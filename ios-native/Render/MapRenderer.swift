import UIKit
import MetalKit
import LieguojiCore

/// v16.4.0：三缓冲环形池（3-Slot Triple-Buffered Ring Pool），彻底消除 120Hz ProMotion 连续两帧未完工时的 CPU-GPU 竞态重分配抖动。
final class MapBufferPool {
    private struct Slot {
        let buffer: MTLBuffer
        var lastRead: MTLCommandBuffer?
    }

    private var slots: [Slot?] = [nil, nil, nil]
    private var current = 0
    var buffer: MTLBuffer? { slots[current]?.buffer }

    func write(device: MTLDevice, length: Int, capacity: Int? = nil, _ fill: (MTLBuffer) -> Void) -> MTLBuffer? {
        let safeLength = max(16, length)
        let allocLength = max(safeLength, capacity ?? safeLength)
        let count = slots.count
        var chosenIndex = (current + 1) % count
        // 优先挑选任意一个 GPU 已读完且容量足够的空闲槽位，实现真正的 0 分配复用
        for step in 1..<count {
            let idx = (current + step) % count
            if let slot = slots[idx], slot.buffer.length >= safeLength,
               slot.lastRead == nil || slot.lastRead?.status == .completed || slot.lastRead?.status == .error {
                chosenIndex = idx
                break
            }
        }
        let buffer: MTLBuffer
        if let slot = slots[chosenIndex], slot.buffer.length >= safeLength,
           slot.lastRead == nil || slot.lastRead?.status == .completed || slot.lastRead?.status == .error {
            buffer = slot.buffer
        } else {
            guard let replacement = device.makeBuffer(length: allocLength, options: .storageModeShared) else { return nil }
            PerfLog.stages.recordDynamicBufferAlloc()
            buffer = replacement
        }
        fill(buffer)
        slots[chosenIndex] = Slot(buffer: buffer, lastRead: nil)
        current = chosenIndex
        return buffer
    }

    func recordRead(in command: MTLCommandBuffer) {
        slots[current]?.lastRead = command
    }

    func reset() {
        slots = [nil, nil, nil]
        current = 0
    }
}

/// 只管理视觉权重。切换从当前帧衔接，暂停推演时底图仍能独立完成过渡。
struct MapArtworkBlend {
    private(set) var weight: Float = 0
    private(set) var target: Float = 0
    private var start = 0.0
    private var from: Float = 0
    var animating: Bool { weight != target }
    mutating func advance(enabled: Bool, now: Double, reducedMotion: Bool) -> Float {
        let next: Float = enabled ? 1 : 0
        if next != target {
            from = weight
            target = next
            start = now
        }
        guard animating else { return weight }
        let duration = reducedMotion ? 0.12 : 0.36
        let t = Float(min(1, max(0, (now - start) / duration)))
        weight = t >= 1 ? target : from + (target - from) * t * t * (3 - 2 * t)
        return weight
    }
}

/// 缩远时仅压低每支军队自己的装饰层数。缩放和显示设置绝不替换实体或改动人数。
struct ArmyMapLOD {
    let entry: Double
    var exit: Double { entry * 1.26 }
    init(fit: Double) { entry = min(0.95, max(0.30, fit * 1.65)) }
    func compact(scale: Double, wasCompact: Bool) -> Bool {
        scale > 0 && scale < (wasCompact ? exit : entry)
    }
    // 编号来自按稳定 ID 排序后的同点名次。第一个单位留在实际位置，后续沿螺旋错开。
    // 上限约 1.25 个军标。即使数十队停在同一处，点原锚也能展开全部队伍。
    static func offset(_ index: Int) -> SIMD2<Float> {
        guard index > 0 else { return .zero }
        let angle = Float(index) * 2.3999632
        let radius = min(1.25, 0.39 * Float(index).squareRoot())
        return SIMD2(cos(angle) * radius, sin(angle) * radius)
    }
}

/// 港口静态标记、近景栈桥与文字布局共享缩放尺度。
enum HarbourDetail {
    static func opacity(at scale: Double) -> Float {
        guard scale.isFinite else { return 0 }
        let t = Float(min(1.0, max(0.0, (scale - 2.05) / 0.65)))
        return t * t * (3 - 2 * t)
    }
    /// 与 gpuLandmarkVertex 共用同一曲线。delta 在投影后以点为单位加入，不能再乘屏幕倍率。
    static func landmarkScale(_ scale: Float) -> Float {
        let extra = max(0, scale - 2.4)
        return min(2.4, scale) + extra / (1 + extra * extra / 3.24).squareRoot()
    }

    static func footprint(anchor: SIMD2<Float>, offset: SIMD2<Float>, radius: Float,
                          magnification: Float) -> MapLODLayout.ScreenRect {
        let center = anchor + offset * magnification
        let r = radius * magnification + 1.5
        return .init(minX: center.x - r, maxX: center.x + r, minY: center.y - r, maxY: center.y + r)
    }
}

/// 装裱位于画心外。短边决定远景的卷径，近景限制到 23 点，避免放大成一堵墙。
struct ScrollMountLayout {
    static func bands(width: Float, height: Float, scale: Float) -> SIMD4<Float> {
        guard width.isFinite, height.isFinite, scale.isFinite, min(width, height, scale) > 0 else { return .zero }
        let unit = min(width, height)
        let roller = min(unit * 0.051, 23 / scale)
        let silk = roller * 0.64
        let cap = roller * 0.38
        return SIMD4(roller, silk, cap, roller * 1.96)
    }
}

private final class ScrollTextures: @unchecked Sendable {
    struct Set {
        let silk: MTLTexture
        let roller: MTLTexture
        let corner: MTLTexture
        let readyAt: CFTimeInterval
    }
    private let lock = NSLock()
    private var art: Set?
    func current() -> Set? {
        lock.lock()
        defer { lock.unlock() }
        return art
    }
    init(device: MTLDevice) {
        // 随共享管线只准备一次，绝不在捏合或拖动手势里解码图片。
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let loader = MTKTextureLoader(device: device)
            func load(_ name: String) -> MTLTexture? {
                guard let path = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Art")
                        ?? Bundle.main.url(forResource: name, withExtension: "png") else { return nil }
                return try? loader.newTexture(URL: path, options: [.SRGB: false, .generateMipmaps: true])
            }
            guard let silk = load("scroll-border-h"), let roller = load("scroll-roller-v"),
                  let corner = load("scroll-corner"), let self else { return }
            let set = Set(silk: silk, roller: roller, corner: corner, readyAt: CACurrentMediaTime())
            self.lock.lock()
            self.art = set
            self.lock.unlock()
        }
    }
}

/// Single-pass Metal map renderer:
/// sea texture → land cells (1-multiply seasonal tint) → war ink wash & flip sweep →
/// province lines → rivers → ornaments / relief → state borders → city/fort/port icons →
/// carved-lacquer armies & fleets → parchment multiply → precomputed geometric antique scroll mount.
/// Zero offscreen render targets, zero per-pixel noise/SDF heaters, zero dead pipelines.
final class MapRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let cellPipeline: MTLRenderPipelineState
    /// 在已绘制的山川上由都城向外呈现列国颜色。
    private let revealPipeline: MTLRenderPipelineState
    /// 易主逐顶点平滑渐变（LieguojiCore.LandFade）。
    private let fadePipeline: MTLRenderPipelineState
    private var previousColors: MTLBuffer?
    private(set) var landFade = LandFade()
    private var fadeOnRecolor = false
    /// 统一单调渲染时钟（秒）。
    let clockStart = CACurrentMediaTime()
    func clock(_ t: CFTimeInterval = CACurrentMediaTime()) -> Float { Float(t - clockStart) }
    /// 本帧时刻（draw 开头取一次，各图层共用；同事务拖拽缩放时由 MapView 钉住同一时刻，确保军队与兵力数字 0px 错位）。
    private(set) var frameTime: CFTimeInterval = CACurrentMediaTime()
    var pinnedFrameTime: CFTimeInterval?
    private var fading: Bool { previousColors != nil && landFade.fading(at: clock()) }
    /// 某顶点此刻显示的陆地颜色（CI 逐帧记录用）。
    func displayedLand(_ v: Int, at t: Float) -> SIMD3<Float> { landFade.shown(v, at: t) }
    /// CI 测量：整帧编码、战争晕染编码、GPU 执行、实际上屏间隔、易主重着色（毫秒）。
    final class FrameProbe { var encode = [Double](), wash = [Double](), gpu = [Double](), presented = [Double](), recolor = [Double](); var lastPresent: CFTimeInterval = 0 }
    static var frameProbe: FrameProbe?
    /// 战争晕染：GPU 墨场（Render/Ink.swift）与易主扫色（Render/Wash.swift）。
    let sweepPipeline: MTLRenderPipelineState
    let inkPipes: InkPipelines
    var ink: InkField?
    var sweep: FlipSweep?
    var washTopology: WashTopology?
    var washBuilding = 0
    var washFrame = WashFrame.empty
    var washEpoch = 0
    var sweepMeshCache: (revision: Int, vertices: MTLBuffer, indices: MTLBuffer, count: Int)?
    let sweepVertexPool = MapBufferPool()
    let sweepIndexPool = MapBufferPool()
    var washCaptures: [Int: (nation: Int, armies: [SIMD2<Float>], direction: SIMD2<Float>?, time: Float)] = [:]
    var washRegimes: [Int: Float] = [:]
    var washOld: [Float] = []

    private let flatPipeline: MTLRenderPipelineState
    private let riverPipeline: MTLRenderPipelineState
    private let lakeShelfPipeline: MTLRenderPipelineState
    private let coloredPipeline: MTLRenderPipelineState
    private let approachPipeline: MTLRenderPipelineState
    private let borderSdfPipeline: MTLRenderPipelineState
    private let gpuLandmarkPipeline: MTLRenderPipelineState
    private let palaceAssets: PalaceAssets?
    private let settlementTrim = SettlementTrim()
    private let studies = StudyAssets()
    private var studyMiniatureCounts = [FieldMiniatures.Key: (kind: StudyKind, count: Int)]()
    private var studyMiniatureTotal = 0
    private var lampFrom: Float = 0
    private var lampTo: Float = 0
    private var lampStart: CFTimeInterval = -10
    private var lampLevel: Float {
        let x = min(1, max(0, Float(CACurrentMediaTime() - lampStart) / 0.86))
        return lampFrom + (lampTo - lampFrom) * x * x * (3 - 2 * x)
    }

    /// Static buffers are shared by the title, game and restored worlds on this device.
    /// Built lazily per visible slot so cold launch allocates zero unused settlement buffers.
    private final class PrecinctAssets {
        struct SlotCut {
            let mesh: MTLBuffer
            let indices: MTLBuffer
            let count: Int
            let studySpans: [StudyReplacement]?
        }
        struct PlotAtlas {
            let buffer: MTLBuffer
            let pieces: [Range<Int>]
        }

        private let device: MTLDevice
        private var slotCuts = [Int: SlotCut]()
        private var failedSlots = Set<Int>()
        private var plotAtlas: PlotAtlas?

        init(device: MTLDevice) {
            self.device = device
        }

        func cut(for slot: Int, mesh: MTLBuffer, replacements: [StudyReplacement]?) -> SlotCut? {
            if let cached = slotCuts[slot] { return cached }
            if failedSlots.contains(slot) { return nil }
            let id = slot / 2
            let isCapitalModel = SettlementArchitecture.Model(rawValue: id - SettlementArt.count)?.capital == true
            guard id < 16 || (SettlementArt.centres..<SettlementArt.count).contains(id) || isCapitalModel else {
                failedSlots.insert(slot)
                return nil
            }
            let count = mesh.length / MemoryLayout<PalaceMesh.Vertex>.stride
            let source = UnsafeBufferPointer(
                start: mesh.contents().assumingMemoryBound(to: PalaceMesh.Vertex.self),
                count: count
            )
            let kept = SettlementPrecinct.kept(source, palace: id == 3 || isCapitalModel)
            guard !kept.isEmpty else {
                failedSlots.insert(slot)
                return nil
            }
            let mapped = replacements.map { StudyGeometry.retainedSpans($0, in: kept) }
            let spans = (mapped?.isEmpty == false) ? mapped : nil
            let indexBuf = kept.withUnsafeBytes { raw -> MTLBuffer? in
                guard let start = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: start, length: raw.count, options: .storageModeShared)
            }
            guard let indexBuf else { return nil }
            let entry = SlotCut(mesh: mesh, indices: indexBuf, count: kept.count, studySpans: spans)
            slotCuts[slot] = entry
            return entry
        }

        func plots() -> PlotAtlas? {
            if let plotAtlas { return plotAtlas }
            var vertices: [PalaceMesh.Vertex] = []
            var geometry: [Range<Int>] = []
            for piece in SettlementPrecinct.Piece.allCases {
                for palace in [false, true] {
                    for detail in [false, true] {
                        let start = vertices.count
                        vertices.append(contentsOf: SettlementPrecinct.mesh(piece, palace: palace, detail: detail))
                        geometry.append(start..<vertices.count)
                    }
                }
            }
            let buffer = vertices.withUnsafeBytes { raw -> MTLBuffer? in
                guard let start = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: start, length: raw.count, options: .storageModeShared)
            }
            guard let buffer else { return nil }
            let atlas = PlotAtlas(buffer: buffer, pieces: geometry)
            self.plotAtlas = atlas
            return atlas
        }
    }

    private final class PalaceAssets {
        static let firstLane = SettlementArchitecture.count * 2
        static let laneParts = 4
        static let firstGate = firstLane + laneParts * 2
        static let slots = firstGate + SettlementRoutes.gateCount
        struct Placement {
            let scene: SIMD4<Float>
            let basis: SIMD4<Float> // cosine, sine, signed mirror, height scale
            // w >= 1 for buildings (xy = world slope), 0 for waterfront (xy = translation).
            // Preserve the 48-byte stride and 3072-byte maximum per 64 placements.
            var offset = SIMD4<Float>(0,0,1,0)
        }
        private let device: MTLDevice
        private let lock = NSLock()
        let pipeline: MTLRenderPipelineState
        let studyPipeline: MTLRenderPipelineState
        let depth: MTLDepthStencilState
        let baseSeaDepth: MTLDepthStencilState
        private var cachedMeshes: [MTLBuffer?]
        private var cachedReplacements = [Int: [StudyReplacement]]()
        private var laneStrips = [Bool: MTLBuffer]()
        private var marketGateMesh: MTLBuffer?
        private let precincts: PrecinctAssets

        init?(device: MTLDevice, pipeline: MTLRenderPipelineState, studyPipeline: MTLRenderPipelineState) {
            let ds = MTLDepthStencilDescriptor()
            ds.depthCompareFunction = .greaterEqual
            ds.isDepthWriteEnabled = true
            guard let depth = device.makeDepthStencilState(descriptor: ds) else { return nil }
            ds.depthCompareFunction = .less
            guard let sea = device.makeDepthStencilState(descriptor: ds) else { return nil }
            self.device = device
            self.depth = depth
            self.baseSeaDepth = sea
            self.pipeline = pipeline
            self.studyPipeline = studyPipeline
            self.cachedMeshes = Array(repeating: nil, count: Self.slots)
            self.precincts = PrecinctAssets(device: device)
        }

        private func makeLaneStrip(modern: Bool) -> MTLBuffer? {
            if let existing = laneStrips[modern] { return existing }
            typealias C = SIMD3<Float>
            var paving = [PalaceMesh.Vertex]()
            func band(_ left: Float, _ right: Float, _ color: C) {
                for p in [SIMD2<Float>(left,0), SIMD2(right,0), SIMD2(right,1),
                          SIMD2(left,0), SIMD2(right,1), SIMD2(left,1)] {
                    paving.append(.init(site: SIMD4(p.x,p.y,0.012,0), paint: SIMD4(color,1)))
                }
            }
            let edge = modern ? C(0.81,0.80,0.75) : PalaceMesh.stone * 0.92
            band(-0.16,-0.126,edge)
            band(0.126,0.16,edge)
            band(-0.126,0.126,modern ? C(0.65,0.65,0.62) : PalaceMesh.stone * 1.14)
            let strip = paving.withUnsafeBytes { raw -> MTLBuffer? in
                guard let base = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: base, length: raw.count, options: .storageModeShared)
            }
            if let strip { laneStrips[modern] = strip }
            return strip
        }

        private func makeMarketGate() -> MTLBuffer? {
            if let marketGateMesh { return marketGateMesh }
            let gate = SettlementArchitecture.marketGate().withUnsafeBytes { bytes -> MTLBuffer? in
                guard let start = bytes.baseAddress else { return nil }
                return device.makeBuffer(bytes: start, length: bytes.count, options: .storageModeShared)
            }
            marketGateMesh = gate
            return gate
        }

        private func meshUnlocked(for slot: Int) -> (buffer: MTLBuffer, replacements: [StudyReplacement]?)? {
            guard (0..<Self.slots).contains(slot) else { return nil }
            if let cached = cachedMeshes[slot] {
                return (cached, cachedReplacements[slot])
            }
            if slot < Self.firstLane {
                let shape = slot / 2
                let detail = slot % 2 == 1
                var slotParts = [StudyReplacement]()
                let vertices = SettlementArchitecture.meshParts(shape, detail: detail) { part in
                    slotParts.append(part)
                }
                if !slotParts.isEmpty {
                    slotParts.sort { $0.span.lowerBound < $1.span.lowerBound }
                    cachedReplacements[slot] = slotParts
                }
                let result = vertices.withUnsafeBytes { bytes -> MTLBuffer? in
                    guard let p = bytes.baseAddress else { return nil }
                    return device.makeBuffer(bytes: p, length: bytes.count, options: .storageModeShared)
                }
                guard let result else { return nil }
                cachedMeshes[slot] = result
                return (result, cachedReplacements[slot])
            }
            if slot < Self.firstGate {
                let modern = slot >= Self.firstLane + Self.laneParts
                guard let strip = makeLaneStrip(modern: modern) else { return nil }
                cachedMeshes[slot] = strip
                return (strip, nil)
            }
            guard let gate = makeMarketGate() else { return nil }
            cachedMeshes[slot] = gate
            return (gate, nil)
        }

        func mesh(for slot: Int) -> (buffer: MTLBuffer, replacements: [StudyReplacement]?)? {
            lock.lock()
            defer { lock.unlock() }
            return meshUnlocked(for: slot)
        }

        func precinctCut(for slot: Int) -> PrecinctAssets.SlotCut? {
            lock.lock()
            defer { lock.unlock() }
            guard let entry = meshUnlocked(for: slot) else { return nil }
            return precincts.cut(for: slot, mesh: entry.buffer, replacements: entry.replacements)
        }

        func precinctPlots() -> PrecinctAssets.PlotAtlas? {
            lock.lock()
            defer { lock.unlock() }
            return precincts.plots()
        }
    }

    // One buffer for all families. A failed upload always keeps the sprite fallback.
    // Build on first approach, not when opening a menu or creating a distant world.
    private struct FieldAtlas {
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
    private var fieldAtlas: FieldAtlas?
    private var requestedFields = false
    private var drawFigures = false
    private var fieldEra = ""
    private var fieldBatches: [FieldMiniatures.Key:[PalaceAssets.Placement]] = [:]
    private var fieldOrder: [FieldMiniatures.Key] = []
    private func updateFieldDetail(enabled: Bool) {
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
    private func drawMiniatures(_ encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        guard drawFigures, !fieldOrder.isEmpty, let assets = palaceAssets, let atlas = fieldAtlas else { return }
        encoder.setDepthStencilState(assets.depth)
        encoder.setRenderPipelineState(assets.pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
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
        if studyBound { encoder.setRenderPipelineState(assets.pipeline) }
        if let noDepthState { encoder.setDepthStencilState(noDepthState) }
    }

    private var architecture = SettlementArchitecture.Index()
    private struct RidgeAtlas {
        let vertices, indices: MTLBuffer
        let tiles: [MountainRelief.Tile]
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
            tiles = mesh.tiles
            focus = point
        }
    }
    private var ridges: RidgeAtlas?
    private var ridgeBusy = false
    private var ridgeAttempt: UInt?
    private var drewSummit = false
    private var landscapePlots = LandscapePlots()
    private var groveAttempt: UInt?
    private var groveRegion = ""
    private var groveBatch = [PalaceAssets.Placement]()
    private static let groveMesh = ForestEdge.mesh()
    private static let groundMeshes = GroundPatch.allCases.map { $0.mesh() }
    private static let bankMesh = BankReeds.mesh()
    private static let fieldMesh = FieldBanks.mesh()
    private static let townFieldMesh = FieldBanks.mesh(overview:true)

    // The player can turn vegetation back on after the ridges have loaded.
    private func prepareLandscapePlots() {
        // A loaded map can receive its region after its first frame.
        // Never keep a completed (or in-flight) layout for the old region.
        let region = activeHistoricalRegion
        if groveRegion != region {
            groveRegion = region
            groveAttempt = nil
            landscapePlots = LandscapePlots()
        }
        guard !released, !ridgeBusy, groveAttempt != layoutGeneration else { return }
        guard settlementLayout != nil || map.meta.cities.isEmpty else { prepareSettlementLayout(); return }
        let generation = layoutGeneration, source = map, relief = ridges?.vertices
        let towns = settlementLayout
        groveAttempt = generation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            // One snapshot per layout, never a scan as the player pans.
            var lots = [SIMD3<Float>](repeating:.zero,count:source.meta.cities.count)
            towns?.forEachTownFootprint { city, center, radius in
                if lots.indices.contains(city) { lots[city] = SIMD3(center.x,center.y,radius) }
            }
            let sites: LandscapePlots
            if let relief {
                sites = withExtendedLifetime(relief) {
                    let bytes = UnsafeRawBufferPointer(start:relief.contents(),count:relief.length)
                    return LandscapePlots.prepare(source,relief:bytes.bindMemory(to:PalaceMesh.Vertex.self),
                                                  lots:lots,historical:!region.isEmpty && region != "custom")
                }
            } else {
                sites = LandscapePlots.prepare(source,lots:lots)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.layoutGeneration == generation,
                      self.groveAttempt == generation, self.activeHistoricalRegion == region else { return }
                self.landscapePlots = sites
                self.onOutlines?()
            }
        }
    }

    private func drawLandscapePlots(_ encoder: MTLRenderCommandEncoder, uniforms u: inout Uniforms) {
        let fieldGrowth = FieldBanks.growth(at:u.scale)
        // The beds already have surveyed sites and materials. They need
        // no biome texture, even when that optional atlas is unavailable.
        guard fieldGrowth > 0, wantsTerrainCover, u.fxParams2.z > 0.5, extraRivers == nil,
              mode == .terrain || (mode == .political && viewKey.isEmpty) else { return }
        prepareLandscapePlots()
        guard let assets = palaceAssets, let restore = noDepthState else { return }
        let half = camera.halfExtents(width:Double(u.viewport.x), height:Double(u.viewport.y))
        let x = Float(camera.centerX), y = Float(camera.centerY)
        let w = Float(half.x) + 1.7, h = Float(half.y) + 1.7
        let close = max(0,min(1,(u.scale - 10.5)/5.5))
        let growth = close * close * (3 - 2*close)
        var bound = false
        @discardableResult
        func draw(_ sites: [LandscapePlots.Site], mesh: [PalaceMesh.Vertex], limit: Int, field: Bool = false, terrain: Bool = false) -> Int {
            guard limit > 0, !sites.isEmpty, !mesh.isEmpty else { return 0 }
            groveBatch.removeAll(keepingCapacity:true)
            var lo = 0, hi = sites.count
            while lo < hi {
                let middle = (lo + hi)/2
                if sites[middle].x < x-w { lo = middle+1 } else { hi = middle }
            }
            for site in sites[lo...] {
                if site.x > x+w || groveBatch.count == limit { break }
                guard abs(site.y-y) <= h else { continue }
                let width: Float = field ? 0.84 + 0.16 * abs(sin(site.x*0.17 + site.y*0.32)) : 1
                let foot = (terrain || field) ? landscapePlots.supports[SIMD2(site.x,site.y)] : nil
                let offset: SIMD4<Float>
                if let foot {
                    offset = SIMD4(foot.x,foot.y,foot.z,field ? -0.4375 : -0.375)
                } else {
                    offset = SIMD4(0,0,width,field ? -0.25 : 0)
                }
                groveBatch.append(PalaceAssets.Placement(
                    scene:SIMD4(site.x,site.y,u.landTint.w,site.z*(field ? fieldGrowth : growth)),
                    basis:SIMD4(cos(site.w),sin(site.w),field && foot != nil ? width : 1,foot?.w ?? 1),offset:offset))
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
        if growth > 0 && u.seaTint.w > 0 {
            var remaining = denseLimit - draw(landscapePlots.trees, mesh:Self.groveMesh, limit:denseLimit)
            for i in Self.groundMeshes.indices where remaining > 0 {
                let used = draw(landscapePlots.ground[i], mesh:Self.groundMeshes[i], limit:remaining, terrain:true)
                remaining -= used
            }
            draw(landscapePlots.banks, mesh:Self.bankMesh, limit:(Energy.hot || map.cellCount >= 90_000) ? 40 : 64)
        }
        let beds = u.scale < 11.5 ? Self.townFieldMesh : Self.fieldMesh
        draw(landscapePlots.fields, mesh:beds, limit:(Energy.hot || map.cellCount >= 90_000) ? 32 : 56, field:true)
        if bound { encoder.setDepthStencilState(restore) }
    }

    private func prepareRidges() {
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
                }
                self.onOutlines?()
            }
        }
    }
    private func drawRidges(_ encoder: MTLRenderCommandEncoder, uniforms u: inout Uniforms) {
        guard let atlas = ridges, let assets = palaceAssets, let restore = noDepthState else { return }
        let half = camera.halfExtents(width:Double(u.viewport.x), height:Double(u.viewport.y))
        let bounds = CGRect(x:camera.centerX-half.x, y:camera.centerY-half.y, width:half.x*2, height:half.y*2)
        var piece = PalaceAssets.Placement(scene:.zero,basis:.zero,offset:SIMD4(0,0,1,0.5))
        encoder.setDepthStencilState(assets.depth)
        encoder.setRenderPipelineState(assets.pipeline)
        encoder.setVertexBuffer(atlas.vertices,offset:0,index:0)
        encoder.setVertexBytes(&piece,length:MemoryLayout<PalaceAssets.Placement>.stride,index:3)
        encoder.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
        encoder.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
        for tile in atlas.tiles where tile.bounds.intersects(bounds) {
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:tile.range.count,indexType:.uint32,
                indexBuffer:atlas.indices,indexBufferOffset:tile.range.lowerBound*MemoryLayout<UInt32>.stride)
            drewSummit = true
        }
        encoder.setDepthStencilState(restore)
    }

    func summitFocus() -> SIMD2<Float>? { ridges?.focus }
    func submittedSummit() -> Bool { drewSummit }
    // Camera-independent targets in the current world. These queries are for
    // the paused simulator tour only. Never inject units or fabricate a port.
    func studyTarget(_ kind: StudyKind) -> SIMD2<Float>? {
        if kind == .wharf { return settlementLayout?.tourHoist() }
        guard kind.isMiniature else { return nil }
        for item in placedSprites() {
            let a = item.sprite
            guard a.army >= 0, !a.crossing else { continue }
            let fallback = map.meta.nations.indices.contains(a.nation) ? map.meta.nations[a.nation].culture : ""
            let style = SettlementLayout.style(for: a.culture.isEmpty ? fallback : a.culture)
            let modelRole = a.unit == "Fleet" && a.passenger != nil ? "Transport" : a.role
            let key = FieldMiniatures.choose(style: style, era: activeEra, role: modelRole, unit: a.unit, landing: false)
            if !key.kind.water && a.embarked { continue }
            if StudyKind.miniature(for: key, unit: a.unit, era: activeEra) == kind {
                return SIMD2(item.x, item.y)
            }
        }
        return nil
    }
    func submittedStudy(_ kind: StudyKind, near point: SIMD2<Float>) -> Bool {
        guard studies.drew(kind) else { return false }
        if kind.isMiniature {
            for (key, entry) in studyMiniatureCounts where entry.kind == kind && entry.count > 0 {
                if let entries = fieldBatches[key],
                   entries.prefix(entry.count).contains(where: { hypot($0.scene.x - point.x, $0.scene.y - point.y) < 0.65 }) {
                    return true
                }
            }
            return false
        }
        switch kind {
        case .foot, .heavyCavalry, .horseArcher, .westFoot, .islamicFoot,
             .junkWarship, .galleon, .tank, .battleship:
            return false
        case .wharf:
            return drawnSettlements.contains { item in
                guard let bank = item.bank, item.detailed, bank.sea, !bank.lake else { return false }
                return bank.point == point && SettlementArt.quay(item.shape,sea:true,lake:false,
                    alternate:item.alternateQuay) == SettlementArt.coast
            }
        case .gate, .imperialHall:
            return drawnSettlements.contains { $0.shape == 3 && $0.detailed && $0.anchor == point }
        case .dome:
            return drawnSettlements.contains { $0.center == point && submittedTown($0.city) &&
                architecture.sites[$0.city].place == .shanghai }
        case .clockTower:
            return drawnSettlements.contains { $0.center == point && submittedTown($0.city) &&
                architecture.sites[$0.city].place == .hongKong }
        case .mountainFort:
            return drawnSettlements.contains { $0.center == point && $0.detailed &&
                architecture.sites.indices.contains($0.city) && architecture.sites[$0.city].upland }
        case .cathedral, .mosque, .temple, .tenshu, .geunjeongjeon, .shikhara, .angkor, .nordicHall, .onionCathedral, .orduPalace, .potala, .andesSun, .teocalli:
            return drawnSettlements.contains { item in
                guard item.shape == 3, item.detailed, item.anchor == point,
                      architecture.sites.indices.contains(item.city) else { return false }
                let site = architecture.sites[item.city]
                if kind == .onionCathedral { return site.slavic }
                if site.slavic { return false }
                let style = site.style
                switch kind {
                case .cathedral: return style == 1 || style == 14
                case .mosque: return style == 5
                case .temple: return style == 6
                case .tenshu: return style == 4
                case .geunjeongjeon: return style == 15
                case .shikhara: return style == 9
                case .angkor: return style == 13
                case .nordicHall: return style == 7
                case .orduPalace: return style == 8
                case .potala: return style == 12
                case .andesSun: return style == 10
                case .teocalli: return style == 11
                default: return false
                }
            }
        }
    }

    func submittedTown(_ index: Int) -> Bool {
        guard let item = drawnSettlements.first(where: { $0.city == index }),
              architecture.sites.indices.contains(index) else { return false }
        let model: SettlementArchitecture.Model
        switch architecture.sites[index].place {
        case .shanghai: model = .bund
        case .hongKong: model = .victoria
        default: return false
        }
        let slot = model.id*2 + (item.detailed ? 1 : 0)
        return activeCityBatches.contains(slot) && settlementBatches[slot].contains {
            $0.scene.x == item.center.x && $0.scene.y == item.center.y
        }
    }
    private var tourTarget: SIMD2<Float>?
    func fieldFocus(water: Bool) -> SIMD2<Float>? {
        tourTarget = nil
        for item in placedSprites() where item.sprite.army > -100_000 {
            let role = UnitArt.role(item.sprite.unit)
            if role == "Port" || role == "Merchant" { continue }
            let sailing = item.sprite.embarked || role == "Fleet" || role == "Transport"
            if sailing == water && item.x.isFinite && item.y.isFinite {
                tourTarget = SIMD2(item.x,item.y)
                break
            }
        }
        return tourTarget
    }
    func submittedFigures(water: Bool) -> Bool {
        guard drawFigures, let point = tourTarget,
              abs(camera.centerX-Double(point.x)) < 0.65, abs(camera.centerY-Double(point.y)) < 0.65 else { return false }
        return fieldOrder.contains { key in
            let kind = key.kind
            guard kind != .pier, kind != .beacon, kind != .merchant, kind.water == water,
                  let batch = fieldBatches[key] else { return false }
            return batch.contains { abs($0.scene.x-point.x) < 0.5 && abs($0.scene.y-point.y) < 0.5 }
        }
    }

    private var architectureEra = ""
    private var settlementLayout: SettlementLayout?
    private var openingStyles: [Int]
    private let settlementPicker: CellPicker?
    private var layoutGeneration: UInt = 0
    private var layoutBuilding = false

    // Build static shoreline and neighbour distances off the gesture thread. At most one worker
    // holds a map. An editor burst collapses to the most recent layout when that worker returns.
    private func prepareSettlementLayout() {
        guard !released, !layoutBuilding, palaceAssets != nil, settlementLayout == nil else { return }
        let target = map, generation = layoutGeneration, picker = settlementPicker, styles = openingStyles
        layoutBuilding = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let layout = SettlementLayout(target, picker: picker, openingStyles: styles)
            let index = SettlementArchitecture.Index(map: target, styles: styles)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released else { return }
                self.layoutBuilding = false
                guard generation == self.layoutGeneration else { self.prepareSettlementLayout(); return }
                self.settlementLayout = layout
                self.architecture = index
                self.metalLabels?.lakeCenters = layout.lakeCenters
                self.settlementFrame = nil
                if self.camera.scale > 8 || !layout.lakeCenters.isEmpty { self.onOutlines?() }
            }
        }
    }

    private func invalidateSettlements() {
        layoutGeneration &+= 1
        ridges = nil
        landscapePlots = LandscapePlots()
        drewSummit = false
        pierPinsDirty = true
        settlementLayout = nil
        architecture = SettlementArchitecture.Index()
        metalLabels?.lakeCenters = [:]
        placedCities.removeAll()
        precinctDirty = true
        approachVertexCount = 0
        approachBufferPool.reset()
        visibleRoutes = nil
        roadSites.removeAll(keepingCapacity: true)
        settlementModels.removeAll(keepingCapacity: true)
        drawnSettlements.removeAll(keepingCapacity: true)
        marchSites.removeAll(keepingCapacity: true)
        cityMarches.removeAll(keepingCapacity: true)
        gateAnimating = false
        armyFramePending = !armySprites.isEmpty
        settlementFrame = nil
        settlementCapitals = nil
    }

    private var settlementFrame: (camera: MapCamera, width: Double, height: Double, modern: Bool)?
    private var settlementModels: [SettlementLayout.Instance] = []
    private var roadSites: [SettlementLayout.Instance] = []
    private var visibleRoutes: SettlementRoutes?
    private let approachBufferPool = MapBufferPool()
    private var approachVertexCount = 0
    private var settlementCapitals: [Int: Bool]?
    private(set) var drawnSettlements: [SettlementLayout.Instance] = []
    private var settlementBatches = Array(repeating: [PalaceAssets.Placement](), count: PalaceAssets.slots)
    // Placements are in world coordinates. A pan, zoom or dawn/dusk change needs only
    // new uniforms. Keep the previous arrays until visible cities, era or gates change.
    private var placedCities: [SettlementLayout.Instance] = []
    private var showsMarketGates = false
    private var activeCityBatches: [Int] = []

    private func queueBuilding(_ slot: Int, _ building: PalaceAssets.Placement) {
        if settlementBatches[slot].isEmpty { activeCityBatches.append(slot) }
        settlementBatches[slot].append(building)
    }
    private var precinctIndex: [SIMD2<Float>:SettlementPrecinct.Uses] = [:]
    private var shownPrecincts = Set<SIMD2<Float>>()
    private var scratchPrecincts = Set<SIMD2<Float>>()
    private var precinctDirty = false
    private var lastPrecinctScale = 0.0
    private var precinctBatches = Array(repeating: [PalaceAssets.Placement](),
                                        count: PalaceAssets.firstLane + SettlementPrecinct.Piece.allCases.count * 4)
    private var activePrecinctBatches = [Int]()

    private func queuePrecinct(_ index: Int, _ instance: PalaceAssets.Placement) {
        if precinctBatches[index].isEmpty { activePrecinctBatches.append(index) }
        precinctBatches[index].append(instance)
    }

    private func updatePrecinctPins(_ cities: [SettlementLayout.Instance]) {
        guard precinctDirty || (!precinctIndex.isEmpty && !cities.isEmpty) || !shownPrecincts.isEmpty else { return }
        precinctDirty = false
        scratchPrecincts.removeAll(keepingCapacity: true)
        if palaceAssets != nil {
            for item in cities where precinctIndex[item.anchor] != nil {
                guard settlementLayout?.firstCity[item.province] == item.city else { continue }
                let projected = item.factor * Float(camera.scale)
                if projected >= (shownPrecincts.contains(item.anchor) ? 5.6 : 6.5) { scratchPrecincts.insert(item.anchor) }
            }
        }
        guard scratchPrecincts != shownPrecincts else { return }
        placedCities.removeAll(keepingCapacity:true)
        swap(&shownPrecincts, &scratchPrecincts)
        rebuildInfraLandmarks()
    }

    private var marchSites: [Int: SettlementLayout.Instance] = [:]
    private var cityMarches: [String: SettlementMarch] = [:]
    private var nextCityMarches: [String: SettlementMarch] = [:]
    private var gateAnimating = false
    private var formationBasis = SIMD4<Double>.zero

    /// The lens toolbar and Metal draw pass use one visibility query. Keep the last actually
    /// drawn list separate so taps cannot pick an instance that has not reached a frame.
    private func settlements(camera lens: MapCamera, viewport vp: (width: Double, height: Double)) -> [SettlementLayout.Instance] {
        guard palaceAssets != nil, landDepthState != nil, seaDepthState != nil, noDepthState != nil,
              let labels = metalLabels, display.cityIcons, display.tabletop != false,
              lens.pitch > 0.02, lens.scale > 8 else { return [] }
        let modern = labels.isModernEra
        if let f = settlementFrame, f.camera == lens, f.width == vp.width, f.height == vp.height, f.modern == modern {
            return settlementModels
        }
        guard settlementLayout != nil else { prepareSettlementLayout(); return [] }
        if settlementCapitals == nil {
            var capitals: [Int: Bool] = [:]
            for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
                // A conqueror's court does not change the original building tradition.
                let province = map.meta.cities[n.capital].province
                capitals[n.capital] = openingStyles.indices.contains(province)
            }
            settlementCapitals = capitals
        }
        guard let settlementLayout, let settlementCapitals else { return [] }
        settlementModels = settlementLayout.visible(camera: lens, viewport: vp, modern: modern,
                                                    capitals: settlementCapitals, previous: settlementModels)
        settlementFrame = (lens, vp.width, vp.height, modern)
        return settlementModels
    }

    private func nearestPalace(_ items: [SettlementLayout.Instance], camera lens: MapCamera) -> SIMD2<Float>? {
        var winner: SIMD2<Float>?
        var best = Double.infinity
        for item in items where item.shape == 3 {
            let d = lens.screenDelta(Double(item.anchor.x)-lens.centerX, Double(item.anchor.y)-lens.centerY)
            let r = d.x*d.x + d.y*d.y
            if r < best { best = r; winner = item.anchor }
        }
        return winner
    }

    func settlementTourSites() -> (town: Int?, shore: Int?, river: Int?, medium: Int?) {
        settlementLayout?.tourSites(excluding: Set(map.meta.nations.map(\.capital))) ?? (nil, nil, nil, nil)
    }

    func settlementTourPair() -> (Int, Int)? { settlementLayout?.tourPair() }

    func lensSettlements(camera lens: MapCamera, viewport vp: (width: Double, height: Double)) -> [SettlementLayout.Instance] {
        settlements(camera: lens, viewport: vp)
    }

    private func drawSettlements(_ items: [SettlementLayout.Instance], encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        drawnSettlements = items
        metalLabels?.palaceCenter = nearestPalace(items,camera: camera)
        metalLabels?.setSettlementModels(items, precincts: shownPrecincts)
        guard !items.isEmpty, let assets = palaceAssets else { return }
        let gates = (display.mapDetail ?? true) && camera.scale > 13 && approachVertexCount > 0
        if placedCities != items || architectureEra != activeEra || showsMarketGates != gates {
            showsMarketGates = gates
            architectureEra = activeEra
            prepareCityBatches(items)
        }
        encodeCityBatches(assets,encoder:encoder,uniforms:&uniforms)
    }

    private func prepareCityBatches(_ items: [SettlementLayout.Instance]) {
        placedCities = items
        for i in activeCityBatches { settlementBatches[i].removeAll(keepingCapacity:true) }
        activeCityBatches.removeAll(keepingCapacity:true)
        for i in activePrecinctBatches { precinctBatches[i].removeAll(keepingCapacity: true) }
        activePrecinctBatches.removeAll(keepingCapacity: true)
        for item in items {
            let original = SettlementArt.centre(item.shape, alternate: item.alternateWard)
            let hasSite = precinctIndex[item.anchor] != nil && settlementLayout?.firstCity[item.province] == item.city
            let plan = architecture.plan(city: item.city, era: architectureEra, modern: item.shape == 2,
                                         capital: item.shape == 3, waterfront: item.frontageDirection != nil,
                                         alternate: item.alternateWard, small: !item.medium,
                                         grade: item.grade, mainStreet: item.mainStreet, shore: item.frontageKind)
            let centre = (hasSite && item.shape != 3) ? original : (plan.centre ?? original)
            let slot = centre * 2 + (item.detailed ? 1 : 0)
            let rotation = item.quarterTurn
            let mirror: Float = item.shape != 3 && (item.variation & 4) != 0 ? -1 : 1
            let rise: Float = item.shape == 3 ? 1 : 0.91 + Float((item.variation >> 3) % 7) * 0.025
            let placement = PalaceAssets.Placement(scene: SIMD4(item.center.x,item.center.y,0,item.factor),
                                                   basis: SIMD4(rotation.x,rotation.y,mirror,rise),
                                                   offset: SIMD4(item.grade.x,item.grade.y,1,1))
            if !shownPrecincts.isEmpty, shownPrecincts.contains(item.anchor),
               let uses = precinctIndex[item.anchor], settlementLayout?.firstCity[item.province] == item.city {
                queuePrecinct(slot, placement)
                let style = openingStyles.indices.contains(item.province) ? openingStyles[item.province] : item.shape
                let variant = (item.shape == 3 ? 2 : 0) + (item.detailed ? 1 : 0)
                SettlementPrecinct.visit(uses, style: style, modern: item.shape == 2) { piece in
                    queuePrecinct(PalaceAssets.firstLane + piece.rawValue * 4 + variant, placement)
                }
            } else {
                var centrePlacement = placement
                if item.shape == 0 && (precinctIndex[item.anchor] == nil || settlementLayout?.firstCity[item.province] != item.city) {
                    centrePlacement.offset.w = SettlementArt.townLayout(item.shape, variation: item.variation)
                }
                queueBuilding(slot,centrePlacement)
            }
            if item.medium {
                let ward = (plan.ward ?? SettlementArt.ward(item.shape, alternate: item.alternateWard)) * 2 + (item.detailed ? 1 : 0)
                queueBuilding(ward,placement)
                if showsMarketGates && plan.ward == SettlementArchitecture.Model.walledMarket.id {
                    visibleRoutes?.marketEntrances(at:item) { side,axis in
                        queueBuilding(PalaceAssets.firstGate+side,
                                      .init(scene:placement.scene,basis:SIMD4(axis.x,axis.y,mirror,rise),
                                            offset:placement.offset))
                    }
                }
            }
            if let bank = item.bank {
                let quay = SettlementArt.quay(item.shape, sea: bank.sea, lake: bank.lake, alternate: item.alternateQuay)
                let shore = quay * 2 + (item.detailed ? 1 : 0)
                let n = bank.outward
                let delta = bank.point - item.center
                var shoreScene = placement.scene
                shoreScene.w *= bank.quayScale
                queueBuilding(shore,.init(scene: shoreScene, basis: SIMD4(n.y,-n.x,mirror,1),
                                                      offset: SIMD4(delta.x,delta.y,1,0)))
                let lane = item.quayWalk(to: bank)
                let laneBase = PalaceAssets.firstLane + (item.shape == 2 ? PalaceAssets.laneParts : 0)
                func pave(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ part: Int) {
                    let vector = b-a, length = hypot(vector.x,vector.y)
                    guard length > 0.001 else { return }
                    let along = vector / length, start = a-item.center-along*(shoreScene.w*0.09)
                    queueBuilding(laneBase+part,.init(scene: shoreScene,
                        basis: SIMD4(along.y,-along.x,1,1),
                        offset: SIMD4(start.x,start.y,length/shoreScene.w+0.18,0)))
                }
                pave(lane.start,lane.near,0)
                pave(lane.near,lane.mid,1)
                pave(lane.mid,lane.far,2)
                pave(lane.far,lane.end,3)
            }
        }
        // Preserve the original stable draw order at shared depth edges.
        activeCityBatches.sort()
    }

    private func encodeCityBatches(_ assets: PalaceAssets, encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        encoder.setDepthStencilState(assets.depth)
        encoder.setRenderPipelineState(assets.pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
        var studyBound = false
        func usePalace() {
            if studyBound {
                encoder.setRenderPipelineState(assets.pipeline)
                studyBound = false
            }
        }
        func useStudy() {
            if !studyBound {
                encoder.setRenderPipelineState(assets.studyPipeline)
                studyBound = true
            }
        }
        for slot in activeCityBatches {
            guard let entry = assets.mesh(for: slot) else { continue }
            let mesh = entry.buffer
            settlementBatches[slot].withUnsafeBytes { bytes in
                guard let start = bytes.baseAddress else { return }
                encoder.setVertexBytes(start, length: bytes.count, index: 3)
                let instances = bytes.count / MemoryLayout<PalaceAssets.Placement>.stride
                let total = mesh.length / MemoryLayout<PalaceMesh.Vertex>.stride
                var meshBound = false
                func draw(_ range: Range<Int>) {
                    guard !range.isEmpty else { return }
                    usePalace()
                    if !meshBound {
                        encoder.setVertexBuffer(mesh, offset: 0, index: 0)
                        meshBound = true
                    }
                    encoder.drawPrimitives(type:.triangle,vertexStart:range.lowerBound,
                                           vertexCount:range.count,instanceCount:instances)
                }
                if let parts = entry.replacements, !parts.isEmpty {
                    var cursor = 0
                    for part in parts {
                        if let study = studies.detail(part.kind, device: device) {
                            draw(cursor..<part.span.lowerBound)
                            useStudy()
                            study.draw(encoder, instances: instances)
                            studies.record(part.kind)
                            meshBound = false
                            cursor = part.span.upperBound
                        }
                    }
                    draw(cursor..<total)
                } else {
                    draw(0..<total)
                }
                if let trim = settlementTrim.detail(slot, device:device) {
                    usePalace()
                    encoder.setVertexBuffer(trim, offset:0, index:0)
                    encoder.drawPrimitives(type:.triangle,vertexStart:0,
                                           vertexCount:trim.length / MemoryLayout<PalaceMesh.Vertex>.stride,
                                           instanceCount:instances)
                }
            }
        }
        if !activePrecinctBatches.isEmpty {
            let plotAtlas = assets.precinctPlots()
            for slot in activePrecinctBatches {
                precinctBatches[slot].withUnsafeBytes { bytes in
                    guard let start = bytes.baseAddress else { return }
                    let instances = bytes.count / MemoryLayout<PalaceAssets.Placement>.stride
                    encoder.setVertexBytes(start, length: bytes.count, index: 3)
                    if slot < PalaceAssets.firstLane {
                        guard let cut = assets.precinctCut(for: slot) else { return }
                        let mesh = cut.mesh
                        var meshBound = false
                        func retained(_ slice: Range<Int>) {
                            guard !slice.isEmpty else { return }
                            usePalace()
                            if !meshBound {
                                encoder.setVertexBuffer(mesh, offset: 0, index: 0)
                                meshBound = true
                            }
                            encoder.drawIndexedPrimitives(type:.triangle,indexCount:slice.count,indexType:.uint32,
                                indexBuffer:cut.indices,indexBufferOffset:slice.lowerBound*4,instanceCount:instances)
                        }
                        if let parts = cut.studySpans, !parts.isEmpty {
                            var cursor = 0
                            for part in parts {
                                if let study = studies.detail(part.kind, device: device) {
                                    retained(cursor..<part.span.lowerBound)
                                    useStudy()
                                    study.draw(encoder, instances: instances)
                                    studies.record(part.kind)
                                    meshBound = false
                                    cursor = part.span.upperBound
                                }
                            }
                            retained(cursor..<cut.count)
                        } else {
                            retained(0..<cut.count)
                        }
                    } else if let plotAtlas {
                        usePalace()
                        let range = plotAtlas.pieces[slot - PalaceAssets.firstLane]
                        encoder.setVertexBuffer(plotAtlas.buffer, offset: 0, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: range.lowerBound,
                                               vertexCount: range.count, instanceCount: instances)
                    }
                }
            }
        }
        usePalace()
        if let noDepthState { encoder.setDepthStencilState(noDepthState) }
    }


    private let deskPipeline: MTLRenderPipelineState
    private let mountPipeline: MTLRenderPipelineState
    private let mountTextures: ScrollTextures
    private let seaPipeline: MTLRenderPipelineState
    private let reliefTilePipeline: MTLRenderPipelineState
    private let proceduralReliefPipeline: MTLRenderPipelineState
    private let terrainCompute: TerrainComputePipeline?
    private var proceduralReliefTex: MTLTexture?
    private var terrainCover: (texture: MTLTexture, phase: Float)?
    private var deferredTerrainCover = false
    private var wantsTerrainCover: Bool {
        display.mapDetail != false && display.reducedMapFX != true && display.vegetation
    }
    private var proceduralReliefGen: UInt64 = 0
    private let multiplyPipeline: MTLRenderPipelineState
    private let spritePipeline: MTLRenderPipelineState
    /// v16.3.0：纯 Metal GPU Instanced 战火/围城/封锁/登陆特效管线与零缓冲全屏四季大气管线（彻底取代百层 CoreAnimation 离屏合成）
    private let gpuFxPipeline: MTLRenderPipelineState
    private let gpuWeatherPipeline: MTLRenderPipelineState
    /// v38.5.5：屏幕空间自适应白晕行军箭管线与立体空军（航程雷达圈/机群掠飞/防空高炮）管线
    private let gpuArrowPipeline: MTLRenderPipelineState
    private let gpuAirPipeline: MTLRenderPipelineState
    struct GPUArrowVertex {
        var worldPos: SIMD2<Float>
        var screenDir: SIMD2<Float>
        var offsetPx: SIMD2<Float>
        var uv: SIMD2<Float>
        var color: SIMD4<Float>
    }
    struct GPUAirInstance {
        var p0: SIMD2<Float>
        var p1: SIMD2<Float>
        var color: SIMD4<Float>
        var params: SIMD4<Float>
        var extra: SIMD4<Float>
    }
    struct AirbaseRenderItem: Equatable {
        var province: Int
        var pos: SIMD2<Float>
        var color: SIMD4<Float>
        var level: Int
        var radar: Int
        var rangeWorld: Float
        var superiority: Float
    }
    struct AirSortieRenderItem: Equatable {
        var nation: Int
        var from: SIMD2<Float>
        var to: SIMD2<Float>
        var color: SIMD4<Float>
        var kind: Int
        var intensity: Float
        var phase: Float
    }
    /// 只对地图上的图形作短暂交接，绝不向推演或战报回写旧任务。
    struct AirContinuity {
        struct Route: Hashable {
            let from: SIMD2<Float>
            let to: SIMD2<Float>
            let kind: Int
            let nation: Int
        }
        struct Track {
            let route: Route
            let item: AirSortieRenderItem
            let expires: Float?
        }
        private(set) var tracks: [Track] = []
        private(set) var time: Float = 0
        private var last: Double?
        var active: Bool { tracks.contains { ($0.expires ?? .infinity) > time } }

        mutating func tick(_ now: Double, playing: Bool) {
            guard now.isFinite else { return }
            defer { last = now }
            guard playing, let last else { return }
            time += Float(min(0.1, max(0, now - last)))
        }

        mutating func update(_ incoming: [AirSortieRenderItem]) {
            var seen = Set<Route>()
            var next = [Track]()
            next.reserveCapacity(48)
            // 本机每次最多 18 条。额外余量留给跨版本数据，旧图形另设上限。
            for item in incoming {
                let delta = item.to - item.from
                guard delta.x.isFinite, delta.y.isFinite,
                      delta.x * delta.x + delta.y * delta.y >= 1,
                      item.phase.isFinite, item.intensity.isFinite else { continue }
                let key = Route(from: item.from, to: item.to, kind: item.kind, nation: item.nation)
                guard seen.insert(key).inserted else { continue }
                next.append(Track(route: key, item: item, expires: nil))
                if next.count == 24 { break }
            }
            // 留足一整批的收尾名额。之前 18 队同时结束只淡出 12 队，其余在同帧消失。
            var remaining = 24
            for old in tracks where !seen.contains(old.route) {
                let end = old.expires ?? time + 0.78
                guard end > time else { continue }
                next.append(Track(route: old.route, item: old.item, expires: end))
                remaining -= 1
                if remaining == 0 { break }
            }
            tracks = next
        }
    }
    struct GPULandmarkInstance {
        var worldPos: SIMD2<Float>
        var radius: Float
        var kind: Float // 0=fort, 1=port, 2=holy, 3=wonder, 4=ruin
        var offset: SIMD2<Float>
        var reserved = SIMD2<Float>.zero
    }
    struct GPUFxInstance {
        var worldPos: SIMD2<Float>
        var extra: SIMD2<Float>
        var color: SIMD4<Float>
        var params: SIMD4<Float> // x=kind, y=radiusPx, z=phase, w=intensity
    }
    struct GPUWeatherUniforms {
        var mode: Float
        var intensity: Float
        var time: Float
        var scale: Float
        var viewport: SIMD2<Float>
        var wind: SIMD2<Float>
    }
    private let gpuFxPool = MapBufferPool()
    private var gpuFxBuffer: MTLBuffer?
    private var gpuFxCount: Int = 0
    private let gpuAirPool = MapBufferPool()
    private var gpuAirBuffer: MTLBuffer?
    private var gpuAirCount: Int = 0
    private var flights = AirContinuity()
    private var hasAirbaseRings = false
    private var gpuWeatherMode: Float = 0
    private var gpuWeatherIntensity: Float = 0
    private var gpuWeatherActive: Bool = false
    private var weatherClock = WeatherClock()
    private var weatherTexture: MTLTexture?
    private var snowTimeline = SnowTimeline()
    private var groundSnow = GroundSnow()
    private var snowTexture: MTLTexture?
    private var stormBounds = CGRect.null
    private var weatherRevision: UInt64 = 0
    private var weatherPending: [WeatherField.Zone] = []
    private var weatherPreparing = false
    private var weatherOnscreen: Bool {
        guard !stormBounds.isNull, lastViewportSize.width > 0, lastViewportSize.height > 0,
              camera.isValid else { return false }
        let half = camera.halfExtents(width: Double(lastViewportSize.width), height: Double(lastViewportSize.height))
        return stormBounds.intersects(CGRect(x: camera.centerX - half.x, y: camera.centerY - half.y,
                                             width: 2 * half.x, height: 2 * half.y))
    }
    private var drawsWeather: Bool {
        guard gpuWeatherActive, gpuWeatherMode > 0.5, gpuWeatherIntensity > 0.01,
              display.showRainSnowHeat != false, display.ambientMapFX != false, display.reducedMapFX != true else { return false }
        // No floating snow in a dry winter. Skip the full-screen pass if
        // there are no precipitation events or heat zones inside this lens.
        return gpuWeatherMode != 5 || weatherOnscreen
    }
    /// 当前剧本/推演历史时代（用于区分一战双翼机 / 二战活塞与轰炸机 / 现代喷气机剪影）。
    var activeEra: String = ""
    var hasActiveGPUAir: Bool {
        (gpuAirCount > 0 && (hasAirbaseRings || flights.active)) || (gpuArrows?.count ?? 0) > 0
    }
    var hasActiveGPUFx: Bool {
        if hasActiveGPUAir { return true }
        if display.reducedMapFX ?? false { return false }
        let battleOn = display.battleAnimations ?? true
        return (battleOn && gpuFxCount > 0) || drawsWeather
    }
    /// v14.0.0：纯 Metal 世界空间国名/城名/军牌渲染器（零滑屏飘移、与羊皮纸光照原生融合、120Hz 锁死军队）
    let metalLabels: MetalLabelRenderer?
    private struct DenseBadge {
        let ratio: Float
        let text: String
        let color: RGB?
    }
    var troopBadgeTexts: [String: String] = [:] { didSet { badgeCacheDirty = true } }
    var troopBadgeRatios: [String: Float] = [:] { didSet { badgeCacheDirty = true } }
    var troopBadgeColors: [String: RGB] = [:] { didSet { badgeCacheDirty = true } }
    private var badgeCacheDirty = true
    private var spriteBadgeCache: [DenseBadge?] = []
    private var scratchTroopBadges: [MetalLabelRenderer.TroopBadgeInput] = []
    var showTroopBadges = true
    private let landDepthState: MTLDepthStencilState?
    private let landOnlyDepthState: MTLDepthStencilState?
    private let seaDepthState: MTLDepthStencilState?
    private let noDepthState: MTLDepthStencilState?
    /// 当前激活的真实地理分区（用于流式挂载 HotPack v6 `ReliefTiles/{region}.lgtr` 8K–16K 卫星地貌瓦片与名山大川注记）。
    var activeHistoricalRegion: String = "" {
        didSet {
            if activeHistoricalRegion != oldValue {
                metalLabels?.setHistoricalRegion(activeHistoricalRegion)
            }
        }
    }
    private var loadedUnitEra: String = ""
    private var loadedUnitRootPath: String = ""

    /// Army icons grouped by unit type: texture, vertex buffer, count, and pool.
    private var units: [(texture: MTLTexture, buffer: MTLBuffer, count: Int, pool: MapBufferPool)] = []
    let positions: MTLBuffer
    private let vertexCount: Int
    private(set) var indices: MTLBuffer
    private(set) var indexCount: Int
    private var colors: MTLBuffer
    private var provinceLines: (buffer: MTLBuffer, count: Int)?
    private var rivers: (buffer: MTLBuffer, count: Int)?
    private var extraRivers: (buffer: MTLBuffer, count: Int)?
    private var relief: (buffer: MTLBuffer, count: Int)?
    /// v37.0.0 Stage C1：动静分离解析 SDF 国界体系（静态海岸线整局零重建 + 动态国界按需重算，消除 55%–70% 冗余构网）。
    private var coastOutlines: (buffer: MTLBuffer, count: Int)?
    private var lakeShelf: (buffer: MTLBuffer, count: Int, inkMask: Float)?
    private var shelfRevision: UInt = 0
    private var shelfAttempt: UInt?
    private var shelfBusy = false

    private func invalidateLakeShelf() {
        shelfRevision &+= 1
        shelfAttempt = nil
        lakeShelf = nil
    }

    // Only on first approach. Independent of political boundaries, city
    // changes, the camera tilt and the more expensive tabletop models.
    private func prepareLakeShelf() {
        // An all-sea chart has no lake mask. The source is also cleared
        // during teardown so a late frame cannot enqueue a replacement.
        guard !released, !shelfBusy, shelfAttempt != shelfRevision,
              !seaSource.isEmpty, !map.edges.isEmpty else { return }
        let generation = shelfRevision, source = map, gpu = device
        shelfBusy = true
        shelfAttempt = generation
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let mesh = LakeShelf.mesh(source)
            let buffer = mesh.vertices.withUnsafeBytes { bytes -> MTLBuffer? in
                guard !bytes.isEmpty, let address = bytes.baseAddress else { return nil }
                return gpu.makeBuffer(bytes:address,length:bytes.count,options:.storageModeShared)
            }
            let count = mesh.vertices.count, inkMask = mesh.inkMask
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released else { return }
                self.shelfBusy = false
                if self.shelfRevision == generation, let buffer { self.lakeShelf = (buffer,count,inkMask) }
                self.onOutlines?()
            }
        }
    }
    private var frontierOutlines: (buffer: MTLBuffer, count: Int)?
    /// v38.0.2 增量局部国界缓存（只重算易主州相邻边界段，交战换旗不再全图重扫边界）。
    private var incrementalFrontierCache: MapLayers.IncrementalFrontierCache?
    /// v38.0.7 / v38.1.4 真实海上领土、战略商路/补给线与 GPU 战箭三缓冲持久化显存池（帧内 0 次 device.makeBuffer）。
    private let inFlightSemaphore = DispatchSemaphore(value: 3)
    private var redrawPending = false
    private var sampledGesture: CFTimeInterval?
    func recordGesture(_ time: CFTimeInterval) {
        if sampledGesture == nil { sampledGesture = time }
    }
    private let maritimeFillPool = MapBufferPool()
    private let maritimeBorderPool = MapBufferPool()
    private let strategicFlowPool = MapBufferPool()
    private let gpuArrowsPool = MapBufferPool()
    private var maritimeOverlay: (buffer: MTLBuffer, count: Int)?
    private var maritimeBorderLines: (buffer: MTLBuffer, count: Int)?
    private var maritimeOverlayKey: String = ""
    private var strategicFlowLines: (buffer: MTLBuffer, count: Int)?
    private var strategicFlowKey: String = ""
    private var gpuArrows: (buffer: MTLBuffer, count: Int)?
    private var icons: (buffer: MTLBuffer, count: Int)?
    private var ornaments: (buffer: MTLBuffer, count: Int)?
    private var fineDetail: (buffer: MTLBuffer, count: Int)?
    private var postRoadStart = 0
    private var seaLanes: (buffer: MTLBuffer, count: Int)?
    private var gangwayRequests: [String: ShoreTransfer] = [:]
    private var gangways: [String: ShoreTransfer] = [:]
    private var gangwayBasis = SIMD4<Double>.zero
    private var gangwayScale: Double = 0
    private var gangwayBuffer: (buffer: MTLBuffer, count: Int)?
    /// v37.0.0 Stage C2：要塞/军港/圣地/奇观/古迹统一 GPU Instanced SDF 地标池（32B/实例，单 DrawCall 替代数千 CPU 三角形）。
    private var infraLandmarks: (buffer: MTLBuffer, count: Int)?
    private let infraLandmarkPool = MapBufferPool()
    private lazy var gridLines: (buffer: MTLBuffer, count: Int)? = {
        var m = ColoredMesh()
        let w = self.map.width, h = self.map.height, ink = RGB(hex: 0x3A3027), width = MapLayers.lineWidth * 0.5
        for i in 1..<12 { let x = w * Float(i) / 12; m.polyline([x, 0, x, h], width: width, ink, alpha: 0.28) }
        for j in 1..<8 { let y = h * Float(j) / 8; m.polyline([0, y, w, y], width: width, ink, alpha: j == 4 ? 0.42 : 0.28) }
        return self.buffer(m.vertices, stride: 6)
    }()
    private var seaLaneKey: [SIMD2<Float>] = []
    private var harbourAnchors: [HarbourAnchor] = []
    private var uniquePorts: [Int: SIMD2<Float>] = [:]
    private var pierOffsets: [SIMD2<Float>: SIMD2<Float>] = [:]
    private var pierPinsDirty = true
    private var pierMagnified = false

    private func alignPierPins(_ sites: [SettlementLayout.Instance]) {
        pierPinsDirty = false
        var next: [SIMD2<Float>: SIMD2<Float>] = [:]
        if let picker = settlementPicker, !uniquePorts.isEmpty, !seaLaneKey.isEmpty {
            for site in sites {
                guard let bank = site.bank, bank.sea, !bank.lake,
                      settlementLayout?.firstCity[site.province] == site.city,
                      let port = uniquePorts[site.province] else { continue }
                next[port] = HarbourPin.offset(port:port, province:site.province, shore:bank.point,
                                               outward:bank.outward, picker:picker, map:map)
            }
        }
        guard next != pierOffsets else { return }
        pierOffsets = next
        rebuildInfraLandmarks()
    }
    private var seaLaneRevision: UInt64?
    private var fortKey: [SIMD2<Float>] = []
    private var holyKey: [SIMD2<Float>] = []
    private var cellsByProvince: [[Int]] = []
    private var baseCleanPoliticalDensity: Float?
    private var lastFrontierLineKey: [String] = []
    private var seaSource: [UInt8] = []
    private var seaMask: [UInt8] = []
    private var lakeMask: [UInt8] = []
    private var seaSurface = SeaSurface()
    private var shorePacked = false
    private var coastRefined = false
    /// 画心之外的薄纸镶边。
    private var scrollFrameMesh: (buffer: MTLBuffer, count: Int)?
    private var sea: MTLTexture?
    private let parchment: MTLTexture?
    private let paperDetail: MTLTexture?
    private let sampler: MTLSamplerState?
    private let repeatSampler: MTLSamplerState?
    private let mirrorSampler: MTLSamplerState?
    private(set) var map: WorldMap { didSet { revealFields = nil; revealFieldData = nil } }
    private(set) var nationColors: [RGB]
    private(set) var tint: [Int: RGB] = [:]
    private(set) var fills: [RGB]?
    private(set) var viewKey = ""
    var camera: MapCamera
    var onDraw: ((CFTimeInterval) -> Void)?
    // The simulator reports command completion. A device confirms actual drawable presentation.
    var onOpeningFrame: ((CFTimeInterval, Bool) -> Void)?
    private(set) var mode: MapMode = .political
    private(set) var highlight: Int?
    /// 四时节气相位（0..1，负数表示未启用）；在 CPU 预算出 RGB 系数传入 Uniform，片元零三角函数运算。
    var seasonPhase: Float = -1

    struct Uniforms {
        var viewport: SIMD2<Float>
        var center: SIMD2<Float>
        var scale: Float
        var halfWidth: Float
        var alpha: Float = 1
        var time: Float = 0
        var lighting: Float = 1
        var mapWidth: Float = 1600
        var mapHeight: Float = 900
        var pad: Float = 0
        var iconZoom: Float = 1
        var pad2: Float = 0
        var pad3: Float = 0
        var seaDepthBias: Float = 0
        var landTint: SIMD4<Float> = SIMD4(1, 1, 1, 1)
        var seaTint: SIMD4<Float> = SIMD4(1, 1, 1, 1)
        /// CPU 预计算四季权重 `(winter, spring, summer, autumn)`，片元零三角函数运算。
        var seasonWeights: SIMD4<Float> = SIMD4(0, 0, 0, 0)
        /// v38.9.8 画面微调参数 1：`(hillshadeDepth, bathymetryOn, cloudShadowsOn, borderWidthScale)`。
        var fxParams: SIMD4<Float> = SIMD4(1, 1, 1, 1)
        /// v38.9.8 画面微调参数 2：`(borderHaloStrength, weatherIntensity, 0, 0)`。
        var fxParams2: SIMD4<Float> = SIMD4(1, 1, 0, 0)
        var cameraBasis = SIMD4<Float>(1, 0, 1, 0)
        // Weather field availability, elevation availability, paused phase, rain detail.
        var weatherState = SIMD4<Float>.zero
        // Simulation days since the last deposit, maximum melt duration.
        var snowState = SIMD2<Float>(-1,0)
    }

    /// 跨世界复用的 11 条精简单 Pass Metal 管线、Early-Z 深度状态与共享贴图（启动编译一次，后续切换世界零编译耗时）。
    private struct SharedMetalAssets {
        let deviceID: ObjectIdentifier
        let pixelFormat: MTLPixelFormat
        let depthFormat: MTLPixelFormat
        let sampleCount: Int
        let library: MTLLibrary
        let cellPipeline: MTLRenderPipelineState
        let revealPipeline: MTLRenderPipelineState
        let fadePipeline: MTLRenderPipelineState
        let flatPipeline: MTLRenderPipelineState
        let riverPipeline: MTLRenderPipelineState
        let lakeShelfPipeline: MTLRenderPipelineState
        let coloredPipeline: MTLRenderPipelineState
        let approachPipeline: MTLRenderPipelineState
        let borderSdfPipeline: MTLRenderPipelineState
        let gpuLandmarkPipeline: MTLRenderPipelineState
        let palaceAssets: PalaceAssets?
        let deskPipeline: MTLRenderPipelineState
        let mountPipeline: MTLRenderPipelineState
        let mountTextures: ScrollTextures
        let seaPipeline: MTLRenderPipelineState
        let reliefTilePipeline: MTLRenderPipelineState
        let proceduralReliefPipeline: MTLRenderPipelineState
        let terrainCompute: TerrainComputePipeline?
        let multiplyPipeline: MTLRenderPipelineState
        let spritePipeline: MTLRenderPipelineState
        let gpuFxPipeline: MTLRenderPipelineState
        let gpuWeatherPipeline: MTLRenderPipelineState
        let gpuArrowPipeline: MTLRenderPipelineState
        let gpuAirPipeline: MTLRenderPipelineState
        let labelPipeline: MTLRenderPipelineState
        let sweepPipeline: MTLRenderPipelineState
        let inkPipes: InkPipelines
        let landDepthState: MTLDepthStencilState?
        let landOnlyDepthState: MTLDepthStencilState?
        let seaDepthState: MTLDepthStencilState?
        let noDepthState: MTLDepthStencilState?
        let parchment: MTLTexture?
        let paperDetail: MTLTexture?
        let sampler: MTLSamplerState?
        let repeatSampler: MTLSamplerState?
        let mirrorSampler: MTLSamplerState?
        let unitTextures: [String: MTLTexture]
    }
    private static var sharedAssets: SharedMetalAssets?

    static let paper = RGB(hex: 0xEDE3CC)
    struct QuadUniforms { var origin: SIMD2<Float>; var size: SIMD2<Float> }

    /// 零 UB 安全 Metal 缓冲构造：当数组为空时绝不传入空指针调用 `makeBuffer(bytes:length:)`，确保全海面或极端地图绝不越界崩溃。
    private static func makeSafeBuffer<T>(device: MTLDevice, _ data: [T], minLength: Int = 16) -> MTLBuffer? {
        let byteCount = data.count * MemoryLayout<T>.stride
        let length = max(minLength, byteCount)
        if byteCount == 0 {
            return device.makeBuffer(length: length, options: .storageModeShared)
        }
        if byteCount == length {
            return data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: base, length: length, options: .storageModeShared)
            }
        }
        guard let buf = device.makeBuffer(length: length, options: .storageModeShared) else { return nil }
        data.withUnsafeBytes { raw in
            if let base = raw.baseAddress { memcpy(buf.contents(), base, byteCount) }
        }
        return buf
    }

    init?(view: MTKView, map: WorldMap, picker: CellPicker? = nil, parchmentURL: URL?, unitURL: (String) -> URL? = { _ in nil }) {
        self.settlementPicker = picker
        self.openingStyles = SettlementLayout.openingStyles(map)
        _ = unitURL
        guard let device = view.device, let queue = device.makeCommandQueue() else {
            NSLog("Lieguoji Metal: no rendering device or command queue")
            return nil
        }
        self.device = device; self.queue = queue; self.map = map; self.vertexCount = map.vertices.count / 2
        nationColors = map.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        camera = MapCamera.fit(map: (Double(map.width), Double(map.height)), viewport: (390, 844))
        // v11.0.0：2× MSAA + 16-bit 片上 Early-Z 深度缓冲（storeAction=.dontCare 零 DRAM 写回）+ framebufferOnly：
        // 陆地先绘写深度、海面后绘深度测试剔除 60–80% 陆下无效海面片元，显著降温提帧！
        view.sampleCount = device.supportsTextureSampleCount(2) ? 2 : 1
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth16Unorm
        view.clearDepth = 1.0
        view.framebufferOnly = true

        let devID = ObjectIdentifier(device)
        let assets: SharedMetalAssets
        if let cached = Self.sharedAssets,
           cached.deviceID == devID,
           cached.pixelFormat == view.colorPixelFormat,
           cached.depthFormat == view.depthStencilPixelFormat,
           cached.sampleCount == view.sampleCount {
            assets = cached
        } else {
            do {
                let shaderSource = MapRenderer.shaders + MapRenderer.sweepShaders + InkPipelines.shaders + MetalLabelRenderer.shaders
                let library = try device.makeLibrary(source: shaderSource, options: nil)
                // v17.0.0：MTLBinaryArchive 磁盘二进制管线缓存（按着色器指纹+GPU型号+MSAA哈希索引），
                // 首次启动后台异步落盘，二次冷启动直接加载原生 GPU 机器码管线，管线构建耗时 250–450ms → <10ms！
                let archiveKey: String = {
                    var h: UInt64 = 0xcbf29ce484222325
                    for b in shaderSource.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
                    let env = "|\(device.name)|\(view.colorPixelFormat.rawValue)|\(view.depthStencilPixelFormat.rawValue)|\(view.sampleCount)|v37"
                    for b in env.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
                    return String(format: "%016llx", h)
                }()
                let archiveURL: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                    .appendingPathComponent("LieguojiMetalPipelines-\(archiveKey).metallib")
                var binaryArchive: MTLBinaryArchive? = nil
                var shouldSerializeArchive = false
                #if !targetEnvironment(simulator)
                if let archiveURL {
                    let desc = MTLBinaryArchiveDescriptor()
                    if FileManager.default.fileExists(atPath: archiveURL.path) {
                        desc.url = archiveURL
                        binaryArchive = try? device.makeBinaryArchive(descriptor: desc)
                    }
                    if binaryArchive == nil {
                        let freshDesc = MTLBinaryArchiveDescriptor()
                        if let created = try? device.makeBinaryArchive(descriptor: freshDesc) {
                            binaryArchive = created
                            shouldSerializeArchive = true
                        }
                    }
                }
                #endif
                var recordedDescriptors: [MTLRenderPipelineDescriptor] = []
                enum Blend { case none, alpha, multiply }
                func pipeline(_ vertex: String, _ fragment: String, _ blend: Blend) throws -> MTLRenderPipelineState {
                    let d = MTLRenderPipelineDescriptor()
                    d.vertexFunction = library.makeFunction(name: vertex)
                    d.fragmentFunction = library.makeFunction(name: fragment)
                    d.colorAttachments[0].pixelFormat = view.colorPixelFormat
                    d.depthAttachmentPixelFormat = view.depthStencilPixelFormat
                    d.rasterSampleCount = view.sampleCount
                    let a: MTLRenderPipelineColorAttachmentDescriptor = d.colorAttachments[0]
                    switch blend {
                    case .none: break
                    case .alpha:
                        a.isBlendingEnabled = true
                        a.sourceRGBBlendFactor = .sourceAlpha; a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                        a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                    case .multiply:
                        a.isBlendingEnabled = true
                        a.sourceRGBBlendFactor = .destinationColor; a.destinationRGBBlendFactor = .zero
                        a.sourceAlphaBlendFactor = .zero; a.destinationAlphaBlendFactor = .one
                    }
                    if let binaryArchive {
                        d.binaryArchives = [binaryArchive]
                        if shouldSerializeArchive { recordedDescriptors.append(d) }
                    }
                    return try device.makeRenderPipelineState(descriptor: d)
                }
                let landDSDesc = MTLDepthStencilDescriptor()
                landDSDesc.depthCompareFunction = .always
                landDSDesc.isDepthWriteEnabled = true
                let landDS = device.makeDepthStencilState(descriptor: landDSDesc)
                let landOnlyDSDesc = MTLDepthStencilDescriptor()
                landOnlyDSDesc.depthCompareFunction = .equal
                landOnlyDSDesc.isDepthWriteEnabled = false
                let landOnlyDS = device.makeDepthStencilState(descriptor: landOnlyDSDesc)
                let seaDSDesc = MTLDepthStencilDescriptor()
                seaDSDesc.depthCompareFunction = .less
                seaDSDesc.isDepthWriteEnabled = false
                let seaDS = device.makeDepthStencilState(descriptor: seaDSDesc)
                let noDSDesc = MTLDepthStencilDescriptor()
                noDSDesc.depthCompareFunction = .always
                noDSDesc.isDepthWriteEnabled = false
                let noDS = device.makeDepthStencilState(descriptor: noDSDesc)

                let loader = MTKTextureLoader(device: device)
                let pTex: MTLTexture? = parchmentURL.flatMap { try? loader.newTexture(URL: $0, options: [.SRGB: false, .generateMipmaps: true]) }
                let dTex: MTLTexture? = Bundle.main.url(forResource: "paper-detail", withExtension: "jpg", subdirectory: "World")
                    .flatMap { try? loader.newTexture(URL: $0, options: [.SRGB: false, .generateMipmaps: true]) }
                let sDesc = MTLSamplerDescriptor()
                sDesc.minFilter = .linear; sDesc.magFilter = .linear; sDesc.mipFilter = .linear
                sDesc.maxAnisotropy = 4
                sDesc.sAddressMode = .clampToEdge; sDesc.tAddressMode = .clampToEdge
                let smp = device.makeSamplerState(descriptor: sDesc)
                let rsDesc = MTLSamplerDescriptor()
                rsDesc.minFilter = .linear; rsDesc.magFilter = .linear; rsDesc.mipFilter = .linear
                rsDesc.maxAnisotropy = 4
                rsDesc.sAddressMode = .repeat; rsDesc.tAddressMode = .repeat
                let rsmp = device.makeSamplerState(descriptor: rsDesc)
                let msDesc = MTLSamplerDescriptor()
                msDesc.minFilter = .linear; msDesc.magFilter = .linear; msDesc.mipFilter = .linear
                msDesc.maxAnisotropy = 4
                msDesc.sAddressMode = .mirrorRepeat; msDesc.tAddressMode = .clampToEdge
                let msmp = device.makeSamplerState(descriptor: msDesc)

                var uTex: [String: MTLTexture] = [:]
                for role in ["infantry", "spear", "shield", "archer", "crossbow", "cavalry", "heavy", "horseArcher", "elite", "elephant", "Fleet", "Transport", "Port", "Merchant"] {
                    let probe = ["Fleet", "Transport", "Port", "Merchant"].contains(role) ? role : (UnitKinds.kinds.first { $0.role.rawValue == role }?.key ?? "Infantry")
                    guard let image = UnitArt.image(probe) else { continue }
                    if let texture = try? loader.newTexture(cgImage: image, options: [.SRGB: false, .generateMipmaps: true]) { uTex[role] = texture }
                    else if let texture = Self.texture(device, image) { uTex[role] = texture }
                }
                uTex["banner"] = uTex["elite"]
                // 4.1 经典雕漆盾牌军牌（内嵌柔和落地柔影，零额外阴影 Pass 渲染开销）
                let plateArt = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.preferredRange = .standard; return f }()).image { ctx in
                    let g = ctx.cgContext
                    func shieldPath(inset d: CGFloat, dx: CGFloat = 0, dy: CGFloat = 0) -> CGPath {
                        let p = CGMutablePath()
                        let l = 10 + d + dx, r = 114 - d + dx, t = 8 + d + dy, midY = 72 - d * 0.15 + dy, b = 116 - d + dy
                        let corner: CGFloat = max(4, 15 - d * 0.65)
                        p.move(to: CGPoint(x: l + corner, y: t))
                        p.addLine(to: CGPoint(x: r - corner, y: t))
                        p.addQuadCurve(to: CGPoint(x: r, y: t + corner), control: CGPoint(x: r, y: t))
                        p.addLine(to: CGPoint(x: r, y: midY))
                        p.addQuadCurve(to: CGPoint(x: 62 + dx, y: b), control: CGPoint(x: r - 2, y: b - 14))
                        p.addQuadCurve(to: CGPoint(x: l, y: midY), control: CGPoint(x: l + 2, y: b - 14))
                        p.addLine(to: CGPoint(x: l, y: t + corner))
                        p.addQuadCurve(to: CGPoint(x: l + corner, y: t), control: CGPoint(x: l, y: t))
                        p.closeSubpath()
                        return p
                    }
                    // v39.2.7 精修薄边珐琅盾牌军牌：轻柔东南落影 + 收细温墨外廓 + 纤锐象牙倒角
                    g.setFillColor(red: 0.08, green: 0.06, blue: 0.04, alpha: 0.24)
                    g.addPath(shieldPath(inset: -0.5, dx: 3.0, dy: 4.0)); g.fillPath()
                    g.setFillColor(red: 0.14, green: 0.13, blue: 0.12, alpha: 0.96)
                    g.addPath(shieldPath(inset: 0)); g.fillPath()
                    g.setFillColor(red: 0.78, green: 0.77, blue: 0.74, alpha: 1)
                    g.addPath(shieldPath(inset: 3.2)); g.fillPath()
                    let inner = shieldPath(inset: 5.6)
                    g.saveGState()
                    g.addPath(inner); g.clip()
                    if let grad = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(), colorComponents: [1.0, 0.996, 0.988, 1.0, 0.95, 0.944, 0.932, 1.0, 0.82, 0.81, 0.79, 1.0], locations: [0.0, 0.54, 1.0], count: 3) {
                        g.drawLinearGradient(grad, start: CGPoint(x: 16, y: 12), end: CGPoint(x: 108, y: 112), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    } else {
                        g.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
                    }
                    g.restoreGState()
                    g.setStrokeColor(red: 0.30, green: 0.29, blue: 0.27, alpha: 0.32); g.setLineWidth(1.35)
                    g.addPath(shieldPath(inset: 10.2)); g.strokePath()
                }.cgImage
                if let plateArt { uTex["0plate"] = (try? loader.newTexture(cgImage: plateArt, options: [.SRGB: false, .generateMipmaps: true])) ?? Self.texture(device, plateArt) }
                let wakeArt = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.preferredRange = .standard; return f }()).image { ctx in
                    let g = ctx.cgContext
                    g.setLineCap(.round)
                    g.setFillColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.24)
                    g.fillEllipse(in: CGRect(x: 10, y: 66, width: 108, height: 42))
                    g.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.72)
                    g.setLineWidth(3.4)
                    g.strokeEllipse(in: CGRect(x: 18, y: 74, width: 92, height: 28))
                    g.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.42)
                    g.setLineWidth(2.0)
                    g.strokeEllipse(in: CGRect(x: 8, y: 68, width: 112, height: 40))
                }.cgImage
                if let wakeArt { uTex["0fleetwake"] = (try? loader.newTexture(cgImage: wakeArt, options: [.SRGB: false, .generateMipmaps: true])) ?? Self.texture(device, wakeArt) }

                let sternArt = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: {
                    let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.preferredRange = .standard; return f
                }()).image { ctx in
                    let g = ctx.cgContext
                    g.setLineCap(.round)
                    for side: CGFloat in [-1, 1] {
                        for j in 0..<5 {
                            let t = CGFloat(j), x = 64 + side * (4 + 8 * t), y = 5 + t * 23
                            g.setStrokeColor(gray: 1, alpha: 0.76 - t * 0.13)
                            g.setLineWidth(4.4 - 0.62 * t)
                            g.move(to: CGPoint(x: x, y: y))
                            g.addQuadCurve(to: CGPoint(x: x + side * (8 + t), y: y + 22 - t),
                                           control: CGPoint(x: x + side * 2, y: y + 11))
                            g.strokePath()
                            g.setLineWidth(1.6)
                            g.move(to: CGPoint(x: x + side * 6, y: y + 8))
                            g.addLine(to: CGPoint(x: x + side * 11, y: y + 18))
                            g.strokePath()
                        }
                    }
                }.cgImage
                if let sternArt {
                    uTex["0stern"] = (try? loader.newTexture(cgImage: sternArt, options: [.SRGB: false, .generateMipmaps: true])) ?? Self.texture(device, sternArt)
                }

                assets = SharedMetalAssets(
                    deviceID: devID,
                    pixelFormat: view.colorPixelFormat,
                    depthFormat: view.depthStencilPixelFormat,
                    sampleCount: view.sampleCount,
                    library: library,
                    cellPipeline: try pipeline("cellVertex", "landFragment", .none),
                    revealPipeline: try pipeline("revealVertex", "revealFragment", .none),
                    fadePipeline: try pipeline("fadeVertex", "landFragment", .none),
                    flatPipeline: try pipeline("flatVertex", "flatFragment", .alpha),
                    riverPipeline: try pipeline("riverVertex", "riverFragment", .alpha),
                    lakeShelfPipeline: try pipeline("riverVertex", "lakeShelfFragment", .alpha),
                    coloredPipeline: try pipeline("coloredVertex", "colorFragment", .alpha),
                    approachPipeline: try pipeline("approachVertex", "colorFragment", .alpha),
                    borderSdfPipeline: try pipeline("borderSdfVertex", "borderSdfFragment", .alpha),
                    gpuLandmarkPipeline: try pipeline("gpuLandmarkVertex", "gpuLandmarkFragment", .alpha),
                    palaceAssets: PalaceAssets(
                        device: device,
                        pipeline: try pipeline("palaceVertex", "palaceFragment", .alpha),
                        studyPipeline: try pipeline("studyVertex", "studyFragment", .alpha)
                    ),
                    deskPipeline: try pipeline("deskVertex", "deskFragment", .none),
                    mountPipeline: try pipeline("mountVertex", "mountFragment", .alpha),
                    mountTextures: ScrollTextures(device: device),
                    seaPipeline: try pipeline("waterVertex", "seaFragment", .none),
                    reliefTilePipeline: try pipeline("seaVertex", "reliefTileFragment", .alpha),
                    proceduralReliefPipeline: try pipeline("seaVertex", "proceduralReliefFragment", .multiply),
                    terrainCompute: TerrainComputePipeline(device: device),
                    multiplyPipeline: try pipeline("seaVertex", "parchmentFragment", .multiply),
                    spritePipeline: try pipeline("spriteVertex", "spriteFragment", .alpha),
                    gpuFxPipeline: try pipeline("gpuFxVertex", "gpuFxFragment", .alpha),
                    gpuWeatherPipeline: try pipeline("gpuWeatherVertex", "gpuWeatherFragment", .alpha),
                    gpuArrowPipeline: try pipeline("gpuArrowVertex", "gpuArrowFragment", .alpha),
                    gpuAirPipeline: try pipeline("gpuAirVertex", "gpuAirFragment", .alpha),
                    labelPipeline: try pipeline("labelVertex", "labelFragment", .alpha),
                    sweepPipeline: try pipeline("sweepVertex", "sweepFragment", .alpha),
                    inkPipes: try InkPipelines.make(
                        device: device,
                        library: library,
                        mainFormat: view.colorPixelFormat,
                        depthFormat: view.depthStencilPixelFormat,
                        sampleCount: view.sampleCount,
                        binaryArchive: binaryArchive,
                        recordDescriptor: shouldSerializeArchive ? { recordedDescriptors.append($0) } : nil
                    ),
                    landDepthState: landDS,
                    landOnlyDepthState: landOnlyDS,
                    seaDepthState: seaDS,
                    noDepthState: noDS,
                    parchment: pTex,
                    paperDetail: dTex,
                    sampler: smp,
                    repeatSampler: rsmp,
                    mirrorSampler: msmp,
                    unitTextures: uTex
                )
                Self.sharedAssets = assets
                if shouldSerializeArchive, let archive = binaryArchive, let url = archiveURL, !recordedDescriptors.isEmpty {
                    let toCache = recordedDescriptors
                    DispatchQueue.global(qos: .utility).async {
                        // 清理旧版本着色器哈希遗留的过期 .metallib 缓存文件
                        let dir = url.deletingLastPathComponent()
                        if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                            for item in items where item.lastPathComponent.hasPrefix("LieguojiMetalPipelines-") && item != url {
                                try? FileManager.default.removeItem(at: item)
                            }
                        }
                        for desc in toCache {
                            try? archive.addRenderPipelineFunctions(descriptor: desc)
                        }
                        try? archive.serialize(to: url)
                    }
                }
            } catch {
                NSLog("Lieguoji Metal: pipeline setup failed at %dx MSAA: %@", view.sampleCount, error.localizedDescription)
                return nil
            }
        }
        cellPipeline = assets.cellPipeline
        revealPipeline = assets.revealPipeline
        fadePipeline = assets.fadePipeline
        flatPipeline = assets.flatPipeline
        riverPipeline = assets.riverPipeline
        lakeShelfPipeline = assets.lakeShelfPipeline
        coloredPipeline = assets.coloredPipeline
        approachPipeline = assets.approachPipeline
        borderSdfPipeline = assets.borderSdfPipeline
        gpuLandmarkPipeline = assets.gpuLandmarkPipeline
        palaceAssets = assets.palaceAssets
        deskPipeline = assets.deskPipeline
        mountPipeline = assets.mountPipeline
        mountTextures = assets.mountTextures
        seaPipeline = assets.seaPipeline
        reliefTilePipeline = assets.reliefTilePipeline
        proceduralReliefPipeline = assets.proceduralReliefPipeline
        terrainCompute = assets.terrainCompute
        multiplyPipeline = assets.multiplyPipeline
        spritePipeline = assets.spritePipeline
        gpuFxPipeline = assets.gpuFxPipeline
        gpuWeatherPipeline = assets.gpuWeatherPipeline
        gpuArrowPipeline = assets.gpuArrowPipeline
        gpuAirPipeline = assets.gpuAirPipeline
        metalLabels = MetalLabelRenderer(
            device: device,
            library: assets.library,
            colorPixelFormat: view.colorPixelFormat,
            depthPixelFormat: view.depthStencilPixelFormat,
            sampleCount: view.sampleCount,
            prebuiltPipeline: assets.labelPipeline
        )
        metalLabels?.setWorld(map: map, fullNames: true, animated: false)
        metalLabels?.setHistoricalRegion(activeHistoricalRegion)
        sweepPipeline = assets.sweepPipeline
        inkPipes = assets.inkPipes
        landDepthState = assets.landDepthState
        landOnlyDepthState = assets.landOnlyDepthState
        seaDepthState = assets.seaDepthState
        noDepthState = assets.noDepthState
        parchment = assets.parchment
        paperDetail = assets.paperDetail
        sampler = assets.sampler
        repeatSampler = assets.repeatSampler
        mirrorSampler = assets.mirrorSampler
        unitTextures = assets.unitTextures
        loadedUnitEra = UnitArt.activeEra
        loadedUnitRootPath = UnitArt.hotPackEraUnitsRoot?.path ?? ""

        let mesh = CellMesh(map: map)
        guard let p = Self.makeSafeBuffer(device: device, mesh.positions, minLength: 16),
              let i = Self.makeSafeBuffer(device: device, mesh.indices, minLength: 16) else { return nil }
        positions = p; indices = i; indexCount = mesh.indices.count
        let c = CellMesh.colors(map: map, mode: .political, nationColors: nationColors)
        guard let cb = Self.makeSafeBuffer(device: device, c, minLength: 16) else { return nil }
        colors = cb

        let seaDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(1, map.seaWidth), height: max(1, map.seaHeight), mipmapped: false)
        seaDescriptor.usage = .shaderRead
        sea = device.makeTexture(descriptor: seaDescriptor)
        seaSource = map.seaRGBA
        super.init()
        settlementTrim.onReady = { [weak self] in self?.onOutlines?() }
        studies.onReady = { [weak self] in self?.onOutlines?() }

        let ready = Self.prepared.flatMap { $0.matches(map) ? $0 : nil }
        Self.prepared = nil
        revealFieldData = ready?.reveal
        provinceLines = buffer(ready?.provinceLines ?? MapLayers.sdfProvinceLines(map).vertices, stride: 8)
        if let ready {
            rivers = buffer(ready.rivers, stride: 4)
            fineDetail = buffer(ready.fine, stride: 6)
            postRoadStart = ready.postRoadStart
        } else {
            let mouths = RiverMouth.find(map, lakes: Set(InlandWater.lakeCells(map)))
            rivers = buffer(MapLayers.stylizedRiverMesh(from: map.rivers, outlets: mouths.tips), stride: 4)
            let survey = MapLayers.surveyDetail(map, mouths:mouths)
            fineDetail = buffer(survey.mesh.vertices, stride:6)
            postRoadStart = survey.roadStart
        }
        relief = buffer(ready?.relief ?? MapLayers.relief(map).vertices, stride: 6)
        coastOutlines = buffer(ready?.sdfCoasts ?? MapLayers.sdfCoastOutlines(map).vertices, stride: 8)
        frontierOutlines = buffer(ready?.sdfFrontiers ?? MapLayers.sdfFrontierOutlines(map).vertices, stride: 8)
        lastFrontierLineKey = map.meta.nations.map(\.line)
        icons = buffer(ready?.icons ?? MapLayers.cityIcons(map).vertices, stride: 6)
        ornaments = buffer(ready?.ornaments ?? MapLayers.ornaments(map).vertices, stride: 6)
        coastRefined = !map.coast.isEmpty
        seaMask = ready?.sea ?? MapLayers.waterlines(map)
        lakeMask = ready?.lakes ?? InlandWater.mask(map)
        if let readyFrame = ready?.scrollFrame, !readyFrame.isEmpty {
            scrollFrameMesh = buffer(readyFrame, stride: 6)
        } else {
            scrollFrameMesh = buffer(MapLayers.scrollFrame(width: map.width, height: map.height).vertices, stride: 6)
        }
        uploadSea()
        if let start = map.meta.economy {
            setArmies(start.armies.filter { $0.troops > 0 }.enumerated().map { ArmySprite(army: $0.offset, x: $0.element.x, y: $0.element.y, unit: $0.element.unit, nation: $0.element.nation, selected: false) }, route: [])
        }
        // v39.3.9：错峰延后后台州格索引、增量国界缓存与 3D 地形晕渲烘焙，削平开局切世界瞬间真机 Jetsam 内存尖峰并保 60/120fps 转场零卡顿。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.prepareSettlementLayout()
        }
        let warmMap = map
        let warmWork = workRevision.replaceMap()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, !self.released, self.workRevision.acceptsGeometry(warmWork) else { return }
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let idx = CellMesh.provinceCellsIndex(map: warmMap)
                let fc = MapLayers.IncrementalFrontierCache(map: warmMap)
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.released, self.workRevision.acceptsGeometry(warmWork) else { return }
                    if self.cellsByProvince.isEmpty { self.cellsByProvince = idx }
                    if self.incrementalFrontierCache == nil { self.incrementalFrontierCache = fc }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { [weak self] in
            guard let self, !self.released, self.workRevision.acceptsGeometry(warmWork) else { return }
            self.bakeProceduralReliefAsync(for: warmMap)
        }
    }

    /// 热更下载完成或切换时代时清理共享管线里的旧兵模贴图缓存，确保新 `EraUnits/` 即刻生效。
    static func invalidateUnitTextureCache() {
        sharedAssets = nil
        UnitArt.clearCache()
    }

    /// 当历史时代切换或 HotPack v6 `EraUnits/` 刚刚挂载时，原地热替换 GPU 兵模贴图（保留盾牌底托与战舰尾浪）。
    @discardableResult
    func reloadUnitTexturesIfNeeded() -> Bool {
        let curEra = UnitArt.activeEra
        let curRoot = UnitArt.hotPackEraUnitsRoot?.path ?? ""
        guard curEra != loadedUnitEra || curRoot != loadedUnitRootPath else { return false }
        loadedUnitEra = curEra
        loadedUnitRootPath = curRoot
        let loader = MTKTextureLoader(device: device)
        var next = unitTextures
        for role in ["infantry", "spear", "shield", "archer", "crossbow", "cavalry", "heavy", "horseArcher", "elite", "elephant", "Fleet", "Transport", "Port", "Merchant"] {
            let probe = ["Fleet", "Transport", "Port", "Merchant"].contains(role) ? role : (UnitKinds.kinds.first { $0.role.rawValue == role }?.key ?? "Infantry")
            guard let image = UnitArt.image(probe, era: curEra) else { continue }
            if let texture = try? loader.newTexture(cgImage: image, options: [.SRGB: false, .generateMipmaps: true]) {
                next[role] = texture
            } else if let texture = Self.texture(device, image) {
                next[role] = texture
            }
        }
        next["banner"] = next["elite"]
        unitTextures = next
        rebuildArmies()
        return true
    }

    private var released = false
    var isReleased: Bool { released }

    /// 世界切换前夕抢先释放高内存瞬态数据（墨场、拓扑、扫色、海面源字节与展卷场），在保留最后一帧静图的同时削平双世界内存尖峰。
    func releaseHeavyTransientResources() {
        settlementTrim.invalidate()
        studies.invalidate()
        groveAttempt = nil
        landscapePlots = LandscapePlots()
        groveBatch = []
        deferredTerrainCover = false
        terrainCover = nil
        proceduralReliefGen &+= 1
        ink = nil
        sweep = nil
        washTopology = nil
        sweepMeshCache = nil
        washOld.removeAll(keepingCapacity: false)
        previousColors = nil
        revealFields = nil
        revealFieldData = nil
        revealTerrain = nil
        invalidateLandscape()
        seaSource.removeAll(keepingCapacity: false)
        seaMask.removeAll(keepingCapacity: false)
        lakeMask.removeAll(keepingCapacity: false)
        invalidateLakeShelf()
        gangwayRequests.removeAll()
        gangways.removeAll()
        gangwayBuffer = nil
        gpuFxBuffer = nil
        gpuFxCount = 0
        gpuFxPool.reset()
        gpuAirBuffer = nil
        gpuAirCount = 0
        flights = AirContinuity()
        hasAirbaseRings = false
        gpuAirPool.reset()
        gpuWeatherActive = false
        clearWeatherField()
    }

    /// v39.3.7：后台零卡顿烘焙 GPU Compute 3D MDOW 地形晕渲贴图（激活 `TerrainComputePipeline`）。
    private func bakeProceduralReliefAsync(for targetMap: WorldMap) {
        guard !released, let compute = terrainCompute else { return }
        deferredTerrainCover = wantsTerrainCover && Energy.hot
        if Energy.hot && targetMap.cellCount >= 90_000 { return }
        proceduralReliefGen &+= 1
        let gen = proceduralReliefGen
        let q = queue
        let aspect = max(0.45, Double(targetMap.height) / max(1.0, Double(targetMap.width)))
        let constrained = Energy.hot || targetMap.cellCount >= 90_000
        let maxPixels: Double = constrained ? 520_000 : 1_850_000
        let capW = constrained ? 896 : 1536
        let bakeW = max(512, min(capW, Int(floor(sqrt(maxPixels / aspect)))))
        let mapCopy = targetMap
        let includeCover = wantsTerrainCover && !Energy.hot
        DispatchQueue.global(qos: .utility).async { [weak self] in
            autoreleasepool {
                let atlas = PixelMapAtlas.rasterize(from: mapCopy, width: bakeW)
                guard let tex = compute.makeTargetTexture(width: atlas.width, height: atlas.height),
                      let cb = q.makeCommandBuffer() else { return }
                var style = PixelHydrology.ReliefStyle()
                style.exaggeration = 2.75
                style.ambient = 0.65
                // Preserve slope lighting without baking permanent bands into the map.
                style.showContours = false
                compute.encode(atlas: atlas, style: style, tiles: nil, into: tex, commandBuffer: cb)
                // Reuse the same raster and generation as hill shading. Camera
                // movement and changes of ownership never reclassify the ground.
                let cover = includeCover ? TerrainCover.upload(atlas, seed: mapCopy.meta.seed, device: q.device, commandBuffer: cb) : nil
                cb.addCompletedHandler { command in
                    guard command.status == .completed else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, !self.released, self.proceduralReliefGen == gen else { return }
                        self.terrainCover = cover
                        self.proceduralReliefTex = tex
                        self.onOutlines?()
                    }
                }
                cb.commit()
            }
        }
    }

    private func rebuildBadgeCacheIfNeeded() {
        guard badgeCacheDirty else { return }
        badgeCacheDirty = false
        spriteBadgeCache.removeAll(keepingCapacity: true)
        spriteBadgeCache.reserveCapacity(armySprites.count)
        for s in armySprites {
            let k = s.key
            if let ratio = troopBadgeRatios[k], ratio.isFinite, ratio > 0 {
                spriteBadgeCache.append(DenseBadge(ratio: ratio, text: troopBadgeTexts[k] ?? "", color: troopBadgeColors[k]))
            } else {
                spriteBadgeCache.append(nil)
            }
        }
    }

    /// 切换世界卸载旧地图时主动释放重型顶点与墨场缓冲，防止真机内存叠加触发 Jetsam 闪退。
    func releaseResources() {
        released = true
        _ = workRevision.replaceMap()
        onDraw = nil
        onOpeningFrame = nil
        onOutlines = nil
        releaseHeavyTransientResources()
        base = nil
        baseCleanPoliticalDensity = nil
        terrainBase = nil
        shade.removeAll(keepingCapacity: false)
        cellsByProvince.removeAll(keepingCapacity: false)
        lastFrontierLineKey.removeAll(keepingCapacity: false)
        sea = nil
        provinceLines = nil
        rivers = nil
        extraRivers = nil
        relief = nil
        proceduralReliefTex = nil
        proceduralReliefGen &+= 1
        coastOutlines = nil
        frontierOutlines = nil
        incrementalFrontierCache = nil
        maritimeOverlay = nil
        maritimeBorderLines = nil
        maritimeOverlayKey = ""
        maritimeFillPool.reset()
        maritimeBorderPool.reset()
        strategicFlowLines = nil
        strategicFlowKey = ""
        strategicFlowPool.reset()
        gpuArrows = nil
        gpuArrowsPool.reset()
        icons = nil
        ornaments = nil
        fineDetail = nil
        seaLanes = nil
        infraLandmarks = nil
        metalLabels?.landmarkInstances = []
        infraLandmarkPool.reset()
        harbourAnchors.removeAll(keepingCapacity: false)
        uniquePorts.removeAll()
        pierOffsets.removeAll()
        seaLaneKey.removeAll(keepingCapacity: false)
        fortKey.removeAll(keepingCapacity: false)
        holyKey.removeAll(keepingCapacity: false)
        wonderKey.removeAll(keepingCapacity: false)
        ruinKey.removeAll(keepingCapacity: false)
        shownPrecincts.removeAll(keepingCapacity: false)
        precinctIndex.removeAll(keepingCapacity: false)
        scrollFrameMesh = nil
        route = nil
        simDaysPerSecond = 0
        combatClock = WeatherClock()
        smoothedSimDaysPerSecond = 0
        scratchSprites.removeAll(keepingCapacity: false)
        scratchGhosts.removeAll(keepingCapacity: false)
        scratchEvalPos.removeAll(keepingCapacity: false)
        scratchEvalVel.removeAll(keepingCapacity: false)
        scratchEvalMoving.removeAll(keepingCapacity: false)
        scratchTargetSpread.removeAll(keepingCapacity: false)
        scratchNextSpread.removeAll(keepingCapacity: false)
        scratchClusterHead.removeAll(keepingCapacity: false)
        scratchClusterNext.removeAll(keepingCapacity: false)
        scratchClusterScratch.removeAll(keepingCapacity: false)
        culledWorldRect = .null
        invalidateSettlements()
        pathMotions.removeAll(keepingCapacity: false)
        arriving.removeAll(keepingCapacity: false)
        clearMarchInk()
        armyFramePending = false
        armySprites.removeAll(keepingCapacity: false)
        dying.removeAll(keepingCapacity: false)
        deathDelays.removeAll(keepingCapacity: false)
        routePoints.removeAll(keepingCapacity: false)
        legFrom.removeAll(keepingCapacity: false)
        legTo.removeAll(keepingCapacity: false)
        legLead.removeAll(keepingCapacity: false)
        trajectories.removeAll(keepingCapacity: false)
        smoothSpread.removeAll(keepingCapacity: false)
        stationarySince.removeAll(keepingCapacity: false)
        smoothHeading.removeAll(keepingCapacity: false)
        combatOpponent.removeAll(keepingCapacity: false)
        smoothMoveBlend.removeAll(keepingCapacity: false)
        spread.removeAll(keepingCapacity: false)
        fresh.removeAll(keepingCapacity: false)
        fieldOrder.removeAll()
        fieldBatches.removeAll()
        drawFigures = false
        fieldAtlas = nil
        requestedFields = false
        lastEvaluatedSprites.removeAll(keepingCapacity: false)
        troopBadgeTexts.removeAll(keepingCapacity: false)
        troopBadgeRatios.removeAll(keepingCapacity: false)
        troopBadgeColors.removeAll(keepingCapacity: false)
        spriteBadgeCache.removeAll(keepingCapacity: false)
        scratchTroopBadges.removeAll(keepingCapacity: false)
        badgeCacheDirty = true
        stableSeeds.removeAll(keepingCapacity: false)
        armyRoleBuffers.reset()
        for pool in unitBufferPool.values { pool.reset() }
        unitBufferPool.removeAll(keepingCapacity: false)
        cachedPlacedSprites.removeAll(keepingCapacity: false)
        cachedPlacedSpritesTime = -1
        armySpritesRevision &+= 1
        units.removeAll(keepingCapacity: false)
        colorBufferPool.reset()
        prevColorBufferPool.reset()
        approachBufferPool.reset()
        approachVertexCount = 0
        sweepVertexPool.reset()
        sweepIndexPool.reset()
        gpuFxPool.reset()
        gpuFxBuffer = nil
        gpuFxCount = 0
        gpuAirPool.reset()
        gpuAirBuffer = nil
        gpuAirCount = 0
        flights = AirContinuity()
        hasAirbaseRings = false
        gpuWeatherActive = false
        gpuWeatherMode = 0
        gpuWeatherIntensity = 0
        clearWeatherField()
    }

    /// v16.3.0 / v38.1.5：将交战火光、围城脉冲阵、海港封锁链、两栖抢滩波、被合围断补给警示圈与宣战闪光全部打包进 GPU Instance Buffer，
    /// 同时将进攻箭线直接编织进三缓冲 `gpuArrowsPool`（彻底消灭大战期 CoreAnimation `CAShapeLayer` 卡顿）。
    func setGPUEffects(_ effects: MapEffects, encircledPoints: [SIMD2<Float>] = [], showArrows: Bool = true) {
        var instances: [GPUFxInstance] = []
        let cap = min(240, effects.battles.count + effects.sieges.count + effects.blockades.count + effects.landings.count + effects.flashes.count + encircledPoints.count)
        instances.reserveCapacity(cap)

        func stablePhase(_ key: String) -> Float {
            var h: UInt32 = 2166136261
            for b in key.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
            return Float(h & 0xFFFF) / 65536.0 * Float.pi * 2.0
        }

        if display.showWarSmoke ?? true {
            for b in effects.battles.prefix(48) {
                guard b.x.isFinite, b.y.isFinite else { continue }
                let c: SIMD4<Float> = b.left.map { SIMD4(Float($0.r), Float($0.g), Float($0.b), 1.0) } ?? SIMD4(0.92, 0.34, 0.16, 1.0)
                let isNaval: Float = b.key.hasPrefix("s") ? 1.0 : 0.0
                instances.append(GPUFxInstance(
                    worldPos: SIMD2(Float(b.x), Float(b.y)),
                    extra: SIMD2(isNaval, Float(min(1.0, max(0.35, (Double(b.leftTroops) + Double(b.rightTroops)) / 30_000.0)))),
                    color: c,
                    params: SIMD4(0, 26.0, stablePhase(b.key), 1.0)
                ))
            }
        }
        if display.showSiegeBurn ?? true {
            for s in effects.sieges.prefix(48) {
                guard s.x.isFinite, s.y.isFinite else { continue }
                let prog = Float(max(0.05, min(1.0, s.progress.isFinite ? s.progress : 0.25)))
                instances.append(GPUFxInstance(
                    worldPos: SIMD2(Float(s.x), Float(s.y)),
                    extra: SIMD2(prog, 0),
                    color: SIMD4(Float(s.r), Float(s.g), Float(s.b), 1.0),
                    params: SIMD4(1, 22.0, stablePhase(s.key), 0.95)
                ))
            }
        }
        if display.showPortBlockadeFX ?? true {
            for bk in effects.blockades.prefix(32) {
                guard bk.x.isFinite, bk.y.isFinite else { continue }
                instances.append(GPUFxInstance(
                    worldPos: SIMD2(Float(bk.x), Float(bk.y)),
                    extra: SIMD2(bk.occupied ? 1.0 : 0.0, Float(max(0, min(1, bk.value / 100.0)))),
                    color: SIMD4(Float(bk.r), Float(bk.g), Float(bk.b), 1.0),
                    params: SIMD4(2, 22.0, stablePhase(bk.key), 0.90)
                ))
            }
        }
        for ld in effects.landings.prefix(24) {
            guard ld.x.isFinite, ld.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(ld.x), Float(ld.y)),
                extra: SIMD2(ld.hasFire ? 1.0 : 0.0, 0),
                color: SIMD4(Float(ld.r), Float(ld.g), Float(ld.b), 1.0),
                params: SIMD4(3, 25.0, stablePhase(ld.key), 0.95)
            ))
        }
        for fl in effects.flashes.prefix(24) {
            guard fl.x.isFinite, fl.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(fl.x), Float(fl.y)),
                extra: SIMD2(fl.atlasStyle ? 1.0 : 0.0, 0),
                color: SIMD4(Float(fl.r), Float(fl.g), Float(fl.b), 1.0),
                params: SIMD4(4, 30.0, stablePhase(fl.id), 0.85)
            ))
        }
        // v38.5.8：被合围断供军团专属精致脉冲虚线合围口袋框（kind == 5，取代旧版刺眼粗红实圈）
        for (idx, pt) in encircledPoints.prefix(32).enumerated() {
            guard pt.x.isFinite, pt.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: pt,
                extra: SIMD2(0.85, 1.0),
                color: SIMD4(0.84, 0.20, 0.16, 1.0),
                params: SIMD4(5, 25.0, Float(idx) * 0.7, 0.92)
            ))
        }

        // v38.5.5：屏幕空间自适应精工行军箭（18 点三次/二次平滑贝塞尔 + 首尾退让留白 + 屏幕像素恒宽绝不挡视角 + 实心锐利三角箭簇 + 象牙白晕流动光纹）
        if showArrows && !effects.arrows.isEmpty {
            var arrowVerts = [GPUArrowVertex]()
            let segs = 16
            let cappedArrows = Array(effects.arrows.prefix(14))
            arrowVerts.reserveCapacity(cappedArrows.count * (segs * 6 + 6))
            for ar in cappedArrows {
                guard ar.sx.isFinite, ar.sy.isFinite, ar.cx.isFinite, ar.cy.isFinite, ar.ex.isFinite, ar.ey.isFinite else { continue }
                let sx = Float(ar.sx), sy = Float(ar.sy)
                let cx = Float(ar.cx), cy = Float(ar.cy)
                let ex = Float(ar.ex), ey = Float(ar.ey)
                let rawLen = hypot(ex - sx, ey - sy)
                guard rawLen > 1e-3 else { continue }
                let shallowCol = SIMD3<Float>(Float(ar.shallow.0), Float(ar.shallow.1), Float(ar.shallow.2))
                let deepCol = SIMD3<Float>(Float(ar.deep.0), Float(ar.deep.1), Float(ar.deep.2))

                // 首尾退让留白（t ∈ [0.14, 0.78]），永不压盖出发军牌与目标城标
                var pts = [SIMD2<Float>]()
                var dirs = [SIMD2<Float>]()
                pts.reserveCapacity(segs + 1)
                dirs.reserveCapacity(segs + 1)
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

                // 渐细箭杆（屏幕半宽从 3.10pt 优雅收细到 1.65pt，含白晕护边，清爽绝不挡图）
                for s in 0..<segs {
                    let k0 = Float(s) / Float(segs)
                    let k1 = Float(s + 1) / Float(segs)
                    let w0: Float = 3.10 - 1.45 * k0 * k0 * (3.0 - 2.0 * k0)
                    let w1: Float = 3.10 - 1.45 * k1 * k1 * (3.0 - 2.0 * k1)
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
                    arrowVerts.append(contentsOf: [l0, r0, l1, l1, r0, r1])
                }

                // 实心锐利燕尾三角箭簇（1:1 等比屏幕空间 SDF 四边形：1.0 单位 = 8.0pt，四边均带均匀象牙白晕与细墨轮廓）
                let tipP = pts[segs], tipD = dirs[segs]
                let headCol = SIMD4<Float>(deepCol.x, deepCol.y, deepCol.z, 0.96)
                let hUnit: Float = 8.0
                let lxMin: Float = -0.60, lxMax: Float = 1.30
                let lyMax: Float = 0.85
                let hBL = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMin * hUnit, -lyMax * hUnit), uv: SIMD2(2.0 + lxMin, -lyMax), color: headCol)
                let hBR = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMax * hUnit, -lyMax * hUnit), uv: SIMD2(2.0 + lxMax, -lyMax), color: headCol)
                let hTL = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMin * hUnit, lyMax * hUnit), uv: SIMD2(2.0 + lxMin, lyMax), color: headCol)
                let hTR = GPUArrowVertex(worldPos: tipP, screenDir: tipD, offsetPx: SIMD2(lxMax * hUnit, lyMax * hUnit), uv: SIMD2(2.0 + lxMax, lyMax), color: headCol)
                arrowVerts.append(contentsOf: [hBL, hBR, hTL, hTL, hBR, hTR])
            }
            if !arrowVerts.isEmpty {
                let bLen = arrowVerts.count * MemoryLayout<GPUArrowVertex>.stride
                if let buf = gpuArrowsPool.write(device: device, length: bLen, capacity: max(bLen, 2048 * MemoryLayout<GPUArrowVertex>.stride)) { b in
                    arrowVerts.withUnsafeBytes { raw in if let base = raw.baseAddress { memcpy(b.contents(), base, bLen) } }
                } {
                    gpuArrows = (buf, arrowVerts.count)
                }
            } else {
                gpuArrows = nil
            }
        } else {
            gpuArrows = nil
        }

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

    /// v38.5.5：将实体空军机场航程范围圈、旋转预警雷达扫频、活跃出击战机编队曲线掠飞与目标高炮爆闪提交至纯 GPU Instanced 缓冲。
    func setAirOverlay(bases: [AirbaseRenderItem], sorties: [AirSortieRenderItem], selectedProvince: Int?, emphasizeAir: Bool, mode: String = "contrail") {
        hasAirbaseRings = false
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
        hasAirbaseRings = !items.isEmpty
        flights.update(sorties)
        var seenFlak = Set<SIMD2<Float>>()
        for track in flights.tracks {
            let s = track.item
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
            let mouths = RiverMouth.find(next, lakes: Set(InlandWater.lakeCells(next)))
            rivers = buffer(MapLayers.stylizedRiverMesh(from: next.rivers, outlets: mouths.tips), stride: 4)
            let survey = MapLayers.surveyDetail(next, mouths:mouths)
            fineDetail = buffer(survey.mesh.vertices, stride:6)
            postRoadStart = survey.roadStart
        }
        map = next; base = nil; baseCleanPoliticalDensity = nil; shade = []; terrainBase = nil; cellsByProvince = []
        prepareSettlementLayout()
        nationColors = next.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        let mesh = CellMesh(map: next)
        if !mesh.indices.isEmpty, let i = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * 4, options: .storageModeShared) { indices = i; indexCount = mesh.indices.count }
        else if mesh.indices.isEmpty { indexCount = 0 }
        provinceLines = buffer(MapLayers.sdfProvinceLines(next).vertices, stride: 8)
        relief = buffer(MapLayers.relief(next).vertices, stride: 6)
        invalidateLakeShelf()
        coastOutlines = buffer(MapLayers.sdfCoastOutlines(next).vertices, stride: 8)
        frontierOutlines = buffer(MapLayers.sdfFrontierOutlines(next, wide: borderWide).vertices, stride: 8)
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
            ornaments = buffer(MapLayers.ornaments(next).vertices, stride: 6)
        }
        ink?.terrain = nil
        recolor()
        bakeProceduralReliefAsync(for: next)
    }

    /// v37.0.0 Stage C2：打包全图要塞/军港/圣地/天下奇观/四海古迹到单个 32B/实例 GPU Buffer，单次 Instanced SDF 绘制。
    private func rebuildInfraLandmarks() {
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
    func renderedHarbour(at point: CGPoint, overLand: Bool) -> HarbourAnchor? {
        guard reveal >= 1, !harbourAnchors.isEmpty, lastViewportSize.width > 1, lastViewportSize.height > 1 else { return nil }
        let detail = display.cityIcons && infraLandmarks != nil ? HarbourDetail.opacity(at: camera.scale) : 0
        let badge = showArmies && unitTextures["Port"] != nil && detail < 0.98
        guard badge || detail > 0.02 else { return nil }
        let vp = SIMD2(Double(lastViewportSize.width), Double(lastViewportSize.height))
        // 扩大水面点选范围，但不吞掉近岸的小州郡。
        let symbol = max(Self.iconPoints(camera.scale, iconScale: Double(iconScale)) * 0.35,
                         Double(HarbourDetail.landmarkScale(Float(camera.scale)) * 2.15 * MapLayers.cityUnit))
        let radius = overLand ? min(22, max(7, symbol)) : 22
        return HarbourAnchor.nearest(in: harbourAnchors, tap: SIMD2(Double(point.x), Double(point.y)),
                                     viewport: vp, radius: radius) { anchor in
            let shift = self.pierOffsets[anchor] ?? .zero
            let shown = anchor + shift * HarbourPin.blend(Float(self.camera.scale))
            let p = self.camera.toScreen(x: Double(shown.x), y: Double(shown.y), viewport: (vp.x, vp.y))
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
    private var extraRiverKey: [[Float]] = []

    private var wonderKey: [SIMD2<Float>] = []
    private var ruinKey: [SIMD2<Float>] = []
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

    private func uploadSea() {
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

    func setMap(_ next: WorldMap, replayFast: Bool = false, skipStatic: Bool = false, skipOutlines: Bool = false, animateColors: Bool? = nil) {
        // 硬隔离：setMap 仅用于同一地图网格的疆域/国色更新，严禁跨拓扑传入新世界（否则旧 terrainBase/positions 长度失配会瞬间越界闪退）。
        guard !released, next.vertices.count == map.vertices.count, next.cellCount == map.cellCount else { return }
        let work = workRevision.replaceMap()
        let noStatic = replayFast || skipStatic
        let doFade = animateColors ?? !replayFast
        ink?.scrubbingReplay = skipOutlines
        // Borders change far more often than settlements. Never rebuild coast distances for a treaty.
        let sameCities = next.meta.cities.count == map.meta.cities.count && next.meta.cities.withUnsafeBufferPointer { new in
            map.meta.cities.withUnsafeBufferPointer { old in
                new.baseAddress == old.baseAddress || new.elementsEqual(old, by: {
                    $0.x == $1.x && $0.y == $1.y && $0.province == $1.province && $0.id == $1.id
                })
            }
        }
        if !sameCities || next.coast.count != map.coast.count || next.rivers.count != map.rivers.count ||
            next.cityRoads != map.cityRoads {
            if !sameCities { openingStyles = SettlementLayout.openingStyles(next) }
            invalidateSettlements()
        }
        settlementFrame = nil
        settlementCapitals = nil
        map = next
        prepareSettlementLayout()
        if !coastRefined && !next.coast.isEmpty {
            // 同一格网由预览切到完整世界。浅滩与湖色均来自原边，
            // 无须异步重做，更不能让旧任务覆盖编辑过的地形。
            coastRefined = true
            invalidateLakeShelf()
            if seaSource != next.seaRGBA {
                seaSource = next.seaRGBA
                uploadSea()
            }
        }
        nationColors = next.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        let capitals = next.meta.nations.map(\.capital)
        let rebuildIcons = !noStatic && (icons == nil || capitals != lastCapitalKey)
        if rebuildIcons { lastCapitalKey = capitals }
        let wide = borderWide
        let density = Float(display.colorDensity)
        let inputs = BaseInputs(mode: mode, nationColors: nationColors, highlight: highlight, tint: tint, fills: fills, density: density, terrain: terrainBase, shade: shade, needsShadedTerrain: reveal < 1)
        let isCleanPolitical = mode == .political && highlight == nil && tint.isEmpty && fills == nil
        let prevBase = self.base
        let prevTerrainBase = self.terrainBase
        let prevShade = self.shade
        let cachedProvCells = self.cellsByProvince
        let nextOwners = next.meta.provinces.map(\.nation)
        let nextLineKey = next.meta.nations.map(\.line)
        var changedProvinces: [Int]? = nil
        // v38.5.7：将脏州增量着色上限由 32 放宽至 256，史诗图大型会战/和谈割地不再跌回 12 万格全量重算
        let incrementalCap = 256
        if isCleanPolitical,
           reveal >= 1,
           baseCleanPoliticalDensity == density,
           let pb = prevBase,
           pb.palette == nationColors,
           pb.owners.count == nextOwners.count,
           pb.land.count == next.vertices.count * 2,
           let tb = prevTerrainBase,
           tb.count == pb.land.count,
           prevShade.count == next.vertices.count / 2 {
            var diff: [Int] = []
            diff.reserveCapacity(24)
            for p in 0..<nextOwners.count where pb.owners[p] != nextOwners[p] {
                diff.append(p)
                if diff.count > incrementalCap { break }
            }
            if diff.count <= incrementalCap {
                changedProvinces = diff
            }
        }
        let frontierUnchanged = (changedProvinces?.isEmpty == true) && prevBase?.palette == nationColors && lastFrontierLineKey == nextLineKey && frontierOutlines != nil
        if changedProvinces?.isEmpty == true && frontierUnchanged && !rebuildIcons {
            onOutlines?()
            return
        }
        let existingFrontierCache = self.incrementalFrontierCache
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let tOutline = CACurrentMediaTime()
            var createdFrontierCache: MapLayers.IncrementalFrontierCache? = nil
            let vertices: [Float]?
            if skipOutlines || frontierUnchanged {
                vertices = nil
            } else {
                let cache: MapLayers.IncrementalFrontierCache
                if let existingFrontierCache {
                    cache = existingFrontierCache
                } else {
                    let built = MapLayers.IncrementalFrontierCache(map: next)
                    createdFrontierCache = built
                    cache = built
                }
                vertices = cache.update(map: next, changedProvinces: changedProvinces, wide: wide)
            }
            if vertices != nil {
                PerfLog.stages.record(.outlines, ms: (CACurrentMediaTime() - tOutline) * 1000)
            }
            let marks = rebuildIcons ? MapLayers.cityIcons(next).vertices : nil
            let colours: (land: [Float], terrain: [Float], terrainBase: [Float], shade: [Float])
            var builtProvCells: [[Int]]? = nil
            if let diff = changedProvinces, let pb = prevBase, let tb = prevTerrainBase {
                if diff.isEmpty {
                    colours = (pb.land, pb.terrain, tb, prevShade)
                } else {
                    let provCells: [[Int]]
                    if cachedProvCells.count == nextOwners.count {
                        provCells = cachedProvCells
                    } else {
                        let idx = CellMesh.provinceCellsIndex(map: next)
                        builtProvCells = idx
                        provCells = idx
                    }
                    var nextLand = pb.land
                    CellMesh.patchPoliticalColors(
                        land: &nextLand,
                        terrainBase: tb,
                        shade: prevShade,
                        map: next,
                        provinceCells: provCells,
                        changedProvinces: diff,
                        nationColors: inputs.nationColors,
                        density: density
                    )
                    colours = (nextLand, pb.terrain, tb, prevShade)
                }
            } else {
                colours = MapRenderer.baseColors(next, inputs)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.workRevision.acceptsGeometry(work) else { return }
                if let builtProvCells, self.cellsByProvince.isEmpty { self.cellsByProvince = builtProvCells }
                if let createdFrontierCache, self.incrementalFrontierCache == nil { self.incrementalFrontierCache = createdFrontierCache }
                if let vertices, self.workRevision.acceptsOutlineGeometry(work) {
                    self.frontierOutlines = self.buffer(vertices, stride: 8)
                    self.lastFrontierLineKey = nextLineKey
                }
                if let marks { self.icons = self.buffer(marks, stride: 6) }
                self.workRevision.installGeometry(work)
                if self.terrainBase == nil { self.terrainBase = colours.terrainBase }
                if self.shade.isEmpty { self.shade = colours.shade }
                if self.workRevision.acceptsColours(work) {
                    self.workRevision.installColours(work)
                    self.base = (colours.land, colours.terrain, nextOwners, inputs.nationColors)
                    self.baseCleanPoliticalDensity = isCleanPolitical ? density : nil
                    self.fadeOnRecolor = doFade
                    self.recolor()
                    self.fadeOnRecolor = false
                }
                self.onOutlines?()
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

    private var workRevision = MapWorkRevision()
    private var lastCapitalKey: [Int] = []
    private var borderWide = Set<Int>()
    func setBorderEmphasis(_ wide: Set<Int>) {
        guard !released, wide != borderWide else { return }
        borderWide = wide
        let work = workRevision.changeOutlines()
        let next = map
        let nextLineKey = next.meta.nations.map(\.line)
        let existingCache = self.incrementalFrontierCache
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let cache = existingCache ?? MapLayers.IncrementalFrontierCache(map: next)
            let vertices = cache.update(map: next, changedProvinces: nil, wide: wide)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.workRevision.acceptsOutlineGeometry(work) else { return }
                if self.incrementalFrontierCache == nil { self.incrementalFrontierCache = cache }
                self.frontierOutlines = self.buffer(vertices, stride: 8)
                self.lastFrontierLineKey = nextLineKey
                self.onOutlines?()
            }
        }
    }
    var onOutlines: (() -> Void)?

    private(set) var reveal: Float = 1
    func setReveal(_ t: Float) {
        reveal = max(0, min(1, t))
        if base == nil { recolor() }
    }
    private(set) var base: (land: [Float], terrain: [Float], owners: [Int], palette: [RGB])? { didSet { revealTerrain = nil } }
    private var revealFields: MTLBuffer?
    private var revealFieldData: [Float]?
    private var revealTerrain: MTLBuffer?
    private func revealBuffers() -> (fields: MTLBuffer, terrain: MTLBuffer)? {
        guard let base else { return nil }
        if revealTerrain == nil { revealTerrain = Self.makeSafeBuffer(device: device, base.terrain, minLength: 16) }
        if revealFields == nil {
            var data = revealFieldData ?? []
            if data.count != map.vertices.count { data = MapLayers.revealFields(map) }
            revealFieldData = nil
            revealFields = Self.makeSafeBuffer(device: device, data, minLength: 16)
        }
        guard let a = revealFields, let b = revealTerrain else { return nil }
        return (a, b)
    }

    private(set) var display = DisplaySettings()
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

    private func recolor() {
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
    private let colorBufferPool = MapBufferPool()
    private let prevColorBufferPool = MapBufferPool()
    private(set) var shade: [Float] = []
    private(set) var terrainBase: [Float]? { didSet { invalidateLandscape() } }
    private var landscape: MTLBuffer?
    private var landscapeRevision: UInt64 = 0
    private var bakingLandscape = false
    private var baseBlend = MapArtworkBlend()
    private var wantsLandscape: Bool {
        display.landscapeBase == true && mode == .political && fills == nil && viewKey.isEmpty
    }
    private func invalidateLandscape() {
        landscapeRevision &+= 1
        landscape = nil
        bakingLandscape = false
        baseBlend = MapArtworkBlend()
    }

    /// 复用原有地形与坡向，只在选择山水底图时后台打包一次。每顶点 4 字节，
    /// 不保留第二张全屏图，也不因版图易主、主题切换、拖动或缩放重新计算。
    private func prepareLandscapeIfNeeded() {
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

    static func texture(_ device: MTLDevice, _ image: CGImage) -> MTLTexture? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        return t
    }

    /// 不写回战局。采样、命中、足迹及接战共用本帧提交的世界位置。
    struct MarchInk {
        struct Mark {
            var point: SIMD2<Float>
            var time: Double
        }
        struct Trail {
            var marks: [Mark] = []

            mutating func append(_ value: Mark, scale: Float) {
                if let last = marks.last {
                    let gap = value.time - last.time
                    let step = hypot(value.point.x - last.point.x, value.point.y - last.point.y) * scale
                    // Repeated samples of a stopped unit must not erase or refresh its last footprint.
                    if gap >= 0 && step < 0.02 { return }
                    if gap < 0 || gap > 0.18 || step > 96 {
                        // 失联重定位、离屏返回或者拖动回放时不补画一条跨海直线。
                        marks.removeAll(keepingCapacity: true)
                    } else if marks.count >= 2 {
                        let anchor = marks[marks.count - 2]
                        let spacing = hypot(value.point.x - anchor.point.x, value.point.y - anchor.point.y) * scale
                        if spacing < 3 && value.time - anchor.time < 0.045 {
                            // 最后一滴始终贴着旗位，低速时只合并中间样本。
                            marks[marks.count - 1] = value
                            return
                        }
                    }
                }
                if marks.count >= 24 { marks.removeFirst() }
                marks.append(value)
            }
        }
        private(set) var trails = [String: Trail]()
        struct Contact: Hashable {
            let first, second: String
        }
        struct Bloom {
            var point: SIMD2<Float>
            var time: Double
            var pair: Contact?
            var impact: SIMD2<Float>?
            var seen = false
            var released: Double?
        }
        private(set) var blooms = [Bloom]()
        private(set) var vertices = [Float]()
        private struct Engagement {
            let pair: Contact
            let point: SIMD2<Float>
            var onset: Bool
        }
        private var engagements = [Engagement]()
        private var slots = [Contact: Int]()
        private var previousSlots = [Contact: Int]()
        var active: Bool { !trails.isEmpty || !blooms.isEmpty || !engagements.isEmpty }

        mutating func beginContacts() {
            swap(&slots, &previousSlots)
            slots.removeAll(keepingCapacity: true)
            engagements.removeAll(keepingCapacity: true)
        }

        mutating func track(_ id: String, against other: String, at point: SIMD2<Float>, onset: Bool) {
            guard !id.isEmpty, !other.isEmpty, id != other, point.x.isFinite, point.y.isFinite else { return }
            let pair = Contact(first: min(id, other), second: max(id, other))
            // Both armies report the same midpoint. Either one may have just
            // arrived, or both may have been fighting different opponents.
            if let i = slots[pair] {
                if onset { engagements[i].onset = true }
                return
            }
            let joining = !previousSlots.isEmpty && previousSlots[pair] == nil
            slots[pair] = engagements.count
            engagements.append(Engagement(pair: pair, point: point, onset: onset || joining))
        }

        // Snapshot membership is independent of sprite culling. Only visible
        // marks use the 24 draw slots. Consume even an offscreen first impact
        // so a later camera change restores a quiet stain, never a new strike.
        mutating func projectContacts(now: Double, scale: Float, paused: Bool,
                                      visible: (SIMD2<Float>) -> Bool) {
            blooms.removeAll { !visible($0.point) }
            // Retire old pairs at their own last point before assigning any
            // nearby newcomer, even when the entire visible budget was full.
            for i in blooms.indices where blooms[i].released == nil {
                if let pair = blooms[i].pair, slots[pair] == nil { blooms[i].released = now }
            }
            for i in engagements.indices {
                let e = engagements[i]
                if e.onset { engagements[i].onset = false }
                guard visible(e.point) else { continue }
                engage(e.pair.first, against: e.pair.second, at: e.point, now: now, scale: scale, onset: e.onset && !paused)
            }
            finishContacts(now: now, paused: paused)
        }

        func animating(at now: Double) -> Bool {
            !trails.isEmpty || blooms.contains { $0.pair == nil || $0.released != nil || now - $0.time < 0.86 }
        }

        /// A live contact keeps one quiet stain. Resuming a saved fight
        /// or panning back over it must not replay its first impact.
        mutating func engage(_ id: String, against other: String, at p: SIMD2<Float>,
                             now: Double, scale: Float, onset: Bool) {
            guard !id.isEmpty, !other.isEmpty, id != other, now.isFinite,
                  p.x.isFinite, p.y.isFinite, scale.isFinite, scale > 0 else { return }
            let pair = Contact(first: min(id, other), second: max(id, other))
            if let i = blooms.firstIndex(where: { $0.pair == pair && $0.released == nil }) {
                // A moving front leaves its first splash behind. The quiet
                // live stain follows the pair, without dragging that splash.
                if let first = blooms[i].impact, hypot(first.x - p.x, first.y - p.y) * scale > 4 {
                    let start = blooms[i].time
                    blooms[i].impact = nil
                    blooms[i].time = now - 1
                    if now - start < 0.86 && blooms.count < 24 {
                        blooms.append(Bloom(point: first, time: start))
                    }
                }
                blooms[i].point = p
                blooms[i].seen = true
                return
            }
            // Share only with another live pair. Look up its current point
            // so a roster reorder cannot transfer or duplicate its mark.
            for mark in blooms where mark.released == nil {
                guard let owner = mark.pair else { continue }
                let point: SIMD2<Float>
                if mark.seen { point = mark.point }
                else if let j = slots[owner] { point = engagements[j].point }
                else { continue }
                if hypot(point.x - p.x, point.y - p.y) * scale < 21 { return }
            }
            if blooms.count >= 24, let fading = blooms.firstIndex(where: { $0.released != nil || $0.pair == nil }) {
                blooms.remove(at: fading)
            }
            guard blooms.count < 24 else { return }
            blooms.append(Bloom(point: p, time: onset ? now : now - 1, pair: pair, impact: onset ? p : nil, seen: true))
        }

        /// Release only the contacts absent from the latest projection.
        mutating func finishContacts(now: Double, paused: Bool) {
            for i in blooms.indices where blooms[i].pair != nil && blooms[i].released == nil {
                if !blooms[i].seen { blooms[i].released = now }
                blooms[i].seen = false
            }
            if paused { blooms.removeAll { $0.released != nil } }
        }

        mutating func sample(_ key: String, point: SIMD2<Float>, now: Double, scale: Float,
                             moving: Bool, controlled: Bool, contact: Bool) {
            guard !key.isEmpty, point.x.isFinite, point.y.isFinite, now.isFinite,
                  scale.isFinite, scale > 0 else { return }
            let value = Mark(point: point, time: now)
            if controlled && (moving || trails[key] != nil) && (trails.count < 24 || trails[key] != nil) {
                trails[key, default: Trail()].append(value, scale: scale)
            }
            guard contact, blooms.count < 24 else { return }
            // 多支部队在同一处交锋，扩散只触发一次，不叠成一团黑斑。
            if !blooms.contains(where: {
                now - $0.time < 0.6 && hypot($0.point.x - point.x, $0.point.y - point.y) * scale < 21
            }) { blooms.append(Bloom(point: point, time: now)) }
        }

        private mutating func vertex(_ p: SIMD2<Float>, _ rgb: SIMD3<Float>, _ a: Float) {
            vertices.append(p.x)
            vertices.append(p.y)
            vertices.append(rgb.x)
            vertices.append(rgb.y)
            vertices.append(rgb.z)
            vertices.append(a)
        }

        mutating func compose(now: Double, scale: Float, atlas: Bool, dark: Bool) {
            vertices.removeAll(keepingCapacity: true)
            guard now.isFinite, scale.isFinite && scale > 0 else { return }
            for (key, trail) in trails where (trail.marks.last?.time ?? 0) + 0.92 <= now {
                trails.removeValue(forKey: key)
            }
            blooms.removeAll { bloom in
                if let end = bloom.released { return now - end >= 0.38 }
                return bloom.pair == nil && now - bloom.time >= 0.86
            }
            let pigment = atlas ? SIMD3<Float>(0.04, 0.15, 0.16) : SIMD3<Float>(0.15, 0.12, 0.09)
            let rim = atlas ? SIMD3<Float>(0.71, 0.89, 0.81) : SIMD3<Float>(0.96, 0.79, 0.52)
            for trail in trails.values where trail.marks.count >= 2 {
                var distance: Float = 0
                for i in (1..<trail.marks.count).reversed() {
                    let a = trail.marks[i-1], b = trail.marks[i]
                    let age = Float(max(0, now - b.time)) / 0.92
                    if age >= 1 || distance >= 64 { break }
                    let delta = b.point - a.point
                    let length = hypot(delta.x, delta.y)
                    if length < 0.00001 { continue }
                    let strength = (1 - age) * (1 - distance / 64)
                    let width = (1.5 + 2.2 * strength) / scale
                    let normal = SIMD2(-delta.y, delta.x) / length * width
                    let alpha = strength * (dark ? 0.38 : 0.32)
                    for side: Float in [-1, 1] {
                        let offset = normal * side
                        vertex(a.point, pigment, alpha)
                        vertex(b.point, pigment, alpha)
                        vertex(b.point + offset, pigment, 0)
                        vertex(a.point, pigment, alpha)
                        vertex(b.point + offset, pigment, 0)
                        vertex(a.point + offset, pigment, 0)
                    }
                    distance += length * scale
                }
            }
            for bloom in blooms {
                let t = min(Float(1), max(0, Float((bloom.released ?? now) - bloom.time) / 0.86))
                // Hold the last confirmed spot briefly, then ease into and
                // out of the fade. No new pulse or movement on disengagement.
                let u = bloom.released.map { min(1, max(0, Float(now - $0 - 0.06) / 0.32)) } ?? 0
                let release = u * u * (3 - 2 * u)
                let held: Float = bloom.pair == nil ? 0 : 1
                let spread = 7 + 27 * (1 - (1 - t) * (1 - t)) - held * 15 * t * t
                let radius = spread * (1 - release * 0.56) / scale
                let rest = held * (dark ? Float(0.34) : Float(0.28))
                let fade = (rest + (1 - rest) * (1 - t) * (1 - t)) * (1 - release)
                let seed = bloom.point.x * 0.13 + bloom.point.y * 0.07
                var last = SIMD2<Float>.zero
                for i in 0...24 {
                    let a = Float(i % 24) * (Float.pi / 12)
                    let f = 1 + 0.10 * sin(5 * a + seed) + 0.045 * sin(9 * a - seed)
                    let p = SIMD2(cos(a), sin(a) * 0.86) * radius * f
                    if i > 0 {
                        let center = bloom.point
                        vertex(center, pigment, fade * 0.5)
                        vertex(center + last, pigment, 0)
                        vertex(center + p, pigment, 0)
                        // 淡润外缘先于墨心展开，接触后自行淡出，无持续频闪。
                        vertex(center + last * 0.60, rim, 0)
                        vertex(center + last, rim, fade * 0.32)
                        vertex(center + p, rim, fade * 0.32)
                        vertex(center + p, rim, fade * 0.32)
                        vertex(center + p * 0.60, rim, 0)
                        vertex(center + last * 0.60, rim, 0)
                    }
                    last = p
                }
            }
        }
    }


    private var inkProjectionCamera: MapCamera?
    private var inkProjectionSize: CGSize = .zero
    private func projectCombatInk() {
        let lens = camera, size = lastViewportSize
        inkProjectionCamera = lens
        inkProjectionSize = size
        let vp = (width: Double(size.width), height: Double(size.height))
        marchInk.projectContacts(now: combatClock.phase, scale: Float(max(0.001, lens.scale)),
                                 paused: simDaysPerSecond <= 0.001) { point in
            guard vp.width > 1, vp.height > 1 else { return false }
            let p = lens.toScreen(x: Double(point.x), y: Double(point.y), viewport: vp)
            return p.x >= 0 && p.y >= 0 && p.x <= vp.width && p.y <= vp.height
        }
    }

    private var marchInk = MarchInk()
    private var combatClock = WeatherClock()
    private var awaitingContact = Set<String>()
    private let marchInkPool = MapBufferPool()
    private var allowsMarchInk: Bool {
        showArmies && (display.battleGround ?? true) && !(display.reducedMapFX ?? false) &&
            fills == nil && reveal >= 1 && !UIAccessibility.isReduceMotionEnabled
    }
    func clearMarchInk() {
        marchInk = MarchInk()
        awaitingContact.removeAll(keepingCapacity: true)
        marchInkPool.reset()
    }

    struct ArmySprite: Equatable {
        var army: Int; var x: Float; var y: Float; var unit: String; var nation: Int; var selected: Bool; var key = ""; var tier = 1; var banner = 0; var reorganizing = false
        var fighting = false
        var facing: BattleFronts.Facing?
        var retreating = false
        var culture: String = ""
        var embarked: Bool = false
        var startX: Float? = nil
        var startY: Float? = nil
        /// v16.4.0：路径参数化本地航位推演契约（服务端一次下发固定路线，客户端 120Hz 沿路无顿挫自走）
        var pathHash: UInt32 = 0
        var pathSpeed: Float = 0
        var pathPoints: [SIMD2<Float>] = []
        var manual = false
        var cityGate: CityGate?
        var cityProvince: Int?
        var travel = ""
        var crossing = false
        var passenger: String?
        var transfer: ShoreTransfer?
    }

    /// v16.4.0：客户端 120Hz 路径参数化航位推演器（Path-Parametric Dead Reckoner）
    private struct PathMotionState {
        var hash: UInt32
        var points: [SIMD2<Float>]
        var cumDist: [Float]
        var totalDist: Float
        var localDist: Float
        var speedPerSimDay: Float
        var correctionVel: Float
        private(set) var confirmedDist: Float = 0
        var lastAnchor: SIMD2<Float>
        var lastUpdateTime: CFTimeInterval
        var lastServerTime: CFTimeInterval

        init?(hash: UInt32, start: SIMD2<Float>, waypoints: [SIMD2<Float>], speedPerSimDay: Float, anchor: SIMD2<Float>, now: CFTimeInterval) {
            guard start.x.isFinite, start.y.isFinite, speedPerSimDay.isFinite, speedPerSimDay > 0.001, !waypoints.isEmpty else { return nil }
            var pts = [SIMD2<Float>]()
            pts.reserveCapacity(waypoints.count + 1)
            pts.append(start)
            var cum = [Float]()
            cum.reserveCapacity(waypoints.count + 1)
            cum.append(0)
            var total: Float = 0
            for wp in waypoints where wp.x.isFinite && wp.y.isFinite {
                let prev = pts[pts.count - 1]
                let d = hypot(wp.x - prev.x, wp.y - prev.y)
                if d > 0.0001 {
                    total += d
                    pts.append(wp)
                    cum.append(total)
                }
            }
            guard pts.count >= 2, total > 0.1 else { return nil }
            self.hash = hash
            self.points = pts
            self.cumDist = cum
            self.totalDist = total
            self.localDist = 0
            self.speedPerSimDay = speedPerSimDay
            self.correctionVel = 0
            self.lastAnchor = anchor
            self.lastUpdateTime = now
            self.lastServerTime = now
        }

        /// 同一路线上落后的里程可以补走，但不能从屏幕位置直接跳到新的进度。
        mutating func acknowledge(_ distance: Float) {
            guard distance.isFinite else { return }
            confirmedDist = min(totalDist, max(confirmedDist, distance))
        }

        static func landing(_ step: ShoreTransfer, target: SIMD2<Float>, now: CFTimeInterval) -> Self? {
            guard step.landing else { return nil }
            // This path is only sampled by Arrival. No speculative sea motion.
            return Self(hash: 0, start: step.ship, waypoints: [step.land, target],
                        speedPerSimDay: 1, anchor: target, now: now)
        }

        /// The engine can send a fresh window of turns while the flag is
        /// still behind. Keep bends between its visible and confirmed points.
        static func joined(hash: UInt32, visible: SIMD2<Float>, anchor: SIMD2<Float>, waypoints: [SIMD2<Float>],
                           speed: Float, now: CFTimeInterval, overland: Bool = false,
                           previous: Self? = nil) -> Self? {
            let gap = hypot(visible.x - anchor.x, visible.y - anchor.y)
            let needsBridge = gap.isFinite && (gap > 28 || (overland && gap > 0.0001))
            var path = [SIMD2<Float>]()
            if needsBridge, overland, let old = previous {
                let from = old.project(point: visible), to = old.project(point: anchor)
                // A delayed gate update may arrive after the flag crossed it.
                // Stay on the shared forward leg instead of walking back.
                if from.dist > to.dist, from.perpErr < 0.02, to.perpErr < 0.02,
                   var ahead = Self(hash: hash, start: anchor, waypoints: waypoints,
                                    speedPerSimDay: speed, anchor: anchor, now: now) {
                    let projected = ahead.project(point: visible)
                    // Compare distance along the old shore, not the straight
                    // chord across a bend. A different branch or U-turn must
                    // still rejoin at the order's actual point of departure.
                    let travelled = from.dist - to.dist
                    if projected.dist > 0, projected.perpErr < 0.02,
                       abs(projected.dist - travelled) < 0.04 {
                        ahead.localDist = projected.dist
                        return ahead
                    }
                }
                if from.perpErr < 0.02 && to.perpErr < 0.02 && from.dist < to.dist {
                    for i in old.points.indices where old.cumDist[i] > from.dist && old.cumDist[i] < to.dist {
                        path.append(old.points[i])
                    }
                }
            }
            if needsBridge { path.append(anchor) }
            let prefixCount = path.count
            path.append(contentsOf: waypoints)
            guard var next = Self(hash: hash, start: visible, waypoints: path,
                                  speedPerSimDay: speed, anchor: anchor, now: now) else { return nil }
            if prefixCount > 0 { next.acknowledge(next.project(point: anchor).dist) }
            return next
        }

        /// 保留原弧长和转折点，不把途中的折线抽成四个点后再切一条跨海的弦。
        /// 独立的收步时间不受自适应网络延迟变化或后续同坐标状态帧挤压。
        struct Arrival {
            let path: PathMotionState?
            let origin, join, target: SIMD2<Float>
            let arc, length: Float
            let duration: Double
            let manualStep: Bool
            private(set) var elapsed: Double = 0
            var lastFrame: Double

            init?(path: PathMotionState?, visible: SIMD2<Float>, target: SIMD2<Float>,
                  scale: Double, now: Double, manualStep: Bool) {
                var end = visible
                var along: Float = 0
                if let path {
                    let projection = path.project(point: target)
                    if projection.perpErr <= 3 && projection.dist > path.localDist {
                        end = path.sample(atDist: projection.dist).pos
                        along = projection.dist - path.localDist
                    }
                }
                let distance = along + hypot(target.x - end.x, target.y - end.y)
                guard distance.isFinite, distance > 0.001 else { return nil }
                self.path = path
                self.origin = visible
                self.join = end
                self.target = target
                self.arc = along
                self.length = distance
                self.duration = min(0.85, 0.115 + Double(distance) * max(0.1, scale) / 630)
                self.lastFrame = now
                self.manualStep = manualStep
            }

            var done: Bool { elapsed >= duration }
            var position: SIMD2<Float> {
                if done { return target }
                if elapsed <= 0 { return origin }
                let t = Float(elapsed / duration)
                let d = length * (t + t * t * (1 - t))
                if let path, d < arc {
                    return path.sample(atDist: path.localDist + d).pos
                }
                guard length > arc else { return target }
                return join + (target - join) * min(1, max(0, (d - arc) / (length - arc)))
            }

            mutating func advance(to now: Double, playing: Bool) {
                let dt = now - lastFrame
                guard dt > 0 && dt.isFinite else { return }
                lastFrame = now
                if playing || manualStep { elapsed = min(duration, elapsed + min(1.0 / 30, dt)) }
            }
        }

        mutating func advance(to now: CFTimeInterval, simDaysPerSec: Double) {
            let dt = now - lastUpdateTime
            guard dt.isFinite, dt > 0 else { return }
            lastUpdateTime = now
            let clampedDt = min(0.08, dt)
            guard simDaysPerSec.isFinite, simDaysPerSec > 0.001 else { return }
            // v17.8.0（#216 根治弱网走过头）：严禁 6.0s 盲目狂奔！
            // 超过 0.12s 静默即指数减速，超过 0.35s 平滑悬停等待服务端，绝不冲过头再被拉回！
            let silence = max(0.0, now - lastServerTime)
            let baseVel = Double(speedPerSimDay) * simDaysPerSec
            let phaseRate = baseVel > 1e-4 ? max(0.12, min(1.45, 1.0 + Double(correctionVel) / baseVel)) : 1.0
            let nextDist = MotionSmoothingV178.WeakNetMotion.advanceMonotonic(
                currentDist: Double(localDist),
                totalDist: Double(totalDist),
                baseVel: baseVel,
                phaseRate: phaseRate,
                silenceSec: silence,
                dt: clampedDt
            )
            // 已确认的进度与向未来的预测分开。停顿后第一帧也只补一小段。
            let catchUp = max(0, confirmedDist - localDist) * (1 - exp(-Float(min(clampedDt, 1.0 / 30.0)) * 13))
            localDist = min(totalDist, max(Float(nextDist), localDist + catchUp))
            correctionVel *= exp(-Float(clampedDt) * 3.8)
            if abs(correctionVel) < 0.01 { correctionVel = 0 }
        }

        func sample(atDist d: Float) -> (pos: SIMD2<Float>, tangent: SIMD2<Float>, reachedEnd: Bool) {
            let clamped = min(totalDist, max(0, d))
            let n = points.count
            if n < 2 { return (points.first ?? .zero, SIMD2(1, 0), true) }
            if clamped >= totalDist - 1e-4 {
                let a = points[n - 2], b = points[n - 1]
                let delta = b - a
                let len = hypot(delta.x, delta.y)
                let tan = len > 1e-4 ? (delta / len) : SIMD2(1, 0)
                return (b, tan, true)
            }
            // 对累计弧长做 lowerBound，长途路线无需每军每帧从第一段扫起。
            var lo = 1, hi = n - 1
            while lo < hi {
                let mid = lo + (hi - lo) / 2
                if cumDist[mid] < clamped { lo = mid + 1 } else { hi = mid }
            }
            let seg = lo - 1
            let d0 = cumDist[seg], d1 = cumDist[seg + 1]
            let span = max(1e-4, d1 - d0)
            let t = min(1, max(0, (clamped - d0) / span))
            let a = points[seg], b = points[seg + 1]
            let pos = a + (b - a) * t
            let delta = b - a
            let len = hypot(delta.x, delta.y)
            let tan = len > 1e-4 ? (delta / len) : SIMD2(1, 0)
            return (pos, tan, false)
        }

        func project(point p: SIMD2<Float>) -> (dist: Float, perpErr: Float) {
            var bestDist: Float = 0
            var bestErrSq: Float = .greatestFiniteMagnitude
            let n = points.count
            guard n >= 2 else { return (0, .greatestFiniteMagnitude) }
            for i in 0..<(n - 1) {
                let a = points[i], b = points[i + 1]
                let ab = b - a
                let lenSq = ab.x * ab.x + ab.y * ab.y
                let t: Float
                if lenSq > 1e-5 {
                    let ap = p - a
                    t = min(1, max(0, (ap.x * ab.x + ap.y * ab.y) / lenSq))
                } else {
                    t = 0
                }
                let proj = a + ab * t
                let dx = p.x - proj.x, dy = p.y - proj.y
                let errSq = dx * dx + dy * dy
                if errSq < bestErrSq {
                    bestErrSq = errSq
                    bestDist = cumDist[i] + t * (cumDist[i + 1] - cumDist[i])
                }
            }
            return (bestDist, bestErrSq.squareRoot())
        }
    }

    private var arriving: [String: PathMotionState.Arrival] = [:]
    var simDaysPerSecond: Double = 0 {
        didSet {
            guard (simDaysPerSecond > 0.001) != (oldValue > 0.001) else { return }
            // 暂停期间即使没有绘制帧，恢复时也不能补走这段墙钟时间。
            let instant = CACurrentMediaTime()
            weatherClock.suspend()
            combatClock.suspend()
            for key in Array(cityMarches.keys) { cityMarches[key]?.resetClock(instant) }
            for key in Array(arriving.keys) { arriving[key]?.lastFrame = instant }
            for key in Array(pathMotions.keys) { pathMotions[key]?.lastUpdateTime = instant }
            if simDaysPerSecond <= 0.001 { smoothedSimDaysPerSecond = 0 }
        }
    }
    /// v39.2.4 双向限斜率阻尼流速：抑制单日推演抖动导致的军队集体顿挫/急窜。
    private var smoothedSimDaysPerSecond: Double = 0
    private var scratchSprites: [ArmySprite] = []
    private var scratchGhosts: Set<String> = []
    private var scratchEvalPos: [SIMD2<Float>] = []
    private var scratchEvalVel: [SIMD2<Float>] = []
    private var scratchEvalMoving: [Bool] = []
    private var scratchTargetSpread: [String: SIMD2<Float>] = [:]
    private var scratchNextSpread: [String: SIMD2<Float>] = [:]
    private var scratchClusterHead: [Int64: Int] = [:]
    private var scratchClusterNext: [Int] = []
    private var scratchClusterScratch: [Int] = []
    private var compactArmies = false
    private var armyLOD: ArmyMapLOD {
        let fit = min(Double(lastViewportSize.width) / max(1, Double(map.width)),
                      Double(lastViewportSize.height) / max(1, Double(map.height)))
        return ArmyMapLOD(fit: fit)
    }
    private var usesCompactArmies: Bool {
        lastViewportSize.width > 1 && lastViewportSize.height > 1 &&
            armyLOD.compact(scale: camera.scale, wasCompact: compactArmies)
    }
    private var pathMotions: [String: PathMotionState] = [:]
    var hasActivePathMotions: Bool {
        if gateAnimating && simDaysPerSecond > 0.001 { return true }
        if !arriving.isEmpty &&
            (simDaysPerSecond > 0.001 || arriving.values.contains(where: { $0.manualStep })) { return true }
        guard simDaysPerSecond > 0.001, !pathMotions.isEmpty else { return false }
        let now = pinnedFrameTime ?? CACurrentMediaTime()
        // 核心在 0.35 s 后停止外推。只额外保留短暂收步时间，不让停驻的军团持续唤醒六秒。
        let horizon = MotionSmoothingV178.WeakNetMotion.maxExtrapolationSec + 0.22
        guard now - lastArrivalTime <= horizon else { return false }
        for pm in pathMotions.values {
            if pm.localDist < pm.totalDist - 0.1 && now - pm.lastServerTime <= horizon { return true }
        }
        return false
    }
    /// v16.4.0：世界空间视锥裁剪追踪（大幅削减缩放近景时的军团与军牌顶点上传）
    private var lastViewportSize: CGSize = .zero
    private var culledWorldRect: CGRect = .null

    private func currentVisibleWorldRect(paddingMultiplier: Double = 1.0) -> CGRect {
        guard lastViewportSize.width > 1, lastViewportSize.height > 1, camera.scale.isFinite, camera.scale > 0.001 else {
            return .null
        }
        let e = camera.halfExtents(width: Double(lastViewportSize.width), height: Double(lastViewportSize.height))
        let halfW = e.x * paddingMultiplier
        let halfH = e.y * paddingMultiplier
        let minPad = max(48.0, 140.0 / camera.scale)
        return CGRect(
            x: camera.centerX - halfW - minPad,
            y: camera.centerY - halfH - minPad,
            width: (halfW + minPad) * 2.0,
            height: (halfH + minPad) * 2.0
        )
    }

    private var unitTextures: [String: MTLTexture] = [:]
    /// v39.1.9 AI 战术调试目标连线条目（kind: 1=进攻/登陆朱印红, 2=护航/防御青玉绿, 3=集结/修整/空援鎏金棕）。
    struct AIDebugSegment: Equatable {
        let x0: Float
        let y0: Float
        let x1: Float
        let y1: Float
        let kind: Int
    }
    private var route: (buffer: MTLBuffer, count: Int)?
    private var aiDebugMesh: (buffer: MTLBuffer, count: Int)?
    private var lastAIDebugSegments: [AIDebugSegment] = []
    private var lastAIDebugEnabled = false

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
    private(set) var armySprites: [ArmySprite] = []
    private var dying: [ArmySprite] = []
    var deathDelays: [String: Double] = [:]
    private var routePoints: [SIMD2<Float>] = []
    /// v14.0.0：每军 4 点时间戳轨迹环 + Render-Behind Fritsch-Carlson 单调三次 Hermite 插值 + 平滑航向/散开阻尼 + 稳定 FNV1a 动画相位种子！
    private struct TrajectorySample {
        let t: CFTimeInterval
        let pos: SIMD2<Float>
    }
    private var trajectories: [String: [TrajectorySample]] = [:]
    private var stableSeeds: [String: Float] = [:]
    private var smoothSpread: [String: SIMD2<Float>] = [:]
    private var smoothHeading: [String: SIMD2<Float>] = [:]
    private var combatOpponent = [String: String]()
    private var smoothMoveBlend: [String: Float] = [:]
    private var lastEvalFrameTime: CFTimeInterval = 0
    private var emaStepInterval: Double = 0.085
    private var emaJitter: Double = 0.014
    private var adaptiveJitter = MotionSmoothingV178.AdaptiveJitterBuffer(initialDelay: 0.085)
    private var lastArrivalTime: CFTimeInterval = 0
    /// v17.8.0（#220）：远程弱网静默超过 0.85s 标记，供 HUD 轻提示同步中。
    var isWeakNetworkSyncing: Bool {
        guard lastArrivalTime > 0, simDaysPerSecond > 0.001 else { return false }
        let silence = CACurrentMediaTime() - lastArrivalTime
        return silence > 0.85 && silence < 6 && pathMotions.values.contains { $0.localDist < $0.totalDist - 0.1 }
    }
    private var activeUntilTime: CFTimeInterval = 0
    private var lastEvaluatedSprites: [(spriteIdx: Int, sprite: ArmySprite, pos: SIMD2<Float>, spread: SIMD2<Float>)] = []

    /// Use the same last submitted city position and per-army separation for
    /// both box selection and taps. The controller resolves current live IDs.
    func renderedArmies(in rect: CGRect) -> Set<String> {
        guard showArmies, reveal >= 0.99, lastViewportSize.width > 1, lastViewportSize.height > 1 else { return [] }
        let vp = (width: Double(lastViewportSize.width), height: Double(lastViewportSize.height))
        let icon = Self.iconPoints(camera.scale, iconScale: Double(iconScale))
        var hits = Set<String>()
        for item in lastEvaluatedSprites where item.sprite.army >= 0 && !item.sprite.key.isEmpty {
            let screen = camera.toScreen(x: Double(item.pos.x), y: Double(item.pos.y), viewport: vp)
            let size = item.sprite.selected ? icon * 1.3 : icon
            let x = screen.x + Double(item.spread.x) * size, y = screen.y + Double(item.spread.y) * size
            if x.isFinite && y.isFinite && rect.contains(CGPoint(x: x, y: y)) { hits.insert(item.sprite.key) }
        }
        return hits
    }

    /// 点按才投影最后实际绘出的军标。保留同点各队的稳定标识，阵亡残影、港口与商船不参与点选。
    func renderedArmies(at point: CGPoint) -> [ArmySprite] {
        guard showArmies, reveal >= 0.99, point.x.isFinite, point.y.isFinite,
              lastViewportSize.width > 1, lastViewportSize.height > 1 else { return [] }
        let vp = (width: Double(lastViewportSize.width), height: Double(lastViewportSize.height))
        let icon = Self.iconPoints(camera.scale, iconScale: Double(iconScale))
        var hits: [(distance: Double, sprite: ArmySprite)] = []
        for item in lastEvaluatedSprites where item.sprite.army > -100_000 {
            guard item.pos.x.isFinite, item.pos.y.isFinite else { continue }
            let screen = camera.toScreen(x: Double(item.pos.x), y: Double(item.pos.y), viewport: vp)
            let size = item.sprite.selected ? icon * 1.3 : icon
            let cx = screen.x + Double(item.spread.x) * size
            let cy = screen.y + Double(item.spread.y) * size
            guard cx >= -size / 2, cy >= -size / 2,
                  cx <= vp.width + size / 2, cy <= vp.height + size / 2 else { continue }
            let dx = cx - Double(point.x), dy = cy - Double(point.y)
            let squared = dx * dx + dy * dy
            let limit = max(22, size * 0.78)
            let tx = screen.x - Double(point.x), ty = screen.y - Double(point.y)
            if squared <= limit * limit || tx * tx + ty * ty <= limit * limit {
                hits.append((squared, item.sprite))
            }
        }
        hits.sort { $0.distance == $1.distance ? $0.sprite.key < $1.sprite.key : $0.distance < $1.distance }
        return hits.map(\.sprite)
    }

    private var legFrom: [String: SIMD2<Float>] = [:]
    private var legTo: [String: SIMD2<Float>] = [:]
    private var legStart: CFTimeInterval = 0
    private var legLength: CFTimeInterval = 0.3
    private var fresh = Set<String>()
    private var chasing = false
    private var armyFramePending = false
    var tweenDuration: CFTimeInterval = 0.3
    var tweenEase = true
    /// v16.10.0：将高频运动动画（行军/漂移/淡隐/晕染/标签）与低频氛围着色器（天气/战场火花）分离，
    /// 使仅剩纯大气特效时自动降至 15–30Hz，暂停且画面静止时彻底归零 0% GPU 休眠！
    var isMotionAnimating: Bool { CACurrentMediaTime() < lampStart + 0.88 || baseBlend.animating || ((wantsLandscape && landscape != nil) != (baseBlend.target == 1)) || chasing || (showArmies && armyFramePending) || hasActivePathMotions || fading || (marchInk.animating(at: combatClock.phase) && simDaysPerSecond > 0.001) || washesAnimating || (metalLabels?.isAnimating == true) }
    var isAnimating: Bool { isMotionAnimating || hasActiveGPUFx }

    private var cachedPlacedSprites: [(sprite: ArmySprite, x: Float, y: Float)] = []
    private var cachedPlacedSpritesTime: CFTimeInterval = -1
    private var cachedPlacedSpritesRevision: UInt64 = 0
    private var armySpritesRevision: UInt64 = 0
    /// v18.0.0 军队驻停滞回时间戳：连续静止 ≥ 0.25s 才进入散开编队，消除启停瞬间横跳抖动。
    private var stationarySince: [String: CFTimeInterval] = [:]

    /// Render-Behind 自适应延迟窗口（v17.8.0 #219）：融合 `AdaptiveJitterBuffer` 动态抖动平滑，彻底消除弱网超调回拉与刹车顿挫！
    private var renderDelay: Double {
        let base = max(adaptiveJitter.renderDelay, min(0.24, max(0.06, emaStepInterval + 1.15 * emaJitter)))
        return tweenDuration.isFinite && tweenDuration > 0 ? min(0.28, max(base, min(0.18, tweenDuration * 0.72))) : base
    }

    private func stableSeed(for key: String) -> Float {
        if let s = stableSeeds[key] { return s }
        var h: UInt32 = 2166136261
        for b in key.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        let phase = Float(h & 0xFFFF) / 65536.0 * (Float.pi * 2.0)
        if stableSeeds.count > 4096 { stableSeeds.removeAll(keepingCapacity: true) }
        stableSeeds[key] = phase
        return phase
    }

    /// Fritsch-Carlson 单调三次 Hermite 轨迹采样：C¹ 速度连续、绝对无超调、无折返回弹！
    private func sampleTrajectory(_ samples: [TrajectorySample], at evalT: CFTimeInterval) -> (pos: SIMD2<Float>, vel: SIMD2<Float>, moving: Bool) {
        guard let first = samples.first, let last = samples.last else { return (.zero, .zero, false) }
        if samples.count == 1 || evalT <= first.t {
            return (first.pos, .zero, false)
        }
        if evalT >= last.t {
            // 到达最新样本后平稳停驻，禁止老版本 coast 超调回拉！
            let n = samples.count
            let dt = max(1e-4, last.t - samples[n - 2].t)
            let d = last.pos - samples[n - 2].pos
            let speed = (d.x * d.x + d.y * d.y).squareRoot() / Float(dt)
            let decay = max(0.0, 1.0 - Float((evalT - last.t) / 0.14))
            return (last.pos, (d / Float(dt)) * decay, speed > 0.35 && decay > 0.05)
        }
        // 查找包围 evalT 的区间 [i, i+1]
        var idx = samples.count - 2
        for k in 0..<(samples.count - 1) {
            if evalT >= samples[k].t && evalT <= samples[k + 1].t { idx = k; break }
        }
        let p1 = samples[idx], p2 = samples[idx + 1]
        let h = max(1e-4, p2.t - p1.t)
        let u = Float(max(0.0, min(1.0, (evalT - p1.t) / h)))
        let sec = (p2.pos - p1.pos) / Float(h)
        let secLen = (sec.x * sec.x + sec.y * sec.y).squareRoot()

        func clampedTangent(_ prev: SIMD2<Float>?, _ next: SIMD2<Float>?) -> SIMD2<Float> {
            switch (prev, next) {
            case (let a?, let b?):
                // 折角过大或反向时衰减切线，保证 Fritsch-Carlson 单调性
                let la = (a.x * a.x + a.y * a.y).squareRoot()
                let lb = (b.x * b.x + b.y * b.y).squareRoot()
                if la < 1e-4 || lb < 1e-4 { return .zero }
                let cosAng = (a.x * b.x + a.y * b.y) / (la * lb)
                if cosAng < -0.2 { return .zero }
                var avg = (a + b) * 0.5
                let avgLen = (avg.x * avg.x + avg.y * avg.y).squareRoot()
                let cap = min(la, lb) * 1.35
                if avgLen > cap && avgLen > 1e-5 { avg *= cap / avgLen }
                return avg
            case (let a?, nil): return a * 0.85
            case (nil, let b?): return b * 0.85
            case (nil, nil): return .zero
            }
        }
        let prevSec: SIMD2<Float>? = idx > 0 ? (p1.pos - samples[idx - 1].pos) / Float(max(1e-4, p1.t - samples[idx - 1].t)) : nil
        let nextSec: SIMD2<Float>? = (idx + 2 < samples.count) ? (samples[idx + 2].pos - p2.pos) / Float(max(1e-4, samples[idx + 2].t - p2.t)) : nil
        let m1 = clampedTangent(prevSec, sec) * Float(h)
        let m2 = clampedTangent(sec, nextSec) * Float(h)

        let u2 = u * u, u3 = u2 * u
        let pos = p1.pos * (2 * u3 - 3 * u2 + 1)
            + m1 * (u3 - 2 * u2 + u)
            + p2.pos * (3 * u2 - 2 * u3)
            + m2 * (u3 - u2)
        let dPosDu = p1.pos * (6 * u2 - 6 * u)
            + m1 * (3 * u2 - 4 * u + 1)
            + p2.pos * (6 * u - 6 * u2)
            + m2 * (3 * u2 - 2 * u)
        let vel = dPosDu / Float(h)
        let safePos = (pos.x.isFinite && pos.y.isFinite) ? pos : p2.pos
        return (safePos, vel, secLen > 0.25)
    }

    /// 商船专用线性轨迹插值：绝对无速度外推、无靠港折返过冲抖动。
    private func sampleLinear(_ samples: [TrajectorySample], at evalT: CFTimeInterval) -> SIMD2<Float> {
        guard let first = samples.first, let last = samples.last else { return .zero }
        if samples.count == 1 || evalT <= first.t { return first.pos }
        if evalT >= last.t { return last.pos }
        var idx = samples.count - 2
        for k in 0..<(samples.count - 1) {
            if evalT >= samples[k].t && evalT <= samples[k + 1].t { idx = k; break }
        }
        let p1 = samples[idx], p2 = samples[idx + 1]
        let h = max(1e-4, p2.t - p1.t)
        let u = Float(max(0.0, min(1.0, (evalT - p1.t) / h)))
        let pos = p1.pos + (p2.pos - p1.pos) * u
        return (pos.x.isFinite && pos.y.isFinite) ? pos : p2.pos
    }

    private func progress(_ now: CFTimeInterval) -> Float {
        guard now.isFinite, legStart.isFinite, legLength.isFinite, legLength > 1e-6 else { return 1 }
        return Float(max(0.0, min(1.0, (now - legStart) / legLength)))
    }
    private func displayed(_ s: ArmySprite) -> SIMD2<Float> {
        if let walk = cityMarches[s.key] { return walk.position }
        if let tail = arriving[s.key] { return tail.position }
        let now = pinnedFrameTime ?? CACurrentMediaTime()
        if !s.key.isEmpty, var pm = pathMotions[s.key] {
            pm.advance(to: now, simDaysPerSec: simDaysPerSecond)
            return pm.sample(atDist: pm.localDist).pos
        }
        if !s.key.isEmpty, let samples = trajectories[s.key] {
            if s.unit == "Merchant" { return sampleLinear(samples, at: now - renderDelay) }
            return sampleTrajectory(samples, at: now - renderDelay).pos
        }
        return (s.x.isFinite && s.y.isFinite) ? SIMD2(s.x, s.y) : .zero
    }
    static func hermite(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ m0: SIMD2<Float>, _ t: Float) -> SIMD2<Float> {
        let fallback = (b.x.isFinite && b.y.isFinite) ? b : ((a.x.isFinite && a.y.isFinite) ? a : SIMD2<Float>(0, 0))
        guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite, m0.x.isFinite, m0.y.isFinite, t.isFinite else { return fallback }
        let clamped = min(1, max(0, t))
        let t2 = clamped * clamped, t3 = t2 * clamped
        let p = a * (2 * t3 - 3 * t2 + 1) + m0 * (t3 - 2 * t2 + clamped) + b * (3 * t2 - 2 * t3) + (b - a) * (t3 - t2)
        return (p.x.isFinite && p.y.isFinite) ? p : fallback
    }
    private var legLead: [String: SIMD2<Float>] = [:]
    private(set) var spread: [String: SIMD2<Float>] = [:]
    private func advanceChase(at time: CFTimeInterval) -> Float {
        let t = progress(time)
        chasing = time < activeUntilTime || hasActivePathMotions || (!dying.isEmpty && t < 1.0)
        return t
    }

    static func iconZoom(_ scale: Double) -> Double {
        let safeScale = (scale.isFinite && scale > 0) ? scale : 1
        let baseSize = 2.56 * 0.84 * 0.35 * (1600.0 / 240.0) * 0.6
        let points = min(30.5, max(12.0, 12.5 + 5.9 * pow(max(0.0, safeScale - 0.55), 0.56)))
        return points / baseSize
    }
    static func iconPoints(_ scale: Double, iconScale: Double) -> Double {
        let safeIcon = (iconScale.isFinite && iconScale > 0) ? iconScale : 1
        return 2.56 * 0.84 * 0.35 * (1600.0 / 240.0) * 0.6 * safeIcon * iconZoom(scale)
    }
    func placedSprites() -> [(sprite: ArmySprite, x: Float, y: Float)] {
        guard !armySprites.isEmpty else { return [] }
        let now = pinnedFrameTime ?? CACurrentMediaTime()
        let activeMotion = chasing || hasActivePathMotions
        if cachedPlacedSpritesRevision == armySpritesRevision && cachedPlacedSpritesTime >= 0 {
            if (!activeMotion && cachedPlacedSpritesTime == .infinity) || abs(now - cachedPlacedSpritesTime) < 0.003 {
                return cachedPlacedSprites
            }
        }
        let evalT = now - renderDelay
        let result = armySprites.map { s -> (sprite: ArmySprite, x: Float, y: Float) in
            if let walk = cityMarches[s.key] { return (s, walk.position.x, walk.position.y) }
            if let tail = arriving[s.key] {
                let p = tail.position
                return (s, p.x, p.y)
            }
            if !s.key.isEmpty, var pm = pathMotions[s.key] {
                pm.advance(to: now, simDaysPerSec: simDaysPerSecond)
                let p = pm.sample(atDist: pm.localDist).pos
                return (s, p.x, p.y)
            }
            if !s.key.isEmpty, let samples = trajectories[s.key] {
                let p = (s.unit == "Merchant") ? sampleLinear(samples, at: evalT) : sampleTrajectory(samples, at: evalT).pos
                return (s, p.x, p.y)
            }
            return (s, s.x, s.y)
        }
        cachedPlacedSprites = result
        cachedPlacedSpritesRevision = armySpritesRevision
        cachedPlacedSpritesTime = activeMotion ? now : .infinity
        return result
    }

    // Rebuild only on a new shore crossing or a different confirmed step.
    // The waterfront model is decorative; it never supplies a landing point.
    private func updateGangways(_ sprites: [ArmySprite]) {
        var requests: [String: ShoreTransfer] = [:]
        for s in sprites where s.transfer != nil { requests[s.key] = s.transfer }
        guard requests != gangwayRequests else { return }
        gangwayRequests = requests
        var vertices = [Float]()
        gangways.removeAll(keepingCapacity: true)
        if !requests.isEmpty, let picker = settlementPicker {
            for s in sprites {
                guard let t = s.transfer,
                      let ramp = HarbourGangway(ship: t.ship, land: t.land, province: t.province,
                                               picker: picker, map: map) else { continue }
                ramp.append(to: &vertices)
                gangways[s.key] = t
            }
        }
        gangwayBuffer = buffer(vertices, stride: 6)
    }

    func setArmies(_ rawSprites: [ArmySprite], route rawPoints: [SIMD2<Float>], snap: Bool = false) {
        let sprites = rawSprites.allSatisfy { $0.x.isFinite && $0.y.isFinite }
            ? rawSprites : rawSprites.filter { $0.x.isFinite && $0.y.isFinite }
        let points = rawPoints.allSatisfy { $0.x.isFinite && $0.y.isFinite }
            ? rawPoints : rawPoints.filter { $0.x.isFinite && $0.y.isFinite }
        if snap || sprites != armySprites {
            let priorGangways = snap ? [:] : gangways
            updateGangways(sprites)
            if snap {
                cityMarches.removeAll(keepingCapacity: true)
                gateAnimating = false
            }
            let now = CACurrentMediaTime()
            if !snap && lastArrivalTime > 0 {
                let dt = now - lastArrivalTime
                if dt > 0.015 && dt < 1.2 {
                    let jitter = abs(dt - emaStepInterval)
                    emaStepInterval = emaStepInterval * 0.82 + dt * 0.18
                    emaJitter = emaJitter * 0.80 + jitter * 0.20
                }
            }
            _ = adaptiveJitter.observeArrival(at: now)
            lastArrivalTime = now
            var disembarking = Set<String>()
            var previousReorg = Set<String>()
            var previousFighting = Set<String>()
            // 纯 Metal 的连续行军只在可绘制帧里合批。名单或选择改变仍同步更新命中。
            var deferArmyFrame = !snap && showArmies && metalLabels != nil && reveal >= 1 &&
                simDaysPerSecond > 0.001 && lastViewportSize.width > 1 && lastViewportSize.height > 1 &&
                !armySprites.isEmpty && armySprites.count == sprites.count
            for (index, s) in armySprites.enumerated() {
                if deferArmyFrame {
                    let next = sprites[index]
                    deferArmyFrame = next.army == s.army && next.key == s.key && next.selected == s.selected &&
                        next.fighting == s.fighting && next.facing == s.facing && next.reorganizing == s.reorganizing &&
                        next.cityGate == s.cityGate && next.cityProvince == s.cityProvince && next.travel == s.travel &&
                        next.passenger == s.passenger && next.crossing == s.crossing && next.transfer == s.transfer
                }
                if let id = s.passenger { disembarking.insert(id) }
                if s.reorganizing { previousReorg.insert(s.key) }
                if s.fighting { previousFighting.insert(s.key) }
            }
            var nextArrivals: [String: PathMotionState.Arrival] = [:]
            nextArrivals.reserveCapacity(arriving.count)
            if snap { clearMarchInk() }
            let canBloom = !snap && !armySprites.isEmpty && allowsMarchInk
            var contacts = Set<String>()
            let safeTween = tweenDuration.isFinite ? tweenDuration : 0.3
            let newLength = snap ? 0 : max(0.045, safeTween)
            var nextTraj = [String: [TrajectorySample]]()
            nextTraj.reserveCapacity(sprites.count)
            var nextPaths = [String: PathMotionState]()
            nextPaths.reserveCapacity(min(sprites.count, 160))
            var fading = Set<String>()
            var from = [String: SIMD2<Float>](), to = [String: SIMD2<Float>]()
            let evalTNow = now - renderDelay

            for s in sprites where !s.key.isEmpty {
                let target = SIMD2(s.x, s.y)
                // 岸船交接直接取本帧落点，不能延用旧行军或进港路径向前外推。
                if s.crossing, let previous = priorGangways[s.key], !previous.landing,
                   let next = gangways[s.key], !next.landing, previous.ship == next.ship,
                   previous.land != target, !UIAccessibility.isReduceMotionEnabled {
                    // Only interpolate two confirmed steps on the same boarding leg.
                    nextTraj[s.key] = [TrajectorySample(t: evalTNow, pos: previous.land), TrajectorySample(t: now, pos: target)]
                    from[s.key] = previous.land; to[s.key] = target
                    continue
                }
                if s.unit == "Port" || s.crossing {
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = target; to[s.key] = target
                    continue
                }
                // On the first dry frame retain the actual landing bend, even
                // when immediate contact erased the route on that same day.
                var landed: ShoreTransfer?
                if !priorGangways.isEmpty, let step = priorGangways[s.key], step.landing,
                   !s.embarked, let picker = settlementPicker,
                   let dry = picker.cell(atX: step.land.x, y: step.land.y),
                   picker.cell(atX: target.x, y: target.y) == dry {
                    landed = step
                }
                let isFleet = (s.unit == "Fleet")
                let overland = !isFleet && !s.embarked && !s.crossing && landed == nil
                let clampedSpeed: Float = isFleet ? min(s.pathSpeed, 20.0) : s.pathSpeed
                // v16.4.0：路径参数化 120Hz 航位推演更新（同一路径静音期间零回拉，服务端心跳锚点平滑相位校准，换路 C⁰ 无缝接续）
                // v17.1.1：客户端同步对舰队 pathSpeed 设安全上限，即便连接旧版云服也绝不狂飙瞬移；商船不走路径超调。
                if !snap && !s.fighting && s.unit != "Merchant" && s.pathHash != 0 && clampedSpeed > 0.001 && !s.pathPoints.isEmpty {
                    if var existing = pathMotions[s.key], existing.hash == s.pathHash {
                        existing.advance(to: now, simDaysPerSec: simDaysPerSecond)
                        let anchorMoved = hypot(target.x - existing.lastAnchor.x, target.y - existing.lastAnchor.y) > 0.025
                        let tailExtended: Bool = {
                            guard let newTail = s.pathPoints.last, let oldTail = existing.points.last else { return false }
                            return hypot(newTail.x - oldTail.x, newTail.y - oldTail.y) > 4.0
                        }()
                        existing.speedPerSimDay = clampedSpeed
                        existing.lastServerTime = now
                        if tailExtended {
                            let curPos = existing.sample(atDist: existing.localDist).pos
                            if let rebuilt = PathMotionState.joined(hash: s.pathHash, visible: curPos, anchor: target,
                                                                    waypoints: s.pathPoints, speed: clampedSpeed, now: now,
                                                                    overland: overland, previous: existing) {
                                existing = rebuilt
                            }
                        } else if anchorMoved {
                            let proj = existing.project(point: target)
                            let phaseErr = proj.dist - existing.localDist
                            let perpTol: Float = isFleet ? 48 : 28
                            if proj.perpErr > perpTol {
                                let curPos = existing.sample(atDist: existing.localDist).pos
                                if let rebuilt = PathMotionState.joined(hash: s.pathHash, visible: curPos, anchor: target,
                                                                        waypoints: s.pathPoints, speed: clampedSpeed, now: now,
                                                                        overland: overland, previous: existing) {
                                    existing = rebuilt
                                }
                            } else {
                                existing.acknowledge(proj.dist)
                                let baseVel = Double(existing.speedPerSimDay) * max(0.5, simDaysPerSecond)
                                let mult = MotionSmoothingV178.WeakNetMotion.phaseRateMultiplier(phaseErr: Double(phaseErr), baseVel: baseVel)
                                existing.correctionVel = Float((mult - 1.0) * baseVel)
                                existing.lastAnchor = target
                            }
                        }
                        nextPaths[s.key] = existing
                    } else {
                        // 新起步或改道：从当前视觉位置无缝接轨新路径（零瞬移、零停顿）
                        var startPt = target
                        if let tail = arriving[s.key] {
                            startPt = tail.position
                        } else if var oldPath = pathMotions[s.key] {
                            oldPath.advance(to: now, simDaysPerSec: simDaysPerSecond)
                            let curVis = oldPath.sample(atDist: oldPath.localDist).pos
                            startPt = curVis
                        } else if let ring = trajectories[s.key] {
                            let curVis = sampleTrajectory(ring, at: evalTNow).pos
                            startPt = curVis
                        }
                        let points = landed.map { [$0.land, target] + s.pathPoints } ?? s.pathPoints
                        if let pm = PathMotionState.joined(hash: s.pathHash, visible: startPt, anchor: target,
                                                           waypoints: points, speed: clampedSpeed, now: now,
                                                           overland: overland, previous: pathMotions[s.key]) {
                            nextPaths[s.key] = pm
                        }
                    }
                }
                if snap {
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = target; to[s.key] = target
                    continue
                }
                if let sx = s.startX, let sy = s.startY, sx.isFinite, sy.isFinite {
                    let origin = SIMD2(sx, sy)
                    nextTraj[s.key] = [TrajectorySample(t: now - renderDelay, pos: origin), TrajectorySample(t: now, pos: target)]
                    from[s.key] = origin; to[s.key] = target
                    continue
                }
                let justReformed = s.reorganizing && !previousReorg.contains(s.key)
                let contact = s.fighting && !previousFighting.contains(s.key)
                if canBloom && s.fighting && (contact || awaitingContact.contains(s.key)) && contacts.count < 96 {
                    contacts.insert(s.key)
                }
                if nextPaths[s.key] == nil && (landed != nil || contact || justReformed || pathMotions[s.key] != nil || arriving[s.key] != nil) {
                    let oldPath = landed.flatMap { PathMotionState.landing($0, target: target, now: now) } ?? pathMotions[s.key]
                    let previousTail = arriving[s.key]
                    // 从已提交给 GPU 的最后里程接续，不因新一帧到达就先跳过尚未画出的那一步。
                    let visible: SIMD2<Float>
                    if let tail = previousTail { visible = tail.position }
                    else if let oldPath { visible = oldPath.sample(atDist: oldPath.localDist).pos }
                    else if let ring = trajectories[s.key] { visible = sampleTrajectory(ring, at: evalTNow).pos }
                    else { visible = target }
                    if let previousTail, previousTail.target == target {
                        nextArrivals[s.key] = previousTail
                    } else {
                        nextArrivals[s.key] = PathMotionState.Arrival(path: oldPath, visible: visible, target: target,
                                                                      scale: camera.scale, now: now,
                                                                      manualStep: simDaysPerSecond <= 0.001)
                    }
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = visible; to[s.key] = target
                    if justReformed && previousTail == nil && oldPath == nil && visible == target { fading.insert(s.key) }
                    continue
                }
                if var ring = trajectories[s.key], let last = ring.last {
                    let d = target - last.pos
                    let dist = (d.x * d.x + d.y * d.y).squareRoot()
                    if !dist.isFinite {
                        ring = [TrajectorySample(t: now, pos: target)]
                    } else if dist > 120 && s.unit != "Merchant" {
                        let visible = sampleTrajectory(ring, at: evalTNow).pos
                        ring = [TrajectorySample(t: evalTNow, pos: visible), TrajectorySample(t: now, pos: target)]
                    } else if dist > 120 {
                        ring = [TrajectorySample(t: now, pos: target)]
                    } else if dist < 0.0001 && s.unit != "Merchant" {
                        // 重复发布静止坐标不能把尚未播放的最后一段挤出环形缓冲。
                        if evalTNow >= last.t { ring = [last] }
                    } else {
                        // 仅追加时间严格递增的新样本；若停驻超长后突然起步，插入起跑锚点消除瞬移
                        if dist > 0.002 && (now - last.t) > max(0.28, renderDelay * 2.2) {
                            ring = [TrajectorySample(t: evalTNow, pos: last.pos), TrajectorySample(t: now, pos: target)]
                        } else {
                            if now <= last.t {
                                ring[ring.count - 1] = TrajectorySample(t: last.t + 0.001, pos: target)
                            } else {
                                ring.append(TrajectorySample(t: now, pos: target))
                                if ring.count > 4 { ring.removeFirst(ring.count - 4) }
                            }
                        }
                    }
                    nextTraj[s.key] = ring
                    from[s.key] = last.pos; to[s.key] = target
                } else {
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = target; to[s.key] = target
                    // 商船、港口与舰队不触发淡入闪烁，避免航线切换或倍速跳帧时船只频闪
                    if !armySprites.isEmpty && !disembarking.contains(s.key) && s.unit != "Merchant" && s.unit != "Port" && s.unit != "Fleet" {
                        fading.insert(s.key)
                    }
                }
            }

            // v18.0.0 彻底消除军队「重影」：高速推演（simDaysPerSecond > 20）、合并整编或非交战离场绝不生成残影副本，
            // 仅低倍速下真正战殁（fighting）部队才留短促 0.18s 消散（最多 12 个）！
            var gone = [ArmySprite]()
            if !snap && simDaysPerSecond <= 20.0 {
                let keys = Set(sprites.lazy.map(\.key))
                let evalT = now - renderDelay
                for s in armySprites where !s.key.isEmpty && !keys.contains(s.key) && s.fighting && s.army >= 0 && s.unit != "Merchant" && s.unit != "Port" && gone.count < 12 {
                    guard !sprites.contains(where: { $0.passenger == s.key }) else { continue }
                    var g = s
                    let p: SIMD2<Float>
                    if let tail = arriving[s.key] {
                        p = tail.position
                    } else if var oldPm = pathMotions[s.key] {
                        oldPm.advance(to: now, simDaysPerSec: simDaysPerSecond)
                        p = oldPm.sample(atDist: oldPm.localDist).pos
                    } else {
                        p = trajectories[s.key].map { sampleTrajectory($0, at: evalT).pos } ?? SIMD2(s.x, s.y)
                    }
                    g.key = "✝" + s.key; g.x = p.x; g.y = p.y; g.selected = false; g.fighting = false
                    nextTraj[g.key] = [TrajectorySample(t: now, pos: p)]
                    from[g.key] = p; to[g.key] = p; gone.append(g)
                }
            }
            // 退场军团从逐键渲染缓存同步退出，整编/战争运行多年也不会保留全部历史军标。
            if snap {
                smoothHeading.removeAll(keepingCapacity: true)
                combatOpponent.removeAll(keepingCapacity: true)
                smoothMoveBlend.removeAll(keepingCapacity: true)
                stationarySince.removeAll(keepingCapacity: true)
                smoothSpread.removeAll(keepingCapacity: true)
                stableSeeds.removeAll(keepingCapacity: true)
            } else {
                for previous in armySprites where nextTraj[previous.key] == nil {
                    smoothHeading.removeValue(forKey: previous.key)
                    combatOpponent.removeValue(forKey: previous.key)
                    smoothMoveBlend.removeValue(forKey: previous.key)
                    stationarySince.removeValue(forKey: previous.key)
                    stableSeeds.removeValue(forKey: previous.key)
                }
                for ghost in dying {
                    smoothHeading.removeValue(forKey: ghost.key)
                    smoothMoveBlend.removeValue(forKey: ghost.key)
                    stableSeeds.removeValue(forKey: ghost.key)
                }
            }
            awaitingContact = contacts
            arriving = snap ? [:] : nextArrivals
            pathMotions = snap ? [:] : nextPaths
            trajectories = nextTraj
            dying = gone
            legFrom = from; legTo = to; fresh = fading
            legStart = now; legLength = newLength
            // 动画保活窗口覆盖 Render-Behind 延迟 + 平滑收尾缓冲，CADisplayLink 不再中途误关重开！
            activeUntilTime = snap ? now : (now + renderDelay + max(0.22, newLength))
            armySprites = sprites
            badgeCacheDirty = true
            armySpritesRevision &+= 1
            cachedPlacedSprites.removeAll(keepingCapacity: true)
            cachedPlacedSpritesTime = -1
            chasing = !snap || hasActivePathMotions
            if deferArmyFrame && arriving.isEmpty && awaitingContact.isEmpty && dying.isEmpty {
                // 轨迹、时间戳与查询缓存已在上面更新。GPU 忙或没有 drawable 时保留最新一帧。
                armyFramePending = true
            } else {
                rebuildArmies(at: now)
            }
        }
        if points != routePoints {
            routePoints = points
            var mesh = ColoredMesh()
            let ink = RGB(0.55, 0.12, 0.08)
            for (a, b) in zip(points, points.dropFirst()) { mesh.segment(a.x, a.y, b.x, b.y, width: 1.1, ink, alpha: 0.85) }
            route = buffer(mesh.vertices, stride: 6)
        }
    }

    /// v20.0.0（M1-03）64B 16 字节对齐 GPU Instanced 军牌实例结构（每军团仅上传 1 实例而非 6 顶点 384B，CPU→GPU 带宽与写入量直降 6×！）。
    private struct SpriteInstance {
        var centerShift: SIMD4<Float> // xy = world center, zw = screen shift (in sprite units)
        var tint: SIMD4<Float>        // rgb = tint color, w = fade/state flag
        var dirAnim: SIMD4<Float>     // xy = normalized heading, z = moveBlend, w = stable phase seed
        var sizePad: SIMD4<Float>     // x = base icon size, y = stern wake
    }

    private let armyRoleBuffers = SpriteBatchStore<SpriteInstance>()
    // Apply the local street once, after evaluating the actual order but before
    // separation, ink, selection, badges and GPU instances consume the point.
    private func projectCityMarches(_ sprites: [ArmySprite], now: Double, dt: Double, playing: Bool) {
        let reduced = UIAccessibility.isReduceMotionEnabled
        formationBasis = camera.basis
        nextCityMarches.removeAll(keepingCapacity: true)
        gateAnimating = false
        for (i, a) in sprites.enumerated() where a.army >= 0 && !a.key.isEmpty &&
            !a.retreating && !a.embarked && !a.crossing && !a.reorganizing && !scratchGhosts.contains(a.key) {
            let prior = cityMarches[a.key]
            guard a.cityGate != nil || prior != nil,
                  var walk = SettlementMarch.project(previous: prior, sites: marchSites, nation: a.nation,
                    province: a.cityProvince, gate: a.cityGate, travel: a.travel, raw: scratchEvalPos[i],
                    waypoints: a.pathPoints, closingTail: arriving[a.key] != nil, now: now, playing: playing,
                    reduced: reduced || (!playing && a.travel == "arrived" && prior?.pending != true), fighting: a.fighting)
            else { continue }
            if let routes = visibleRoutes, a.travel == "moving", !walk.exiting,
               let gate = a.cityGate, a.cityProvince == walk.province {
                // A rejected shore crossing or ambiguous edge must not snap
                // a moving army to a gate on the other side of the water.
                let point = routes.position(city: walk.city, gate: gate, confirmed: SIMD2(a.x,a.y),
                                            display: scratchEvalPos[i], camera: camera)
                walk.followApproach(point ?? scratchEvalPos[i])
            }
            nextCityMarches[a.key] = walk
            gateAnimating = gateAnimating || walk.pending
            let delta = walk.position - (prior?.position ?? walk.position)
            scratchEvalPos[i] = walk.position
            scratchEvalVel[i] = delta / Float(dt)
            scratchEvalMoving[i] = delta.x * delta.x + delta.y * delta.y > 1e-8
        }
        swap(&cityMarches, &nextCityMarches)
        cachedPlacedSpritesTime = -1
    }

    private func rebuildArmies(at frameNow: CFTimeInterval = CACurrentMediaTime()) {
        armyFramePending = false
        marchInk.beginContacts()
        defer { if marchInk.active { projectCombatInk() } }
        let tArmies = CACurrentMediaTime()
        defer { PerfLog.stages.record(.armies, ms: (CACurrentMediaTime() - tArmies) * 1000) }
        // 没有退场动画时直接读取当前精灵数组，不在每一帧逐个复制。
        let sprites: [ArmySprite]
        if dying.isEmpty {
            sprites = armySprites
            if !scratchSprites.isEmpty { scratchSprites.removeAll(keepingCapacity: true) }
        } else {
            scratchSprites.removeAll(keepingCapacity: true)
            scratchSprites.reserveCapacity(armySprites.count + dying.count)
            scratchSprites.append(contentsOf: armySprites)
            scratchSprites.append(contentsOf: dying)
            sprites = scratchSprites
        }
        if !scratchGhosts.isEmpty { scratchGhosts.removeAll(keepingCapacity: true) }
        for g in dying { scratchGhosts.insert(g.key) }
        let ghosts = scratchGhosts
        let baseSize: Double = 2.56 * 0.84 * 0.35 * (1600.0 / 240.0) * 0.6
        let iconSize = Float(baseSize)
        let dt = lastEvalFrameTime > 0 ? min(0.05, max(0.001, frameNow - lastEvalFrameTime)) : (1.0 / 120.0)
        lastEvalFrameTime = frameNow
        let dampFactor = Float(1.0 - exp(-dt * 12.0))
        let evalT = frameNow - renderDelay

        // 双向限斜率流速平滑：单日推演偶发尖刺不再引起全图军队集体急刹再猛冲。
        let rawRate = (simDaysPerSecond.isFinite && simDaysPerSecond > 0) ? simDaysPerSecond : 0.0
        if rawRate <= 0.001 {
            let brake = min(1.0, dt * 18.0)
            smoothedSimDaysPerSecond += (0.0 - smoothedSimDaysPerSecond) * brake
            if smoothedSimDaysPerSecond < 0.005 { smoothedSimDaysPerSecond = 0.0 }
        } else if smoothedSimDaysPerSecond <= 0.01 {
            smoothedSimDaysPerSecond = rawRate
        } else {
            let clampedTarget = min(max(rawRate, smoothedSimDaysPerSecond * 0.58), max(smoothedSimDaysPerSecond * 1.55, 1.5))
            let blend = min(1.0, dt * 8.0)
            smoothedSimDaysPerSecond += (clampedTarget - smoothedSimDaysPerSecond) * blend
        }
        let simRate = smoothedSimDaysPerSecond

        let showWake = rawRate > 0.001 && display.reducedMapFX != true && display.ambientMapFX != false &&
            display.mapDetail != false && !Energy.hot && !UIAccessibility.isReduceMotionEnabled && unitTextures["0stern"] != nil
        for key in fieldOrder { fieldBatches[key]?.removeAll(keepingCapacity: true) }
        fieldOrder.removeAll(keepingCapacity: true)
        studyMiniatureCounts.removeAll(keepingCapacity: true)
        studyMiniatureTotal = 0
        var modelWeight: Float = 0
        armyRoleBuffers.begin()
        func quad(_ role: String, _ at: SIMD2<Float>, _ c: RGB, _ fade: Float, _ size: Float, _ dir: SIMD2<Float>, _ sx: Float, _ sy: Float, _ moveBlend: Float, _ seed: Float) {
            let inst = SpriteInstance(
                centerShift: SIMD4(at.x, at.y, sx, sy),
                tint: SIMD4(c.r, c.g, c.b, fade),
                dirAnim: SIMD4(dir.x, dir.y, role == "Port" ? -1 : moveBlend, seed),
                sizePad: SIMD4(size, role == "0stern" ? 1 : 0, modelWeight, (role == "0stern" || role == "0fleetwake") ? 0 : 1)
            )
            armyRoleBuffers.append(inst, role: role)
        }

        // 1. 逐军评估（复用实例级 Scratch 数组，120Hz 零每帧堆分配）
        scratchEvalPos.removeAll(keepingCapacity: true)
        scratchEvalVel.removeAll(keepingCapacity: true)
        scratchEvalMoving.removeAll(keepingCapacity: true)
        if scratchEvalPos.capacity < sprites.count {
            scratchEvalPos.reserveCapacity(sprites.count)
            scratchEvalVel.reserveCapacity(sprites.count)
            scratchEvalMoving.reserveCapacity(sprites.count)
        }
        for a in sprites {
            if var tail = arriving[a.key] {
                let previous = tail.position
                let interval = max(0.001, min(1.0 / 30, frameNow - tail.lastFrame))
                tail.advance(to: frameNow, playing: rawRate > 0.001)
                let point = tail.position
                let delta = point - previous
                scratchEvalPos.append(point)
                scratchEvalVel.append(delta / Float(interval))
                scratchEvalMoving.append(delta.x * delta.x + delta.y * delta.y > 1e-8)
                if tail.done { arriving.removeValue(forKey: a.key) }
                else { arriving[a.key] = tail }
            } else if !a.key.isEmpty, var pm = pathMotions[a.key] {
                pm.advance(to: frameNow, simDaysPerSec: simRate)
                pathMotions[a.key] = pm
                let sampled = pm.sample(atDist: pm.localDist)
                let phase = MotionSmoothingV178.WeakNetMotion.deadReckonVelocityScale(silenceSec: max(0, frameNow - pm.lastServerTime))
                let baseVel = pm.speedPerSimDay * Float(max(0, simRate) * phase)
                let moving = simRate > 0.001 && !sampled.reachedEnd && baseVel > 0.01
                scratchEvalPos.append(sampled.pos)
                scratchEvalVel.append(moving ? sampled.tangent * baseVel : .zero)
                scratchEvalMoving.append(moving)
            } else if let ring = trajectories[a.key] {
                let s = sampleTrajectory(ring, at: evalT)
                scratchEvalPos.append(s.pos)
                scratchEvalVel.append(s.vel)
                scratchEvalMoving.append(s.moving)
            } else {
                scratchEvalPos.append(SIMD2(a.x, a.y))
                scratchEvalVel.append(.zero)
                scratchEvalMoving.append(false)
            }
        }
        if !marchSites.isEmpty || !cityMarches.isEmpty {
            projectCityMarches(sprites, now: frameNow, dt: dt, playing: rawRate > 0.001)
        }
        let evaluatedPos = scratchEvalPos
        let evaluatedVel = scratchEvalVel
        let evaluatedMoving = scratchEvalMoving
        // v16.4.0：世界空间视锥裁剪（大军团近景缩放时跳过屏幕外 60%–85% 无效顶点构建与显存上传）
        let useFrustumCull = sprites.count > 64 && lastViewportSize.width > 1 && lastViewportSize.height > 1
        let cullRect = useFrustumCull ? currentVisibleWorldRect(paddingMultiplier: 1.55) : .null
        culledWorldRect = cullRect
        let cullMinX = Float(cullRect.minX), cullMaxX = Float(cullRect.maxX)
        let cullMinY = Float(cullRect.minY), cullMaxY = Float(cullRect.maxY)

        compactArmies = usesCompactArmies

        // 2. 平滑阻尼散开偏移 + 稳定锚槽（v39.3.7 扁平侵入式链表分桶，彻底消除 120Hz 每帧数百次小数组堆分配）
        scratchTargetSpread.removeAll(keepingCapacity: true)
        do {
            let cell = max(0.001, iconSize * iconScale * 0.6)
            scratchClusterHead.removeAll(keepingCapacity: true)
            if scratchClusterNext.count < sprites.count {
                scratchClusterNext = [Int](repeating: -1, count: sprites.count)
            } else {
                for i in 0..<sprites.count { scratchClusterNext[i] = -1 }
            }
            for (i, a) in sprites.enumerated() where a.army > -100_000 && !ghosts.contains(a.key) {
                let e = evaluatedPos[i]
                guard e.x.isFinite && e.y.isFinite else { continue }
                if !cullRect.isNull && !a.selected &&
                    (e.x < cullMinX || e.x > cullMaxX || e.y < cullMinY || e.y > cullMaxY) { continue }
                if evaluatedMoving[i] {
                    stationarySince.removeValue(forKey: a.key)
                } else {
                    let since = stationarySince[a.key] ?? frameNow
                    if stationarySince[a.key] == nil { stationarySince[a.key] = frameNow }
                    if !a.crossing && frameNow - since < 0.22 && simRate > 0.01 && !compactArmies { continue }
                }
                let gx = Int32(max(-1_000_000, min(1_000_000, (e.x / cell).rounded())))
                let gy = Int32(max(-1_000_000, min(1_000_000, (e.y / cell).rounded())))
                let ck = (Int64(gx) << 32) ^ Int64(UInt32(bitPattern: gy))
                scratchClusterNext[i] = scratchClusterHead[ck] ?? -1
                scratchClusterHead[ck] = i
            }
            for head in scratchClusterHead.values {
                scratchClusterScratch.removeAll(keepingCapacity: true)
                var cur = head
                while cur >= 0 {
                    scratchClusterScratch.append(cur)
                    cur = scratchClusterNext[cur]
                }
                if scratchClusterScratch.count > 1 {
                    scratchClusterScratch.sort { sprites[$0].key < sprites[$1].key }
                    for (index, i) in scratchClusterScratch.enumerated() where index > 0 {
                        scratchTargetSpread[sprites[i].key] = ArmyMapLOD.offset(index)
                    }
                }
            }
        }
        // Leave the hull at its true berth. The gangway follows the projected
        // coast direction, even after a rotation or a change in tabletop pitch.
        if !gangways.isEmpty {
            gangwayBasis = camera.basis
            gangwayScale = camera.scale
            let points = Self.iconPoints(camera.scale, iconScale: Double(iconScale))
            for (i, a) in sprites.enumerated() where a.crossing {
                if let transfer = gangways[a.key] {
                    scratchTargetSpread[a.key] = transfer.offset(at: evaluatedPos[i], camera: camera,
                                                               size: a.selected ? points * 1.3 : points)
                } else if a.unit == "Fleet" {
                    scratchTargetSpread.removeValue(forKey: a.key)
                }
            }
        }
        scratchNextSpread.removeAll(keepingCapacity: true)
        for a in sprites where a.army > -100_000 && !ghosts.contains(a.key) {
            let tgt = scratchTargetSpread[a.key] ?? .zero
            let cur = smoothSpread[a.key] ?? tgt
            let blended = a.crossing ? tgt : cur + (tgt - cur) * dampFactor
            if (blended.x * blended.x + blended.y * blended.y) > 1e-5 {
                scratchNextSpread[a.key] = blended
            }
        }
        swap(&smoothSpread, &scratchNextSpread)
        let nextSpread = smoothSpread
        self.spread = nextSpread

        lastEvaluatedSprites.removeAll(keepingCapacity: true)
        lastEvaluatedSprites.reserveCapacity(sprites.count)
        let drawingInk = allowsMarchInk
        let calmCombat = display.reducedMapFX == true || UIAccessibility.isReduceMotionEnabled
        let inkScale = Float(max(0.001, camera.scale))

        for (idx, a) in sprites.enumerated() {
            let isGhost = ghosts.contains(a.key)
            let prior = combatOpponent.isEmpty ? nil : combatOpponent[a.key]
            let ready = a.facing?.ready(preferred: prior) { arriving[$0] != nil }
            let engaged = a.fighting && !isGhost && arriving[a.key] == nil && (a.facing == nil || ready != nil)
            let opponent = engaged ? ready?.opponent : nil
            if prior != opponent { combatOpponent[a.key] = opponent }
            let bloom = engaged && awaitingContact.remove(a.key) != nil
            if drawingInk && engaged && a.army > -100_000, let facing = a.facing {
                facing.forEachReady(excluding: { arriving[$0] != nil }) { contact in
                    marchInk.track(a.key, against: contact.opponent, at: contact.midpoint, onset: bloom)
                }
            }
            let fade: Float = isGhost ? -2 - Float(min(0.85, max(0, (deathDelays[String(a.key.dropFirst())] ?? 0) / max(0.05, legLength)))) : fresh.contains(a.key) ? -1 : engaged && !calmCombat ? 2 : a.retreating ? 0.55 : a.army <= -100_000 ? 0.99 : 1
            let c = a.selected ? RGB(1, 0.93, 0.55) : nationColors.indices.contains(a.nation) ? nationColors[a.nation] : RGB(1, 1, 1)
            let role = UnitArt.role(a.unit)
            let at = evaluatedPos[idx]
            if !cullRect.isNull && !a.selected {
                if at.x < cullMinX || at.x > cullMaxX || at.y < cullMinY || at.y > cullMaxY { continue }
            }
            let o: SIMD2<Float> = nextSpread[a.key] ?? .zero
            let vel = evaluatedVel[idx]
            let speed = (vel.x * vel.x + vel.y * vel.y).squareRoot()
            var dir = smoothHeading[a.key] ?? SIMD2(1, 0)
            if engaged, let facing = ready {
                dir = BattleFronts.combatTurn(from: smoothHeading[a.key], to: facing.direction,
                                              elapsed: dt, immediate: calmCombat || rawRate <= 0.001)
                if dir != facing.direction { armyFramePending = true }
                smoothHeading[a.key] = dir
            } else if speed > 0.15 {
                let targetDir = vel / speed
                // Linear blending of opposite headings keeps a flag facing
                // backwards indefinitely on high refresh rate displays.
                let step: Float = calmCombat || rawRate <= 0.001 ? 1 : min(1, dampFactor * 1.15)
                dir = BattleFronts.turn(from: smoothHeading[a.key], to: targetDir, step: step)
                smoothHeading[a.key] = dir
            } else if !isGhost && a.army >= 0 && smoothHeading[a.key] == nil {
                // A stationary flag also has a visible bearing before its first fight.
                smoothHeading[a.key] = dir
            }
            let targetBlend: Float = (evaluatedMoving[idx] && !isGhost) ? min(1.0, speed / 2.2) : 0.0
            let prevBlend = smoothMoveBlend[a.key] ?? targetBlend
            let moveBlend = prevBlend + (targetBlend - prevBlend) * dampFactor
            smoothMoveBlend[a.key] = moveBlend
            let seed = stableSeed(for: a.key)

            if !isGhost {
                lastEvaluatedSprites.append((idx, a, at, o))
                if drawingInk && a.army > -100_000 && (a.selected || a.manual || bloom || arriving[a.key] != nil) {
                    let tail = arriving[a.key] != nil && marchInk.trails[a.key] != nil
                    marchInk.sample(a.key, point: at, now: combatClock.phase, scale: inkScale,
                                    moving: evaluatedMoving[idx], controlled: a.selected || a.manual || tail,
                                    contact: bloom && a.facing == nil)
                }
            }

            let size = iconSize * iconScale * (a.unit == "Port" ? 0.7 : a.unit == "Merchant" ? 0.75 : 1) * (a.selected ? 1.3 : 1)
            let resolvedRole: String = (a.embarked || a.unit == "Transport") ? "Transport" : role
            let isNavalPiece = (resolvedRole == "Fleet" || resolvedRole == "Transport")

            modelWeight = 0
            if a.banner > 0 {
                let k: Float = 0.62
                quad("banner", at, a.banner == 2 ? RGB(0.95, 0.76, 0.24) : RGB(0.78, 0.20, 0.14), fade, size * k, dir, (0.52 + o.x) / k, (-0.42 + o.y) / k, moveBlend, seed)
            }
            if isNavalPiece && showWake && !isGhost && a.travel == "moving" && evaluatedMoving[idx] &&
                speed > 0.05 && moveBlend > 0.015 {
                let k: Float = 1.35
                quad("0stern", at, RGB(0.90, 0.98, 0.95), 1, size * k, vel / speed, o.x / k, o.y / k, moveBlend, seed)
            }
            var figurine: FieldMiniatures.Key?
            if drawFigures && !isGhost && (role != "Port" || display.cityIcons) {
                let province = role == "Port" ? -100_000 - a.army : -1
                let fallback = map.meta.nations.indices.contains(a.nation) ? map.meta.nations[a.nation].culture : ""
                let style = openingStyles.indices.contains(province) ? openingStyles[province]
                    : SettlementLayout.style(for: a.culture.isEmpty ? fallback : a.culture)
                let modelRole = a.unit == "Fleet" && a.passenger != nil ? "Transport" : resolvedRole
                let key = FieldMiniatures.choose(style:style, era:fieldEra, role:modelRole,
                                                 unit:a.unit, landing:pierOffsets[at] != nil)
                if fieldAtlas?.ranges[key] != nil {
                    figurine = key
                    modelWeight = 1
                    if fieldBatches[key]?.isEmpty != false { fieldOrder.append(key) }
                }
            }
            if isNavalPiece, unitTextures["0fleetwake"] != nil {
                quad("0fleetwake", at, RGB(0.95, 0.98, 1.0), fade, size * 1.24, dir, o.x / 1.24, (0.22 + o.y) / 1.24, moveBlend, seed)
            }
            let token = !isNavalPiece && role != "Port" && role != "Merchant" && a.army > -100_000 && unitTextures["0plate"] != nil
            if token {
                quad("0plate", at, c, fade, size * 0.98, dir, o.x / 0.98, (0.14 + o.y) / 0.98, moveBlend, seed)
            }
            let piece: RGB = token
                ? RGB(0.86 + c.r * 0.14, 0.86 + c.g * 0.14, 0.86 + c.b * 0.14)
                : (isNavalPiece ? RGB(min(1, c.r * 1.10 + 0.12), min(1, c.g * 1.10 + 0.12), min(1, c.b * 1.10 + 0.12)) : c)
            let n = role == "Port" || a.army <= -100_000 || (compactArmies && !a.selected) ? 1 : max(1, min(3, a.tier))
            let layout: [(Float, Float, Float)] = {
                if let walk = cityMarches[a.key], walk.progress < 1, let site = marchSites[walk.province] {
                    // Retain every representative but close ranks at the arch.
                    let d = walk.trailingDirection(site: site, camera: camera)
                    if n == 1 { return [(0,0,0.86)] }
                    if n == 2 { return [(d.x*0.30,d.y*0.30,0.54),(0,0,0.80)] }
                    return [(d.x*0.49,d.y*0.49,0.44),(d.x*0.26,d.y*0.26,0.60),(0,0,0.80)]
                }
                if isNavalPiece {
                    return n == 1 ? [(0, 0, 1.08)]
                        : n == 2 ? [(-0.32, -0.14, 0.78), (0.10, 0.04, 1.08)]
                        : [(-0.38, -0.10, 0.74), (0.38, -0.10, 0.74), (0, 0.06, 1.10)]
                }
                return n == 1 ? [(0, -0.06, 1)] : n == 2 ? [(0.26, -0.16, 0.74), (0, -0.04, 1)]
                    : [(-0.28, -0.16, 0.70), (0.28, -0.16, 0.70), (0, -0.04, 1)]
            }()
            // Partition only render placements. The sprite list, real unit IDs,
            // tap targets, marching position and the count of figures never change.
            let studyKind: StudyKind? = {
                guard let key = figurine, a.army >= 0, !a.crossing,
                      let kind = StudyKind.miniature(for: key, unit: a.unit, era: fieldEra) else { return nil }
                let existing = studyMiniatureCounts[key]?.count ?? 0
                guard existing + layout.count <= StudyKind.maxFigures,
                      studyMiniatureTotal + layout.count <= StudyKind.maxTotalFigures else { return nil }
                return kind
            }()
            for (i, (dx, dy, k)) in layout.enumerated() {
                if let key = figurine {
                    let port = role == "Port"
                    let shift = port ? (pierOffsets[at] ?? .zero) : SIMD2(dx + o.x,dy + o.y)
                    let axis: SIMD2<Float>
                    if port, hypot(shift.x, shift.y) > 0.0001 { axis = shift / hypot(shift.x, shift.y) }
                    else { axis = dir }
                    // The same evaluated position and screen separation used by tap and box selection.
                    // A port uses the verified wet-leg offset instead of displacing its route anchor.
                    let extra: Float = port ? 1.54 : (key.kind.water ? 0.88 : 1.18)
                    let model = PalaceAssets.Placement(scene: SIMD4(at.x,at.y,c.b,size),
                        basis: SIMD4(axis.x,axis.y,c.r,c.g), offset: SIMD4(shift.x,shift.y,k*extra,port ? -2 : -1))
                    fieldBatches[key, default: []].append(model)
                    if let kind = studyKind {
                        let current = studyMiniatureCounts[key]?.count ?? 0
                        let last = fieldBatches[key, default: []].count - 1
                        fieldBatches[key, default: []].swapAt(current, last)
                        studyMiniatureCounts[key] = (kind, current + 1)
                        studyMiniatureTotal += 1
                    }
                }
                let shade: Float = i < layout.count - 1 && n > 1 ? 0.90 : 1
                quad(resolvedRole, at, RGB(piece.r * shade, piece.g * shade, piece.b * shade), fade, size * k, dir, (dx + o.x) / k, (dy + o.y) / k, moveBlend, seed)
            }
        }
        units.removeAll(keepingCapacity: true)
        for batch in armyRoleBuffers.ordered {
            let role = batch.role
            guard !batch.data.isEmpty, let texture = unitTextures[role] else { continue }
            let data = batch.data
            let byteLen = data.count * MemoryLayout<SpriteInstance>.stride
            let pool: MapBufferPool
            if let current = unitBufferPool[role] { pool = current }
            else { pool = MapBufferPool(); unitBufferPool[role] = pool }
            let uploaded = pool.write(device: device, length: byteLen, capacity: max(256, byteLen * 3 / 2)) { buffer in
                data.withUnsafeBytes { raw in
                    if let base = raw.baseAddress { memcpy(buffer.contents(), base, byteLen) }
                }
            }
            guard let buffer = uploaded else { continue }
            units.append((texture: texture, buffer: buffer, count: data.count, pool: pool))
        }
    }
    private var unitBufferPool: [String: MapBufferPool] = [:]
    private var mipmapFollowUpScheduled = false

    var showArmies = true
    var iconScale: Float = 1 { didSet { if iconScale != oldValue { rebuildArmies() } } }
    static var prepared: MapLayers.Prepared?

    private var allowsSnowMelt: Bool {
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

    private func clearWeatherField() {
        weatherRevision &+= 1
        groundSnow = GroundSnow()
        snowTexture = nil
        weatherPending = []
        weatherTexture = nil
        stormBounds = .null
        weatherClock = WeatherClock()
    }

    func setWeatherZones(_ zones: [WeatherField.Zone]) {
        weatherRevision &+= 1
        weatherPending = zones
        if zones.isEmpty {
            // Stop the sky immediately. Only ground pixels retain a trace.
            weatherTexture = nil
            stormBounds = .null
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
                self.stormBounds = .null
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
                        self.stormBounds = field.storms
                    }
                }
                self.onOutlines?()
            }
        }
    }

    private func buffer(_ data: [Float], stride: Int) -> (MTLBuffer, Int)? {
        guard stride > 0, !data.isEmpty, let b = device.makeBuffer(bytes: data, length: data.count * 4, options: .storageModeShared) else { return nil }
        return (b, data.count / stride)
    }

    func setAppearance(mode: MapMode, highlight: Int?, tint: [Int: RGB] = [:], fills: [RGB]? = nil, view: String = "") {
        guard mode != self.mode || highlight != self.highlight || tint != self.tint || fills != self.fills || view != viewKey else { return }
        let data = mode == self.mode && highlight == self.highlight && tint == self.tint && view == viewKey && fills != nil && self.fills != nil
        // v26.0.0：仅变更州高亮或国家外交着色（tint）属于同视图轻量叠加，绝不触发整图 washViewChanged 撕裂与重绘卡顿！
        let overlayOnly = mode == self.mode && fills == self.fills && view == viewKey
        self.mode = mode; self.highlight = highlight; self.tint = tint; self.fills = fills; viewKey = view
        rebuildAppearance(fade: data, viewSwitch: !data && !overlayOnly)
    }
    private var washViewSwitch = false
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

    func draw(in view: MTKView) {
        let tDrawStart = CACurrentMediaTime()
        defer { PerfLog.stages.record(.draw, ms: (CACurrentMediaTime() - tDrawStart) * 1000) }
        guard !released else { return }
        let size = view.bounds.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        lastViewportSize = size
        let tWait = CACurrentMediaTime()
        // 三帧均未完成时只保留最新的镜头与部队状态。不要阻塞主线程 32 ms 后继续提交第四帧。
        guard inFlightSemaphore.wait(timeout: .now()) == .success else {
            PerfLog.stages.recordGPUBackpressure()
            if !redrawPending {
                redrawPending = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self, weak view] in
                    guard let self, self.redrawPending else { return }
                    self.redrawPending = false
                    if !self.released, view?.window != nil { view?.setNeedsDisplay() }
                }
            }
            return
        }
        redrawPending = false
        var submitted = false
        defer { if !submitted { inFlightSemaphore.signal() } }
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let buffer = queue.makeCommandBuffer() else { return }
        PerfLog.stages.record(.gpuWait, ms: (CACurrentMediaTime() - tWait) * 1000)
        buffer.addCompletedHandler { [semaphore = inFlightSemaphore] _ in semaphore.signal() }
        let now = CACurrentMediaTime()
        if let pinned = pinnedFrameTime, pinned.isFinite, abs(now - pinned) < 0.05 {
            frameTime = pinned
        } else {
            frameTime = now
        }
        pinnedFrameTime = nil
        combatClock.tick(frameTime, moving: simDaysPerSecond > 0.001)
        if gpuAirCount > 0 { flights.tick(frameTime, playing: simDaysPerSecond > 0.001) }
        let probe = Self.frameProbe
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
            iconZoom: Float(Self.iconZoom(camera.scale)),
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
        // The sea uses RGB only. Keep the CPU/Metal uniform layout unchanged.
        let allowCover = waterDetail && wantsTerrainCover && fills == nil &&
            (isTerrainMode || (mode == .political && viewKey.isEmpty))
        if allowCover && deferredTerrainCover { bakeProceduralReliefAsync(for: map) }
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
        u.weatherState = SIMD4(showSky && weatherTexture != nil ? 1 : 0,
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
        // Match the draw list before projecting the army or performing picks.
        if camera.scale > 13, !cities.isEmpty, let roads = settlementLayout?.roads {
            if cities != roadSites {
                let visible = SettlementRoutes(cities, roads: roads, previous: visibleRoutes)
                visibleRoutes = visible
                let mesh = visible.mesh(for: cities)
                if !mesh.isEmpty {
                    let byteLen = mesh.count * MemoryLayout<Float>.stride
                    if approachBufferPool.write(device: device, length: byteLen, capacity: max(4096, byteLen * 3 / 2), { buf in
                        mesh.withUnsafeBytes { raw in
                            if let base = raw.baseAddress { memcpy(buf.contents(), base, byteLen) }
                        }
                    }) != nil {
                        approachVertexCount = mesh.count / 7
                    } else {
                        approachVertexCount = 0
                    }
                } else {
                    approachVertexCount = 0
                }
                roadSites = cities
                armyFramePending = !armySprites.isEmpty || armyFramePending
            }
        } else if visibleRoutes != nil {
            visibleRoutes = nil
            approachVertexCount = 0
            roadSites.removeAll(keepingCapacity: true)
            armyFramePending = !armySprites.isEmpty || armyFramePending
        }
        let showRidges = (display.mapDetail ?? true) && display.tabletop != false && camera.scale > 8
            && canDrawLand && palaceAssets != nil && landDepthState != nil && seaDepthState != nil
        if showRidges { prepareRidges() }
        drewSummit = false
        updateFieldDetail(enabled: showArmies && !armySprites.isEmpty && display.tabletop != false &&
            canDrawLand && reveal >= 1 && camera.pitch > 0.02 && camera.scale > 10 &&
            palaceAssets != nil && landDepthState != nil && seaDepthState != nil && noDepthState != nil)
        studies.beginFrame(scale:camera.scale,enabled:canDrawLand && display.tabletop != false &&
            display.mapDetail != false && reveal >= 1 && camera.pitch > 0.02)
        let closeToPier = camera.scale >= 13
        if pierPinsDirty || pierMagnified != closeToPier || (closeToPier && cities != drawnSettlements) {
            pierMagnified = closeToPier
            alignPierPins(closeToPier ? cities : [])
            if drawFigures { armyFramePending = true }
        }
        if precinctDirty || cities != drawnSettlements ||
            (!precinctIndex.isEmpty && !cities.isEmpty && abs(camera.scale - lastPrecinctScale) >= 0.25) {
            lastPrecinctScale = camera.scale
            updatePrecinctPins(cities)
        }
        if cities != drawnSettlements {
            marchSites.removeAll(keepingCapacity: true)
            for site in cities where settlementLayout?.firstCity[site.province] == site.city {
                marchSites[site.province] = site
            }
            if !armySprites.isEmpty { armyFramePending = true }
            if cities.isEmpty {
                drawnSettlements = []
                metalLabels?.palaceCenter = nil
                metalLabels?.setSettlementModels([])
            }
        }

        // v14.0.0/v16.4.0：每帧动画态按 VSync 实时推进 120Hz 路径航位推演/单调三次 Hermite；若平移动态移出视锥裁剪安全区亦立即补齐可见军团！
        if showArmies && !armySprites.isEmpty {
            if !cityMarches.isEmpty && formationBasis != camera.basis { armyFramePending = true }
            if !gangways.isEmpty && (gangwayBasis != camera.basis || gangwayScale != camera.scale) {
                armyFramePending = true
            }
            let needsFrustumRefill: Bool = {
                guard !culledWorldRect.isNull else { return false }
                let vis = currentVisibleWorldRect(paddingMultiplier: 1.0)
                return !vis.isNull && !culledWorldRect.contains(vis)
            }()
            // advanceChase 已按当前帧统一计算路径是否仍在推进，无需再次扫描 pathMotions。
            if armyFramePending || chasing || !dying.isEmpty || needsFrustumRefill || usesCompactArmies != compactArmies {
                // 手势帧的时间可能早于刚收到的数据。即使动画已经结束，仍须提交最后一次变更。
                rebuildArmies(at: armyFramePending ? max(legStart, frameTime) : frameTime)
            }
        }
        metalLabels?.flushMipmapsIfNeeded(commandBuffer: buffer, now: frameTime)

        // 深度缓冲纯片上 SRAM 暂态使用（.dontCare 零 DRAM 带宽写回）
        pass.depthAttachment.clearDepth = 1.0
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        if let noDepthState { encoder.setDepthStencilState(noDepthState) }

        // 只有露出画心外缘时才绘制背景。
        if deskVisible {
            encoder.setScissorRect(fullScissor)
            encoder.setRenderPipelineState(deskPipeline)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }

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
        func colored(_ layer: (buffer: MTLBuffer, count: Int)?, alpha: Float = 1) {
            guard let layer, layer.count > 0, alpha > 0 else { return }
            u.alpha = alpha
            encoder.setRenderPipelineState(coloredPipeline)
            encoder.setVertexBuffer(layer.buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.count)
            u.alpha = 1
        }
        func cartographicStrokes(_ layer: (buffer: MTLBuffer, count: Int)?, start: Int = 0,
                                  alpha: Float, cap: Float) {
            guard let layer, start >= 0, start < layer.count, (layer.count-start).isMultiple(of:6),
                  alpha > 0 else { return }
            var strokes = u
            strokes.alpha = alpha
            strokes.pad3 = -cap
            encoder.setRenderPipelineState(coloredPipeline)
            encoder.setVertexBuffer(layer.buffer,offset:start*6*MemoryLayout<Float>.stride,index:0)
            encoder.setVertexBytes(&strokes,length:uniformLength,index:2)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:layer.count-start)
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

        if mapScissor.width > 0 && mapScissor.height > 0 {
            encoder.setScissorRect(mapScissor)
            // Shaders branch on weatherState before sampling. Bind a valid
            // fallback during initial loading and on a cloudless map.
            encoder.setFragmentTexture(weatherTexture ?? sea ?? parchment, index: 7)
            encoder.setFragmentTexture(proceduralReliefTex ?? sea ?? parchment, index: 8)
            encoder.setFragmentTexture(terrainCover?.texture ?? sea ?? parchment, index: 9)
            encoder.setFragmentTexture(snowTexture ?? sea ?? parchment, index: 10)
            let stage = reveal
            func ramp(_ from: Float) -> Float {
                let t = min(1, max(0, (stage - from) / 0.14))
                return t * t * (3 - 2 * t)
            }

            // 1 & 2. v11.0.0 Early-Z 深度零过绘顺序：
            // 常规模式（stage >= 1）先绘不透明陆地写深度 z=0，再绘海面做 depth < 1.0 硬件早剔，跳过 60–80% 陆下无效海面片元！
            // 开卷动画阶段（stage < 1）维持海面先绘、陆地渐现。

            func drawLandPass() {
                guard canDrawLand else { return }
                if stage < 1, let rb = revealBuffers(), rb.terrain.length >= minColorBytes, rb.fields.length >= minFieldBytes {
                    var r = SIMD4<Float>(Self.paper.r, Self.paper.g, Self.paper.b, stage)
                    encoder.setRenderPipelineState(revealPipeline)
                    encoder.setVertexBuffer(rb.terrain, offset: 0, index: 3)
                    encoder.setVertexBuffer(rb.fields, offset: 0, index: 4)
                    encoder.setFragmentBytes(&r, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                } else if fading, let previous = previousColors, previous.length >= minColorBytes {
                    var t = SIMD2<Float>(clock(frameTime), LandFade.duration)
                    encoder.setRenderPipelineState(fadePipeline)
                    encoder.setVertexBuffer(previous, offset: 0, index: 3)
                    prevColorBufferPool.recordRead(in: buffer)
                    encoder.setVertexBytes(&t, length: MemoryLayout<SIMD2<Float>>.stride, index: 4)
                    encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                } else {
                    if previousColors != nil { previousColors = nil }
                    encoder.setRenderPipelineState(cellPipeline)
                    encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                }
                // 未启用底图时绑定已存在的缓冲作为合法占位，着色器不会读取。
                encoder.setVertexBuffer(landscape ?? colors, offset: 0, index: 5)
                encoder.setVertexBuffer(positions, offset: 0, index: 0)
                encoder.setVertexBuffer(colors, offset: 0, index: 1)
                colorBufferPool.recordRead(in: buffer)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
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
            if stage >= 1 && canDrawLand && !activeHistoricalRegion.isEmpty && (display.mapDetail ?? true),
               let landOnlyDepthState {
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
                        encoder.setFragmentTexture(tile.texture, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                    }
                    if let noDepthState { encoder.setDepthStencilState(noDepthState) }
                    u.alpha = 1
                }
            }

            // 2.6. v39.3.7 激活 GPU Compute 3D MDOW 地形晕渲叠层（全架空/自定义/未配卫星瓦片的历史地图与地形模式通享，硬件 Early-Z 零海域溢出）
            let reliefDepth = Float(max(0.0, min(1.6, display.hillshadeDepth ?? 1.0)))
            if stage >= 1 && canDrawLand && (display.lighting ?? true) && (display.mapDetail ?? true) && reliefDepth > 0.05 && (!drewSatelliteRelief || isTerrainMode),
               let pTex = proceduralReliefTex,
               let landOnlyDepthState {
                let baseMix: Float = isTerrainMode ? (drewSatelliteRelief ? 0.34 : 0.68) : (fills == nil ? 0.42 : 0.22)
                u.alpha = min(0.92, baseMix * reliefDepth)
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
                    encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:shelf.count)
                    drewShelf = shelf.inkMask
                }
            }

            // Let the new slope cover the ink wash continuously rather than
            // cutting a hard hole in the old vegetation layer with its depth.
            if display.vegetation { colored(relief, alpha:ramp(0.44)*0.94) }
            // Relief precedes roads, rivers, borders and flags so even at a steep
            // pass their domain coordinates and the corresponding taps stay legible.
            if showRidges && stage >= 1 && camera.pitch > 0.02 && reliefDepth > 0.05 && fills == nil {
                drawRidges(encoder, uniforms:&u)
                drawLandscapePlots(encoder, uniforms:&u)
            }

            // 3. 接战留淡墨，停战收墨。只有易主才铺国色。
            if !allowsMarchInk && (marchInk.active || !awaitingContact.isEmpty) { clearMarchInk() }
            if stage >= 1 && (display.battleGround ?? true) && fills == nil {
                let t0 = CACurrentMediaTime()
                drawWashes(encoder, &u, command: buffer)
                if marchInk.active {
                    if inkProjectionCamera != camera || inkProjectionSize != size { projectCombatInk() }
                    let traits = view.traitCollection
                    let appearance = traits[GameAppearanceTrait.self]
                    marchInk.compose(now: combatClock.phase, scale: Float(max(0.001, camera.scale)),
                                     atlas: appearance == .atlas,
                                     dark: appearance.resolvesDark(systemIsDark: traits.userInterfaceStyle == .dark))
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

            // 4. 矢量图层（1 指令 colorFragment / flatFragment）
            if display.provinceLines { borderSdf(provinceLines, alpha: ramp(0.71)) }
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
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rivers.count)
                u.alpha = 1
            }
            if stage > 0.18 { colored(extraRivers, alpha: ramp(0.18)) }
            if display.seaRoutes {
                cartographicStrokes(seaLanes,alpha:ramp(0.7)*0.74,cap:2.0)
            }
            if let sFlow = strategicFlowLines, sFlow.count > 0, stage >= 0.95 {
                let flowAlpha: Float = (viewKey == "maritime" || viewKey == "economy" || viewKey == "goods") ? 0.88 : 0.42
                borderSdf(sFlow, alpha: flowAlpha)
                strategicFlowPool.recordRead(in: buffer)
            }
            if let arrows = gpuArrows, arrows.count > 0, stage >= 0.95 {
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
            let chart = display.mapDetail ?? true
            if chart { colored(ornaments, alpha: ramp(0.44)) }
            let fineFade = Float(min(1, max(0, (camera.scale - 0.46) / 0.44)))
            if chart && fineFade > 0.01, let fine = fineDetail {
                let strength = ramp(0.44)*fineFade
                colored((fine.buffer,min(postRoadStart,fine.count)), alpha:strength)
                let focus = display.tabletop == false ? 0 : max(0,min(1,(u.scale-8)/6))
                cartographicStrokes(fine,start:postRoadStart,alpha:strength*(1-focus),cap:1.45)
            }
            // 开卷和常驻地图沿用同一条岸线，不再逐段绘制重叠的方形端帽。
            borderSdf(coastOutlines, alpha: display.borders ? 1 : 1 - ramp(0.68), shelf:drewShelf)
            if display.borders { borderSdf(frontierOutlines, alpha: ramp(0.75)) }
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
            if stage >= 0.98, drawsWeather, animatedSky {
                var wu = GPUWeatherUniforms(
                    mode: gpuWeatherMode,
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
            if display.cityIcons {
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
                    infraLandmarkPool.recordRead(in: buffer)
                    u.alpha = 1
                }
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
                    spriteUniforms.halfWidth = display.cityIcons && infraLandmarks != nil ? HarbourDetail.opacity(at: camera.scale) : 0
                    encoder.setVertexBytes(&spriteUniforms, length: uniformLength, index: 2)
                    encoder.setVertexBytes(&spriteProgress, length: MemoryLayout<Float>.stride, index: 4)
                    encoder.setVertexBytes(&clock, length: MemoryLayout<Float>.stride, index: 5)
                    encoder.setFragmentSamplerState(sampler, index: 0)
                    for unit in units where unit.count > 0 {
                        encoder.setVertexBuffer(unit.buffer, offset: 0, index: 0)
                        encoder.setFragmentTexture(unit.texture, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: unit.count)
                        unit.pool.recordRead(in: buffer)
                    }
                }
            }

            // 5.2. v16.3.0 / v38.9.6 纯 Metal GPU Instanced 战火/围城/海港封锁/两栖登陆特效（受战场动画与精简动效开关控制）
            if !(display.reducedMapFX ?? false) && (display.battleAnimations ?? true), stage >= 0.96, let fxBuf = gpuFxBuffer, gpuFxCount > 0 {
                encoder.setRenderPipelineState(gpuFxPipeline)
                encoder.setVertexBuffer(fxBuf, offset: 0, index: 0)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuFxCount)
                gpuFxPool.recordRead(in: buffer)
            }

            // 5.3. v38.5.5 / v38.9.8 纯 Metal GPU Instanced 立体空军（受 airRouteMode 开关控制）
            if (display.airRouteMode ?? "contrail") != "off", stage >= 0.96, let airBuf = gpuAirBuffer, gpuAirCount > 0 {
                var airUniforms = u
                airUniforms.time = flights.time
                encoder.setRenderPipelineState(gpuAirPipeline)
                encoder.setVertexBuffer(airBuf, offset: 0, index: 0)
                encoder.setVertexBytes(&airUniforms, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&airUniforms, length: uniformLength, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuAirCount)
                gpuAirPool.recordRead(in: buffer)
            }

            // 5.5. v15.0.0 HOI4/AoH3 纯 Metal 世界空间曲线国名（位于羊皮纸之前，随展卷渐隐绽放，0.00ms 滑屏 CPU！）
            if let ml = metalLabels {
                let lblRaw = Float(max(0, min(1, (Double(stage) - 0.72) / 0.26)))
                ml.revealAlpha = lblRaw * lblRaw * (3.0 - 2.0 * lblRaw)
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
                if stage >= 0.99 && showArmies && showTroopBadges && !compactArmies && !lastEvaluatedSprites.isEmpty {
                    let iconPx = Float(Self.iconPoints(camera.scale, iconScale: Double(iconScale)))
                    if iconPx >= 15.8 && camera.scale >= 1.15 {
                        rebuildBadgeCacheIfNeeded()
                        scratchTroopBadges.removeAll(keepingCapacity: true)
                        if scratchTroopBadges.capacity < min(lastEvaluatedSprites.count, 160) {
                            scratchTroopBadges.reserveCapacity(min(lastEvaluatedSprites.count, 160))
                        }
                        let badgeVis = currentVisibleWorldRect(paddingMultiplier: 1.12)
                        let bvMinX = Float(badgeVis.minX), bvMaxX = Float(badgeVis.maxX)
                        let bvMinY = Float(badgeVis.minY), bvMaxY = Float(badgeVis.maxY)
                        let badgeCount = spriteBadgeCache.count
                        for item in lastEvaluatedSprites where item.sprite.army > -100_000 {
                            if !badgeVis.isNull && (item.pos.x < bvMinX || item.pos.x > bvMaxX || item.pos.y < bvMinY || item.pos.y > bvMaxY) {
                                continue
                            }
                            guard item.spriteIdx >= 0, item.spriteIdx < badgeCount, let b = spriteBadgeCache[item.spriteIdx] else { continue }
                            let ratio = b.ratio
                            let barC: RGB
                            if ratio < 0.25 { barC = RGB(0.84, 0.24, 0.18) }
                            else if ratio < 0.48 { barC = RGB(0.88, 0.68, 0.22) }
                            else if let cc = b.color { barC = cc }
                            else { barC = RGB(0.32, 0.66, 0.36) }
                            let markerSize = item.sprite.selected ? iconPx * 1.3 : iconPx
                            let isFl = item.sprite.unit == "Fleet" || item.sprite.embarked
                            scratchTroopBadges.append(MetalLabelRenderer.TroopBadgeInput(
                                worldX: item.pos.x,
                                worldY: item.pos.y,
                                spreadPxX: item.spread.x * markerSize,
                                spreadPxY: item.spread.y * markerSize,
                                text: b.text,
                                ratio: ratio,
                                barR: barC.r,
                                barG: barC.g,
                                barB: barC.b,
                                isFleet: isFl,
                                priority: item.sprite.selected ? 2 : (item.sprite.fighting ? 1 : 0)
                            ))
                        }
                        if !scratchTroopBadges.isEmpty {
                            ml.drawTroopBadges(scratchTroopBadges, encoder: encoder, commandBuffer: buffer, uniforms: &u, camera: camera, viewport: size, iconPixels: iconPx)
                        }
                    }
                }
            }
        }

        // 7. 边框全部位于画心之外，画心铺满时跳过。
        encoder.setScissorRect(fullScissor)
        if deskVisible && (display.scrollMount ?? display.darkEdges) {
            if let art = mountTextures.current(), let sampler {
                var bands = ScrollMountLayout.bands(width: u.mapWidth, height: u.mapHeight, scale: u.scale)
                let fade = UIAccessibility.isReduceMotionEnabled ? Float(1) : min(1, max(0, Float((frameTime - art.readyAt) / 0.18)))
                if fade < 1 { colored(scrollFrameMesh, alpha: 1 - fade) }
                u.alpha = fade
                encoder.setRenderPipelineState(mountPipeline)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.setVertexBytes(&bands, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
                encoder.setFragmentBytes(&bands, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
                encoder.setFragmentTexture(art.silk, index: 0)
                encoder.setFragmentTexture(art.roller, index: 1)
                encoder.setFragmentTexture(art.corner, index: 2)
                encoder.setFragmentSamplerState(sampler, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6 * 120, instanceCount: 4)
                u.alpha = 1
            } else {
                colored(scrollFrameMesh)
            }
        }

        encoder.endEncoding()
        if let probe {
            let encodeMs = (CACurrentMediaTime() - frameTime) * 1000
            if encodeMs.isFinite && encodeMs >= 0 { probe.encode.append(encodeMs) }
            buffer.addCompletedHandler { [weak probe] b in
                let g = (b.gpuEndTime - b.gpuStartTime) * 1000
                guard g.isFinite && g >= 0 else { return }
                DispatchQueue.main.async { [weak probe] in
                    probe?.gpu.append(g)
                }
            }
            #if !targetEnvironment(simulator)
            drawable.addPresentedHandler { [weak probe] d in
                let t = d.presentedTime
                guard t.isFinite && t > 0 else { return }
                DispatchQueue.main.async { [weak probe] in
                    guard let probe else { return }
                    if probe.lastPresent > 0 {
                        let gap = (t - probe.lastPresent) * 1000
                        if gap.isFinite && gap >= 0 { probe.presented.append(gap) }
                    }
                    probe.lastPresent = t
                }
            }
            #endif
        }
        if let sample = sampledGesture {
            sampledGesture = nil
            PerfLog.stages.record(.gestureToSubmit, ms: (CACurrentMediaTime() - sample) * 1000)
            #if !targetEnvironment(simulator)
            drawable.addPresentedHandler { presented in
                let time = presented.presentedTime
                if time > 0 { PerfLog.stages.record(.gestureToPresent, ms: (time - sample) * 1000) }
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
        submitted = true
        if view.presentsWithTransaction {
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
        } else {
            buffer.present(drawable)
            buffer.commit()
        }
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
        onDraw?(CACurrentMediaTime())
    }

}

/// Per-role persistent CPU buffers. While panning, only an unseen role changes layer order.
final class SpriteBatchStore<Element> {
    final class Batch {
        let role: String
        let layer: Int
        var data = ContiguousArray<Element>()
        init(role: String) {
            self.role = role
            switch role {
            case "0fleetwake", "0stern": layer = 0
            case "banner": layer = 1
            case "0plate": layer = 2
            default: layer = 3
            }
        }
    }
    private var byRole = [String: Batch]()
    private(set) var ordered = [Batch]()
    func begin() {
        for batch in ordered { batch.data.removeAll(keepingCapacity: true) }
    }
    func append(_ item: Element, role: String) {
        if let batch = byRole[role] {
            batch.data.append(item)
            return
        }
        let batch = Batch(role: role)
        byRole[role] = batch
        batch.data.append(item)
        let index = ordered.firstIndex {
            $0.layer != batch.layer ? $0.layer > batch.layer : $0.role > role
        } ?? ordered.endIndex
        ordered.insert(batch, at: index)
    }
    func reset() {
        ordered.removeAll(keepingCapacity: false)
        byRole.removeAll(keepingCapacity: false)
    }
}
