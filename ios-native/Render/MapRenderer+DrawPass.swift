import UIKit
import MetalKit
import LieguojiCore

extension MapRenderer {

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    /// 在 CPU 单次预算出四季色温系数与四季权重 `(winter, spring, summer, autumn)`，海陆片元零三角函数、零噪声运算。
    /// 政区模式下陆地色温严格克制（≤ ±3.5%），杜绝秋冬白雪/赭染把列国国色盖灰或混色；地形模式保留饱满四季色貌。
    private static func seasonalTints(phase: Float, lighting: Float, terrainMode: Bool) -> (land: SIMD4<Float>, sea: SIMD4<Float>, weights: SIMD4<Float>) {
        guard lighting.isFinite, phase.isFinite, lighting > 0.01, phase >= 0 else { return (SIMD4(1, 1, 1, 1), SIMD4(1, 1, 1, 1), SIMD4(0, 0, 0, 0)) }
        let ang = phase * Float.pi * 2
        func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
            let t = max(0, min(1, (x - a) / (b - a)))
            return t * t * (3 - 2 * t)
        }
        let wWinter = smooth(-0.14, 0.84, cos(ang))
        let wSpring = smooth(-0.14, 0.84, sin(ang))
        let wSummer = smooth(-0.14, 0.84, -cos(ang))
        let wAutumn = smooth(-0.14, 0.84, -sin(ang))
        let wSum = max(0.001, wWinter + wSpring + wSummer + wAutumn)
        let nW = wWinter / wSum, nSp = wSpring / wSum, nSu = wSummer / wSum, nA = wAutumn / wSum

        let landS = SIMD3<Float>(0.956, 1.058, 0.980) * nSp
            + SIMD3<Float>(1.052, 1.028, 0.924) * nSu
            + SIMD3<Float>(1.118, 0.982, 0.846) * nA
            + SIMD3<Float>(0.916, 0.962, 1.074) * nW
        let seaS = SIMD3<Float>(0.946, 1.052, 1.024) * nSp
            + SIMD3<Float>(1.024, 1.044, 0.978) * nSu
            + SIMD3<Float>(1.054, 0.974, 0.916) * nA
            + SIMD3<Float>(0.896, 0.950, 1.078) * nW
        let kLand = min(1, lighting) * (terrainMode ? 0.92 : 0.28)
        let kSea = min(1, lighting) * 0.88
        let lt = SIMD3<Float>(1, 1, 1) + (landS - SIMD3<Float>(1, 1, 1)) * kLand
        let st = SIMD3<Float>(1, 1, 1) + (seaS - SIMD3<Float>(1, 1, 1)) * kSea
        return (SIMD4(lt.x, lt.y, lt.z, 1), SIMD4(st.x, st.y, st.z, 1), SIMD4(nW, nSp, nSu, nA))
    }

    private func finishOpening(at time: CFTimeInterval, presented: Bool) {
        guard let ready = onOpeningFrame else { return }
        onOpeningFrame = nil
        ready(time, presented)
    }

    // A stationary finger can put a paused map to sleep before the gesture ends.
    // Coalesce redraws during a drag, then request one full-detail frame.
    @MainActor private func restoreGrainWhenStill(in view: MTKView) {
        guard !grainRestorePending else { return }
        grainRestorePending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self, weak view] in
            guard let self else { return }
            self.grainRestorePending = false
            guard !self.released, let view, view.delegate === self, view.window != nil,
                  self.lastLightGrainAt > 0 else { return }
            if CACurrentMediaTime() - self.lastLightGrainAt < 0.075 {
                self.restoreGrainWhenStill(in: view)
            } else {
                view.setNeedsDisplay()
            }
        }
    }

    @MainActor func draw(in view: MTKView) {
        guard !released else { return }
        let size = view.bounds.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        lastViewportSize = size
        let probe = Self.frameProbe
        if surface.request(in: view, renderer: self, probe: probe,
                           interactive: metalLabels?.isInteracting == true) { return }

        // UIKit labels have to present in the same transaction as their map.
        let started = CACurrentMediaTime()
        guard submissions.begin() else {
            PerfLog.stages.recordGPUBackpressure()
            probe?.saturated += 1
            return
        }
        let allowed = CACurrentMediaTime()
        probe?.gateMs.append((allowed - started) * 1000)
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else {
            submissions.finish()
            probe?.missingDrawable += 1
            return
        }
        let acquired = CACurrentMediaTime()
        probe?.nextDrawableMs.append((acquired - allowed) * 1000)
        guard let buffer = queue.makeCommandBuffer() else {
            submissions.finish()
            probe?.missingDrawable += 1
            return
        }
        let ready = CACurrentMediaTime()
        probe?.commandBufferMs.append((ready - acquired) * 1000)
        encodeFrame(in: view, pass: pass, drawable: drawable, buffer: buffer, probe: probe,
                    started: started, wait: ready - started, backgroundWait: nil)
    }

    // Both paths own exactly one submission slot on entry. Only a committed
    // buffer transfers responsibility for it to the GPU completion callback.
    @MainActor func encodeFrame(in view: MTKView, pass: MTLRenderPassDescriptor, drawable: CAMetalDrawable,
                     buffer: MTLCommandBuffer, probe: FrameProbe?, started tDrawStart: CFTimeInterval,
                     wait: CFTimeInterval, backgroundWait: CFTimeInterval?) {
        defer { PerfLog.stages.record(.draw, ms: (CACurrentMediaTime() - tDrawStart) * 1000) }
        var submitted = false
        defer {
            if !submitted { submissions.finish() }
            surface.didEncode(submitted, in: view)
        }
        let size = view.bounds.size
        let waitMs = wait * 1000
        PerfLog.stages.record(.gpuWait, ms: waitMs)
        if let probe {
            probe.drawableWait.append(waitMs)
            probe.screenHz = view.window?.windowScene?.screen.maximumFramesPerSecond ?? 0
        }
        let recordGPU = PerfLog.isRecording
        buffer.addCompletedHandler { [weak self, weak view, gate = submissions] command in
            let cost = command.status == .completed ? command.gpuEndTime - command.gpuStartTime : 0
            if recordGPU, cost > 0 { PerfLog.stages.record(.gpu, ms: cost * 1000) }
            guard gate.finish(gpuCost: cost, completedAt: CACurrentMediaTime()) else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                guard gate.consumeWake(), let self, !self.released, let view,
                      view.window != nil, view.delegate === self else { return }
                view.setNeedsDisplay()
            }
        }
        let now = CACurrentMediaTime()
        frameTime = MarchFrame.timestamp(now: now, previous: frameTime,
                                         layerPose: metalLabels == nil ? pinnedFrameTime : nil)
        pinnedFrameTime = nil
        combatClock.tick(frameTime, moving: simDaysPerSecond > 0.001)
        if gpuAirCount > 0 { flights.tick(frameTime, playing: simDaysPerSecond > 0.001) }
        var spriteProgress: Float = advanceChase(at: frameTime)
        if !camera.isValid {
            camera = MapCamera.cover(map: (Double(map.width), Double(map.height)), viewport: (Double(size.width), Double(size.height)))
        }
        let targetTex = pass.colorAttachments[0].texture ?? drawable.texture
        let dw = min(targetTex.width, drawable.texture.width), dh = min(targetTex.height, drawable.texture.height)
        guard dw > 0, dh > 0 else { return }

        let lightStrength: Float = (display.lighting ?? true) ? (Energy.hot ? 0.55 : 1.0) : 0.0
        let isTerrainMode = (mode == .terrain)
        let ready = landscape.map { $0.length >= vertexCount * 4 } ?? false
        let weight = baseBlend.advance(enabled: ready && wantsLandscape, now: frameTime,
                                        reducedMotion: UIAccessibility.isReduceMotionEnabled)
        // 外交、经济等专题填色必须可辨，地形专题仍沿用自己的材质。
        let landscapeWeight: Float = ready && mode == .political && fills == nil && viewKey.isEmpty ? weight : 0
        let tints = Self.seasonalTints(phase: seasonPhase, lighting: lightStrength, terrainMode: isTerrainMode)
        let waterDetail = (display.mapDetail ?? true) && !(display.reducedMapFX ?? false) && !Energy.hot
        seaSurface.tick(frameTime, animate: simDaysPerSecond > 0.001 && waterDetail &&
                        (display.ambientMapFX ?? true) && !UIAccessibility.isReduceMotionEnabled)
        var u = Uniforms(
            viewport: SIMD2(Float(size.width), Float(size.height)),
            center: SIMD2(Float(camera.centerX), Float(camera.centerY)),
            scale: Float(camera.scale),
            halfWidth: 0,
            alpha: 1,
            time: Float(frameTime.truncatingRemainder(dividingBy: 3600)),
            lighting: lightStrength,
            mapWidth: max(1, map.width),
            mapHeight: max(1, map.height),
            pad: seasonPhase,
            iconZoom: Float(Self.iconZoom(camera.scale) * regionalIconFactor),
            pad2: isTerrainMode ? 1.0 : landscapeWeight,
            pad3: landscapeWeight,
            seaDepthBias: 0,
            landTint: tints.land,
            seaTint: tints.sea,
            seasonWeights: tints.weights,
            fxParams: SIMD4(
                Float(max(0.0, min(1.6, display.hillshadeDepth ?? 1.0))),
                (display.bathymetryLines ?? true) ? 1.0 : 0.0,
                (display.cloudShadows ?? true) ? 1.0 : 0.0,
                Float(max(0.6, min(1.6, display.borderWidthScale ?? 1.0)))
            ),
            fxParams2: SIMD4(
                Float(max(0.0, min(1.6, display.borderHaloStrength ?? 1.0))),
                Float(max(0.2, min(1.5, display.weatherIntensity ?? 1.0))),
                waterDetail ? (shorePacked ? (lakeMask.isEmpty ? 2 : 3) : 1) : 0,
                Float(seaSurface.time)
            )
        )
        u.cameraBasis = SIMD4<Float>(camera.basis)
        let grainMoving = metalLabels?.isInteracting == true && lastGrainCamera != nil &&
            lastGrainCamera != camera && captureRequest == nil && !view.presentsWithTransaction
        if grainBudget.useLightGrain(scale: camera.scale, moving: grainMoving, at: now) {
            u.lightGrain = 1
        }
        // The sea uses RGB only. Keep the CPU/Metal uniform layout unchanged.
        let allowCover = waterDetail && wantsTerrainCover && fills == nil &&
            (isTerrainMode || (mode == .political && viewKey.isEmpty))
        if allowCover && deferredTerrainCover && !Energy.hot { bakeProceduralReliefAsync(for: map) }
        u.seaTint.w = allowCover ? (terrainCover?.phase ?? 0) : 0
        // One phase for the city, terrain and water. The spare tint lane
        // keeps the existing Metal layout and the political overview intact.
        let dusk = Float(min(1, max(0, (camera.scale - 6) / 4)))
        u.landTint.w = display.tabletop == false || !display.cityIcons
            ? 0 : lampLevel * dusk * dusk * (3 - 2 * dusk)
        let showSky = display.ambientMapFX != false && display.reducedMapFX != true
        let animatedSky = showSky && gpuWeatherActive && simDaysPerSecond > 0.001 &&
            !UIAccessibility.isReduceMotionEnabled && !Energy.hot
        weatherClock.tick(frameTime, moving: animatedSky)
        if !showSky { u.fxParams.z = 0 }
        u.weatherState = SIMD4(showSky && weatherTexture != nil && weatherVisibility.draw ? 1 : 0,
                               proceduralReliefTex != nil ? 1 : 0,
                               Float(weatherClock.phase.truncatingRemainder(dividingBy: 3600)),
                               waterDetail && showSky && display.showRainSnowHeat != false ? 1 : 0)
        if snowTexture != nil {
            if allowsSnowMelt, let age = groundSnow.age(on:snowTimeline.day) {
                u.snowState = SIMD2(age,Float(GroundSnow.duration))
            } else {
                groundSnow.forgetDrifts()
                snowTexture = nil
            }
        }
        let uniformLength = MemoryLayout<Uniforms>.stride
        let fullScissor = MTLScissorRect(x: 0, y: 0, width: dw, height: dh)

        let vpW = Double(size.width), vpH = Double(size.height)
        let box = camera.screenBounds(map: (Double(map.width), Double(map.height)), viewport: (vpW, vpH))
        let mapTL = (x: box.minX, y: box.minY), mapBR = (x: box.maxX, y: box.maxY)
        let pxScaleX = Double(dw) / max(1, vpW), pxScaleY = Double(dh) / max(1, vpH)
        let rawX0 = (mapTL.x * pxScaleX).isFinite ? mapTL.x * pxScaleX : 0
        let rawY0 = (mapTL.y * pxScaleY).isFinite ? mapTL.y * pxScaleY : 0
        let rawX1 = (mapBR.x * pxScaleX).isFinite ? mapBR.x * pxScaleX : Double(dw)
        let rawY1 = (mapBR.y * pxScaleY).isFinite ? mapBR.y * pxScaleY : Double(dh)
        let sx0 = Int(max(0, min(Double(dw), floor(rawX0))))
        let sy0 = Int(max(0, min(Double(dh), floor(rawY0))))
        let sx1 = Int(max(Double(sx0), min(Double(dw), ceil(rawX1))))
        let sy1 = Int(max(Double(sy0), min(Double(dh), ceil(rawY1))))
        let mapScissor = MTLScissorRect(x: sx0, y: sy0, width: sx1 - sx0, height: sy1 - sy0)
        let deskVisible = camera.exposesDesk(map: (Double(map.width), Double(map.height)), viewport: (vpW, vpH))
        let minColorBytes = vertexCount * 16
        let minFieldBytes = vertexCount * 8
        let canDrawLand = indexCount > 0 && vertexCount > 0 && positions.length >= minFieldBytes && colors.length >= minColorBytes
        let cities = reveal >= 1 && canDrawLand && mapScissor.width > 0 && mapScissor.height > 0
            ? settlements(camera: camera, viewport: (vpW, vpH)) : []
        // Match the draw list asynchronously off the main thread so panning at 13×+ never stalls draw(in:).
        if camera.scale > 13, !cities.isEmpty, let roads = settlementLayout?.roads {
            requestSettlementRoutes(for: cities, roads: roads)
        } else if visibleRoutes != nil || approachVertexCount > 0 || !roadSites.isEmpty ||
            routeActiveWorkerID != 0 || routePendingRequest != nil {
            clearSettlementRoutes()
        }
        let ridgesReady = (display.mapDetail ?? true) && display.tabletop != false
            && canDrawLand && palaceAssets != nil && landDepthState != nil && seaDepthState != nil
        let showRidges = ridgesReady && camera.scale > 8
        // 放大至 4.5× 以上即提前异步预建山脊网格，消除跨越 8× 倍率门槛时的瞬间顿挫与突显。
        if showRidges || (ridgesReady && reveal >= 1 && !Energy.hot && camera.scale > 4.5) {
            prepareRidges()
        }
        drewSummit = false
        updateFieldDetail(enabled: showArmies && !armySprites.isEmpty && display.tabletop != false &&
            canDrawLand && reveal >= 1 && camera.pitch > 0.02 && camera.scale > 10 &&
            palaceAssets != nil && landDepthState != nil && seaDepthState != nil && noDepthState != nil)
        studies.beginFrame(scale:camera.scale,enabled:canDrawLand && display.tabletop != false &&
            display.mapDetail != false && reveal >= 1 && camera.pitch > 0.02)
        let closeToPier = camera.scale >= 13
        let settlementsChanged = cities != drawnSettlements
        if pierPinsDirty || pierMagnified != closeToPier || (closeToPier && settlementsChanged) {
            pierMagnified = closeToPier
            alignPierPins(closeToPier ? cities : [])
        }
        if precinctDirty || settlementsChanged || precinctThresholds.needsRefresh(scale: camera.scale) {
            updatePrecinctPins(cities)
        }
        if settlementsChanged {
            updateMarchSites(cities)
            if cities.isEmpty {
                drawnSettlements = []
                metalLabels?.palaceCenter = nil
                metalLabels?.setSettlementModels([])
            }
        }

        // v14.0.0/v16.4.0：每帧动画态按 VSync 实时推进 120Hz 路径航位推演/单调三次 Hermite；若平移动态移出视锥裁剪安全区亦立即补齐可见军团！
        if showArmies && !armySprites.isEmpty {
            if !portraitOverview.active && !cityMarches.isEmpty && formationBasis != camera.basis { armyFramePending = true }
            if !portraitOverview.active && !gangways.isEmpty && (gangwayBasis != camera.basis || gangwayScale != camera.scale) {
                armyFramePending = true
            }
            let needsFrustumRefill: Bool = {
                guard !culledWorldRect.isNull else { return false }
                let vis = currentVisibleWorldRect(paddingMultiplier: 1.0)
                return !vis.isNull && !culledWorldRect.contains(vis)
            }()
            // advanceChase 已按当前帧统一计算路径是否仍在推进，无需再次扫描 pathMotions。
            if armyFramePending || chasing || !dying.isEmpty || needsFrustumRefill ||
                usesCompactArmies != compactArmies || markerGroupingChanged || siegeLayoutChanged() {
                // 手势帧的时间可能早于刚收到的数据。即使动画已经结束，仍须提交最后一次变更。
                rebuildArmies(at: armyFramePending ? max(legStart, frameTime) : frameTime)
            }
        }
        let refreshedGlyphs = metalLabels?.flushMipmapsIfNeeded(commandBuffer: buffer, now: frameTime) == true

        // 深度缓冲纯片上 SRAM 暂态使用（.dontCare 零 DRAM 带宽写回）
        pass.depthAttachment.clearDepth = 1.0
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else {
            if refreshedGlyphs { metalLabels?.retryMipmapFlush() }
            return
        }
        if let noDepthState { encoder.setDepthStencilState(noDepthState) }

        func quad(_ texture: MTLTexture?, _ pipeline: MTLRenderPipelineState, x: Float, y: Float, width: Float, height: Float, seaPass: Bool = false) {
            guard let texture else { return }
            var q = QuadUniforms(origin: SIMD2(x, y), size: SIMD2(width, height))
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
            encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            var cells = 1
            if seaPass {
                let patch = waterDetail && shorePacked && reveal >= 1 && display.tabletop != false
                    ? OceanPatch.visible(camera, width: vpW, height: vpH, mapWidth: width, mapHeight: height) : nil
                cells = patch?.cells ?? 1
                var grid = patch?.descriptor ?? .zero
                encoder.setVertexBytes(&grid, length: MemoryLayout<SIMD4<Float>>.stride, index: 4)
                encoder.setVertexTexture(texture, index: 0)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6*cells)
        }
        // The same scale can show the whole map on an iPad or a small part of it on a phone.
        // Mesh chunks enclose complete primitives, including triangles that cross a tile edge.
        let detailWorldRect = ViewportCoverage.clipped(
            currentVisibleWorldRect(paddingMultiplier: 1.08, includeMarkerMargin: false),
            mapWidth: map.width, mapHeight: map.height)
        let zoomCull = !detailWorldRect.isNull
        // Wide strokes need extra space for their screen-space expansion. Keep the smaller
        // ordered detail lists on their existing near-view path to avoid broad CPU index uploads.
        let visibleWorldRect = zoomCull ? currentVisibleWorldRect(paddingMultiplier: 1.08) : .null
        let orderedWorldRect = camera.scale > 2.2 ? detailWorldRect : CGRect.null

        func colored(_ layer: (buffer: MTLBuffer, count: Int)?, alpha: Float = 1, detail: OrderedDetailPass? = nil) {
            guard let layer, layer.count > 0, alpha > 0 else { return }
            u.alpha = alpha
            encoder.setRenderPipelineState(coloredPipeline)
            encoder.setVertexBuffer(layer.buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            if detail?.draw(visible: orderedWorldRect, count: layer.count, device: device, encoder: encoder, command: buffer) != true {
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.count)
            }
            u.alpha = 1
        }
        func coloredChunked(_ layer: ChunkedVertexLayer?, alpha: Float = 1) {
            guard let layer, layer.count > 0, alpha > 0 else { return }
            u.alpha = alpha
            encoder.setRenderPipelineState(coloredPipeline)
            encoder.setVertexBuffer(layer.buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            layer.draw(encoder: encoder, visibleRect: detailWorldRect, cull: zoomCull)
            u.alpha = 1
        }
        func cartographicStrokes(_ layer: (buffer: MTLBuffer, count: Int)?, start: Int = 0,
                                  alpha: Float, cap: Float, detail: OrderedDetailPass? = nil) {
            guard let layer, start >= 0, start < layer.count, (layer.count-start).isMultiple(of:6),
                  alpha > 0 else { return }
            var strokes = u
            strokes.alpha = alpha
            strokes.pad3 = -cap
            encoder.setRenderPipelineState(coloredPipeline)
            encoder.setVertexBuffer(layer.buffer,offset:start*6*MemoryLayout<Float>.stride,index:0)
            encoder.setVertexBytes(&strokes,length:uniformLength,index:2)
            if detail?.draw(visible: orderedWorldRect, count: layer.count - start, device: device, encoder: encoder, command: buffer) != true {
                encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:layer.count-start)
            }
        }
        func borderSdf(_ layer: (buffer: MTLBuffer, count: Int)?, alpha: Float = 1, shelf: Float = 0) {
            guard let layer, layer.count > 0, layer.count.isMultiple(of: 6), alpha > 0 else { return }
            var ink = u
            ink.alpha = alpha
            ink.pad3 = shelf
            encoder.setRenderPipelineState(borderSdfPipeline)
            encoder.setVertexBuffer(layer.buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&ink, length: uniformLength, index: 2)
            encoder.setFragmentBytes(&ink, length: uniformLength, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.count)
        }
        func borderSdfChunked(_ layer: ChunkedVertexLayer?, alpha: Float = 1, shelf: Float = 0) {
            guard let layer, layer.count > 0, layer.count.isMultiple(of: 6), alpha > 0 else { return }
            var ink = u
            ink.alpha = alpha
            ink.pad3 = shelf
            encoder.setRenderPipelineState(borderSdfPipeline)
            encoder.setVertexBuffer(layer.buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&ink, length: uniformLength, index: 2)
            encoder.setFragmentBytes(&ink, length: uniformLength, index: 2)
            layer.draw(encoder: encoder, visibleRect: visibleWorldRect, cull: zoomCull)
        }

        var encodedMarkers = false, encodedBadgePass = false
        var encodedPortBadges = false, encodedPortLandmarks = false
        if mapScissor.width > 0 && mapScissor.height > 0 {
            encoder.setScissorRect(mapScissor)
            // Shaders branch on weatherState before sampling. Bind a valid
            // fallback during initial loading and on a cloudless map.
            encoder.setFragmentTexture(weatherTexture ?? sea ?? parchment, index: 7)
            encoder.setFragmentTexture(proceduralReliefTex ?? sea ?? parchment, index: 8)
            encoder.setFragmentTexture(terrainCover?.texture ?? sea ?? parchment, index: 9)
            encoder.setFragmentTexture(snowTexture ?? sea ?? parchment, index: 10)
            encoder.setFragmentTexture(sea ?? parchment, index: 11)
            let stage = reveal
            func ramp(_ from: Float) -> Float {
                let t = min(1, max(0, (stage - from) / 0.14))
                return t * t * (3 - 2 * t)
            }

            // 1 & 2. v11.0.0 Early-Z 深度零过绘顺序：
            // 常规模式（stage >= 1）先绘不透明陆地写深度 z=0，再绘海面做 depth < 1.0 硬件早剔，跳过 60–80% 陆下无效海面片元！
            // 开卷动画阶段（stage < 1）维持海面先绘、陆地渐现。

            // Keep the original overlay when tiles might be drawn between land
            // and relief, or when the land shader would skip its height sample.
            let wantsRelief = stage >= 1 && canDrawLand && (display.lighting ?? true) &&
                (display.mapDetail ?? true) && u.fxParams.x > 0.05 && landOnlyDepthState != nil
            let mayDrawSatellite = !activeHistoricalRegion.isEmpty && map.meta.regionalMapRegion == nil
            var landInk = u
            if wantsRelief, !mayDrawSatellite, waterDetail, u.lighting > 0.01,
               landDepthState != nil, seaDepthState != nil, let atlas = proceduralReliefTex,
               ReliefComposition.canReuse(scale: camera.scale, pitchCosine: camera.basis.z,
                                          pixelsPerPoint: min(pxScaleX, pxScaleY),
                                          mapWidth: map.width, mapHeight: map.height,
                                          texelsX: atlas.width, texelsY: atlas.height) {
                // The width lane is unused by land fragments. Never modify the
                // vertex or line uniforms shared with labels, strokes and sea.
                landInk.halfWidth = ReliefComposition.strength(depth: u.fxParams.x, terrain: isTerrainMode,
                                                              thematic: fills != nil, satellite: false)
                probe?.reliefInLand += 1
            }

            func drawLandPass() {
                guard canDrawLand else { return }
                if stage < 1, let rb = revealBuffers(), rb.terrain.length >= minColorBytes, rb.fields.length >= minFieldBytes {
                    var r = SIMD4<Float>(Self.paper.r, Self.paper.g, Self.paper.b, stage)
                    var radius = LaunchCeremony.pigmentFront(stage)
                    encoder.setRenderPipelineState(revealPipeline)
                    encoder.setVertexBuffer(rb.terrain, offset: 0, index: 3)
                    encoder.setVertexBuffer(rb.fields, offset: 0, index: 4)
                    encoder.setFragmentBytes(&r, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    encoder.setFragmentBytes(&radius, length: MemoryLayout<Float>.stride, index: 1)
                    encoder.setFragmentBytes(&landInk, length: uniformLength, index: 2)
                } else if fading, let previous = previousColors, previous.length >= minColorBytes {
                    var t = SIMD2<Float>(clock(frameTime), LandFade.duration)
                    encoder.setRenderPipelineState(fadePipeline)
                    encoder.setVertexBuffer(previous, offset: 0, index: 3)
                    prevColorBufferPool.recordRead(in: buffer)
                    encoder.setVertexBytes(&t, length: MemoryLayout<SIMD2<Float>>.stride, index: 4)
                    encoder.setFragmentBytes(&landInk, length: uniformLength, index: 2)
                } else {
                    if previousColors != nil { previousColors = nil }
                    encoder.setRenderPipelineState(cellPipeline)
                    encoder.setFragmentBytes(&landInk, length: uniformLength, index: 2)
                }
                // 未启用底图时绑定已存在的缓冲作为合法占位，着色器不会读取。
                encoder.setVertexBuffer(landscape ?? colors, offset: 0, index: 5)
                encoder.setVertexBuffer(positions, offset: 0, index: 0)
                encoder.setVertexBuffer(colors, offset: 0, index: 1)
                colorBufferPool.recordRead(in: buffer)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                if let landChunks {
                    landChunks.draw(encoder: encoder, visibleRect: detailWorldRect, cull: zoomCull)
                } else {
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
                }
            }

            if stage >= 1 && canDrawLand, let landDepthState, let seaDepthState {
                encoder.setDepthStencilState(landDepthState)
                drawLandPass()
                // Land is 0. Only the map sea writes 1/32, leaving the desk at 1.
                // Buildings can now project eaves over water without punching through the scroll.
                // Restore read-only comparison before maritime borders and relief.
                if let assets = palaceAssets, !cities.isEmpty || drawFigures {
                    u.seaDepthBias = 1.0 / 32.0
                    encoder.setDepthStencilState(assets.baseSeaDepth)
                } else {
                    encoder.setDepthStencilState(seaDepthState)
                }
                quad(sea, seaPipeline, x: 0, y: 0, width: map.width, height: map.height, seaPass: true)
                u.seaDepthBias = 0
                encoder.setDepthStencilState(seaDepthState)
                // v38.0.7 真实海上领土图层（严格复用 Early-Z 海域深度测试，仅画在海面上零压盖陆地）
                if let mFill = maritimeOverlay, mFill.count > 0 {
                    let fillAlpha: Float = (viewKey == "maritime") ? 0.62 : 0.16
                    colored(mFill, alpha: fillAlpha)
                }
                if let mBorder = maritimeBorderLines, mBorder.count > 0 {
                    let lineAlpha: Float = (viewKey == "maritime") ? 0.92 : 0.42
                    borderSdf(mBorder, alpha: lineAlpha)
                }
                if let noDepthState { encoder.setDepthStencilState(noDepthState) }
            } else {
                quad(sea, seaPipeline, x: 0, y: 0, width: map.width, height: map.height, seaPass: true)
                if let mFill = maritimeOverlay, mFill.count > 0 {
                    let fillAlpha: Float = (viewKey == "maritime") ? 0.62 : 0.16
                    colored(mFill, alpha: fillAlpha)
                }
                if let mBorder = maritimeBorderLines, mBorder.count > 0 {
                    let lineAlpha: Float = (viewKey == "maritime") ? 0.92 : 0.42
                    borderSdf(mBorder, alpha: lineAlpha)
                }
                drawLandPass()
            }

            // 2.5. 8K–16K 真实卫星地貌 GPU 瓦片金字塔叠层（v38.9.5：复用 Early-Z 陆地深度严格裁切于实绘陆面内，绝不溢出海域投出重影）
            var drewSatelliteRelief = false
            // LGTR v1/v2 的经纬矩形与新版等积投影不重合。新局由下方的本局高程绘制山影。
            if stage >= 1 && canDrawLand && !activeHistoricalRegion.isEmpty && (display.mapDetail ?? true),
               map.meta.regionalMapRegion == nil, let landOnlyDepthState {
                let tiles = MapTileStreamer.shared.visibleTiles(
                    region: activeHistoricalRegion,
                    device: device,
                    camera: camera,
                    viewport: size,
                    mapWidth: map.width,
                    mapHeight: map.height
                )
                if !tiles.isEmpty {
                    drewSatelliteRelief = true
                    u.alpha = isTerrainMode ? 0.48 : (fills == nil ? 0.20 : 0.12)
                    encoder.setDepthStencilState(landOnlyDepthState)
                    encoder.setRenderPipelineState(reliefTilePipeline)
                    encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                    encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                    encoder.setFragmentSamplerState(sampler, index: 0)
                    for tile in tiles {
                        var q = QuadUniforms(origin: SIMD2(tile.x, tile.y), size: SIMD2(tile.w, tile.h))
                        encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
                        var crop = tile.uvRect
                        encoder.setFragmentBytes(&crop, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
                        encoder.setFragmentTexture(tile.texture, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                    }
                    if let noDepthState { encoder.setDepthStencilState(noDepthState) }
                    u.alpha = 1
                }
            } else {
                MapTileStreamer.shared.cancelVisibleRequests()
            }

            // 2.6. v39.3.7 激活 GPU Compute 3D MDOW 地形晕渲叠层（全架空/自定义/未配卫星瓦片的历史地图与地形模式通享，硬件 Early-Z 零海域溢出）
            if wantsRelief, landInk.halfWidth == 0, !drewSatelliteRelief || isTerrainMode,
               let pTex = proceduralReliefTex, let landOnlyDepthState {
                probe?.reliefOverlay += 1
                u.alpha = ReliefComposition.strength(depth: u.fxParams.x, terrain: isTerrainMode,
                                                     thematic: fills != nil, satellite: drewSatelliteRelief)
                var q = QuadUniforms(origin: SIMD2(0, 0), size: SIMD2(map.width, map.height))
                encoder.setDepthStencilState(landOnlyDepthState)
                encoder.setRenderPipelineState(proceduralReliefPipeline)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentTexture(pTex, index: 0)
                encoder.setFragmentSamplerState(sampler, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                if let noDepthState { encoder.setDepthStencilState(noDepthState) }
                u.alpha = 1
            }

            // The band follows the exact shared edge, below roads and city
            // furniture. The borders toggle controls ink only, not the beach.
            var drewShelf: Float = 0
            if stage >= 1 && canDrawLand && waterDetail && fills == nil &&
                u.scale > 3.8 && u.fxParams2.z > 1.5 && (isTerrainMode || (mode == .political && viewKey.isEmpty)) {
                prepareLakeShelf()
                if let shelf = lakeShelf {
                    encoder.setRenderPipelineState(lakeShelfPipeline)
                    encoder.setVertexBuffer(shelf.buffer,offset:0,index:0)
                    encoder.setVertexBytes(&u,length:uniformLength,index:2)
                    encoder.setFragmentBytes(&u,length:uniformLength,index:2)
                    // Keep original triangle order and vertex_id % 3 for headland turns.
                    if shelf.detail?.draw(visible: detailWorldRect, count: shelf.count, device: device,
                                          encoder: encoder, command: buffer) != true {
                        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:shelf.count)
                    }
                    drewShelf = shelf.inkMask
                }
            }

            // Let the new slope cover the ink wash continuously rather than
            // cutting a hard hole in the old vegetation layer with its depth.
            if display.vegetation { coloredChunked(relief, alpha:ramp(0.44)*0.94) }
            // Relief precedes roads, rivers, borders and flags so even at a steep
            // pass their domain coordinates and the corresponding taps stay legible.
            if stage >= 1 && canDrawLand && fills == nil && u.scale > 1.8 {
                let raised = showRidges && camera.pitch > 0.02 && u.fxParams.x > 0.05
                if raised { drawRidges(encoder, uniforms:&u) }
                drawLandscapePlots(encoder, uniforms:&u, raised:raised)
            }

            // 3. 接战留国色彩墨，停战收墨。
            if !allowsMarchInk && (marchInk.active || !awaitingContact.isEmpty) { clearMarchInk() }
            if stage >= 1 && (display.battleGround ?? true) && fills == nil {
                let t0 = CACurrentMediaTime()
                drawWashes(encoder, &u, command: buffer, visibleRect: detailWorldRect, cull: zoomCull)
                if marchInk.active {
                    if inkProjectionCamera != camera || inkProjectionSize != size { projectCombatInk() }
                    let traits = view.traitCollection
                    let appearance = traits[GameAppearanceTrait.self]
                    marchInk.compose(now: combatClock.phase, scale: Float(max(0.001, camera.scale)),
                                     atlas: appearance == .atlas,
                                     dark: appearance.resolvesDark(systemIsDark: traits.userInterfaceStyle == .dark),
                                     visible: detailWorldRect)
                    let length = marchInk.vertices.count * MemoryLayout<Float>.stride
                    if length > 0, let marks = marchInkPool.write(device: device, length: length, capacity: max(8192, length + length / 4), { target in
                        marchInk.vertices.withUnsafeBytes { data in
                            if let base = data.baseAddress { target.contents().copyMemory(from: base, byteCount: length) }
                        }
                    }) {
                        let intensity = Float(max(0.3, min(1.4, display.inkWashIntensity ?? 1.0)))
                        colored((marks, marchInk.vertices.count / 6), alpha: intensity)
                        marchInkPool.recordRead(in: buffer)
                    }
                }
                probe?.wash.append((CACurrentMediaTime() - t0) * 1000)
            }

            // 4. 矢量图层（空间分块近景视口裁剪 + 1 指令 colorFragment / flatFragment）
            if display.provinceLines && portraitOverview.showsProvinceLines { borderSdfChunked(provinceLines, alpha: ramp(0.71)) }
            else if display.provinceLines { borderSdfChunked(provinceLines, alpha: ramp(0.71) * 0.30) }
            if let rivers, rivers.count > 0, stage > 0.18 {
                // v16.0.0 解析古舆图真水文着色器：随当前海面色调动态联动深心/浅岸水色 + 下凹暖褐河岸柔影 + fwidth 抗锯齿 + 活水微澜！
                struct RiverParams {
                    var deepColor: SIMD4<Float>
                    var shallowColor: SIMD4<Float>
                    var bankColor: SIMD4<Float>
                }
                let pal = MapPalette.ocean(display.ocean)
                // v17.2.0 四季水文微调：春汛清碧、夏盛深青、秋澄淡蓝、冬寒霜蓝（零片元开销，CPU 预算）
                let sw = u.seasonWeights
                let wWinter = sw.x, wSpring = sw.y, wAutumn = sw.w
                let sr: Float = 1.0 + wWinter * 0.14 - wSpring * 0.04 + wAutumn * 0.02
                let sg: Float = 1.0 + wWinter * 0.16 + wSpring * 0.06
                let sb: Float = 1.0 + wWinter * 0.18 + wSpring * 0.02 + wAutumn * 0.04
                let deep = SIMD4<Float>(
                    min(1, max(0, (pal.deep.r * 0.78 + MapLayers.river.r * 0.24) * sr)),
                    min(1, max(0, (pal.deep.g * 0.80 + MapLayers.river.g * 0.22) * sg)),
                    min(1, max(0, (pal.deep.b * 0.84 + MapLayers.river.b * 0.20) * sb)),
                    1
                )
                let shallow = SIMD4<Float>(
                    min(1, max(0, (pal.shallow.r * 0.56 + MapLayers.river.r * 0.44) * sr + wWinter * 0.06)),
                    min(1, max(0, (pal.shallow.g * 0.58 + MapLayers.river.g * 0.42) * sg + wWinter * 0.07)),
                    min(1, max(0, (pal.shallow.b * 0.60 + MapLayers.river.b * 0.40) * sb + wWinter * 0.08)),
                    1
                )
                let bank = SIMD4<Float>(0.34 + wWinter * 0.08, 0.27 + wWinter * 0.07, 0.19 + wWinter * 0.07, 1)
                var rp = RiverParams(deepColor: deep, shallowColor: shallow, bankColor: bank)
                u.alpha = ramp(0.18)
                encoder.setRenderPipelineState(riverPipeline)
                encoder.setVertexBuffer(rivers.buffer, offset: 0, index: 0)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&rp, length: MemoryLayout<RiverParams>.stride, index: 3)
                rivers.draw(encoder: encoder, visibleRect: detailWorldRect, cull: zoomCull)
                u.alpha = 1
            }
            if stage > 0.18 { colored(extraRivers, alpha: ramp(0.18)) }
            if display.seaRoutes && portraitOverview.showsSeaRoutes {
                cartographicStrokes(seaLanes,alpha:ramp(0.7)*0.74,cap:2.0)
            }
            if portraitOverview.showsSeaRoutes, let sFlow = strategicFlowLines, sFlow.count > 0, stage >= 0.95 {
                let flowAlpha: Float = (viewKey == "maritime" || viewKey == "economy" || viewKey == "goods") ? 0.88 : 0.42
                borderSdf(sFlow, alpha: flowAlpha)
                strategicFlowPool.recordRead(in: buffer)
            }
            if let arrows = gpuArrows, arrows.count > 0, stage >= 0.95, battleVisibility.arrows {
                u.alpha = 0.94
                encoder.setRenderPipelineState(gpuArrowPipeline)
                encoder.setVertexBuffer(arrows.buffer, offset: 0, index: 0)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: arrows.count)
                gpuArrowsPool.recordRead(in: buffer)
                u.alpha = 1
            }
            if maritimeOverlay != nil { maritimeFillPool.recordRead(in: buffer) }
            if maritimeBorderLines != nil { maritimeBorderPool.recordRead(in: buffer) }
            if display.gridLines == true && stage >= 1 { colored(gridLines) }
            let chart = portraitOverview.showsRegionalNames && (display.mapDetail ?? true)
            if display.mapDetail ?? true {
                colored(ornaments, alpha: portraitOverview.showsRegionalNames ? ramp(0.44) : ramp(0.44) * 0.78, detail: ornamentPass)
            }
            let fineFade = Float(min(1, max(0, (camera.scale - 0.46) / 0.44)))
            if chart && fineFade > 0.01, let fine = fineDetail {
                let strength = ramp(0.44)*fineFade
                colored((fine.buffer,min(postRoadStart,fine.count)), alpha:strength, detail: finePass)
                let focus = display.tabletop == false ? 0 : max(0,min(1,(u.scale-8)/6))
                cartographicStrokes(fine,start:postRoadStart,alpha:strength*(1-focus),cap:1.45,detail:postRoadPass)
            }
            // 开卷和常驻地图沿用同一条岸线，不再逐段绘制重叠的方形端帽。
            borderSdfChunked(coastOutlines, alpha: display.borders ? 1 : 1 - ramp(0.68), shelf:drewShelf)
            if display.borders { borderSdfChunked(frontierOutlines, alpha: ramp(0.75)) }
            // At 13× model footprints have settled. Cache until visible sites
            // change. Camera heading, pitch and the day clock are uniforms.
            if chart, camera.scale > 13, !cities.isEmpty {
                if approachVertexCount > 0, let approachBuf = approachBufferPool.buffer {
                    u.alpha = Float(min(1, (camera.scale-13)/2))
                    encoder.setRenderPipelineState(approachPipeline)
                    encoder.setVertexBuffer(approachBuf, offset: 0, index: 0)
                    encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: approachVertexCount)
                    approachBufferPool.recordRead(in: buffer)
                    u.alpha = 1
                }
            }
            encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
            drawSettlements(cities, encoder: encoder, uniforms: &u)
            if showArmies && !armySprites.isEmpty && camera.scale > 11 {
                drawMiniatures(encoder, uniforms: &u)
            }
            // Rain and snow coat the physical world. Draw labels, standards
            // and bars afterwards, so even a storm cannot cover them.
            let atmosphere: Float = stage >= 0.98 && animatedSky ? weatherPassMode : 0
            if atmosphere > 0 {
                if atmosphere == 5 { probe?.localWeatherFrames += 1 } else { probe?.seasonalFrames += 1 }
                var wu = GPUWeatherUniforms(
                    mode: atmosphere,
                    intensity: min(1.4, gpuWeatherIntensity * u.fxParams2.y),
                    time: u.weatherState.z,
                    scale: Float(camera.scale),
                    viewport: SIMD2(Float(size.width), Float(size.height)),
                    wind: SIMD2(-0.24, 1.0)
                )
                encoder.setRenderPipelineState(gpuWeatherPipeline)
                encoder.setFragmentBytes(&wu, length: MemoryLayout<GPUWeatherUniforms>.stride, index: 0)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            if display.cityIcons && portraitOverview.showsHarbours {
                // v19.0.0 统一由 MetalLabelRenderer 高倍缩放绘制精致圆形城标；要塞/港口/圣地/奇观/古迹（v37.0.0 GPU Instanced SDF 单 DrawCall）收紧至战区近景渐现
                if metalLabels == nil {
                    colored(icons, alpha: ramp(0.85))
                }
                let infraFade = HarbourDetail.opacity(at: camera.scale)
                if infraFade > 0.02, let lm = infraLandmarks, lm.count > 0 {
                    u.alpha = ramp(0.85) * infraFade
                    encoder.setRenderPipelineState(gpuLandmarkPipeline)
                    encoder.setVertexBuffer(lm.buffer, offset: 0, index: 0)
                    var landmarkUniforms = u
                    landmarkUniforms.pad3 = drawFigures && fieldOrder.contains(where: { $0.kind == .pier || $0.kind == .beacon }) ? 1 : 0
                    encoder.setVertexBytes(&landmarkUniforms, length: uniformLength, index: 2)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: lm.count)
                    encodedPortLandmarks = stage >= 1 && !harbourAnchors.isEmpty
                    infraLandmarkPool.recordRead(in: buffer)
                    u.alpha = 1
                }
            }

            // 5.2. v16.3.0 / v38.9.6 纯 Metal GPU Instanced 战火/围城/海港封锁/两栖登陆特效（受战场动画与精简动效开关控制）
            if !(display.reducedMapFX ?? false) && (display.battleAnimations ?? true), stage >= 0.96, let fxBuf = gpuFxBuffer, gpuFxCount > 0, battleVisibility.effects {
                encoder.setRenderPipelineState(gpuFxPipeline)
                encoder.setVertexBuffer(fxBuf, offset: 0, index: 0)
                // 同一批烟火先于军牌绘制。仅改变本次特效用的缩放与时钟。
                var fx = u
                fx.iconZoom *= CombatReadability.effectScale(scale: camera.scale, hot: Energy.hot)
                fx.time = Float(combatClock.phase.truncatingRemainder(dividingBy: 3600))
                encoder.setVertexBytes(&fx, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&fx, length: uniformLength, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuFxCount)
                gpuFxPool.recordRead(in: buffer)
            }

            // 5. 军队、舰队与行军线（v4.1 雕漆军牌 + 航向踏步倾身冲锋微韵，单 Pass 零重复阴影绘制）
            if stage >= 1 {
                if showArmies && display.tabletop != false && display.mapDetail != false && camera.scale > 6 {
                    colored(gangwayBuffer, alpha: min(1, Float((camera.scale - 6) / 5)))
                }
                colored(route)
                if aiDebugMesh != nil { colored(aiDebugMesh, alpha: 0.92) }
                if showArmies && !units.isEmpty {
                    var clock = Float(combatClock.phase.truncatingRemainder(dividingBy: 3600))
                    encoder.setRenderPipelineState(spritePipeline)
                    var spriteUniforms = u
                    // 和近景栈桥徽共享同一条曲线，避免两个锚标在同位置同时满亮。
                    spriteUniforms.halfWidth = encodedPortLandmarks ? HarbourDetail.opacity(at: camera.scale) : 0
                    encoder.setVertexBytes(&spriteUniforms, length: uniformLength, index: 2)
                    encoder.setVertexBytes(&spriteProgress, length: MemoryLayout<Float>.stride, index: 4)
                    encoder.setVertexBytes(&clock, length: MemoryLayout<Float>.stride, index: 5)
                    encoder.setFragmentSamplerState(sampler, index: 0)
                    for unit in units where unit.count > 0 {
                        encoder.setVertexBuffer(unit.buffer, offset: 0, index: 0)
                        encoder.setFragmentTexture(unit.texture, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: unit.count)
                        if unit.port && spriteUniforms.halfWidth < 0.98 { encodedPortBadges = true }
                        unit.pool.recordRead(in: buffer)
                        encodedMarkers = true
                    }
                }
            }


            // 5.3. v38.5.5 / v38.9.8 纯 Metal GPU Instanced 立体空军（受 airRouteMode 开关控制）
            if stage >= 0.96, let airBuf = gpuAirBuffer, airVisibility.draw {
                var airUniforms = u
                airUniforms.time = flights.time
                encoder.setRenderPipelineState(gpuAirPipeline)
                encoder.setVertexBuffer(airBuf, offset: 0, index: 0)
                encoder.setVertexBytes(&airUniforms, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&airUniforms, length: uniformLength, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuAirCount)
                gpuAirPool.recordRead(in: buffer)
            }

            scratchProjectedTroops.removeAll(keepingCapacity: true)
            let icon = Float(mapIconPoints)
            if metalLabels != nil && showArmies && (encodedMarkers || (showTroopBadges && stage >= 0.99)) {
                scratchProjectedTroops.reserveCapacity(lastEvaluatedSprites.count)
                for (index, item) in lastEvaluatedSprites.enumerated() where item.sprite.army > -100_000 {
                    if let projected = MapAnnotationLayout.projectTroop(
                        spriteIdx: index, worldX: item.pos.x, worldY: item.pos.y,
                        spreadX: item.spread.x, spreadY: item.spread.y,
                        markerSize: item.sprite.selected ? icon * 1.3 : icon, camera: camera, viewport: size) {
                        scratchProjectedTroops.append(projected)
                    }
                }
            }

            // 5.5. 国名与地名预留本帧可见军标、选中兵力和工具栏位置。
            if let ml = metalLabels {
                let lblRaw = Float(max(0, min(1, (Double(stage) - 0.72) / 0.26)))
                ml.revealAlpha = lblRaw * lblRaw * (3.0 - 2.0 * lblRaw)
                let markers = encodedMarkers && showArmies && !lastEvaluatedSprites.isEmpty
                let numbers = showTroopBadges && stage >= 0.99
                let military = viewKey == "military"
                if ml.beginAnnotations(camera: camera, viewport: size, icon: icon, revision: troopBadgeRevision,
                                       markers: markers, military: military, numbers: numbers) {
                    if markers {
                        for projected in scratchProjectedTroops where projected.inViewport {
                            let item = lastEvaluatedSprites[projected.spriteIdx]
                            ml.markUnit(x: projected.sx, y: projected.sy, size: projected.markerSize,
                                        viewport: size, badge: numbers && (item.sprite.selected || military))
                        }
                    }
                    ml.endAnnotations(viewport: size)
                }
                ml.drawNations(encoder: encoder, commandBuffer: buffer, uniforms: &u, camera: camera, viewport: size, now: frameTime)
            }

            // 6. 原作羊皮纸正片叠底 + 高倍缩放双尺度无缝宣纸纤维（远景单采样、近景纤毫毕现无糊块）
            if display.parchment, let parchment {
                var q = QuadUniforms(origin: SIMD2(0, 0), size: SIMD2(map.width, map.height))
                encoder.setRenderPipelineState(multiplyPipeline)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentTexture(parchment, index: 0)
                encoder.setFragmentTexture(paperDetail ?? parchment, index: 1)
                encoder.setFragmentSamplerState(sampler, index: 0)
                encoder.setFragmentSamplerState(repeatSampler ?? sampler, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }

            // 6.5. v14.0.0/v20.0.0 纯 Metal 都城/城名 + 120Hz 零延迟军牌兵力条（移除已弃用的每帧 160 军团 armyObstacles 投影空循环）
            if let ml = metalLabels {
                ml.drawCities(encoder: encoder, commandBuffer: buffer, uniforms: &u, camera: camera, viewport: size)
                if stage >= 0.99 && showArmies && showTroopBadges && !lastEvaluatedSprites.isEmpty {
                    let iconPx = Float(mapIconPoints)
                    let policy = TroopBadgePolicy(width: Double(size.width), height: Double(size.height),
                                                  scale: camera.scale, compact: compactArmies, iconPixels: iconPx,
                                                  military: viewKey == "military")
                    var visibleCount = 0, highlandCount = 0
                    for projected in scratchProjectedTroops where projected.inViewport {
                        visibleCount += 1
                        let pos = lastEvaluatedSprites[projected.spriteIdx].pos
                        if let cell = settlementPicker?.cell(atX: pos.x, y: pos.y),
                           map.elevation.indices.contains(cell), map.elevation[cell] >= 44 {
                            highlandCount += 1
                        }
                    }
                    let mountainShare = Float(highlandCount) / Float(max(1, visibleCount))
                    let cfg = ml.troopLayout.begin(scale: camera.scale, visibleUnits: visibleCount,
                                                   mountainShare: mountainShare, militaryView: viewKey == "military")
                    let totals = cfg.mergeActive && policy.allowGroups && !garrisons.isEmpty
                    if policy.showPriority || policy.showSingles || totals { rebuildBadgeCacheIfNeeded() }
                    let priorityOnly = !policy.showSingles && policy.showPriority && hasPriorityBadge
                    if let frame = ml.beginTroopPass(individuals: policy.showSingles, totals: totals, priorityOnly: priorityOnly, revision: troopBadgeRevision,
                                                     encoder: encoder, commandBuffer: buffer, uniforms: &u,
                                                     camera: camera, viewport: size, iconPixels: iconPx) {
                        scratchTroopBadges.removeAll(keepingCapacity: true)
                        scratchTroopBadges.reserveCapacity(min(lastEvaluatedSprites.count, 160))
                        let w = Float(size.width), h = Float(size.height)
                        var combatSlots = policy.combatLimit
                        for projected in scratchProjectedTroops where projected.inViewport {
                            let item = lastEvaluatedSprites[projected.spriteIdx]
                            let sx = projected.sx, sy = projected.sy
                            ml.reserveTroopMarker(x: sx, y: sy, size: projected.markerSize, viewport: size)
                            guard spriteBadgeCache.indices.contains(item.spriteIdx), let b = spriteBadgeCache[item.spriteIdx],
                                  !b.text.isEmpty else { continue }
                            let priority = policy.priority(selected: item.sprite.selected, fighting: item.sprite.fighting,
                                                           retreating: item.sprite.retreating)
                            guard policy.accepts(priority: priority, grouped: totals && b.garrison != nil) else { continue }
                            guard sx >= 15.5, sx + 15.5 <= w, sy >= 0, sy <= h else { continue }
                            if priority == 1 {
                                guard combatSlots > 0 else { continue }
                                combatSlots -= 1
                            }
                            if totals, let g = b.garrison, let province = item.sprite.cityProvince {
                                ml.troopLayout.add(.init(index: scratchTroopBadges.count, nation: item.sprite.nation,
                                                         province: province, x: sx, y: sy, count: g.count, capacity: g.capacity))
                            }
                            scratchTroopBadges.append(.init(key: item.sprite.key, worldX: item.pos.x, worldY: item.pos.y,
                                spreadPxX: projected.spreadX, spreadPxY: projected.spreadY, sx: sx, sy: sy,
                                text: b.text, ratio: b.ratio, nationColor: b.color,
                                priority: priority))
                        }
                        if !scratchTroopBadges.isEmpty {
                            ml.drawTroopBadges(scratchTroopBadges, frame: frame, encoder: encoder,
                                               commandBuffer: buffer, uniforms: &u)
                        }
                    }
                } else {
                    ml.clearTroopBadges()
                }
                ml.drawRegionalLabels(encoder: encoder, commandBuffer: buffer, uniforms: &u)
                ml.reserveUnbadgedSieges(encodedMarkers && stage >= 0.99 ? siegeProjections : [],
                                         camera: camera, viewport: size, icon: Float(mapIconPoints), revision: troopBadgeRevision)
                encodedBadgePass = showTroopBadges && stage >= 0.99
            }
        }

        // Cover the four exterior regions once, after all map detail. An opaque
        // leaf prevents tilted or oversized marks from bleeding into its margin.
        if deskVisible {
            let mountTraits = view.traitCollection
            let mountAppearance = mountTraits[GameAppearanceTrait.self]
            let mountDark: Float = mountAppearance.resolvesDark(systemIsDark: mountTraits.userInterfaceStyle == .dark) ? 1 : 0
            let mountAtlas: Float = mountAppearance == .atlas ? 1 : 0
            let width = ScrollMountLayout.rollerWidth(chart: SIMD2(u.mapWidth,u.mapHeight) * u.scale, viewport: u.viewport)
            var mountStyle = SIMD4<Float>(mountDark, mountAtlas, 20.0, scrollArt == nil ? 0 : width)
            let rawBands = ScrollMountLayout.bands(width: u.mapWidth, height: u.mapHeight, camera: camera,
                viewport: u.viewport, decorated: display.scrollMount ?? display.darkEdges)
            let hud = metalLabels?.labelHUD ?? MapHUDLayout()
            var bands = MapAnnotationLayout.portraitFraming(rawBands: rawBands, mapWidth: u.mapWidth,
                mapHeight: u.mapHeight, scale: u.scale, viewport: size, chrome: hud).bands
            if size.height > size.width && portraitOverview.active {
                let fitScale = MapCamera.scaleBounds(map: (Double(map.width), Double(map.height)), viewport: (vpW, vpH)).lowerBound
                let weight = camera.portraitFrameWeight(viewport: size, mapWidth: Double(map.width), fitScale: fitScale)
                if weight > 0 {
                    // 使用按屏宽稳定的常规安全留白，避免微操条/天气条/提示横幅弹出时卷轴底纸上下跳动。
                    let metrics = PortraitFramePolicy.chromeMetrics(width: size.width, height: size.height, wars: 0, dateChars: 10)
                    let restrained = PortraitFramePolicy.restrainedBands(rawBands: bands, mapWidth: u.mapWidth,
                        mapHeight: u.mapHeight, scale: u.scale, viewport: size,
                        topClearance: Float(metrics.topClearance), bottomClearance: Float(metrics.bottomClearance))
                    bands.y += (restrained.bands.y - bands.y) * Float(weight)
                }
            }
            encoder.setScissorRect(fullScissor)
            if let noDepthState { encoder.setDepthStencilState(noDepthState) }
            encoder.setRenderPipelineState(mountPipeline)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
            encoder.setFragmentBytes(&bands, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
            encoder.setFragmentBytes(&mountStyle, length: MemoryLayout<SIMD4<Float>>.stride, index: 4)
            let blank = parchment ?? sea ?? paperDetail
            encoder.setFragmentTexture(scrollArt?.silk ?? blank, index: 0)
            encoder.setFragmentTexture(scrollArt?.roller ?? blank, index: 1)
            encoder.setFragmentTexture(scrollArt?.corner ?? blank, index: 2)
            let backing = scrollArt?.backing
            var crop = ScrollMountLayout.backingCrop(viewport: u.viewport,
                texture: SIMD2(Float(backing?.width ?? 0), Float(backing?.height ?? 0)))
            encoder.setFragmentBytes(&crop, length: MemoryLayout<SIMD2<Float>>.stride, index: 5)
            encoder.setFragmentTexture(backing ?? blank, index: 3)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 4)
        }

        encoder.endEncoding()
        if let probe {
            let encodedAt = CACurrentMediaTime()
            probe.cpuDraw.append((encodedAt - tDrawStart) * 1000)
            let encodeMs = (encodedAt - now) * 1000
            if encodeMs.isFinite && encodeMs >= 0 { probe.encode.append(encodeMs) }
            probe.pendingGPU += 1
            buffer.addCompletedHandler { [weak probe] b in
                let g = (b.gpuEndTime - b.gpuStartTime) * 1000
                DispatchQueue.main.async { [weak probe] in
                    probe?.pendingGPU -= 1
                    if g.isFinite && g >= 0 { probe?.gpu.append(g) }
                }
            }
            #if !targetEnvironment(simulator)
            probe.pendingPresentation += 1
            let gestureStart = sampledGesture
            let moving = lastGrainCamera.map { $0 != camera } ?? (metalLabels?.isInteracting == true)
            let segment = probe.segment
            drawable.addPresentedHandler { [weak probe] d in
                let t = d.presentedTime
                DispatchQueue.main.async { [weak probe] in
                    guard let probe else { return }
                    probe.pendingPresentation -= 1
                    guard t.isFinite && t > 0 else { return }
                    guard t > probe.lastPresent else { probe.unordered += 1; return }
                    if t >= encodedAt { probe.encodeEndToPresent.append((t - encodedAt) * 1000) }
                    if let gestureStart, gestureStart > 0, t >= gestureStart {
                        probe.gestureToPresent.append((t - gestureStart) * 1000)
                    }
                    if probe.lastPresent > 0 { probe.presented.append((t - probe.lastPresent) * 1000) }
                    probe.slices.record(time: t, moving: moving, segment: segment)
                    probe.lastPresent = t
                }
            }
            #endif
        }
        let inputSample = sampledGesture
        sampledGesture = nil
        if let sample = inputSample, gestureReadout != nil {
            PerfLog.stages.record(.gestureToSubmit, ms: (CACurrentMediaTime() - sample) * 1000)
        }
        #if !targetEnvironment(simulator)
        // Include every presented frame of the gesture and its glide. Touch
        // events can arrive less frequently than display refreshes.
        let readout = gestureReadout.flatMap { inputSample != nil || $0.active() ? $0 : nil }
        if let readout {
            let segment = readout.segment
            drawable.addPresentedHandler { [weak readout] presented in
                let time = presented.presentedTime
                guard time.isFinite, time > 0 else { return }
                DispatchQueue.main.async { [weak readout] in
                    guard let readout else { return }
                    // A final presentation may arrive after the link stops.
                    PerfLog.recordPresentation(at: time, input: inputSample, hz: readout.hz,
                                               segment: segment, source: readout)
                    readout.presented(at: time, input: inputSample, segment: segment)
                }
            }
        }
        #endif
        if let id = captureRequest, confirmedCapture?.id != id || confirmedCapture?.camera != camera {
            let painted = camera
            let pixels = view.drawableSize
            let confirm = { [weak self, weak view] in
                guard let self, let view, !self.released, self.captureRequest == id,
                      self.captureView === view, view.delegate === self, view.drawableSize == pixels,
                      self.camera == painted else { return }
                self.confirmedCapture = (id, painted)
            }
            #if targetEnvironment(simulator)
            buffer.addCompletedHandler { result in
                if result.status == .completed { DispatchQueue.main.async { confirm() } }
            }
            #else
            drawable.addPresentedHandler { d in
                if d.presentedTime > 0 { DispatchQueue.main.async { confirm() } }
            }
            #endif
        }
        if onOpeningFrame != nil {
            #if targetEnvironment(simulator)
            buffer.addCompletedHandler { [weak self] command in
                guard command.status == .completed else { return }
                let time = CACurrentMediaTime()
                DispatchQueue.main.async { [weak self] in self?.finishOpening(at: time, presented: false) }
            }
            #else
            drawable.addPresentedHandler { [weak self] target in
                let time = target.presentedTime
                guard time.isFinite, time > 0 else { return }
                DispatchQueue.main.async { [weak self] in self?.finishOpening(at: time, presented: true) }
            }
            #endif
        }
        recordTroopProjection(viewport: size, markers: encodedMarkers, badges: encodedBadgePass)
        recordHarbourProjection(viewport: size, badges: encodedPortBadges, landmarks: encodedPortLandmarks)
        lastGrainCamera = camera
        if u.lightGrain > 0 {
            probe?.lightGrainFrames += 1
            lastLightGrainAt = CACurrentMediaTime()
            restoreGrainWhenStill(in: view)
        } else {
            lastLightGrainAt = 0
        }
        submitted = true
        if view.presentsWithTransaction {
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
        } else {
            buffer.present(drawable)
            buffer.commit()
        }
        if backgroundWait == nil { probe?.syncCommitted += 1 }
        else { probe?.asyncCommitted += 1 }
        // v16.1.0：按合并节拍安排单次闲时 Mipmap 补帧（绝不忙等 120Hz 空转，也不连续帧触发 16MB GPU Blit）
        if let ml = metalLabels, ml.hasDirtyMipmaps && !ml.isInteracting && !mipmapFollowUpScheduled {
            mipmapFollowUpScheduled = true
            let delay = ml.mipmapFlushDelay(now: frameTime)
            if delay <= 0.005 {
                DispatchQueue.main.async { [weak self, weak view] in
                    self?.mipmapFollowUpScheduled = false
                    view?.setNeedsDisplay()
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.01) { [weak self, weak view] in
                    self?.mipmapFollowUpScheduled = false
                    view?.setNeedsDisplay()
                }
            }
        }
        let finished = CACurrentMediaTime()
        onDraw?(finished, finished - tDrawStart + (backgroundWait ?? 0))
    }
}
