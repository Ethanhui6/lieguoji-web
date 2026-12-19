import UIKit
import MetalKit
import LieguojiCore

extension MapRenderer {

    /// 箭线只随战况快照更新，移动镜头时单独替换超额的战场点，保留箭线及其可见范围。
    func setGPUWarFrame(_ frame: CombatLens.Frame, arrows: [MapEffects.Arrow]) {
        battleViewport.reset()
        setGPUArrows(arrows)
        setGPUEffects(frame.effects, encircledPoints: frame.encircled)
    }

    /// CombatLens 已按视口挑好各类实例。这里保留原始顺序，避免随镜头位移改变叠放关系。
    func setGPUEffects(_ effects: MapEffects, encircledPoints: [SIMD2<Float>] = []) {
        battleViewport.resetEffects()
        var instances: [GPUFxInstance] = []
        let cap = min(240, effects.battles.count + effects.sieges.count + effects.blockades.count + effects.landings.count + encircledPoints.count)
        instances.reserveCapacity(cap)

        func stablePhase(_ key: String) -> Float {
            var h: UInt32 = 2166136261
            for b in key.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
            return Float(h & 0xFFFF) / 65536.0 * Float.pi * 2.0
        }

        if display.showWarSmoke ?? true {
            for b in effects.battles {
                guard b.x.isFinite, b.y.isFinite else { continue }
                // Battle ink has its own palette. Carry the world heading in its unused tint.
                let axis = CombatReadability.attackAxis(ax: b.ax, ay: b.ay, bx: b.bx, by: b.by)
                let isNaval: Float = b.key.hasPrefix("s") ? 1.0 : 0.0
                instances.append(GPUFxInstance(
                    worldPos: SIMD2(Float(b.x), Float(b.y)),
                    extra: SIMD2(isNaval, Float(min(1.0, max(0.35, (Double(b.leftTroops) + Double(b.rightTroops)) / 30_000.0)))),
                    color: SIMD4(axis.x, axis.y, 0, 1),
                    params: SIMD4(0, 26.0, stablePhase(b.key), 1.0)
                ))
            }
        }
        if display.showSiegeBurn ?? true {
            for s in effects.sieges {
                guard s.x.isFinite, s.y.isFinite else { continue }
                // City snapshots store remaining defence. Port snapshots already store damage.
                let damage = s.key.hasPrefix("port-") ? s.progress : 1 - s.progress
                let prog = Float(max(0.05, min(1.0, damage.isFinite ? damage : 0.25)))
                instances.append(GPUFxInstance(
                    worldPos: SIMD2(Float(s.x), Float(s.y)),
                    extra: SIMD2(prog, 0),
                    color: SIMD4(Float(s.r), Float(s.g), Float(s.b), 1.0),
                    params: SIMD4(1, 22.0, stablePhase(s.key), 0.95)
                ))
            }
        }
        if display.showPortBlockadeFX ?? true {
            for bk in effects.blockades {
                guard bk.x.isFinite, bk.y.isFinite else { continue }
                instances.append(GPUFxInstance(
                    worldPos: SIMD2(Float(bk.x), Float(bk.y)),
                    extra: SIMD2(bk.occupied ? 1.0 : 0.0, Float(max(0, min(1, bk.value / 100.0)))),
                    color: SIMD4(Float(bk.r), Float(bk.g), Float(bk.b), 1.0),
                    params: SIMD4(2, 22.0, stablePhase(bk.key), 0.90)
                ))
            }
        }
        for ld in effects.landings {
            guard ld.x.isFinite, ld.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(ld.x), Float(ld.y)),
                extra: SIMD2(ld.hasFire ? 1.0 : 0.0, 0),
                color: SIMD4(Float(ld.r), Float(ld.g), Float(ld.b), 1.0),
                params: SIMD4(3, 25.0, stablePhase(ld.key), 0.95)
            ))
        }
        // 易主旗帜与回放涟漪由 EffectsView 限时显示，不能注册为持续请求下一帧的战况。
        // v38.5.8：被合围断供军团专属精致脉冲虚线合围口袋框（kind == 5，取代旧版刺眼粗红实圈）
        for (idx, pt) in encircledPoints.enumerated() {
            guard pt.x.isFinite, pt.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: pt,
                extra: SIMD2(0.85, 1.0),
                color: SIMD4(0.84, 0.20, 0.16, 1.0),
                params: SIMD4(5, 25.0, Float(idx) * 0.7, 0.92)
            ))
        }

        for instance in instances { battleViewport.include(instance.worldPos) }
        gpuFxCount = instances.count
        guard !instances.isEmpty else {
            gpuFxBuffer = nil
            return
        }
        let bytes = instances.count * MemoryLayout<GPUFxInstance>.stride
        gpuFxBuffer = gpuFxPool.write(device: device, length: bytes, capacity: max(bytes, 48 * 64)) { buf in
            instances.withUnsafeBytes { raw in
                if let base = raw.baseAddress { memcpy(buf.contents(), base, bytes) }
            }
        }
    }

    func setGPUArrows(_ arrows: [MapEffects.Arrow]) {
        battleViewport.resetArrows()
        // v38.5.5：屏幕空间自适应精工行军箭（18 点三次/二次平滑贝塞尔 + 首尾退让留白 + 屏幕像素恒宽绝不挡视角 + 实心锐利三角箭簇 + 象牙白晕流动光纹）
        if !arrows.isEmpty {
            var arrowVerts = [GPUArrowVertex]()
            swap(&arrowVerts, &arrowMeshScratch)
            arrowVerts.removeAll(keepingCapacity: true)
            defer { swap(&arrowVerts, &arrowMeshScratch) }
            let segs = 16
            let cappedArrows = arrows.prefix(14)
            var pts = [SIMD2<Float>]()
            var dirs = [SIMD2<Float>]()
            pts.reserveCapacity(segs + 1)
            dirs.reserveCapacity(segs + 1)
            arrowVerts.reserveCapacity(cappedArrows.count * (segs * 6 + 6))
            for ar in cappedArrows {
                guard ar.sx.isFinite, ar.sy.isFinite, ar.cx.isFinite, ar.cy.isFinite, ar.ex.isFinite, ar.ey.isFinite else { continue }
                let sx = Float(ar.sx), sy = Float(ar.sy)
                let cx = Float(ar.cx), cy = Float(ar.cy)
                let ex = Float(ar.ex), ey = Float(ar.ey)
                let rawLen = hypot(ex - sx, ey - sy)
                guard rawLen > 1e-3 else { continue }
                battleViewport.includeArrow(SIMD2(sx, sy), SIMD2(cx, cy), SIMD2(ex, ey))
                let shallowCol = SIMD3<Float>(Float(ar.shallow.0), Float(ar.shallow.1), Float(ar.shallow.2))
                let deepCol = SIMD3<Float>(Float(ar.deep.0), Float(ar.deep.1), Float(ar.deep.2))

                // 首尾退让留白（t ∈ [0.14, 0.78]），永不压盖出发军牌与目标城标
                pts.removeAll(keepingCapacity: true)
                dirs.removeAll(keepingCapacity: true)
                for s in 0...segs {
                    let k = Float(s) / Float(segs)
                    let t = 0.14 + 0.64 * k
                    let omt = 1.0 - t
                    let px = omt * omt * sx + 2.0 * omt * t * cx + t * t * ex
                    let py = omt * omt * sy + 2.0 * omt * t * cy + t * t * ey
                    let tx = 2.0 * omt * (cx - sx) + 2.0 * t * (ex - cx)
                    let ty = 2.0 * omt * (cy - sy) + 2.0 * t * (ey - cy)
                    let tLen = max(1e-4, hypot(tx, ty))
                    pts.append(SIMD2(px, py))
                    dirs.append(SIMD2(tx / tLen, ty / tLen))
                }

                // 渐细箭杆（屏幕半宽从 2.56pt 收细到 1.48pt，含白晕护边，清爽绝不挡图）
                for s in 0..<segs {
                    let k0 = Float(s) / Float(segs)
                    let k1 = Float(s + 1) / Float(segs)
                    let w0: Float = 2.56 - 1.08 * k0 * k0 * (3.0 - 2.0 * k0)
                    let w1: Float = 2.56 - 1.08 * k1 * k1 * (3.0 - 2.0 * k1)
                    let rgb0 = shallowCol * (1.0 - k0) + deepCol * k0
                    let rgb1 = shallowCol * (1.0 - k1) + deepCol * k1
                    let c0 = SIMD4<Float>(rgb0.x, rgb0.y, rgb0.z, 0.90)
                    let c1 = SIMD4<Float>(rgb1.x, rgb1.y, rgb1.z, 0.94)
                    let p0 = pts[s], d0 = dirs[s]
                    let p1 = pts[s + 1], d1 = dirs[s + 1]

                    let l0 = GPUArrowVertex(worldPos: p0, screenDir: d0, offsetPx: SIMD2(0, w0), uv: SIMD2(k0, 1.0), color: c0)
                    let r0 = GPUArrowVertex(worldPos: p0, screenDir: d0, offsetPx: SIMD2(0, -w0), uv: SIMD2(k0, -1.0), color: c0)
                    let l1 = GPUArrowVertex(worldPos: p1, screenDir: d1, offsetPx: SIMD2(0, w1), uv: SIMD2(k1, 1.0), color: c1)
                    let r1 = GPUArrowVertex(worldPos: p1, screenDir: d1, offsetPx: SIMD2(0, -w1), uv: SIMD2(k1, -1.0), color: c1)
                    arrowVerts.append(l0)
                    arrowVerts.append(r0)
                    arrowVerts.append(l1)
                    arrowVerts.append(l1)
                    arrowVerts.append(r0)
                    arrowVerts.append(r1)
                }

                // 实心锐利燕尾三角箭簇（1:1 等比屏幕空间 SDF 四边形：1.0 单位 = 6.8pt，四边均带均匀象牙白晕与细墨轮廓）
                let tipP = pts[segs], tipD = dirs[segs]
                let headCol = SIMD4<Float>(deepCol.x, deepCol.y, deepCol.z, 0.96)
                let hUnit: Float = 6.8
                let lxMin: Float = -0.60, lxMax: Float = 1.30
                let lyMax: Float = 0.85
                let hBL = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMin * hUnit, -lyMax * hUnit), uv: SIMD2(2.0 + lxMin, -lyMax), color: headCol)
                let hBR = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMax * hUnit, -lyMax * hUnit), uv: SIMD2(2.0 + lxMax, -lyMax), color: headCol)
                let hTL = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMin * hUnit, lyMax * hUnit), uv: SIMD2(2.0 + lxMin, lyMax), color: headCol)
                let hTR = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMax * hUnit, lyMax * hUnit), uv: SIMD2(2.0 + lxMax, lyMax), color: headCol)
                arrowVerts.append(hBL)
                arrowVerts.append(hBR)
                arrowVerts.append(hTL)
                arrowVerts.append(hTL)
                arrowVerts.append(hBR)
                arrowVerts.append(hTR)
            }
            if !arrowVerts.isEmpty {
                let bLen = arrowVerts.count * MemoryLayout<GPUArrowVertex>.stride
                if let buf = gpuArrowsPool.write(device: device, length: bLen, capacity: max(bLen, 2048 * MemoryLayout<GPUArrowVertex>.stride)) { b in
                    arrowVerts.withUnsafeBytes { raw in if let base = raw.baseAddress { memcpy(b.contents(), base, bLen) } }
                } {
                    gpuArrows = (buf, arrowVerts.count)
                } else {
                    gpuArrows = nil
                }
            } else {
                gpuArrows = nil
            }
        } else {
            gpuArrows = nil
        }
    }

    /// v38.5.5：将实体空军机场航程范围圈、旋转预警雷达扫频、活跃出击战机编队曲线掠飞与目标高炮爆闪提交至纯 GPU Instanced 缓冲。
    func setAirOverlay(bases: [AirbaseRenderItem], sorties: [AirSortieRenderItem], selectedProvince: Int?, emphasizeAir: Bool, mode: String = "contrail") {
        airViewport.reset()
        guard mode != "off" else {
            flights = AirContinuity()
            gpuAirBuffer = nil
            gpuAirCount = 0
            return
        }
        var items = [GPUAirInstance]()
        items.reserveCapacity(min(64, bases.count + sorties.count * 2))

        // 1) 航程圈与雷达扫频：仅在玩家选中含机场的州郡或切入军事/空战图层时显示，常规政局看海图绝不糊屏！
        let showAllAmbient = emphasizeAir
        var emittedBases = 0
        for (idx, b) in bases.enumerated() {
            let isSel = (selectedProvince != nil && b.province == selectedProvince)
            if !isSel && !showAllAmbient { continue }
            if !isSel && emittedBases >= 12 { continue }
            guard b.pos.x.isFinite, b.pos.y.isFinite, b.rangeWorld.isFinite, b.rangeWorld > 4 else { continue }
            let intensity: Float = isSel ? 0.85 : 0.52
            airViewport.includeRing(center: b.pos, radius: b.rangeWorld, animated: isSel || b.radar > 0)
            items.append(GPUAirInstance(
                p0: b.pos,
                p1: SIMD2(b.rangeWorld, 0),
                color: b.color,
                params: SIMD4(0, Float(b.radar), Float(idx) * 1.13, intensity),
                extra: SIMD4(b.superiority, Float(b.level), b.rangeWorld, isSel ? 1.0 : 0.0)
            ))
            if !isSel { emittedBases += 1 }
        }

        // 2) 活跃空军编队曲线出击（附时代剪影、地面投影与双丝凝结尾迹）+ 轰炸/支援目标高炮防空烟团
        let airEraCode: Float = {
            if activeEra == "ww1" { return 0 }
            if activeEra == "modern" || activeEra == "coldwar" { return 2 }
            return 1 // 默认二战螺旋桨战机 / 轰炸机
        }()
        let showStaticRoute: Float = (mode == "full" || emphasizeAir) ? 1.0 : 0.0
        flights.update(sorties)
        var seenFlak = Set<SIMD2<Float>>()
        for track in flights.tracks {
            let s = track.item
            airViewport.includeFlight(from: s.from, to: s.to, expires: track.expires)
            items.append(GPUAirInstance(
                p0: s.from,
                p1: s.to,
                color: s.color,
                params: SIMD4(1, Float(s.kind), s.phase, max(0.55, s.intensity)),
                extra: SIMD4(track.expires ?? -1, airEraCode, track.expires == nil ? showStaticRoute : 0, 0)
            ))
            if s.kind >= 1 && track.expires == nil {
                let key = s.to
                if seenFlak.insert(key).inserted && seenFlak.count <= 12 {
                    items.append(GPUAirInstance(
                        p0: s.from,
                        p1: s.to,
                        color: s.color,
                        params: SIMD4(2, Float(s.kind), s.phase + 1.7, max(0.55, s.intensity)),
                        extra: SIMD4(1, 0, 0, 0)
                    ))
                }
            }
        }

        gpuAirCount = items.count
        guard !items.isEmpty else {
            gpuAirBuffer = nil
            return
        }
        let bytes = items.count * MemoryLayout<GPUAirInstance>.stride
        gpuAirBuffer = gpuAirPool.write(device: device, length: bytes, capacity: max(bytes, 32 * MemoryLayout<GPUAirInstance>.stride)) { buf in
            items.withUnsafeBytes { raw in
                if let base = raw.baseAddress { memcpy(buf.contents(), base, bytes) }
            }
        }
    }

    /// v16.3.0 / v16.10.0：配置纯 Metal GPU 全屏程序化四季大气参数（0 CAEmitterLayer，自动响应暂停 0-GPU 休眠、低功耗与温控阶梯降强度）。
    func setGPUWeather(seasonPhase phase: Float, zones: [WeatherOverlayView.Zone], active: Bool, reduceMotion: Bool = false, simPaused: Bool = false) {
        let thermalScale = Energy.weatherIntensityScale
        let hasSeason = phase.isFinite && phase >= 0
        let enabled = active && thermalScale > 0.01 && EffectsView.particles && !Energy.hot &&
            !reduceMotion && (hasSeason || !zones.isEmpty)
        gpuWeatherActive = enabled && !simPaused
        if !gpuWeatherActive { weatherClock.suspend() }
        guard enabled else {
            gpuWeatherMode = 0
            gpuWeatherIntensity = 0
            return
        }
        // Season chooses the ambient layer only. A distant flood does not
        // brighten every petal on screen or cause a snowstorm in dry regions.
        let p = hasSeason ? phase - floor(phase) : 0
        if p < 0.16 || p >= 0.88 {
            gpuWeatherMode = 5
        } else if p < 0.42 {
            gpuWeatherMode = 1
        } else if p < 0.67 {
            gpuWeatherMode = 2
        } else {
            gpuWeatherMode = 4
        }
        gpuWeatherIntensity = thermalScale
    }

    func setTerrain(_ next: WorldMap, refreshSea: Bool) {
        guard next.vertices.count == map.vertices.count, next.cellCount == map.cellCount else { return }
        let work = workRevision.replaceMap()
        workRevision.installColours(work)
        workRevision.installGeometry(work)
        proceduralReliefGen &+= 1
        proceduralReliefTex = nil
        terrainCover = nil
        invalidateSettlements()
        openingStyles = SettlementLayout.openingStyles(next)
        if refreshSea || next.rivers != map.rivers {
            let mouths = RiverMouth.find(next, lakes: Set(InlandWater.displayLakeCells(next)))
            rivers = chunkedBuffer(MapLayers.stylizedRiverMesh(from: next.rivers, outlets: mouths.tips), stride: 4, vertsPerPrimitive: 3, width: next.width, height: next.height)
            let survey = MapLayers.surveyDetail(next, mouths:mouths)
            installSurvey(survey.mesh.vertices, roadStart: survey.roadStart, map: next)
        }
        map = next; base = nil; baseCleanPoliticalDensity = nil; shade = []; terrainBase = nil; cellsByProvince = []
        prepareSettlementLayout()
        nationColors = next.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        invalidateSpriteMeta()
        let mesh = CellMesh(map: next)
        if let built = ChunkedIndexMesh.build(device: device, positions: mesh.positions, indices: mesh.indices, mapWidth: next.width, mapHeight: next.height) {
            landChunks = built
            indices = built.buffer
            indexCount = built.count
        } else if !mesh.indices.isEmpty, let i = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * 4, options: .storageModeShared) {
            landChunks = nil
            indices = i; indexCount = mesh.indices.count
        } else if mesh.indices.isEmpty {
            landChunks = nil
            indexCount = 0
        }
        provinceLines = chunkedBuffer(MapLayers.sdfProvinceLines(next).vertices, stride: 8, vertsPerPrimitive: 6, width: next.width, height: next.height)
        relief = chunkedBuffer(MapLayers.relief(next).vertices, stride: 6, vertsPerPrimitive: 3, width: next.width, height: next.height)
        invalidateLakeShelf()
        coastOutlines = chunkedBuffer(MapLayers.sdfCoastOutlines(next).vertices, stride: 8, vertsPerPrimitive: 6, width: next.width, height: next.height)
        frontierOutlines = chunkedBuffer(MapLayers.sdfFrontierOutlines(next, wide: borderWide).vertices, stride: 8, vertsPerPrimitive: 6, width: next.width, height: next.height)
        lastFrontierLineKey = next.meta.nations.map(\.line)
        icons = buffer(MapLayers.cityIcons(next).vertices, stride: 6)
        incrementalFrontierCache = nil
        if refreshSea {
            coastRefined = !next.coast.isEmpty
            seaSource = next.seaRGBA; seaMask = MapLayers.waterlines(next)
            lakeMask = InlandWater.mask(next)
            gangwayRequests.removeAll()
            gangways.removeAll()
            gangwayBuffer = nil
            updateGangways(armySprites)
            armyFramePending = !armySprites.isEmpty || armyFramePending
            uploadSea(); seaLaneKey = []; seaLanes = nil; seaLaneRevision = nil
            rebuildInfraLandmarks()
            installOrnaments(MapLayers.ornaments(next).vertices, map: next)
        }
        ink?.terrain = nil
        recolor()
        bakeProceduralReliefAsync(for: next)
    }

    /// v37.0.0 Stage C2：打包全图要塞/军港/圣地/天下奇观/四海古迹到单个 32B/实例 GPU Buffer，单次 Instanced SDF 绘制。
    func rebuildInfraLandmarks() {
        let total = fortKey.count + seaLaneKey.count + holyKey.count + wonderKey.count + ruinKey.count
        guard total > 0 else {
            metalLabels?.landmarkInstances = []
            infraLandmarks = nil
            return
        }
        let u = MapLayers.cityUnit
        var instances: [GPULandmarkInstance] = []
        instances.reserveCapacity(total)
        func add(_ points: [SIMD2<Float>], _ kind: Float, radius: Float, offset: SIMD2<Float>) {
            for point in points {
                if kind >= 2 && shownPrecincts.contains(point) { continue }
                instances.append(GPULandmarkInstance(worldPos: point, radius: radius * u, kind: kind, offset: offset * u,
                                                      reserved: kind == 1 ? (pierOffsets[point] ?? .zero) : .zero))
            }
        }
        // 各类地标共用城心。缩放只改变注记间距，不改变城市、港口或点击位置。
        add(fortKey, 0, radius: 2.30, offset: SIMD2(2.75, -2.55))
        add(seaLaneKey, 1, radius: 2.15, offset: .zero)
        add(holyKey, 2, radius: 2.35, offset: SIMD2(-2.75, -2.55))
        add(wonderKey, 3, radius: 2.50, offset: SIMD2(0, -5.30))
        add(ruinKey, 4, radius: 2.00, offset: SIMD2(2.55, 2.45))
        guard !instances.isEmpty else {
            metalLabels?.landmarkInstances = []
            infraLandmarks = nil
            return
        }
        let bytes = instances.count * MemoryLayout<GPULandmarkInstance>.stride
        if let buf = infraLandmarkPool.write(device: device, length: bytes, capacity: max(bytes, 32 * 64), { dst in
            instances.withUnsafeBytes { raw in
                if let ptr = raw.baseAddress { memcpy(dst.contents(), ptr, bytes) }
            }
        }) {
            infraLandmarks = (buf, instances.count)
            metalLabels?.landmarkInstances = instances
        } else {
            metalLabels?.landmarkInstances = []
            infraLandmarks = nil
        }
    }

    @discardableResult func setSeaPorts(_ anchors: [HarbourAnchor], laneVertices: [Float], revision: UInt64) -> Bool {
        let changed = seaLaneRevision != revision
        if changed {
            seaLaneRevision = revision
            seaLanes = buffer(laneVertices, stride: 6)
        }
        guard anchors != harbourAnchors || (seaLaneKey.isEmpty && !anchors.isEmpty) else { return changed }
        harbourAnchors = anchors
        let ports = anchors.map(\.point)
        if ports != lakeShelfHarbours {
            lakeShelfHarbours = ports
            invalidateLakeShelf()
        }
        let grouped = Dictionary(grouping: anchors, by: \.province)
        let counts = Dictionary(grouping: anchors, by: \.point)
        uniquePorts = grouped.compactMapValues { matches in
            guard matches.count == 1, let point = matches.first?.point, counts[point]?.count == 1 else { return nil }
            return point
        }
        pierPinsDirty = true
        pierOffsets.removeAll(keepingCapacity: true)
        seaLaneKey = ports
        rebuildInfraLandmarks()
        return true
    }
    // 港标可能由军标贴图或独立地标绘出。这两条路径都要记住提交时的镜头，
    // 否则已挪动但尚未提交的新镜头会把旧画面里的空白海面判成港口。
    struct HarbourProjection {
        let camera: MapCamera
        let viewport: CGSize
        let icon: Double
        let badges, landmarks: Bool
        let anchors: [HarbourAnchor]
        let offsets: [SIMD2<Float>: SIMD2<Float>]
    }

    func recordHarbourProjection(viewport: CGSize, badges: Bool, landmarks: Bool) {
        guard portraitOverview.showsHarbours, badges || landmarks, !harbourAnchors.isEmpty,
              viewport.width > 1, viewport.height > 1 else {
            submittedHarbours = nil
            return
        }
        submittedHarbours = HarbourProjection(camera: camera, viewport: viewport, icon: mapIconPoints,
                                              badges: badges, landmarks: landmarks,
                                              anchors: harbourAnchors, offsets: pierOffsets)
    }

    func renderedHarbour(at point: CGPoint, overLand: Bool) -> HarbourAnchor? {
        guard portraitOverview.showsHarbours, reveal >= 1, let frame = submittedHarbours,
              frame.viewport == lastViewportSize, frame.anchors == harbourAnchors else { return nil }
        let detail = frame.landmarks && display.cityIcons
        let candidates: [HarbourAnchor]
        if detail {
            candidates = frame.anchors
        } else {
            guard frame.badges, showArmies, submittedTroops?.markers == true else { return nil }
            // 仅在触下时核对经过军标筛选和视锥裁剪的真实港口，不为每帧复制名册。
            let drawn = Set(lastEvaluatedSprites.lazy.filter { $0.sprite.unit == "Port" }.map { $0.sprite.key })
            candidates = frame.anchors.filter { drawn.contains($0.key) }
        }
        let vp = SIMD2(Double(frame.viewport.width), Double(frame.viewport.height))
        // 扩大水面点选范围，但不吞掉近岸的小州郡。
        let symbol = max(frame.icon * 0.35,
                         Double(HarbourDetail.landmarkScale(Float(frame.camera.scale)) * 2.15 * MapLayers.cityUnit))
        let radius = overLand ? min(22, max(7, symbol)) : 22
        return HarbourAnchor.nearest(in: candidates, tap: SIMD2(Double(point.x), Double(point.y)),
                                     viewport: vp, radius: radius) { anchor in
            let shift = detail ? (frame.offsets[anchor] ?? .zero) : .zero
            let shown = anchor + shift * HarbourPin.blend(Float(frame.camera.scale))
            let p = frame.camera.toScreen(x: Double(shown.x), y: Double(shown.y), viewport: (vp.x, vp.y))
            return SIMD2(p.x, p.y)
        }
    }

    @discardableResult func setExtraRivers(_ paths: [[Float]]) -> Bool {
        guard paths != extraRiverKey else { return false }
        extraRiverKey = paths
        var m = ColoredMesh()
        for p in paths where p.count >= 4 { m.polyline(p, width: 2.6, RGB(0.23, 0.49, 0.6), alpha: 0.92) }
        extraRivers = paths.isEmpty ? nil : buffer(m.vertices, stride: 6)
        return true
    }
    @discardableResult func setForts(_ points: [SIMD2<Float>], holy: [SIMD2<Float>] = [], wonders: [SIMD2<Float>] = [], ruins: [SIMD2<Float>] = []) -> Bool {
        guard points != fortKey || holy != holyKey || wonders != wonderKey || ruins != ruinKey else { return false }
        if holy != holyKey || wonders != wonderKey || ruins != ruinKey {
            placedCities.removeAll(keepingCapacity:true)
            precinctIndex = SettlementPrecinct.index(holy: holy, wonders: wonders, ruins: ruins)
            precinctDirty = true
        }
        fortKey = points; holyKey = holy; wonderKey = wonders; ruinKey = ruins
        rebuildInfraLandmarks()
        return true
    }

    func uploadSea() {
        guard !released, let sea, map.seaWidth > 0, map.seaHeight > 0,
              sea.width == map.seaWidth, sea.height == map.seaHeight,
              seaSource.count == map.seaWidth * map.seaHeight * 4 else { return }
        var bytes = MapPalette.recolorSea(seaSource, from: .warmPaper, to: MapPalette.ocean(display.ocean))
        guard bytes.count == map.seaWidth * map.seaHeight * 4 else { return }
        shorePacked = false
        if display.mapDetail ?? true {
            MapLayers.applySeaWash(width: map.seaWidth, height: map.seaHeight, to: &bytes)
            // 每个像素有白沫和浅水两字节，统一由合成函数核验长度。
            MapLayers.applyWaterlines(seaMask, to: &bytes)
            shorePacked = SeaSurface.pack(seaMask, into: &bytes, lakes: lakeMask)
        }
        bytes.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                sea.replace(region: MTLRegionMake2D(0, 0, map.seaWidth, map.seaHeight), mipmapLevel: 0, withBytes: base, bytesPerRow: map.seaWidth * 4)
            }
        }
    }

    /// v38.0.2 零整图拷贝增量疆域更新通道：常规 1–48 州易主时直接原位修补 `map.meta.provinces` 归属并走脏州局部着色 + 增量国界，
    /// 彻底避免主线程每次易主 CoW 拷贝整个 `WorldMap`！
    func applyTerritoryDelta(_ changes: [(province: Int, owner: Int)], animateColors: Bool = true) {
        guard !released, !changes.isEmpty else { return }
        var updated = map
        var dirty = [Int]()
        dirty.reserveCapacity(changes.count)
        for ch in changes where updated.meta.provinces.indices.contains(ch.province) {
            if updated.meta.provinces[ch.province].nation != ch.owner {
                updated.meta.provinces[ch.province].nation = ch.owner
                dirty.append(ch.province)
            }
        }
        guard !dirty.isEmpty else { return }
        setMap(updated, replayFast: false, skipStatic: true, skipOutlines: false, animateColors: animateColors)
    }

    /// v38.0.7 / v38.1.4 挂载或刷新真实海上领土网格（复用三缓冲持久化显存池，帧内 0 次动态 makeBuffer）。
    func setMaritimeTerritory(fillVertices: [Float], borderVertices: [Float], key: String) {
        guard !released, key != maritimeOverlayKey else { return }
        maritimeOverlayKey = key
        if fillVertices.isEmpty {
            maritimeOverlay = nil
        } else {
            let bytes = fillVertices.count * 4
            if let buf = maritimeFillPool.write(device: device, length: bytes, capacity: max(bytes, bytes + 16_384)) { b in
                fillVertices.withUnsafeBytes { raw in if let base = raw.baseAddress { memcpy(b.contents(), base, bytes) } }
            } {
                maritimeOverlay = (buf, fillVertices.count / 6)
            }
        }
        if borderVertices.isEmpty {
            maritimeBorderLines = nil
        } else {
            let bytes = borderVertices.count * 4
            if let buf = maritimeBorderPool.write(device: device, length: bytes, capacity: max(bytes, bytes + 16_384)) { b in
                borderVertices.withUnsafeBytes { raw in if let base = raw.baseAddress { memcpy(b.contents(), base, bytes) } }
            } {
                maritimeBorderLines = (buf, borderVertices.count / 8)
            }
        }
    }

    /// v38.1.9 挂载或刷新实体海陆商路与补给线流光图层（三缓冲零分配）。
    func setStrategicFlows(vertices: [Float], key: String) {
        guard !released, key != strategicFlowKey else { return }
        strategicFlowKey = key
        if vertices.isEmpty {
            strategicFlowLines = nil
            return
        }
        let bytes = vertices.count * 4
        if let buf = strategicFlowPool.write(device: device, length: bytes, capacity: max(bytes, 16_384)) { b in
            vertices.withUnsafeBytes { raw in if let base = raw.baseAddress { memcpy(b.contents(), base, bytes) } }
        } {
            strategicFlowLines = (buf, vertices.count / 8)
        }
    }

    struct BaseInputs {
        let mode: MapMode; let nationColors: [RGB]; let highlight: Int?; let tint: [Int: RGB]; let fills: [RGB]?
        let density: Float; let terrain: [Float]?; let shade: [Float]; var needsShadedTerrain: Bool = false
    }
    static func baseColors(_ map: WorldMap, _ i: BaseInputs) -> (land: [Float], terrain: [Float], terrainBase: [Float], shade: [Float]) {
        var c = CellMesh.colors(map: map, mode: i.mode, nationColors: i.nationColors, highlightProvince: i.highlight, tint: i.tint, provinceColors: i.mode == .political ? i.fills : nil)
        let terrainBase = (i.terrain?.count == c.count ? i.terrain : nil) ?? CellMesh.colors(map: map, mode: .terrain, nationColors: i.nationColors)
        if i.mode == .political && i.density < 1 {
            let k = i.fills != nil ? max(0.84, i.density) : max(0, i.density)
            for j in 0..<min(c.count, terrainBase.count) where j % 4 != 3 { c[j] = terrainBase[j] + (c[j] - terrainBase[j]) * k }
        }
        let shade = i.shade.count == map.vertices.count / 2 ? i.shade : MapLayers.vertexHillshade(map)
        let safeLimit = min(shade.count, c.count / 4)
        if i.needsShadedTerrain {
            var terrain = terrainBase
            let tLimit = min(safeLimit, terrain.count / 4)
            for v in 0..<tLimit {
                let k = shade[v], o = v * 4
                c[o] = min(1, c[o] * k); c[o + 1] = min(1, c[o + 1] * k); c[o + 2] = min(1, c[o + 2] * k)
                terrain[o] = min(1, terrain[o] * k); terrain[o + 1] = min(1, terrain[o + 1] * k); terrain[o + 2] = min(1, terrain[o + 2] * k)
            }
            return (c, terrain, terrainBase, shade)
        } else {
            for v in 0..<safeLimit {
                let k = shade[v], o = v * 4
                c[o] = min(1, c[o] * k); c[o + 1] = min(1, c[o + 1] * k); c[o + 2] = min(1, c[o + 2] * k)
            }
            return (c, [], terrainBase, shade)
        }
    }
    func setBorderEmphasis(_ wide: Set<Int>) {
        guard !released, wide != borderWide else { return }
        borderWide = wide
        let work = workRevision.changeOutlines()
        let next = map
        let nextLineKey = next.meta.nations.map(\.line)
        let existingCache = self.incrementalFrontierCache
        let gpu = device
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let cache = existingCache ?? MapLayers.IncrementalFrontierCache(map: next)
            let vertices = cache.update(map: next, changedProvinces: nil, wide: wide)
            let builtLayer = ChunkedVertexLayer.build(device: gpu, vertices: vertices, stride: 8, vertsPerPrimitive: 6, mapWidth: next.width, mapHeight: next.height)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.workRevision.acceptsOutlineGeometry(work) else { return }
                if self.incrementalFrontierCache == nil { self.incrementalFrontierCache = cache }
                self.frontierOutlines = builtLayer
                self.lastFrontierLineKey = nextLineKey
                self.onOutlines?()
            }
        }
    }
    func setReveal(_ t: Float) {
        reveal = max(0, min(1, t))
        if base == nil { recolor() }
        if reveal < 1 {
            _ = revealBuffers()
        } else if postRevealWarmupPending {
            postRevealWarmupPending = false
            let run = postRevealWarmup
            postRevealWarmup = nil
            run?()
        }
    }
    func revealBuffers() -> (fields: MTLBuffer, terrain: MTLBuffer)? {
        guard let base else { return nil }
        if revealTerrain == nil {
            // A prewarmed political map can have only unshaded terrain. An
            // empty 16-byte placeholder otherwise bypasses the entire reveal.
            let required = vertexCount * 4
            guard required > 0 else { return nil }
            if base.terrain.count == required {
                revealTerrain = Self.makeSafeBuffer(device: device, base.terrain, minLength: 16)
            } else if let terrainBase, terrainBase.count == required {
                revealTerrain = Self.makeSafeBuffer(device: device, terrainBase, minLength: 16)
            } else {
                let ground = CellMesh.colors(map: map, mode: .terrain, nationColors: nationColors)
                guard ground.count == required else { return nil }
                terrainBase = ground
                revealTerrain = Self.makeSafeBuffer(device: device, ground, minLength: 16)
            }
        }
        if revealFields == nil {
            var data = revealFieldData ?? []
            if data.count != map.vertices.count { data = MapLayers.revealFields(map) }
            revealFieldData = nil
            revealFields = Self.makeSafeBuffer(device: device, data, minLength: 16)
        }
        guard let a = revealFields, let b = revealTerrain else { return nil }
        return (a, b)
    }
    func setDisplay(_ d: DisplaySettings) {
        if (d.palaceNight ?? false) != (display.palaceNight ?? false) {
            lampFrom = lampLevel
            lampTo = d.palaceNight == true ? 1 : 0
            lampStart = CACurrentMediaTime()
        }
        let recolour = d.colorDensity != display.colorDensity
        let seaChanged = d.ocean != display.ocean, detailChanged = d.mapDetail != display.mapDetail
        if d.cityIcons != display.cityIcons && !armySprites.isEmpty { armyFramePending = true }
        let covered = wantsTerrainCover
        display = d
        if !covered && wantsTerrainCover && terrainCover == nil {
            bakeProceduralReliefAsync(for: map)
        }
        prepareLandscapeIfNeeded()
        if seaChanged || detailChanged { uploadSea() }
        if recolour { rebuildAppearance() }
    }

    func recolor() {
        if base == nil {
            var c = CellMesh.colors(map: map, mode: mode, nationColors: nationColors, highlightProvince: highlight, tint: tint, provinceColors: mode == .political ? fills : nil)
            if terrainBase?.count != c.count { terrainBase = CellMesh.colors(map: map, mode: .terrain, nationColors: nationColors) }
            var terrain = terrainBase ?? CellMesh.colors(map: map, mode: .terrain, nationColors: nationColors)
            if mode == .political && display.colorDensity < 1 {
                let k = fills != nil ? Float(max(0.84, display.colorDensity)) : Float(max(0, display.colorDensity))
                for i in 0..<min(c.count, terrain.count) where i % 4 != 3 { c[i] = terrain[i] + (c[i] - terrain[i]) * k }
            }
            if shade.count != map.vertices.count / 2 { shade = MapLayers.vertexHillshade(map) }
            let safeLimit = min(shade.count, c.count / 4, terrain.count / 4)
            for v in 0..<safeLimit {
                let k = shade[v], o = v * 4
                for j in 0..<3 {
                    c[o + j] = min(1, c[o + j] * k)
                    terrain[o + j] = min(1, terrain[o + j] * k)
                }
            }
            base = (c, terrain, map.meta.provinces.map(\.nation), nationColors)
            baseCleanPoliticalDensity = (mode == .political && highlight == nil && tint.isEmpty && fills == nil) ? Float(display.colorDensity) : nil
        }
        guard let base else { return }
        prepareLandscapeIfNeeded()
        let c = base.land
        guard c.count == vertexCount * 4 else { return }
        let colourBytes = c.count * MemoryLayout<Float>.stride
        let uploaded = colorBufferPool.write(device: device, length: max(16, colourBytes)) { buffer in
            c.withUnsafeBytes { raw in
                if let ptr = raw.baseAddress { memcpy(buffer.contents(), ptr, colourBytes) }
            }
        }
        if let b = uploaded {
            let now = clock(), began = CACurrentMediaTime()
            defer {
                let elapsedMs = (CACurrentMediaTime() - began) * 1000
                PerfLog.stages.record(.recolor, ms: elapsedMs)
                if let probe = Self.frameProbe, fadeOnRecolor { probe.recolor.append(elapsedMs) }
            }
            let fade = fadeOnRecolor && reveal >= 1 && colors.length == b.length
            let handed = fade ? washHandover(next: c, owners: base.owners, now: now) : []
            let vp = washTopology?.vertexProvince
            landFade.set(c, at: now, fade: fade, instant: { v in
                guard !handed.isEmpty, let vp, v < vp.count else { return false }
                return handed.contains(Int(vp[v]))
            })
            if !fade && reveal >= 1 && washViewSwitch { washViewChanged() }
            rebuildInkOwners()
            if landFade.fading(at: now) {
                let previousBytes = landFade.from.count * MemoryLayout<Float>.stride
                previousColors = prevColorBufferPool.write(device: device, length: max(16, previousBytes)) { pb in
                    landFade.from.withUnsafeBytes { raw in
                        if let ptr = raw.baseAddress { memcpy(pb.contents(), ptr, previousBytes) }
                    }
                }
            } else { previousColors = nil }
            colors = b
        }
    }

    func setAIDebugSegments(_ segments: [AIDebugSegment], enabled: Bool) {
        if !enabled {
            if lastAIDebugEnabled || aiDebugMesh != nil {
                lastAIDebugEnabled = false
                lastAIDebugSegments = []
                aiDebugMesh = nil
            }
            return
        }
        if lastAIDebugEnabled && segments == lastAIDebugSegments { return }
        lastAIDebugEnabled = true
        lastAIDebugSegments = segments
        guard !segments.isEmpty else { aiDebugMesh = nil; return }
        var mesh = ColoredMesh()
        // 严格遵循 docs/UI_DESIGN_SPEC.md 官定色盘：朱印红 #A83226 / 青玉 #3F5549 / 鎏金 #755B2E
        let sealRGB = RGB(0.659, 0.196, 0.149)
        let jadeRGB = RGB(0.247, 0.333, 0.286)
        let goldRGB = RGB(0.459, 0.357, 0.180)
        for seg in segments {
            let color: RGB = seg.kind == 2 ? jadeRGB : (seg.kind == 3 ? goldRGB : sealRGB)
            let dx = seg.x1 - seg.x0, dy = seg.y1 - seg.y0
            let len = (dx * dx + dy * dy).squareRoot()
            guard len > 1.5 else { continue }
            mesh.segment(seg.x0, seg.y0, seg.x1, seg.y1, width: 0.72, color, alpha: 0.78)
            // 终点菱形靶标（清晰标示目标坐标/泊位）
            let r: Float = 1.8
            mesh.segment(seg.x1 - r, seg.y1, seg.x1, seg.y1 - r, width: 0.72, color, alpha: 0.90)
            mesh.segment(seg.x1, seg.y1 - r, seg.x1 + r, seg.y1, width: 0.72, color, alpha: 0.90)
            mesh.segment(seg.x1 + r, seg.y1, seg.x1, seg.y1 + r, width: 0.72, color, alpha: 0.90)
            mesh.segment(seg.x1, seg.y1 + r, seg.x1 - r, seg.y1, width: 0.72, color, alpha: 0.90)
        }
        aiDebugMesh = buffer(mesh.vertices, stride: 6)
    }

    func setAppearance(mode: MapMode, highlight: Int?, tint: [Int: RGB] = [:], fills: [RGB]? = nil, view: String = "") {
        guard mode != self.mode || highlight != self.highlight || tint != self.tint || fills != self.fills || view != viewKey else { return }
        let data = mode == self.mode && highlight == self.highlight && tint == self.tint && view == viewKey && fills != nil && self.fills != nil
        // v26.0.0：仅变更州高亮或国家外交着色（tint）属于同视图轻量叠加，绝不触发整图 washViewChanged 撕裂与重绘卡顿！
        let overlayOnly = mode == self.mode && fills == self.fills && view == viewKey
        self.mode = mode; self.highlight = highlight; self.tint = tint; self.fills = fills; viewKey = view
        rebuildAppearance(fade: data, viewSwitch: !data && !overlayOnly)
    }
    private func rebuildAppearance(fade: Bool = false, viewSwitch: Bool = true) {
        guard !released else { return }
        let work = workRevision.changeAppearance(), map = self.map
        let inputs = BaseInputs(mode: mode, nationColors: nationColors, highlight: highlight, tint: tint, fills: fills, density: Float(display.colorDensity), terrain: terrainBase, shade: shade, needsShadedTerrain: reveal < 1)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let colours = MapRenderer.baseColors(map, inputs)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.workRevision.acceptsColours(work) else { return }
                self.workRevision.installColours(work)
                if self.terrainBase == nil { self.terrainBase = colours.terrainBase }
                if self.shade.isEmpty { self.shade = colours.shade }
                self.base = (colours.land, colours.terrain, map.meta.provinces.map(\.nation), inputs.nationColors)
                self.baseCleanPoliticalDensity = (inputs.mode == .political && inputs.highlight == nil && inputs.tint.isEmpty && inputs.fills == nil) ? inputs.density : nil
                self.fadeOnRecolor = fade
                self.washViewSwitch = viewSwitch
                self.recolor()
                self.washViewSwitch = false
                self.fadeOnRecolor = false
                self.onOutlines?()
            }
        }
    }
}
