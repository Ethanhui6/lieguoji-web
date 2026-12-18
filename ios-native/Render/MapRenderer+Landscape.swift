import UIKit
import MetalKit
import LieguojiCore

extension MapRenderer {

    // One buffer for all families. A failed upload always keeps the sprite fallback.
    // Build on first approach, not when opening a menu or creating a distant world.
    struct FieldAtlas {
        let buffer, indices: MTLBuffer
        let ranges: [FieldMiniatures.Key: Range<Int>]
        init?(_ device: MTLDevice) {
            let packed = FieldGeometry()
            func upload<T>(_ elements: [T]) -> MTLBuffer? {
                elements.withUnsafeBytes { raw -> MTLBuffer? in
                    guard let start = raw.baseAddress else { return nil }
                    return device.makeBuffer(bytes:start,length:raw.count,options:.storageModeShared)
                }
            }
            guard let v = upload(packed.vertices), let i = upload(packed.indices) else { return nil }
            buffer = v
            indices = i
            ranges = packed.ranges
        }
    }
    func updateFieldDetail(enabled: Bool) {
        if enabled && !requestedFields {
            requestedFields = true
            let gpu = device
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let atlas = FieldAtlas(gpu)
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.released else { return }
                    self.fieldAtlas = atlas
                    self.armyFramePending = true
                    self.onOutlines?()
                }
            }
        }
        let next = enabled && fieldAtlas != nil
        if next != drawFigures || fieldEra != activeEra {
            drawFigures = next
            fieldEra = activeEra
            armyFramePending = !armySprites.isEmpty || armyFramePending
        }
    }
    func drawMiniatures(_ encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        guard drawFigures, !fieldOrder.isEmpty, let assets = palaceAssets, let atlas = fieldAtlas else { return }
        encoder.setDepthStencilState(assets.depth)
        encoder.setRenderPipelineState(assets.pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
        // Draw at grade before the figures, never over armour or banners.
        // One immutable quad per occupied class, no per-frame shadow geometry.
        for key in fieldOrder {
            guard let quad = FieldMiniatures.contact(key.kind),
                  let placements = fieldBatches[key], !placements.isEmpty else { continue }
            quad.withUnsafeBytes { vertices in
                guard let points = vertices.baseAddress else { return }
                encoder.setVertexBytes(points, length: vertices.count, index: 0)
            }
            placements.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                let stride = MemoryLayout<PalaceAssets.Placement>.stride
                var start = 0
                while start < placements.count {
                    let count = min(64, placements.count - start)
                    encoder.setVertexBytes(base.advanced(by: start * stride), length: count * stride, index: 3)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: quad.count, instanceCount: count)
                    start += count
                }
            }
        }
        // Normal units share a single vertex buffer. Detailed study figures use
        // the smooth-normal studyPipeline and bind vertices + normals on slots 0/1.
        var atlasBound = false
        var studyBound = false
        for key in fieldOrder {
            guard let range = atlas.ranges[key], let placements = fieldBatches[key] else { continue }
            placements.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                let stride = MemoryLayout<PalaceAssets.Placement>.stride
                var start = 0
                if let entry = studyMiniatureCounts[key], entry.count > 0, entry.count <= placements.count,
                   let studyMesh = studies.detail(entry.kind, device: device) {
                    if !studyBound {
                        encoder.setRenderPipelineState(assets.studyPipeline)
                        // v42.0.6：3D 精雕兵模全部为外向闭合网格且无镜像，clip 翻转 Y 后呈顺时针正面，启用硬件背面剔除片元降半！
                        encoder.setFrontFacing(.clockwise)
                        encoder.setCullMode(.back)
                        studyBound = true
                    }
                    encoder.setVertexBytes(base, length: entry.count * stride, index: 3)
                    studyMesh.draw(encoder, instances: entry.count)
                    atlasBound = false
                    studies.record(entry.kind)
                    start = entry.count
                }
                if start < placements.count {
                    if studyBound {
                        encoder.setCullMode(.none)
                        encoder.setFrontFacing(.counterClockwise)
                        encoder.setRenderPipelineState(assets.pipeline)
                        studyBound = false
                    }
                    if !atlasBound {
                        encoder.setVertexBuffer(atlas.buffer,offset:0,index:0)
                        atlasBound = true
                    }
                }
                while start < placements.count {
                    let count = min(64, placements.count - start)
                    encoder.setVertexBytes(base.advanced(by: start*stride), length: count*stride, index: 3)
                    encoder.drawIndexedPrimitives(type:.triangle,indexCount:range.count,indexType:.uint32,
                        indexBuffer:atlas.indices,indexBufferOffset:range.lowerBound*MemoryLayout<UInt32>.stride,
                        instanceCount:count)
                    start += count
                }
            }
        }
        if studyBound {
            encoder.setCullMode(.none)
            encoder.setFrontFacing(.counterClockwise)
            encoder.setRenderPipelineState(assets.pipeline)
        }
        if let noDepthState { encoder.setDepthStencilState(noDepthState) }
    }
    struct RidgeAtlas {
        let vertices, indices: MTLBuffer
        let visibility: ViewportBackingCachePlanner
        let midIndices: MTLBuffer?
        let midVisibility: ViewportBackingCachePlanner?
        let focus: SIMD2<Float>
        init?(map: WorldMap, device: MTLDevice) {
            let mesh = MountainRelief(map)
            guard let point = mesh.summit, !mesh.tiles.isEmpty else { return nil }
            func upload<T>(_ elements: [T]) -> MTLBuffer? {
                elements.withUnsafeBytes { data -> MTLBuffer? in
                    guard let start = data.baseAddress else { return nil }
                    return device.makeBuffer(bytes:start, length:data.count, options:.storageModeShared)
                }
            }
            guard let v = upload(mesh.vertices), let i = upload(mesh.indices) else { return nil }
            vertices = v
            indices = i
            visibility = ViewportBackingCachePlanner(tiles: mesh.tiles.map { ($0.bounds, $0.range) })
            if !mesh.midIndices.isEmpty, !mesh.midTiles.isEmpty, let buffer = upload(mesh.midIndices) {
                midIndices = buffer
                midVisibility = ViewportBackingCachePlanner(tiles: mesh.midTiles.map { ($0.bounds, $0.range) })
            } else {
                midIndices = nil
                midVisibility = nil
            }
            focus = point
        }
    }

    struct CultivatedGround {
        let vertices: MTLBuffer
        let visibility: ViewportBackingCachePlanner
        let exits: SettlementRoads.FieldExits?

        init?(_ sites: LandscapePlots, relief: UnsafeBufferPointer<PalaceMesh.Vertex>? = nil,
              indices: UnsafeBufferPointer<UInt32>? = nil, device: MTLDevice) {
            let mesh = FieldBanks.surface(sites, relief:relief, indices:indices)
            guard !mesh.vertices.isEmpty else { return nil }
            let buffer = mesh.vertices.withUnsafeBytes { data -> MTLBuffer? in
                guard let start = data.baseAddress else { return nil }
                return device.makeBuffer(bytes:start,length:data.count,options:.storageModeShared)
            }
            guard let buffer else { return nil }
            vertices = buffer
            let ends = FieldBanks.exits(sites)
            exits = ends.isEmpty ? nil : SettlementRoads.FieldExits(ends)
            visibility = ViewportBackingCachePlanner(tiles:mesh.tiles.map { ($0.bounds,$0.range) })
        }
    }

    // The player can turn vegetation back on after the ridges have loaded.
    private func prepareLandscapePlots() {
        // A loaded map can receive its region after its first frame.
        // Never keep a completed (or in-flight) layout for the old region.
        let region = activeHistoricalRegion
        if groveRegion != region {
            groveRegion = region
            groveAttempt = nil
            landscapePlots = LandscapePlots()
            cultivatedGround = nil
        }
        guard !released, !ridgeBusy, groveAttempt != layoutGeneration else { return }
        guard settlementLayout != nil || map.meta.cities.isEmpty else { prepareSettlementLayout(); return }
        let generation = layoutGeneration, source = map, relief = ridges?.vertices
        let indices = ridges?.indices, gpu = device
        let towns = settlementLayout, hasSupport = relief != nil
        groveAttempt = generation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            // One snapshot per layout, never a scan as the player pans.
            var lots = [SIMD3<Float>](repeating:.zero,count:source.meta.cities.count)
            towns?.forEachTownFootprint { city, center, radius in
                if lots.indices.contains(city) { lots[city] = SIMD3(center.x,center.y,radius) }
            }
            let sites: LandscapePlots
            let fields: CultivatedGround?
            if let relief, let indices {
                (sites,fields) = withExtendedLifetime((relief,indices)) {
                    let bytes = UnsafeRawBufferPointer(start:relief.contents(),count:relief.length)
                    let raw = UnsafeRawBufferPointer(start:indices.contents(),count:indices.length)
                    let slopes = bytes.bindMemory(to:PalaceMesh.Vertex.self)
                    let layout = LandscapePlots.prepare(source,relief:slopes,
                                                        lots:lots,historical:!region.isEmpty && region != "custom")
                    let ground = CultivatedGround(layout, relief:slopes, indices:raw.bindMemory(to:UInt32.self), device:gpu)
                    return (layout,ground)
                }
            } else {
                sites = LandscapePlots.prepare(source,lots:lots)
                fields = CultivatedGround(sites,device:gpu)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.layoutGeneration == generation,
                      self.groveAttempt == generation, self.activeHistoricalRegion == region,
                      (self.ridges != nil) == hasSupport else { return }
                self.landscapePlots = sites
                self.cultivatedGround = fields
                self.onOutlines?()
            }
        }
    }

    func drawLandscapePlots(_ encoder: MTLRenderCommandEncoder, uniforms u: inout Uniforms, raised: Bool) {
        guard wantsTerrainCover, extraRivers == nil,
              mode == .terrain || (mode == .political && viewKey.isEmpty) else { return }
        guard let assets = palaceAssets, let restore = noDepthState else { return }
        // Don't prepare any world geometry for an overview or while a
        // far camera is moving. Once ready, keep the same surface on screen
        // across thermal changes, with the fine material tier disabled.
        if RidgeLODPolicy.shouldWarmRidges(scale: u.scale, tabletop: display.tabletop != false,
                                           hot: Energy.hot, interacting: metalLabels?.isInteracting == true) {
            prepareRidges()
        }
        if groveAttempt != layoutGeneration || groveRegion != activeHistoricalRegion {
            if u.scale <= 8 && (Energy.hot || metalLabels?.isInteracting == true) { return }
            prepareLandscapePlots()
        }
        let half = camera.halfExtents(width:Double(u.viewport.x), height:Double(u.viewport.y))
        let x = Float(camera.centerX), y = Float(camera.centerY)
        let w = Float(half.x) + 1.7, h = Float(half.y) + 1.7
        let close = max(0,min(1,(u.scale - 10.5)/5.5))
        let growth = close * close * (3 - 2*close)
        var bound = false
        if let fields = cultivatedGround {
            // Include maximum ridge projection, both banks and the feeder.
            let bounds = CGRect(x:camera.centerX-half.x, y:camera.centerY-half.y,
                                width:half.x*2,height:half.y*2).insetBy(dx:-18,dy:-18)
            let spans = fields.visibility.visibleRanges(in:bounds)
            if !spans.isEmpty {
                encoder.setFrontFacing(.clockwise)
                encoder.setCullMode(.back)
                var piece = PalaceAssets.Placement(scene:.zero, basis:.zero,
                                                   offset:SIMD4(0,0,raised ? 1 : 0,0.75))
                encoder.setDepthStencilState(assets.depth)
                encoder.setRenderPipelineState(assets.pipeline)
                encoder.setVertexBuffer(fields.vertices,offset:0,index:0)
                encoder.setVertexBytes(&piece,length:MemoryLayout<PalaceAssets.Placement>.stride,index:3)
                encoder.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
                encoder.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
                for span in spans {
                    encoder.drawPrimitives(type:.triangle,vertexStart:span.lowerBound,vertexCount:span.count)
                }
                bound = true
            }
        }
        encoder.setCullMode(.none)
        encoder.setFrontFacing(.counterClockwise)
        @discardableResult
        func draw(_ sites: [LandscapePlots.PackedSite], mesh: [PalaceMesh.Vertex], limit: Int, scaleMult: Float) -> Int {
            guard limit > 0, !sites.isEmpty, !mesh.isEmpty else { return 0 }
            groveBatch.removeAll(keepingCapacity:true)
            var lo = 0, hi = sites.count
            while lo < hi {
                let middle = (lo + hi)/2
                if sites[middle].x < x-w { lo = middle+1 } else { hi = middle }
            }
            let lamp = u.landTint.w
            for site in sites[lo...] {
                if site.x > x+w || groveBatch.count == limit { break }
                guard abs(site.y-y) <= h else { continue }
                groveBatch.append(PalaceAssets.Placement(
                    scene:SIMD4(site.x,site.y,lamp,site.scale*scaleMult),
                    basis:SIMD4(site.cosW,site.sinW,site.basisZ,site.basisW),
                    offset:site.offset))
            }
            guard !groveBatch.isEmpty else { return 0 }
            // Both inline arguments must fit under Metal's 4 KiB limit.
            guard mesh.count * MemoryLayout<PalaceMesh.Vertex>.stride <= 4096 else { return 0 }
            if !bound {
                encoder.setDepthStencilState(assets.depth)
                encoder.setRenderPipelineState(assets.pipeline)
                encoder.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
                encoder.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
                bound = true
            }
            mesh.withUnsafeBytes { data in
                encoder.setVertexBytes(data.baseAddress!,length:data.count,index:0)
            }
            // Chunk placements at 64 instances (3072 B <= 4096 B Metal inline limit).
            for start in stride(from: 0, to: groveBatch.count, by: 64) {
                let end = min(start + 64, groveBatch.count)
                groveBatch[start..<end].withUnsafeBytes { data in
                    encoder.setVertexBytes(data.baseAddress!,length:data.count,index:3)
                }
                encoder.drawPrimitives(type:.triangle, vertexStart:0, vertexCount:mesh.count, instanceCount:end - start)
            }
            return groveBatch.count
        }
        let denseLimit = (Energy.hot || map.cellCount >= 90_000) ? 72 : 144
        if raised && growth > 0 && u.seaTint.w > 0 && u.fxParams2.z > 0.5 {
            var remaining = denseLimit - draw(landscapePlots.packedTrees, mesh:Self.groveMesh, limit:denseLimit, scaleMult:growth)
            for i in Self.groundMeshes.indices where remaining > 0 {
                let used = draw(landscapePlots.packedGround[i], mesh:Self.groundMeshes[i], limit:remaining, scaleMult:growth)
                remaining -= used
            }
            draw(landscapePlots.packedBanks, mesh:Self.bankMesh, limit:(Energy.hot || map.cellCount >= 90_000) ? 40 : 64, scaleMult:growth)
        }
        encoder.setCullMode(.none)
        encoder.setFrontFacing(.counterClockwise)
        if bound { encoder.setDepthStencilState(restore) }
    }

    func prepareRidges() {
        guard !released, !ridgeBusy, ridges == nil, ridgeAttempt != layoutGeneration else { return }
        ridgeBusy = true
        let generation = layoutGeneration, source = map, gpu = device
        ridgeAttempt = generation
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let scene = RidgeAtlas(map:source,device:gpu)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released else { return }
                self.ridgeBusy = false
                if self.layoutGeneration == generation {
                    self.ridges = scene
                    // Relief can first become available after flat-map play.
                    // Rebuild the support once, keeping the old plain until
                    // the new buffers arrive. Late flat jobs cannot replace it.
                    if scene != nil { self.groveAttempt = nil }
                }
                self.onOutlines?()
            }
        }
    }
    func drawRidges(_ encoder: MTLRenderCommandEncoder, uniforms u: inout Uniforms) {
        guard let atlas = ridges, let assets = palaceAssets, let restore = noDepthState else { return }
        let half = camera.halfExtents(width:Double(u.viewport.x), height:Double(u.viewport.y))
        let bounds = CGRect(x:camera.centerX-half.x, y:camera.centerY-half.y, width:half.x*2, height:half.y*2)
        var piece = PalaceAssets.Placement(scene:.zero,basis:.zero,offset:SIMD4(0,0,1,0.5))
        encoder.setFrontFacing(.clockwise)
        encoder.setCullMode(.back)
        encoder.setDepthStencilState(assets.depth)
        encoder.setRenderPipelineState(assets.pipeline)
        encoder.setVertexBuffer(atlas.vertices,offset:0,index:0)
        encoder.setVertexBytes(&piece,length:MemoryLayout<PalaceAssets.Placement>.stride,index:3)
        encoder.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
        encoder.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
        // The immutable atlas owns its selection. Only contiguous runs of the
        // same index buffer are combined. Preserve depth, scale and tile order.
        ridgeLODTier = RidgeLODPolicy.tier(scale: u.scale, previous: ridgeLODTier, hot: Energy.hot,
            interacting: metalLabels?.isInteracting == true,
            hasMidBuffer: atlas.midIndices != nil && atlas.midVisibility != nil)
        let visibility: ViewportBackingCachePlanner
        let indices: MTLBuffer
        if ridgeLODTier == .mid, let midVisibility = atlas.midVisibility, let midIndices = atlas.midIndices {
            visibility = midVisibility
            indices = midIndices
        } else {
            visibility = atlas.visibility
            indices = atlas.indices
        }
        for range in visibility.visibleRanges(in: bounds) {
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:range.count,indexType:.uint32,
                indexBuffer:indices,indexBufferOffset:range.lowerBound*MemoryLayout<UInt32>.stride)
            drewSummit = true
        }
        encoder.setCullMode(.none)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setDepthStencilState(restore)
    }

    func summitFocus() -> SIMD2<Float>? { ridges?.focus }
    func submittedSummit() -> Bool { drewSummit }

    func invalidateLakeShelf() {
        shelfRevision &+= 1
        shelfAttempt = nil
        lakeShelf = nil
    }

    // Only on first approach. Independent of political boundaries, city
    // changes, the camera tilt and the more expensive tabletop models.
    func prepareLakeShelf() {
        // An all-sea chart has no lake mask. The source is also cleared
        // during teardown so a late frame cannot enqueue a replacement.
        guard !released, !shelfBusy, shelfAttempt != shelfRevision,
              !seaSource.isEmpty, !map.edges.isEmpty else { return }
        let generation = shelfRevision, source = map, gpu = device
        let harbours = harbourAnchors.map(\.point)
        shelfBusy = true
        shelfAttempt = generation
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let mesh = LakeShelf.mesh(source, harbours: harbours)
            let buffer = mesh.vertices.withUnsafeBytes { bytes -> MTLBuffer? in
                guard !bytes.isEmpty, let address = bytes.baseAddress else { return nil }
                return gpu.makeBuffer(bytes:address,length:bytes.count,options:.storageModeShared)
            }
            let count = mesh.vertices.count, inkMask = mesh.inkMask
            let detail = OrderedDetailPass(shore: mesh.vertices, width: source.width, height: source.height)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released else { return }
                self.shelfBusy = false
                if self.shelfRevision == generation, let buffer { self.lakeShelf = (buffer,count,inkMask,detail) }
                self.onOutlines?()
            }
        }
    }
    func invalidateLandscape() {
        landscapeRevision &+= 1
        landscape = nil
        bakingLandscape = false
        baseBlend = MapArtworkBlend()
    }

    /// 复用原有地形与坡向，只在选择山水底图时后台打包一次。每顶点 4 字节，
    /// 不保留第二张全屏图，也不因版图易主、主题切换、拖动或缩放重新计算。
    func prepareLandscapeIfNeeded() {
        guard !released, wantsLandscape, landscape == nil, !bakingLandscape,
              let terrainBase, vertexCount > 0, terrainBase.count == vertexCount * 4,
              shade.count == vertexCount else { return }
        let revision = landscapeRevision, device = self.device, shade = self.shade
        bakingLandscape = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let start = CACurrentMediaTime()
            let result = device.makeBuffer(length: max(16, shade.count * 4), options: .storageModeShared)
            if let result {
                let pixels = result.contents().bindMemory(to: SIMD4<UInt8>.self, capacity: shade.count)
                @inline(__always) func channel(_ value: Float) -> UInt8 {
                    value.isFinite ? UInt8(min(255, max(0, value * 255 + 0.5))) : 0
                }
                for index in shade.indices {
                    let off = index * 4
                    let k = shade[index]
                    pixels[index] = SIMD4(channel(terrainBase[off] * k),
                                          channel(terrainBase[off + 1] * k),
                                          channel(terrainBase[off + 2] * k), 255)
                }
            }
            PerfLog.stages.record(.landscapeBake, ms: (CACurrentMediaTime() - start) * 1000)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, revision == self.landscapeRevision else { return }
                self.bakingLandscape = false
                guard let result, self.wantsLandscape else { return }
                self.landscape = result
                self.onOutlines?()
            }
        }
    }

    var allowsSnowMelt: Bool {
        display.ambientMapFX != false && display.reducedMapFX != true &&
        display.showRainSnowHeat != false && !Energy.hot && !UIAccessibility.isReduceMotionEnabled
    }

    func syncSnowTimeline(day: Int, epoch: Int, replay: Bool) -> Bool {
        let reset = snowTimeline.advance(day:day,epoch:epoch,replay:replay)
        if reset { clearWeatherField() }
        return reset
    }

    private func installSnow(_ next: GroundSnow) {
        groundSnow = next
        if !allowsSnowMelt || next.age(on:snowTimeline.day) == nil {
            groundSnow.forgetDrifts()
            snowTexture = nil
            return
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rg8Unorm,
            width:next.columns,height:next.rows,mipmapped:false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        let texture = device.makeTexture(descriptor:descriptor)
        next.rg.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            texture?.replace(region:MTLRegionMake2D(0,0,next.columns,next.rows),mipmapLevel:0,
                             withBytes:base,bytesPerRow:next.columns*2)
        }
        snowTexture = texture
    }

    func clearWeatherField() {
        weatherRevision &+= 1
        groundSnow = GroundSnow()
        snowTexture = nil
        weatherPending = []
        weatherTexture = nil
        weatherViewport = SkyViewport()
        weatherClock = WeatherClock()
    }

    func setWeatherZones(_ zones: [WeatherField.Zone]) {
        weatherRevision &+= 1
        weatherPending = zones
        if zones.isEmpty {
            // Stop the sky immediately. Only ground pixels retain a trace.
            weatherTexture = nil
            weatherViewport = SkyViewport()
            var snow = groundSnow
            snow.replace(with:nil,day:snowTimeline.day)
            installSnow(snow)
        } else {
            prepareWeatherField()
        }
    }

    /// One bake in flight and at most the newest revision waiting. The old
    /// immutable texture stays valid for submitted command buffers.
    private func prepareWeatherField() {
        guard !released, !weatherPreparing, !weatherPending.isEmpty else { return }
        weatherPreparing = true
        let revision = weatherRevision, input = weatherPending
        let previous = groundSnow, day = snowTimeline.day
        let width = map.width, height = map.height
        weatherPending = []
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let field = WeatherField(width: width, height: height, zones: input)
            var snow = previous
            snow.replace(with:field,day:day)
            let completedSnow = snow
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released else { return }
                self.weatherPreparing = false
                guard self.weatherRevision == revision else { self.prepareWeatherField(); return }
                self.installSnow(completedSnow)
                self.weatherTexture = nil
                self.weatherViewport = SkyViewport()
                if let field {
                    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                        width: field.columns, height: field.rows, mipmapped: false)
                    desc.usage = .shaderRead
                    desc.storageMode = .shared
                    if let texture = self.device.makeTexture(descriptor: desc) {
                        field.rgba.withUnsafeBytes { bytes in
                            guard let start = bytes.baseAddress else { return }
                            texture.replace(region: MTLRegionMake2D(0, 0, field.columns, field.rows),
                                            mipmapLevel: 0, withBytes: start, bytesPerRow: 4 * field.columns)
                        }
                        self.weatherTexture = texture
                        self.weatherViewport = SkyViewport(storms: field.stormDisks, ground: field.groundDisks)
                    }
                }
                self.onOutlines?()
            }
        }
    }
}
