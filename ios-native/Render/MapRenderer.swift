import UIKit
import MetalKit
import LieguojiCore

/// v16.4.0：三缓冲环形池（3-Slot Triple-Buffered Ring Pool），彻底消除 120Hz ProMotion 连续两帧未完工时的 CPU-GPU 竞态重分配抖动。
final class MapBufferPool {
    struct Slot {
        let buffer: MTLBuffer
        var lastRead: MTLCommandBuffer?
    }

    var slots: [Slot?] = [nil, nil, nil]
    var current = 0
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
    var weight: Float = 0
    var target: Float = 0
    var start = 0.0
    var from: Float = 0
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

/// Paper measurements are in view points. The chart keeps its own unmodified projection.
struct ScrollMountLayout {
    private static func visibility(width: Float, height: Float, scale: Float, viewport: SIMD2<Float>) -> Float {
        guard width.isFinite, height.isFinite, scale.isFinite, viewport.x.isFinite, viewport.y.isFinite,
              min(width, height, scale, viewport.x, viewport.y) > 0 else { return 0 }
        let cover = max(viewport.x / width, viewport.y / height)
        let t = max(0, min(1, (scale / cover - 0.86) / 0.86))
        return 1 - t * t * (3 - 2 * t)
    }

    // Crop the backing to the display, independently of the map camera.
    // Zero is the fallback when the optional silk cannot be loaded.
    static func backingCrop(viewport: SIMD2<Float>, texture: SIMD2<Float>) -> SIMD2<Float> {
        guard min(viewport.x,viewport.y,texture.x,texture.y) > 0 else { return .zero }
        let ratio = viewport.x * texture.y / (viewport.y * texture.x)
        guard ratio.isFinite, ratio > 0 else { return .zero }
        return SIMD2(min(1,ratio),min(1,1/ratio))
    }

    // At fit, both end caps must clear the viewport. At close range grow
    // the mount in points, not world units. Hit testing uses this exact width.
    static func rollerWidth(chart: SIMD2<Float>, viewport: SIMD2<Float>) -> Float {
        guard chart.x.isFinite, chart.y.isFinite, viewport.x.isFinite, viewport.y.isFinite,
              min(chart.x, chart.y, viewport.x, viewport.y) > 0 else { return 0 }
        let fitted = min(26, chart.x * 0.051, chart.y * 0.057)
        let cover = min(chart.x / viewport.x, chart.y / viewport.y)
        let t = min(1, max(0, (cover - 1) / 5))
        let enlarged = min(84, min(viewport.x, viewport.y) * 0.21)
        return fitted + (enlarged - fitted) * t * t * (3 - 2 * t)
    }

    /// xy = paper extending past each map edge. z = ruling. w = overall reveal.
    /// Any surplus height on a portrait phone belongs to the unfolded leaf.
    static func bands(width: Float, height: Float, camera: MapCamera, viewport: SIMD2<Float>, decorated: Bool) -> SIMD4<Float> {
        guard camera.isValid, width.isFinite, height.isFinite, viewport.x.isFinite, viewport.y.isFinite,
              min(width, height, viewport.x, viewport.y) > 0 else { return .zero }
        // Measure the actual four corners in the plane of the tilted chart.
        // Include an off-centre landing during a focus or pinch transition.
        let half = camera.halfExtents(width: Double(viewport.x), height: Double(viewport.y))
        let scale = Float(camera.scale)
        let span = SIMD2(Float(half.x), Float(half.y)) * (2 * scale)
        let show = visibility(width: width, height: height, scale: scale, viewport: span)
        let drift = SIMD2(abs(Float(camera.centerX) - width * 0.5), abs(Float(camera.centerY) - height * 0.5))
        let space = (span - SIMD2(width, height) * scale) * 0.5 + drift * scale
        let inset = 5.5 * show
        let rim = 10 * show
        // Reveal the actual mount again whenever the player pulls an edge
        // into view. Keep the wide paper and its HUD rules at overview only.
        let displaced = max(drift.x, drift.y) * scale
        let edge = min(1, displaced / 32, max(0, max(space.x, space.y) / 5))
        let trim = max(show, edge * edge * (3 - 2 * edge))
        return SIMD4(max(rim, space.x - inset), max(rim, space.y - inset), decorated ? trim : 0, show)
    }

    /// Leave room to examine the edges past the HUD. Keep the allowance in
    /// screen points so deep zoom never exposes a whole viewport of desk.
    static func margin(width: Float, height: Float, scale: Double, viewport: (width: Double, height: Double),
                       decorated: Bool) -> Double {
        let show = visibility(width: width, height: height, scale: Float(scale),
                              viewport: SIMD2(Float(viewport.width), Float(viewport.height)))
        guard width.isFinite, height.isFinite, scale.isFinite, viewport.width.isFinite,
              viewport.height.isFinite, min(width, height) > 0, min(viewport.width, viewport.height, scale) > 0 else { return 0 }
        let framed = min((decorated ? 26.0 : 12.0) * scale, decorated ? 15.5 : 8.0)
        // At a corner the join and finial sit above the map, underneath the
        // event banner on a portrait phone. Allow the player to pull them clear.
        let room = decorated ? min(312, viewport.height * 0.40)
                             : min(176, min(viewport.width, viewport.height) * 0.40)
        return (framed * Double(show) + room * (1 - Double(show))) / scale
    }

    /// A double tap on a roller targets the nearest edge. Blank backing
    /// remains inert, and single taps/commands always require real map land or water.
    static func zoomAnchor(x: Double, y: Double, width: Float, height: Float,
                           scale: Double, viewport: SIMD2<Float>, decorated: Bool) -> SIMD2<Double>? {
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite, scale.isFinite,
              min(width, height) > 0, scale > 0 else { return nil }
        let edge = SIMD2(min(Double(width), max(0, x)), min(Double(height), max(0, y)))
        if contains(x: x, y: y, width: width, height: height) { return edge }
        guard decorated else { return nil }
        let r = Double(rollerWidth(chart: SIMD2(width, height) * Float(scale), viewport: viewport))
        guard abs(x - edge.x) * scale <= r + 6, abs(y - edge.y) * scale <= r * 0.95 + 6 else { return nil }
        return edge
    }

    static func contains(x: Double, y: Double, width: Float, height: Float) -> Bool {
        width.isFinite && height.isFinite && x >= 0 && y >= 0 && x < Double(width) && y < Double(height)
    }
}

/// Single-pass Metal map renderer:
/// sea texture → land cells (1-multiply seasonal tint) → war ink wash & flip sweep →
/// province lines → rivers → ornaments / relief → state borders → city/fort/port icons →
/// carved-lacquer armies & fleets → parchment multiply → four outer paper bands.
/// No offscreen render targets or framing textures.
final class MapRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let cellPipeline: MTLRenderPipelineState
    /// 在已绘制的山川上由都城向外呈现列国颜色。
    let revealPipeline: MTLRenderPipelineState
    /// 易主逐顶点平滑渐变（LieguojiCore.LandFade）。
    let fadePipeline: MTLRenderPipelineState
    var previousColors: MTLBuffer?
    var landFade = LandFade()
    var fadeOnRecolor = false
    /// 统一单调渲染时钟（秒）。
    let clockStart = CACurrentMediaTime()
    func clock(_ t: CFTimeInterval = CACurrentMediaTime()) -> Float { Float(t - clockStart) }
    /// Metal 在拿到画面后统一取时。仅 UIKit 回退需要同步已摆好的军牌。
    var frameTime: CFTimeInterval = CACurrentMediaTime()
    var pinnedFrameTime: CFTimeInterval?
    var fading: Bool { previousColors != nil && landFade.fading(at: clock()) }
    /// 某顶点此刻显示的陆地颜色（CI 逐帧记录用）。
    func displayedLand(_ v: Int, at t: Float) -> SIMD3<Float> { landFade.shown(v, at: t) }
    /// CI 测量：整帧编码、战争晕染编码、GPU 执行、实际上屏间隔、易主重着色（毫秒）。
    final class FrameProbe {
        var encode = [Double](), wash = [Double](), gpu = [Double](), presented = [Double](), recolor = [Double]()
        var drawableWait = [Double](), cpuDraw = [Double](), encodeEndToPresent = [Double]()
        var gateMs = [Double](), workerQueueMs = [Double](), commandBufferMs = [Double]()
        var nextDrawableMs = [Double](), resumeMs = [Double]()
        var combinedRequests = 0, pendingAcquisitions = 0, pendingGPU = 0, pendingPresentation = 0
        var lastPresent: CFTimeInterval = 0
        var segment = 0
        var slices = PresentationSlices()
        var seasonalFrames = 0, localWeatherFrames = 0
        var saturated = 0, interactionDeferrals = 0, unordered = 0, missingDrawable = 0
        var asyncCommitted = 0, syncCommitted = 0, attachmentFallbacks = 0
        var reliefInLand = 0, reliefOverlay = 0, lightGrainFrames = 0
        var gestureToPresent = [Double]()
        var screenHz = 0
    }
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
    let riverPipeline: MTLRenderPipelineState
    let lakeShelfPipeline: MTLRenderPipelineState
    let coloredPipeline: MTLRenderPipelineState
    let approachPipeline: MTLRenderPipelineState
    let borderSdfPipeline: MTLRenderPipelineState
    let gpuLandmarkPipeline: MTLRenderPipelineState
    let palaceAssets: PalaceAssets?
    let settlementTrim = SettlementTrim()
    let studies = StudyAssets()
    var studyMiniatureCounts = [FieldMiniatures.Key: (kind: StudyKind, count: Int)]()
    private var studyMiniatureTotal = 0
    var lampFrom: Float = 0
    var lampTo: Float = 0
    var lampStart: CFTimeInterval = -10
    var lampLevel: Float {
        let x = min(1, max(0, Float(CACurrentMediaTime() - lampStart) / 0.86))
        return lampFrom + (lampTo - lampFrom) * x * x * (3 - 2 * x)
    }
    var fieldAtlas: FieldAtlas?
    var requestedFields = false
    var drawFigures = false
    var fieldEra = ""
    var fieldBatches: [FieldMiniatures.Key:[PalaceAssets.Placement]] = [:]
    var fieldOrder: [FieldMiniatures.Key] = []

    var architecture = SettlementArchitecture.Index()
    var ridges: RidgeAtlas?
    var ridgeLODTier: RidgeLODPolicy.Tier = .mid
    var ridgeBusy = false
    var ridgeAttempt: UInt?
    var drewSummit = false
    var landscapePlots = LandscapePlots()
    var groveAttempt: UInt?
    var groveRegion = ""
    var groveBatch = [PalaceAssets.Placement]()
    static let groveMesh = ForestEdge.mesh()
    static let groundMeshes = GroundPatch.allCases.map { $0.mesh() }
    static let bankMesh = BankReeds.mesh()
    var cultivatedGround: CultivatedGround?
    var tourTarget: SIMD2<Float>?

    var architectureEra = ""
    var settlementLayout: SettlementLayout?
    var openingStyles: [Int]
    let settlementPicker: CellPicker?
    var layoutGeneration: UInt = 0
    var layoutBuilding = false

    var settlementFrame: (camera: MapCamera, width: Double, height: Double, modern: Bool)?
    var settlementModels: [SettlementLayout.Instance] = []
    var roadSites: [SettlementLayout.Instance] = []
    var visibleRoutes: SettlementRoutes?
    let approachBufferPool = MapBufferPool()
    var approachVertexCount = 0
    struct RouteBuildRequest {
        let sites: [SettlementLayout.Instance]
        let layoutGeneration: UInt
        let roads: SettlementRoads
    }
    var routeRequestGeneration: UInt64 = 0
    var routeActiveWorkerID: UInt64 = 0
    var routeWorkerCancel: CancellationFlag?
    var routeInFlightSites: [SettlementLayout.Instance]?
    var routeInFlightLayoutGeneration: UInt = 0
    var routePendingRequest: RouteBuildRequest?
    private var routeFieldExits: SettlementRoads.FieldExits?
    private let routeBuildQueue = DispatchQueue(label: "lgj.settlement.routes", qos: .userInitiated)

    func cancelSettlementRoutesBuild() {
        routeRequestGeneration &+= 1
        routeWorkerCancel?.cancel()
        routeWorkerCancel = nil
        routeInFlightSites = nil
        routePendingRequest = nil
    }

    func clearSettlementRoutes() {
        cancelSettlementRoutesBuild()
        routeFieldExits = nil
        if visibleRoutes != nil || approachVertexCount > 0 || !roadSites.isEmpty {
            visibleRoutes = nil
            approachVertexCount = 0
            roadSites.removeAll(keepingCapacity: true)
            placedCities.removeAll(keepingCapacity: true)
            if settlementDependencies.usesApproach { armyFramePending = true }
        }
    }

    func requestSettlementRoutes(for cities: [SettlementLayout.Instance], roads: SettlementRoads) {
        var roads = roads
        if wantsTerrainCover, fills == nil, extraRivers == nil,
           mode == .terrain || (mode == .political && viewKey.isEmpty) {
            roads.fieldExits = cultivatedGround?.exits
        }
        if routeFieldExits !== roads.fieldExits {
            // Keep the last projected army positions until the replacement
            // mesh arrives. A late field upload only invalidates the key.
            cancelSettlementRoutesBuild()
            roadSites.removeAll(keepingCapacity:true)
            routeFieldExits = roads.fieldExits
        }
        let currentLayoutGen = layoutGeneration
        if cities == roadSites && visibleRoutes != nil {
            if routeActiveWorkerID != 0 || routePendingRequest != nil {
                cancelSettlementRoutesBuild()
            }
            return
        }
        if routeActiveWorkerID != 0 {
            if routeInFlightLayoutGeneration == currentLayoutGen && routeInFlightSites == cities {
                routePendingRequest = nil
                return
            }
            if let pending = routePendingRequest,
               pending.layoutGeneration == currentLayoutGen && pending.sites == cities {
                return
            }
            routeRequestGeneration &+= 1
            routeWorkerCancel?.cancel()
            routeInFlightSites = nil
            routePendingRequest = RouteBuildRequest(
                sites: cities,
                layoutGeneration: currentLayoutGen,
                roads: roads
            )
            return
        }
        startSettlementRoutesBuild(RouteBuildRequest(
            sites: cities,
            layoutGeneration: currentLayoutGen,
            roads: roads
        ))
    }

    private func startSettlementRoutesBuild(_ request: RouteBuildRequest) {
        routeRequestGeneration &+= 1
        let token = routeRequestGeneration
        let cancel = CancellationFlag()
        routeActiveWorkerID = token
        routeWorkerCancel = cancel
        routeInFlightSites = request.sites
        routeInFlightLayoutGeneration = request.layoutGeneration
        routePendingRequest = nil

        let sites = request.sites
        let roads = request.roads
        let layoutGen = request.layoutGeneration
        let previous = layoutGen == self.layoutGeneration ? self.visibleRoutes : nil

        routeBuildQueue.async { [weak self] in
            guard self != nil else { return }
            let built = cancel.isCancelled ? nil : SettlementRoutes.prepare(sites, roads: roads, previous: previous) {
                cancel.isCancelled
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.routeActiveWorkerID == token {
                    self.routeActiveWorkerID = 0
                    self.routeWorkerCancel = nil
                    self.routeInFlightSites = nil
                }
                guard !self.released else {
                    self.routePendingRequest = nil
                    return
                }
                if let built,
                   !cancel.isCancelled,
                   token == self.routeRequestGeneration,
                   layoutGen == self.layoutGeneration,
                   self.settlementLayout != nil,
                   self.camera.scale > 13 {
                    self.visibleRoutes = built.routes
                    let mesh = built.mesh
                    if !mesh.isEmpty {
                        let byteLen = mesh.count * MemoryLayout<Float>.stride
                        if self.approachBufferPool.write(device: self.device, length: byteLen, capacity: max(4096, byteLen * 3 / 2), { buf in
                            mesh.withUnsafeBytes { raw in
                                if let base = raw.baseAddress { memcpy(buf.contents(), base, byteLen) }
                            }
                        }) != nil {
                            self.approachVertexCount = mesh.count / 7
                        } else {
                            self.approachVertexCount = 0
                        }
                    } else {
                        self.approachVertexCount = 0
                    }
                    self.roadSites = sites
                    self.placedCities.removeAll(keepingCapacity: true)
                    if self.settlementDependencies.usesApproach { self.armyFramePending = true }
                    self.onOutlines?()
                }
                if self.routeActiveWorkerID == 0, let pending = self.routePendingRequest {
                    self.routePendingRequest = nil
                    if pending.layoutGeneration == self.layoutGeneration,
                       self.settlementLayout != nil,
                       self.camera.scale > 13,
                       pending.sites != self.roadSites || self.visibleRoutes == nil {
                        self.startSettlementRoutesBuild(pending)
                    }
                }
            }
        }
    }
    var settlementCapitals: [Int: Bool]?
    var drawnSettlements: [SettlementLayout.Instance] = []
    var pendingCityDetails = Set<PalaceAssets.Job>()
    var settlementBatches = Array(repeating: [PalaceAssets.Placement](), count: PalaceAssets.slots)
    // Placements are in world coordinates. A pan, zoom or dawn/dusk change needs only
    // new uniforms. Keep the previous arrays until visible cities, era or gates change.
    var settlementGrowth = SettlementBatchGrowth()
    var placedCities: [SettlementLayout.Instance] = []
    var showsMarketGates = false
    var hasRoutedMarketCandidate = false
    var activeCityBatches: [Int] = []
    var precinctIndex: [SIMD2<Float>:SettlementPrecinct.Uses] = [:]
    var shownPrecincts = Set<SIMD2<Float>>()
    var scratchPrecincts = Set<SIMD2<Float>>()
    var precinctDirty = false
    var precinctThresholds = SettlementBatchPolicy()
    var precinctBatches = Array(repeating: [PalaceAssets.Placement](),
                                        count: PalaceAssets.firstLane + SettlementPrecinct.Piece.allCases.count * 4)
    var activePrecinctBatches = [Int]()

    var marchSites: [Int: SettlementLayout.Instance] = [:]
    private var nextMarchSites: [Int: SettlementLayout.Instance] = [:]
    private var settlementDependencies = SettlementArmyDependencies()

    func updateMarchSites(_ cities: [SettlementLayout.Instance]) {
        nextMarchSites.removeAll(keepingCapacity: true)
        for site in cities where !site.displayOnly && settlementLayout?.firstCity[site.province] == site.city {
            nextMarchSites[site.province] = site
        }
        if settlementDependencies.sitesChanged(from: marchSites, to: nextMarchSites) {
            armyFramePending = true
        }
        swap(&marchSites, &nextMarchSites)
    }

    var cityMarches: [String: SettlementMarch] = [:]
    private var nextCityMarches: [String: SettlementMarch] = [:]
    var gateAnimating = false
    var formationBasis = SIMD4<Double>.zero


    let mountPipeline: MTLRenderPipelineState
    let seaPipeline: MTLRenderPipelineState
    let reliefTilePipeline: MTLRenderPipelineState
    let proceduralReliefPipeline: MTLRenderPipelineState
    private let terrainCompute: TerrainComputePipeline?
    var proceduralReliefTex: MTLTexture?
    var terrainCover: (texture: MTLTexture, phase: Float)?
    var deferredTerrainCover = false
    var wantsTerrainCover: Bool {
        display.mapDetail != false && display.reducedMapFX != true && display.vegetation
    }
    var proceduralReliefGen: UInt64 = 0
    let multiplyPipeline: MTLRenderPipelineState
    let spritePipeline: MTLRenderPipelineState
    /// v16.3.0：纯 Metal GPU Instanced 战火/围城/封锁/登陆特效管线与零缓冲全屏四季大气管线（彻底取代百层 CoreAnimation 离屏合成）
    let gpuFxPipeline: MTLRenderPipelineState
    let gpuWeatherPipeline: MTLRenderPipelineState
    /// v38.5.5：屏幕空间自适应白晕行军箭管线与立体空军（航程雷达圈/机群掠飞/防空高炮）管线
    let gpuArrowPipeline: MTLRenderPipelineState
    let gpuAirPipeline: MTLRenderPipelineState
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

        mutating func suspend() { last = nil }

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
    let gpuFxPool = MapBufferPool()
    var gpuFxBuffer: MTLBuffer?
    var gpuFxCount: Int = 0
    var battleViewport = BattleViewport()
    var battleVisibility: (effects: Bool, arrows: Bool) {
        guard !portraitOverview.active else { return (false, false) }
        return battleViewport.visible(camera, size: lastViewportSize)
    }
    let gpuAirPool = MapBufferPool()
    var gpuAirBuffer: MTLBuffer?
    var gpuAirCount: Int = 0
    var flights = AirContinuity()
    var airViewport = SkyViewport()
    var airVisibility: (draw: Bool, animate: Bool) {
        guard !portraitOverview.active || display.airRouteMode == "full" else { return (false, false) }
        guard gpuAirCount > 0, gpuAirBuffer != nil, display.airRouteMode != "off" else { return (false, false) }
        return airViewport.visibility(camera: camera, size: lastViewportSize, time: flights.time)
    }
    var gpuWeatherMode: Float = 0
    var gpuWeatherIntensity: Float = 0
    var gpuWeatherActive: Bool = false
    var weatherClock = WeatherClock()
    var weatherTexture: MTLTexture?
    var snowTimeline = SnowTimeline()
    var groundSnow = GroundSnow()
    var snowTexture: MTLTexture?
    var weatherViewport = SkyViewport()
    var weatherRevision: UInt64 = 0
    var weatherPending: [WeatherField.Zone] = []
    var weatherPreparing = false
    var weatherVisibility: (draw: Bool, animate: Bool) {
        weatherViewport.visibility(camera: camera, size: lastViewportSize)
    }
    // Use the same rule for display-link demand and actual drawing. At fair
    // temperature, pollen alone should never keep redrawing the entire map.
    var weatherPassMode: Float {
        guard gpuWeatherActive, gpuWeatherIntensity > 0.01, simDaysPerSecond > 0.001,
              display.showRainSnowHeat != false, display.ambientMapFX != false, display.reducedMapFX != true else { return 0 }
        return MapAtmosphereBudget.mode(season: gpuWeatherMode, thermal: Energy.level,
            hasLocalWeather: weatherTexture != nil && weatherVisibility.animate, enabled: true)
    }
    var drawsWeather: Bool { weatherPassMode > 0 }
    /// 当前剧本/推演历史时代（用于区分一战双翼机 / 二战活塞与轰炸机 / 现代喷气机剪影）。
    var activeEra: String = ""
    var hasActiveGPUAir: Bool {
        airVisibility.animate || ((gpuArrows?.count ?? 0) > 0 && battleVisibility.arrows)
    }
    var hasActiveCombatFX: Bool {
        if hasActiveGPUAir { return true }
        return display.reducedMapFX != true && display.battleAnimations != false &&
            gpuFxCount > 0 && gpuFxBuffer != nil && battleVisibility.effects
    }
    var hasActiveGPUFx: Bool { hasActiveCombatFX || drawsWeather }
    /// v14.0.0：纯 Metal 世界空间国名/城名/军牌渲染器（零滑屏飘移、与羊皮纸光照原生融合、120Hz 锁死军队）
    let metalLabels: MetalLabelRenderer?
    struct DenseBadge {
        let ratio: Float
        let text: String
        let color: RGB?
        let garrison: GarrisonRoster.Strength?
    }
    var garrisons: [String: GarrisonRoster.Strength] = [:] { didSet { badgeCacheDirty = true } }
    var troopBadgeTexts: [String: String] = [:] { didSet { badgeCacheDirty = true } }
    var troopBadgeRatios: [String: Float] = [:] { didSet { badgeCacheDirty = true } }
    var troopBadgeColors: [String: RGB] = [:] { didSet { badgeCacheDirty = true } }
    private var badgeIndex = [String: Int]()
    private(set) var hasPriorityBadge = false
    private var badgeCacheDirty = true
    // Every evaluated position or fresh roster can change a projected pill.
    // A single army snapshot can produce many distinct interpolated positions.
    private(set) var troopBadgeRevision: UInt64 = 0
    var spriteBadgeCache: [DenseBadge?] = []
    var scratchTroopBadges: [MetalLabelRenderer.TroopBadgeInput] = []
    var scratchProjectedTroops: [MapAnnotationLayout.ProjectedTroop] = []
    var showTroopBadges = true
    let landDepthState: MTLDepthStencilState?
    let landOnlyDepthState: MTLDepthStencilState?
    let seaDepthState: MTLDepthStencilState?
    let noDepthState: MTLDepthStencilState?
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
    var units: [(texture: MTLTexture, buffer: MTLBuffer, count: Int, pool: MapBufferPool, port: Bool)] = []
    let positions: MTLBuffer
    let vertexCount: Int
    var indices: MTLBuffer
    var indexCount: Int
    /// v42.0.6：陆地/战墨共享的空间分块索引网格与矢量分块缓冲，放大地图时自动裁剪屏外 80%–92% 几何。
    var landChunks: ChunkedIndexMesh?
    var colors: MTLBuffer
    var provinceLines: ChunkedVertexLayer?
    var rivers: ChunkedVertexLayer?
    var extraRivers: (buffer: MTLBuffer, count: Int)?
    var relief: ChunkedVertexLayer?
    /// v37.0.0 Stage C1：动静分离解析 SDF 国界体系（静态海岸线整局零重建 + 动态国界按需重算，消除 55%–70% 冗余构网）。
    var coastOutlines: ChunkedVertexLayer?
    var lakeShelf: (buffer: MTLBuffer, count: Int, inkMask: Float, detail: OrderedDetailPass?)?
    var shelfRevision: UInt = 0
    var shelfAttempt: UInt?
    var shelfBusy = false
    var frontierOutlines: ChunkedVertexLayer?
    /// v38.0.2 增量局部国界缓存（只重算易主州相邻边界段，交战换旗不再全图重扫边界）。
    var incrementalFrontierCache: MapLayers.IncrementalFrontierCache?
    /// v38.0.7 / v38.1.4 真实海上领土、战略商路/补给线与 GPU 战箭三缓冲持久化显存池（帧内 0 次 device.makeBuffer）。
    let submissions = FrameSubmissionGate()
    let surface = InteractiveRenderSurface()
    weak var captureView: MTKView?
    var captureRequest: UUID?
    var confirmedCapture: (id: UUID, camera: MapCamera)?
    func invalidateSurface(release: Bool = false) {
        submittedTroops = nil
        submittedHarbours = nil
        captureRequest = nil
        confirmedCapture = nil
        surface.invalidate(release: release)
    }
    /// Allocated only for the optional device readout. Interrupted gestures
    /// never contribute an interval across an idle wait or a covered map.
    @MainActor final class GestureReadout {
        let hz: Int
        private var window = FrameBudgetTelemetry()
        private(set) var segment: UInt64 = 0
        private var dirty = false
        private var scheduled = false
        private var text = ""
        let active: () -> Bool
        let refresh: (GestureReadout) -> Void

        init(hz: Int, active: @escaping () -> Bool, refresh: @escaping (GestureReadout) -> Void) {
            self.hz = max(1, hz)
            self.active = active
            self.refresh = refresh
        }
        func interrupt() { segment &+= 1 }

        func presented(at time: Double, input: Double?, segment: UInt64) {
            window.record(presented: time, input: input, budgetMs: 1000 / Double(hz), segment: segment)
            dirty = true
            guard !scheduled else { return }
            scheduled = true
            // The last presentation can arrive after the draw link has stopped.
            // Update the label only. Never wake Metal for the metrics overlay.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                guard let self else { return }
                self.scheduled = false
                if self.dirty { self.refresh(self) }
            }
        }

        func read() -> (text: String, columns: String?) {
            guard dirty else { return (text, nil) }
            dirty = false
            let stats = window.summary()
            text = ""
            if let p95 = stats.inputP95Ms {
                text = String(format: "\n  首个手势回调到上屏 P95 %.1f 毫秒 · %d 帧  ", p95, stats.inputs)
            }
            if let excess = stats.excessMsPerSecond {
                text += String(format: "\n  屏幕上限 %d Hz · 每秒超出 %.1f 毫秒  ", hz, excess)
            }
            let fields = [String(hz), String(stats.intervals),
                          stats.excessMsPerSecond.map { String(format: "%.2f", $0) } ?? "",
                          String(stats.inputs), stats.inputP95Ms.map { String(format: "%.2f", $0) } ?? ""]
            return (text, fields.joined(separator: "\t"))
        }
    }
    var gestureReadout: GestureReadout?
    var sampledGesture: CFTimeInterval?
    func recordGesture(_ time: CFTimeInterval) {
        if sampledGesture == nil { sampledGesture = time }
    }
    let maritimeFillPool = MapBufferPool()
    let maritimeBorderPool = MapBufferPool()
    let strategicFlowPool = MapBufferPool()
    let gpuArrowsPool = MapBufferPool()
    var maritimeOverlay: (buffer: MTLBuffer, count: Int)?
    var maritimeBorderLines: (buffer: MTLBuffer, count: Int)?
    var maritimeOverlayKey: String = ""
    var strategicFlowLines: (buffer: MTLBuffer, count: Int)?
    var strategicFlowKey: String = ""
    var gpuArrows: (buffer: MTLBuffer, count: Int)?
    var icons: (buffer: MTLBuffer, count: Int)?
    var ornaments: (buffer: MTLBuffer, count: Int)?
    var fineDetail: (buffer: MTLBuffer, count: Int)?
    var postRoadStart = 0
    var ornamentPass: OrderedDetailPass?
    var finePass: OrderedDetailPass?
    var postRoadPass: OrderedDetailPass?

    func installOrnaments(_ data: [Float], map: WorldMap) {
        ornaments = buffer(data, stride: 6)
        ornamentPass = OrderedDetailPass(vertices: data, range: 0..<(data.count / 6), primitive: 3,
                                          width: map.width, height: map.height)
    }

    func installSurvey(_ data: [Float], roadStart: Int, map: WorldMap) {
        fineDetail = buffer(data, stride: 6)
        let count = data.count / 6
        postRoadStart = min(count, max(0, roadStart))
        finePass = OrderedDetailPass(vertices: data, range: 0..<postRoadStart, primitive: 3,
                                      width: map.width, height: map.height)
        postRoadPass = OrderedDetailPass(vertices: data, range: postRoadStart..<count, primitive: 6,
                                          width: map.width, height: map.height)
    }
    var seaLanes: (buffer: MTLBuffer, count: Int)?
    var gangwayRequests: [String: ShoreTransfer] = [:]
    var gangways: [String: ShoreTransfer] = [:]
    var gangwayBasis = SIMD4<Double>.zero
    var gangwayScale: Double = 0
    var gangwayBuffer: (buffer: MTLBuffer, count: Int)?
    /// v37.0.0 Stage C2：要塞/军港/圣地/奇观/古迹统一 GPU Instanced SDF 地标池（32B/实例，单 DrawCall 替代数千 CPU 三角形）。
    var infraLandmarks: (buffer: MTLBuffer, count: Int)?
    let infraLandmarkPool = MapBufferPool()
    lazy var gridLines: (buffer: MTLBuffer, count: Int)? = {
        var m = ColoredMesh()
        let w = self.map.width, h = self.map.height, ink = RGB(hex: 0x3A3027), width = MapLayers.lineWidth * 0.5
        for i in 1..<12 { let x = w * Float(i) / 12; m.polyline([x, 0, x, h], width: width, ink, alpha: 0.28) }
        for j in 1..<8 { let y = h * Float(j) / 8; m.polyline([0, y, w, y], width: width, ink, alpha: j == 4 ? 0.42 : 0.28) }
        return self.buffer(m.vertices, stride: 6)
    }()
    var seaLaneKey: [SIMD2<Float>] = []
    var harbourAnchors: [HarbourAnchor] = []
    var lakeShelfHarbours: [SIMD2<Float>] = []
    var submittedHarbours: HarbourProjection?
    var uniquePorts: [Int: SIMD2<Float>] = [:]
    var pierOffsets: [SIMD2<Float>: SIMD2<Float>] = [:]
    var pierPinsDirty = true
    var pierMagnified = false

    func alignPierPins(_ sites: [SettlementLayout.Instance]) {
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
        if next != pierOffsets {
            pierOffsets = next
            rebuildInfraLandmarks()
        }
        // setSeaPorts can clear the landmark offsets before this pass.
        // Compare against the shifts actually used by the army instances.
        if drawFigures && settlementDependencies.portsChanged(to: next) {
            armyFramePending = true
        }
    }
    var seaLaneRevision: UInt64?
    var fortKey: [SIMD2<Float>] = []
    var holyKey: [SIMD2<Float>] = []
    var cellsByProvince: [[Int]] = []
    var baseCleanPoliticalDensity: Float?
    var lastFrontierLineKey: [String] = []
    var seaSource: [UInt8] = []
    var seaMask: [UInt8] = []
    var lakeMask: [UInt8] = []
    var seaSurface = SeaSurface()
    var shorePacked = false
    var coastRefined = false
    var sea: MTLTexture?
    let parchment: MTLTexture?
    let paperDetail: MTLTexture?
    let scrollArt: ScrollArt?
    let sampler: MTLSamplerState?
    let repeatSampler: MTLSamplerState?
    private let mirrorSampler: MTLSamplerState?
    var map: WorldMap { didSet { revealFields = nil; revealFieldData = nil } }
    var nationColors: [RGB]
    var tint: [Int: RGB] = [:]
    var fills: [RGB]?
    var viewKey = ""
    var camera: MapCamera
    var onDraw: ((CFTimeInterval, CFTimeInterval) -> Void)?
    // The simulator reports command completion. A device confirms actual drawable presentation.
    var onOpeningFrame: ((CFTimeInterval, Bool) -> Void)?
    var mode: MapMode = .political
    var highlight: Int?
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
        var lightGrain: Float = 0
    }

    /// 跨世界复用的 11 条精简单 Pass Metal 管线、Early-Z 深度状态与共享贴图（启动编译一次，后续切换世界零编译耗时）。
    struct ScrollArt {
        let silk, roller, corner: MTLTexture
        let backing: MTLTexture?
        init?(loader: MTKTextureLoader) {
            func load(_ name: String) -> MTLTexture? {
                guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Art")
                        ?? Bundle.main.url(forResource: name, withExtension: "png") else { return nil }
                return try? loader.newTexture(URL: url, options: [.SRGB: false, .generateMipmaps: true])
            }
            guard let silk = load("scroll-border-h"), let roller = load("scroll-roller-v"),
                  let corner = load("scroll-corner") else { return nil }
            self.silk = silk
            self.roller = roller
            self.corner = corner
            backing = load("scroll-court-silk")
        }
    }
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
        let mountPipeline: MTLRenderPipelineState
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
        let scrollArt: ScrollArt?
        let sampler: MTLSamplerState?
        let repeatSampler: MTLSamplerState?
        let mirrorSampler: MTLSamplerState?
        let unitTextures: [String: MTLTexture]
    }
    private static var sharedAssets: SharedMetalAssets?

    static let paper = RGB(hex: 0xEDE3CC)
    struct QuadUniforms { var origin: SIMD2<Float>; var size: SIMD2<Float> }

    /// 零 UB 安全 Metal 缓冲构造：当数组为空时绝不传入空指针调用 `makeBuffer(bytes:length:)`，确保全海面或极端地图绝不越界崩溃。
    static func makeSafeBuffer<T>(device: MTLDevice, _ data: [T], minLength: Int = 16) -> MTLBuffer? {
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
        camera = map.meta.regionalMapRegion == nil
            ? MapCamera.fit(map: (Double(map.width), Double(map.height)), viewport: (390, 844))
            : MapCamera.opening(for: map, viewport: (390, 844))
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
                    mountPipeline: try pipeline("mountVertex", "mountFragment", .none),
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
                    scrollArt: ScrollArt(loader: loader),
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
        mountPipeline = assets.mountPipeline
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
        metalLabels?.nationPicker = picker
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
        scrollArt = assets.scrollArt
        sampler = assets.sampler
        repeatSampler = assets.repeatSampler
        mirrorSampler = assets.mirrorSampler
        unitTextures = assets.unitTextures
        loadedUnitEra = UnitArt.activeEra
        loadedUnitRootPath = UnitArt.hotPackEraUnitsRoot?.path ?? ""

        let mesh = CellMesh(map: map)
        guard let p = Self.makeSafeBuffer(device: device, mesh.positions, minLength: 16) else { return nil }
        if let builtLand = ChunkedIndexMesh.build(device: device, positions: mesh.positions, indices: mesh.indices, mapWidth: map.width, mapHeight: map.height) {
            positions = p; indices = builtLand.buffer; indexCount = builtLand.count; landChunks = builtLand
        } else if let i = Self.makeSafeBuffer(device: device, mesh.indices, minLength: 16) {
            positions = p; indices = i; indexCount = mesh.indices.count; landChunks = nil
        } else {
            return nil
        }
        let c = CellMesh.colors(map: map, mode: .political, nationColors: nationColors)
        guard let cb = Self.makeSafeBuffer(device: device, c, minLength: 16) else { return nil }
        colors = cb

        let seaDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(1, map.seaWidth), height: max(1, map.seaHeight), mipmapped: false)
        seaDescriptor.usage = .shaderRead
        sea = device.makeTexture(descriptor: seaDescriptor)
        seaSource = map.seaRGBA
        super.init()
        observeSettlementResources()
        settlementTrim.onReady = { [weak self] in self?.onOutlines?() }
        studies.onReady = { [weak self] in self?.onOutlines?() }

        let ready = Self.prepared.flatMap { $0.matches(map) ? $0 : nil }
        Self.prepared = nil
        if let readyReveal = ready?.reveal, readyReveal.count == map.vertices.count {
            revealFields = Self.makeSafeBuffer(device: device, readyReveal, minLength: 16)
            revealFieldData = nil
        } else {
            revealFieldData = ready?.reveal
        }
        provinceLines = chunkedBuffer(ready?.provinceLines ?? MapLayers.sdfProvinceLines(map).vertices, stride: 8, vertsPerPrimitive: 6, width: map.width, height: map.height)
        if let ready {
            rivers = chunkedBuffer(ready.rivers, stride: 4, vertsPerPrimitive: 3, width: map.width, height: map.height)
            installSurvey(ready.fine, roadStart: ready.postRoadStart, map: map)
        } else {
            let mouths = RiverMouth.find(map, lakes: Set(InlandWater.displayLakeCells(map)))
            rivers = chunkedBuffer(MapLayers.stylizedRiverMesh(from: map.rivers, outlets: mouths.tips), stride: 4, vertsPerPrimitive: 3, width: map.width, height: map.height)
            let survey = MapLayers.surveyDetail(map, mouths:mouths)
            installSurvey(survey.mesh.vertices, roadStart: survey.roadStart, map: map)
        }
        relief = chunkedBuffer(ready?.relief ?? MapLayers.relief(map).vertices, stride: 6, vertsPerPrimitive: 3, width: map.width, height: map.height)
        coastOutlines = chunkedBuffer(ready?.sdfCoasts ?? MapLayers.sdfCoastOutlines(map).vertices, stride: 8, vertsPerPrimitive: 6, width: map.width, height: map.height)
        frontierOutlines = chunkedBuffer(ready?.sdfFrontiers ?? MapLayers.sdfFrontierOutlines(map).vertices, stride: 8, vertsPerPrimitive: 6, width: map.width, height: map.height)
        lastFrontierLineKey = map.meta.nations.map(\.line)
        icons = buffer(ready?.icons ?? MapLayers.cityIcons(map).vertices, stride: 6)
        installOrnaments(ready?.ornaments ?? MapLayers.ornaments(map).vertices, map: map)
        coastRefined = !map.coast.isEmpty
        seaMask = ready?.sea ?? MapLayers.waterlines(map)
        lakeMask = ready?.lakes ?? InlandWater.mask(map)
        uploadSea()
        if let start = map.meta.economy {
            setArmies(start.armies.filter { $0.troops > 0 }.enumerated().map { ArmySprite(army: $0.offset, x: $0.element.x, y: $0.element.y, unit: $0.element.unit, nation: $0.element.nation, selected: false) }, route: [])
        }
        // v39.3.9：错峰延后后台州格索引、增量国界缓存与 3D 地形晕渲烘焙；
        // 若正在播开局展卷动画（reveal < 0.99），自动延至展卷落位后再错峰执行，彻底消除开局动画中途主线程与 GPU 队列卡顿。
        let warmMap = map
        let warmWork = workRevision.replaceMap()
        let scheduleWarmups: (Double, Double, Double) -> Void = { [weak self] settleDelay, indexDelay, reliefDelay in
            guard let owner = self else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { [weak owner] in
                guard let self = owner, !self.released, self.workRevision.acceptsGeometry(warmWork) else { return }
                if self.reveal < 0.99 { self.postRevealWarmupPending = true; return }
                self.prepareSettlementLayout()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + indexDelay) { [weak owner] in
                guard let self = owner, !self.released, self.workRevision.acceptsGeometry(warmWork) else { return }
                if self.reveal < 0.99 { self.postRevealWarmupPending = true; return }
                DispatchQueue.global(qos: .utility).async { [weak owner] in
                    let idx = CellMesh.provinceCellsIndex(map: warmMap)
                    let fc = MapLayers.IncrementalFrontierCache(map: warmMap)
                    DispatchQueue.main.async { [weak owner] in
                        guard let self = owner, !self.released, self.workRevision.acceptsGeometry(warmWork) else { return }
                        if self.cellsByProvince.isEmpty { self.cellsByProvince = idx }
                        if self.incrementalFrontierCache == nil { self.incrementalFrontierCache = fc }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + reliefDelay) { [weak owner] in
                guard let self = owner, !self.released, self.workRevision.acceptsGeometry(warmWork) else { return }
                if self.reveal < 0.99 { self.postRevealWarmupPending = true; return }
                self.postRevealWarmup = nil
                self.bakeProceduralReliefAsync(for: warmMap)
            }
        }
        postRevealWarmup = {
            scheduleWarmups(0.08, 0.28, 0.62)
        }
        scheduleWarmups(0.25, 0.45, 0.85)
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

    var released = false
    var isReleased: Bool { released }

    /// 世界切换前夕抢先释放高内存瞬态数据（墨场、拓扑、扫色、海面源字节与展卷场），在保留最后一帧静图的同时削平双世界内存尖峰。
    func releaseHeavyTransientResources() {
        scratchProjectedTroops.removeAll(keepingCapacity: false)
        invalidateSurface(release: true)
        settlementGrowth = SettlementBatchGrowth()
        placedCities.removeAll()
        cancelSettlementRoutesBuild()
        palaceAssets?.cancelDetails(for: self)
        settlementTrim.invalidate()
        studies.invalidate()
        groveAttempt = nil
        landscapePlots = LandscapePlots()
        cultivatedGround = nil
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
        postRevealWarmupPending = false
        postRevealWarmup = nil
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
        airViewport = SkyViewport()
        gpuAirPool.reset()
        gpuWeatherActive = false
        clearWeatherField()
    }

    /// v39.3.7：后台零卡顿烘焙 GPU Compute 3D MDOW 地形晕渲贴图（激活 `TerrainComputePipeline`）。
    func bakeProceduralReliefAsync(for targetMap: WorldMap) {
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
        let detailRegion = Energy.hot ? nil : mapCopy.meta.regionalMapRegion
        DispatchQueue.global(qos: .utility).async { [weak self] in
            autoreleasepool {
                var atlas = PixelMapAtlas.rasterize(from: mapCopy, width: bakeW)
                if let region = detailRegion {
                    atlas.refineRegionalRelief(region: region)
                }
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

    func rebuildBadgeCacheIfNeeded() {
        guard badgeCacheDirty else { return }
        badgeCacheDirty = false
        troopBadgeRevision &+= 1
        spriteBadgeCache.removeAll(keepingCapacity: true)
        spriteBadgeCache.reserveCapacity(armySprites.count)
        badgeIndex.removeAll(keepingCapacity: true)
        badgeIndex.reserveCapacity(armySprites.count)
        hasPriorityBadge = false
        for (index, s) in armySprites.enumerated() {
            let k = s.key
            if let ratio = troopBadgeRatios[k], ratio.isFinite, ratio > 0 {
                if !k.isEmpty && s.army > -100_000 {
                    badgeIndex[k] = badgeIndex[k] == nil ? index : -1
                    if s.selected || s.fighting || s.retreating { hasPriorityBadge = true }
                }
                spriteBadgeCache.append(DenseBadge(ratio: ratio, text: troopBadgeTexts[k] ?? "", color: troopBadgeColors[k],
                                                   garrison: s.army >= 0 && !s.selected && !s.fighting && !s.crossing &&
                                                       !s.embarked && !s.retreating && !s.manual && !s.reorganizing &&
                                                       !garrisons.isEmpty ? garrisons[k] : nil))
            } else {
                spriteBadgeCache.append(nil)
            }
        }
    }

    /// 切换世界卸载旧地图时主动释放重型顶点与墨场缓冲，防止真机内存叠加触发 Jetsam 闪退。
    func releaseResources() {
        released = true
        stopObservingSettlementResources()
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
        landChunks = nil
        provinceLines = nil
        rivers = nil
        extraRivers = nil
        relief = nil
        spriteMetaCache.removeAll(keepingCapacity: false)
        fieldSlotByKey.removeAll(keepingCapacity: false)
        fieldSlotKeys.removeAll(keepingCapacity: false)
        fieldSlotBuckets.removeAll(keepingCapacity: false)
        fieldSlotStudyKinds.removeAll(keepingCapacity: false)
        fieldSlotStudyCounts.removeAll(keepingCapacity: false)
        fieldActiveSlots.removeAll(keepingCapacity: false)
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
        ornamentPass = nil
        finePass = nil
        postRoadPass = nil
        seaLanes = nil
        infraLandmarks = nil
        metalLabels?.landmarkInstances = []
        infraLandmarkPool.reset()
        harbourAnchors.removeAll(keepingCapacity: false)
        lakeShelfHarbours.removeAll(keepingCapacity: false)
        submittedHarbours = nil
        uniquePorts.removeAll()
        pierOffsets.removeAll()
        seaLaneKey.removeAll(keepingCapacity: false)
        fortKey.removeAll(keepingCapacity: false)
        holyKey.removeAll(keepingCapacity: false)
        wonderKey.removeAll(keepingCapacity: false)
        ruinKey.removeAll(keepingCapacity: false)
        shownPrecincts.removeAll(keepingCapacity: false)
        precinctIndex.removeAll(keepingCapacity: false)
        route = nil
        simDaysPerSecond = 0
        combatClock = WeatherClock()
        smoothedSimDaysPerSecond = 0
        scratchSprites.removeAll(keepingCapacity: false)
        scratchGhosts.removeAll(keepingCapacity: false)
        scratchEvalPos.removeAll(keepingCapacity: false)
        scratchEvalVel.removeAll(keepingCapacity: false)
        scratchEvalMoving.removeAll(keepingCapacity: false)
        scratchTargetSpreadVec.removeAll(keepingCapacity: false)
        scratchSpreadVec.removeAll(keepingCapacity: false)
        scratchClusterHead.removeAll(keepingCapacity: false)
        scratchClusterNext.removeAll(keepingCapacity: false)
        scratchClusterScratch.removeAll(keepingCapacity: false)
        formationCandidates = FormationCandidates()
        culledWorldRect = .null
        invalidateSettlements()
        pathMotions.removeAll(keepingCapacity: false)
        arriving.removeAll(keepingCapacity: false)
        clearMarchInk()
        armyFramePending = false
        armySprites.removeAll(keepingCapacity: false)
        settlementDependencies = SettlementArmyDependencies()
        nextMarchSites.removeAll(keepingCapacity: false)
        dying.removeAll(keepingCapacity: false)
        deathDelays.removeAll(keepingCapacity: false)
        routePoints.removeAll(keepingCapacity: false)
        legFrom.removeAll(keepingCapacity: false)
        legTo.removeAll(keepingCapacity: false)
        legLead.removeAll(keepingCapacity: false)
        trajectories.removeAll(keepingCapacity: false)
        trajectoryClock = TrajectoryClock()
        smoothSpread.removeAll(keepingCapacity: false)
        nextSmoothSpread.removeAll(keepingCapacity: false)
        arrowMeshScratch.removeAll(keepingCapacity: false)
        scratchSiegeIndices.removeAll(keepingCapacity: false)
        contactMarkers = ContactMarkerLayout()
        siegeProjections.removeAll(keepingCapacity: false)
        siegeView = nil
        stationarySince.removeAll(keepingCapacity: false)
        smoothHeading.removeAll(keepingCapacity: false)
        combatOpponent.removeAll(keepingCapacity: false)
        marchGaits.removeAll(keepingCapacity: false)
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
        garrisons.removeAll(keepingCapacity: false)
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
        cancelSettlementRoutesBuild()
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
        airViewport = SkyViewport()
        gpuWeatherActive = false
        gpuWeatherMode = 0
        gpuWeatherIntensity = 0
        clearWeatherField()
    }
    var extraRiverKey: [[Float]] = []

    var wonderKey: [SIMD2<Float>] = []
    var ruinKey: [SIMD2<Float>] = []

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
            cancelSettlementRoutesBuild()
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
        var nationColorsChanged = lastNationColorCSS.count != next.meta.nations.count
        if !nationColorsChanged {
            for i in next.meta.nations.indices where lastNationColorCSS[i] != next.meta.nations[i].color {
                nationColorsChanged = true
                break
            }
        }
        if nationColorsChanged {
            lastNationColorCSS = next.meta.nations.map(\.color)
            nationColors = next.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
            invalidateSpriteMeta()
        }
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
                    self.frontierOutlines = self.chunkedBuffer(vertices, stride: 8, vertsPerPrimitive: 6, width: next.width, height: next.height)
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

    var workRevision = MapWorkRevision()
    private var lastCapitalKey: [Int] = []
    private var lastNationColorCSS: [String] = []
    var borderWide = Set<Int>()
    var onOutlines: (() -> Void)?

    var reveal: Float = 1
    var postRevealWarmupPending = false
    var postRevealWarmup: (() -> Void)?
    var base: (land: [Float], terrain: [Float], owners: [Int], palette: [RGB])? { didSet { revealTerrain = nil } }
    var revealFields: MTLBuffer?
    var revealFieldData: [Float]?
    var revealTerrain: MTLBuffer?

    var display = DisplaySettings()
    let colorBufferPool = MapBufferPool()
    let prevColorBufferPool = MapBufferPool()
    var shade: [Float] = []
    var terrainBase: [Float]? { didSet { invalidateLandscape() } }
    var landscape: MTLBuffer?
    var landscapeRevision: UInt64 = 0
    var bakingLandscape = false
    var baseBlend = MapArtworkBlend()
    var wantsLandscape: Bool {
        display.landscapeBase == true && mode == .political && fills == nil && viewKey.isEmpty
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
            var color: SIMD3<Float>? = nil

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
            var color: SIMD3<Float>? = nil
        }
        private(set) var blooms = [Bloom]()
        private(set) var vertices = [Float]()
        private struct Engagement {
            let pair: Contact
            let point: SIMD2<Float>
            var onset: Bool
            var color: SIMD3<Float>? = nil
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

        mutating func track(_ id: String, against other: String, at point: SIMD2<Float>, onset: Bool,
                            color: SIMD3<Float>? = nil) {
            guard !id.isEmpty, !other.isEmpty, id != other, point.x.isFinite, point.y.isFinite else { return }
            let pair = Contact(first: min(id, other), second: max(id, other))
            // Both armies report the same midpoint. Either one may have just
            // arrived, or both may have been fighting different opponents.
            if let i = slots[pair] {
                if onset { engagements[i].onset = true }
                if engagements[i].color == nil { engagements[i].color = color }
                return
            }
            let joining = !previousSlots.isEmpty && previousSlots[pair] == nil
            slots[pair] = engagements.count
            engagements.append(Engagement(pair: pair, point: point, onset: onset || joining, color: color))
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
                engage(e.pair.first, against: e.pair.second, at: e.point, now: now, scale: scale,
                       onset: e.onset && !paused, color: e.color)
            }
            finishContacts(now: now, paused: paused)
        }

        // A lone anchor or a clipped trail has no fading triangles to repaint.
        // Keep all world samples so panning back can reconstruct the same tail.
        private var drewTrail = false
        func animating(at now: Double) -> Bool {
            drewTrail || blooms.contains { $0.pair == nil || $0.released != nil || now - $0.time < 0.86 }
        }

        /// A live contact keeps one quiet stain. Resuming a saved fight
        /// or panning back over it must not replay its first impact.
        mutating func engage(_ id: String, against other: String, at p: SIMD2<Float>,
                             now: Double, scale: Float, onset: Bool, color: SIMD3<Float>? = nil) {
            guard !id.isEmpty, !other.isEmpty, id != other, now.isFinite,
                  p.x.isFinite, p.y.isFinite, scale.isFinite, scale > 0 else { return }
            let pair = Contact(first: min(id, other), second: max(id, other))
            if let i = blooms.firstIndex(where: { $0.pair == pair && $0.released == nil }) {
                if blooms[i].color == nil { blooms[i].color = color }
                // A moving front leaves its first splash behind. The quiet
                // live stain follows the pair, without dragging that splash.
                if let first = blooms[i].impact, hypot(first.x - p.x, first.y - p.y) * scale > 4 {
                    let start = blooms[i].time
                    blooms[i].impact = nil
                    blooms[i].time = now - 1
                    if now - start < 0.86 && blooms.count < 24 {
                        blooms.append(Bloom(point: first, time: start, color: blooms[i].color))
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
            blooms.append(Bloom(point: p, time: onset ? now : now - 1, pair: pair, impact: onset ? p : nil, seen: true, color: color))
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
                             moving: Bool, controlled: Bool, contact: Bool, color: SIMD3<Float>? = nil) {
            guard !key.isEmpty, point.x.isFinite, point.y.isFinite, now.isFinite,
                  scale.isFinite, scale > 0 else { return }
            let value = Mark(point: point, time: now)
            if controlled && (moving || trails[key] != nil) && (trails.count < 24 || trails[key] != nil) {
                trails[key, default: Trail()].append(value, scale: scale)
                if let color { trails[key]?.color = color }
            }
            guard contact, blooms.count < 24 else { return }
            // 多支部队在同一处交锋，扩散只触发一次，不叠成一团黑斑。
            if !blooms.contains(where: {
                now - $0.time < 0.6 && hypot($0.point.x - point.x, $0.point.y - point.y) * scale < 21
            }) { blooms.append(Bloom(point: point, time: now, color: color)) }
        }

        private mutating func vertex(_ p: SIMD2<Float>, _ rgb: SIMD3<Float>, _ a: Float) {
            vertices.append(p.x)
            vertices.append(p.y)
            vertices.append(rgb.x)
            vertices.append(rgb.y)
            vertices.append(rgb.z)
            vertices.append(a)
        }

        mutating func compose(now: Double, scale: Float, atlas: Bool, dark: Bool, visible: CGRect = .null) {
            drewTrail = false
            vertices.removeAll(keepingCapacity: true)
            guard now.isFinite, scale.isFinite && scale > 0 else { return }
            for (key, trail) in trails where (trail.marks.last?.time ?? 0) + 0.92 <= now {
                trails.removeValue(forKey: key)
            }
            blooms.removeAll { bloom in
                if let end = bloom.released { return now - end >= 0.38 }
                return bloom.pair == nil && now - bloom.time >= 0.86
            }
            func resolvePigment(_ raw: SIMD3<Float>?, fallback: SIMD3<Float>) -> SIMD3<Float> {
                guard let raw else { return fallback }
                let luma = raw.x * 0.299 + raw.y * 0.587 + raw.z * 0.114
                let saturated = raw * 1.22 - SIMD3<Float>(repeating: luma * 0.22)
                let gain = 1 - 0.12 * luma
                let pigment = SIMD3(min(1, max(0, saturated.x)) * gain,
                                    min(1, max(0, saturated.y)) * gain,
                                    min(1, max(0, saturated.z)) * gain)
                func smoothstep(_ low: Float, _ high: Float) -> Float {
                    let fraction = min(1, max(0, (luma - low) / (high - low)))
                    return fraction * fraction * (3 - 2 * fraction)
                }
                let paleDrop = smoothstep(0.74, 0.96) * 0.55
                let darkLift = (1 - smoothstep(0.06, 0.22)) * 0.65
                let toned = pigment + (pigment * SIMD3<Float>(0.76, 0.74, 0.72) - pigment) * paleDrop
                let lifted = toned * 1.45 + SIMD3<Float>(0.055, 0.052, 0.058)
                let result = toned + (lifted - toned) * darkLift
                return SIMD3(min(1, result.x), min(1, result.y), min(1, result.z))
            }
            let fallback = atlas ? SIMD3<Float>(0.04, 0.15, 0.16) : SIMD3<Float>(0.15, 0.12, 0.09)
            let rim = atlas ? SIMD3<Float>(0.71, 0.89, 0.81) : SIMD3<Float>(0.96, 0.79, 0.52)
            // Expand by the maximum stroke half-width. Reject only if both ends
            // lie beyond the same side, including after a large change in zoom.
            let clip = !visible.isNull && !visible.isInfinite
            let pad = 4 / scale
            let minX = Float(visible.minX) - pad, maxX = Float(visible.maxX) + pad
            let minY = Float(visible.minY) - pad, maxY = Float(visible.maxY) + pad
            for trail in trails.values where trail.marks.count >= 2 {
                let pigment = resolvePigment(trail.color, fallback: fallback)
                var distance: Float = 0
                for i in (1..<trail.marks.count).reversed() {
                    let a = trail.marks[i-1], b = trail.marks[i]
                    let age = Float(max(0, now - b.time)) / 0.92
                    if age >= 1 || distance >= 64 { break }
                    let delta = b.point - a.point
                    let length = hypot(delta.x, delta.y)
                    if length < 0.00001 { continue }
                    if clip && (max(a.point.x, b.point.x) < minX || min(a.point.x, b.point.x) > maxX ||
                                max(a.point.y, b.point.y) < minY || min(a.point.y, b.point.y) > maxY) {
                        // Clipped length still counts towards the 64-point falloff.
                        distance += length * scale
                        continue
                    }
                    let strength = (1 - age) * (1 - distance / 64)
                    let width = (1.5 + 2.2 * strength) / scale
                    let normal = SIMD2(-delta.y, delta.x) / length * width
                    let alpha = strength * (dark ? 0.68 : 0.60)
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
            drewTrail = !vertices.isEmpty
            for bloom in blooms {
                let bloomPigment = resolvePigment(bloom.color, fallback: fallback)
                let bloomRim = bloomPigment * 0.58 + rim * 0.42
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
                        vertex(center, bloomPigment, fade * 0.78)
                        vertex(center + last, bloomPigment, 0)
                        vertex(center + p, bloomPigment, 0)
                        // 淡润外缘先于墨心展开，接触后自行淡出，无持续频闪。
                        vertex(center + last * 0.60, bloomRim, 0)
                        vertex(center + last, bloomRim, fade * 0.46)
                        vertex(center + p, bloomRim, fade * 0.46)
                        vertex(center + p, bloomRim, fade * 0.46)
                        vertex(center + p * 0.60, bloomRim, 0)
                        vertex(center + last * 0.60, bloomRim, 0)
                    }
                    last = p
                }
            }
        }
    }


    var inkProjectionCamera: MapCamera?
    var inkProjectionSize: CGSize = .zero
    func projectCombatInk() {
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

    var marchInk = MarchInk()
    var combatClock = WeatherClock()
    var awaitingContact = Set<String>()
    let marchInkPool = MapBufferPool()
    var allowsMarchInk: Bool {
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
        var watched = false
        var cityGate: CityGate?
        var cityProvince: Int?
        var travel = ""
        var crossing = false
        var passenger: String?
        var transfer: ShoreTransfer?
        var siege: SiegeMarker?

        var allowsCityMarch: Bool {
            army >= 0 && !key.isEmpty && !retreating && !embarked && !crossing && !reorganizing &&
                (travel == "moving" || travel == "arrived")
        }
    }

    /// v16.4.0：客户端 120Hz 路径参数化航位推演器（Path-Parametric Dead Reckoner）
    struct PathMotionState {
        var hash: UInt32
        var points: [SIMD2<Float>]
        var cumDist: [Float]
        var totalDist: Float
        var localDist: Float
        var visibleLeg = 0
        var speedPerSimDay: Float
        var phaseAdjustment: Float = 0
        private var catchUpVelocity: Float = 0
        private var limitedStride: Float = 0
        private var recoverySpeed: Float = 0
        private var recoveryBlend: Float = 0
        private static let rampSeconds: Float = 0.25
        private static let correctionSeconds: Float = 3.25
        private static let contactSeconds = 2.75
        private(set) var displayedSpeed: Float = 0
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
            self.lastAnchor = anchor
            self.lastUpdateTime = now
            self.lastServerTime = now
        }

        // Re-sending a moving order without positional progress is not a
        // fresh motion sample. Do not keep extending the prediction horizon.
        func anchorChanged(_ point: SIMD2<Float>, at now: Double) -> Bool {
            guard now.isFinite, now >= lastServerTime else { return false }
            let d = point - lastAnchor
            let tolerance: Float = now - lastServerTime >= 0.10 ? 0.0001 : 0.025
            return d.x * d.x + d.y * d.y > tolerance * tolerance
        }

        mutating func confirmAnchor(_ point: SIMD2<Float>, distance: Float, at now: Double) {
            guard now.isFinite, now >= lastServerTime, distance.isFinite,
                  point.x.isFinite, point.y.isFinite else { return }
            let before = confirmedDist
            acknowledge(distance)
            if confirmedDist > before { lastServerTime = now }
            lastAnchor = point
        }

        mutating func acknowledge(_ distance: Float) {
            guard distance.isFinite else { return }
            confirmedDist = min(totalDist, max(confirmedDist, distance))
        }

        mutating func resetClock(_ instant: Double) {
            lastUpdateTime = instant
            catchUpVelocity = 0
            limitedStride = 0
            displayedSpeed = 0
            phaseAdjustment = 0
        }

        /// 升速过滤推演间隔的尖峰。降档时先收回旧倍速的惯性，避免继续按快进速度向前预测。
        static func presentationRate(previous: Double, requested: Double, dt: Double) -> (end: Double, mean: Double) {
            guard requested.isFinite, requested > 0.001 else { return (0, 0) }
            guard previous.isFinite, previous > 0.001, previous != requested else { return (requested, requested) }
            var rate = min(previous, requested * 1.2)
            let interval = MarchFrame.elapsed(dt)
            // Run the global speed filter once for the whole roster. Its
            // target changes with the current rate. Use the mean over the
            // frame so a late display callback doesn't apply the final speed
            // retroactively to every step leading up to it.
            let count = max(1, Int(ceil(interval * 120 - 0.000001)))
            let weight = 1 - exp(-8 * interval / Double(count))
            var sum = 0.0
            for _ in 0..<count {
                let target = min(requested, max(1.5, rate * 1.55))
                let next = rate + (target - rate) * weight
                sum += (rate + next) * 0.5
                rate = next
            }
            return (rate, sum / Double(count))
        }

        static func landing(_ step: ShoreTransfer, target: SIMD2<Float>, now: CFTimeInterval) -> Self? {
            guard step.landing else { return nil }
            // This path is only sampled by Arrival. No speculative sea motion.
            return Self(hash: 0, start: step.ship, waypoints: [step.land, target],
                        speedPerSimDay: 1, anchor: target, now: now)
        }

        // A route can be republished more often than its next rendered frame.
        // Preserve that frame's starting clock and pace only on the shared road.
        // A reversal must start at the junction without inheriting forward speed.
        private mutating func continueMarch(from old: Self, visible: SIMD2<Float>) {
            guard old.lastUpdateTime <= lastUpdateTime else { return }
            let prev = old.sample(atDist: old.localDist)
            let delta = prev.pos - visible
            guard delta.x * delta.x + delta.y * delta.y < 0.0004 else { return }
            let next = sample(atDist: localDist)
            guard prev.tangent.x * next.tangent.x + prev.tangent.y * next.tangent.y > 0.995 else { return }
            lastUpdateTime = old.lastUpdateTime
            displayedSpeed = old.displayedSpeed
            if needsConfirmedStep && old.needsConfirmedStep {
                catchUpVelocity = old.catchUpVelocity
                limitedStride = old.limitedStride
                recoverySpeed = old.recoverySpeed
                recoveryBlend = old.recoveryBlend
            }
            if lastAnchor == old.lastAnchor { lastServerTime = old.lastServerTime }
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
                let from = old.project(point: visible, near: old.localDist)
                let to = old.project(point: anchor, near: max(old.localDist, old.confirmedDist))
                // A delayed gate update may arrive after the flag crossed it.
                // Stay on the shared forward leg instead of walking back.
                if from.dist > to.dist, from.perpErr < 0.02, to.perpErr < 0.125,
                   var ahead = Self(hash: hash, start: anchor, waypoints: waypoints,
                                    speedPerSimDay: speed, anchor: anchor, now: now) {
                    let projected = ahead.project(point: visible, near: from.dist - to.dist)
                    // Compare distance along the old shore, not the straight
                    // chord across a bend. A different branch or U-turn must
                    // still rejoin at the order's actual point of departure.
                    let travelled = from.dist - to.dist
                    let fresh = to.dist > old.confirmedDist && anchor != old.lastAnchor
                    if to.perpErr < 0.02, projected.dist > 0, projected.perpErr < 0.02,
                       abs(projected.dist - travelled) < 0.04 {
                        ahead.localDist = projected.dist
                        // A refreshed route window can change its hash while
                        // the actual order is still at the same gate.
                        if !fresh { ahead.lastServerTime = old.lastServerTime }
                        ahead.continueMarch(from: old, visible: visible)
                        return ahead
                    }
                    // A slightly off-line fix behind the flag is harmless
                    // only on the same straight leg with the same next gate.
                    // Keep the exact visible point and the entire road ahead.
                    let leg = old.sample(atDist: from.dist).leg
                    if to.dist >= old.cumDist[leg], to.perpErr < travelled * 0.05,
                       ahead.points[1] == old.points[leg + 1],
                       var shared = Self(hash: hash, start: old.points[leg], waypoints: waypoints,
                                         speedPerSimDay: speed, anchor: anchor, now: now) {
                        shared.localDist = from.dist - old.cumDist[leg]
                        shared.acknowledge(to.dist - old.cumDist[leg])
                        if !fresh { shared.lastServerTime = old.lastServerTime }
                        shared.continueMarch(from: old, visible: visible)
                        return shared
                    }
                }
                if from.perpErr < 0.02 && to.perpErr < 0.02 && from.dist < to.dist {
                    for i in old.points.indices where old.cumDist[i] > from.dist && old.cumDist[i] < to.dist {
                        path.append(old.points[i])
                    }
                } else if from.perpErr < 0.02 && to.perpErr < 0.02 && from.dist > to.dist {
                    // 旧命令预测过弯后才收到撤回命令，先沿原路返回分叉点。
                    for i in old.points.indices.reversed() where old.cumDist[i] < from.dist && old.cumDist[i] > to.dist {
                        path.append(old.points[i])
                    }
                }
            }
            if needsBridge { path.append(anchor) }
            let prefixCount = path.count
            path.append(contentsOf: waypoints)
            guard var next = Self(hash: hash, start: visible, waypoints: path,
                                  speedPerSimDay: speed, anchor: anchor, now: now) else { return nil }
            if prefixCount > 0 {
                // A bridge can pass through the anchor before it reaches the
                // intended junction. Count the nondegenerate legs built above.
                var previous = visible
                var leg = 0
                for p in path.prefix(prefixCount) where hypot(p.x - previous.x, p.y - previous.y) > 0.0001 {
                    previous = p
                    leg += 1
                }
                next.acknowledge(next.cumDist[leg])
            }
            if overland, let previous { next.continueMarch(from: previous, visible: visible) }
            return next
        }

        // A land snapshot may drop the whole route before announcing a
        // halt. A viewport-sized correction cannot fit in the jitter ring.
        static func needsApproach(from origin: SIMD2<Float>?, to target: SIMD2<Float>, scale: Double) -> Bool {
            guard let origin, scale.isFinite, scale > 0 else { return false }
            let offset = target - origin
            let span = Float(510 * 0.85 / scale)
            return offset.x * offset.x + offset.y * offset.y > span * span
        }

        /// 保留原弧长和转折点，不把途中的折线抽成四个点后再切一条跨海的弦。
        /// 独立的收步时间不受自适应网络延迟变化或后续同坐标状态帧挤压。
        struct Arrival {
            let path: PathMotionState?
            let origin, join, target: SIMD2<Float>
            let arc, length, direction: Float
            let duration: Double
            let manualStep: Bool
            private let carriesPace: Bool
            private var entrySpeed: Float = 0
            private var brakingOnly = false
            private var currentSpeed: Float = 0
            private var travelled: Float = 0
            private var cruiseSpeed: Float = 0
            private var entryRamp = PathMotionState.rampSeconds
            private(set) var elapsed: Double = 0
            var lastFrame: Double

            init?(path: PathMotionState?, visible: SIMD2<Float>, target: SIMD2<Float>,
                  scale: Double, now: Double, manualStep: Bool, previous: Self? = nil) {
                guard visible != target else { return nil }
                let path = path ?? previous?.remainingRoute
                var end = visible
                var along: Float = 0
                if let path {
                    let projection = path.project(point: target, near: max(path.confirmedDist, path.localDist))
                    // 接战点落在刚走过的路段时，回到确认点也须沿弯道收步。
                    let forward = projection.dist > path.localDist && projection.perpErr <= 3
                    let reverse = projection.dist < path.localDist && projection.perpErr < 0.02
                    if forward || reverse {
                        end = path.sample(atDist: projection.dist).pos
                        along = projection.dist - path.localDist
                    }
                }
                let distance = abs(along) + hypot(target.x - end.x, target.y - end.y)
                guard distance.isFinite, distance > 0.001 else { return nil }
                self.path = path
                self.origin = visible
                self.join = end
                self.target = target
                self.arc = abs(along)
                self.direction = along < 0 ? -1 : 1
                self.length = distance
                let regular = min(0.85, 0.115 + Double(distance) * max(0.1, scale) / 630)
                // If a slow frame limited a forward correction, include the
                // remaining approach in that correction. Compressing it into
                // the usual stop would simply move the jump to first contact.
                var stop = regular
                if !manualStep, along > 0, let path, path.limitedStride > 0, path.needsConfirmedStep {
                    let pace = max(path.displayedSpeed, Float(510 / max(0.20, scale)))
                    stop = max(stop, min(1.35, Double(distance) / Double(pace) * 8 / 7))
                }
                var incoming = path?.displayedSpeed ?? 0
                if path == nil, let previous {
                    let old = previous.target - visible, next = target - visible
                    if old.x * next.x + old.y * next.y > 0 { incoming = previous.currentSpeed }
                }
                self.currentSpeed = incoming
                // Contact can arrive in the same snapshot as a large correction,
                // before advance() had a chance to establish its recovery speed.
                // At close zoom do not compress several viewports into the normal
                // stop. Keep the regular timing at map scale and on manual moves.
                if !manualStep, along >= 0, stop == regular, (path?.recoverySpeed ?? 0) == 0 {
                    // At the 12x city view allow one second. At the 34x
                    // model view use the full contact window.
                    let closeLimit = min(PathMotionState.contactSeconds, scale / 12)
                    // Keep at most twice the ordinary 510 pt/s correction
                    // as the desired mean before enforcing the time budget.
                    let transit = Double(distance) * scale / 1020
                    stop = max(regular, min(closeLimit, transit))
                    if stop > regular {
                        let ramp = PathMotionState.rampSeconds
                        let span = Float(stop) - ramp
                        let start = min(incoming, distance / span)
                        self.entrySpeed = start
                        self.cruiseSpeed = (distance - 0.5 * ramp * start) / span
                    }
                }
                self.carriesPace = stop > regular
                if !manualStep, along > 0, let path, path.recoverySpeed > 0, path.needsConfirmedStep,
                   distance > 1.5 * max(path.recoverySpeed, path.displayedSpeed) * PathMotionState.rampSeconds {
                    // Preserve the incoming stride, then cruise and brake on the
                    // remaining arc. Area under these ramps is the distance.
                    let ramp = PathMotionState.rampSeconds
                    let start = path.displayedSpeed
                    let left = distance - 0.5 * ramp * start
                    let approach = Double(ramp + left / max(path.recoverySpeed, start))
                    // Leave room to slow down on a late handoff instead of
                    // holding catch-up speed all the way to the final brake.
                    let reserve = min(0.10, max(0, (PathMotionState.contactSeconds - approach) * 0.25))
                    let limit = min(PathMotionState.contactSeconds, max(regular, approach + reserve))
                    stop += Double(path.recoveryBlend) * (limit - stop)
                    if Float(stop) >= 2 * ramp {
                        self.entrySpeed = start
                        // Carry the actual incoming speed. A slower cruise can
                        // start sooner, while keeping the full braking distance.
                        // Integrating the two linear ramps must still cover
                        // exactly the remaining path, including every turn.
                        let steady = left / (Float(stop) - ramp)
                        let change = abs(start - steady) / max(0.001, steady)
                        if steady > start || approach >= regular {
                            // Never compress a large change into a short step.
                            let shortest = min(ramp, max(0.10, ramp * change * 1.15))
                            entryRamp = ramp + (shortest - ramp) * path.recoveryBlend
                        }
                        let span = Float(stop) - 0.5 * (entryRamp + ramp)
                        self.cruiseSpeed = (distance - 0.5 * entryRamp * start) / span
                    }
                }
                // Close contact after a catch-up may leave less road than a
                // full acceleration/braking pair. Brake from the actual stride
                // instead of abruptly switching back to a fresh ease-in curve.
                if !manualStep, along > 0, incoming > 0, path?.needsConfirmedStep == true,
                   cruiseSpeed == 0, Double(2 * distance / incoming) < regular {
                    stop = Double(2 * distance / incoming)
                    brakingOnly = true
                }
                self.duration = stop
                self.lastFrame = previous?.lastFrame ?? now
                self.manualStep = manualStep
            }

            var done: Bool { elapsed >= duration }
            private var distanceAtElapsedTime: Float {
                if done { return length }
                if elapsed <= 0 { return 0 }
                let t = Float(elapsed / duration)
                let d: Float
                if brakingOnly {
                    d = length * t * (2 - t)
                } else if cruiseSpeed > 0 {
                    let ramp = PathMotionState.rampSeconds
                    let time = Float(elapsed), left = Float(duration - elapsed)
                    if time < entryRamp {
                        d = time * (entrySpeed + (cruiseSpeed - entrySpeed) * 0.5 * time / entryRamp)
                    } else if left < ramp {
                        d = length - 0.5 * cruiseSpeed * left * left / ramp
                    } else {
                        d = 0.5 * entrySpeed * entryRamp + cruiseSpeed * (time - 0.5 * entryRamp)
                    }
                } else if carriesPace {
                    // Cruise for 3/4, then brake linearly to zero. The area
                    // under the speed curve is 7/8 of pace × duration.
                    d = length * (t <= 0.75 ? 8 * t / 7 : 1 - 16 * (1 - t) * (1 - t) / 7)
                } else {
                    d = length * (t + t * t * (1 - t))
                }
                return min(length, max(0, d))
            }

            // A changed battle target or a new march can interrupt the stop
            // before it reaches the next bend. Resume on that exact arc.
            var remainingRoute: PathMotionState? {
                guard var road = path, arc > 0 else { return nil }
                let d = travelled
                guard d <= arc else { return nil }
                if direction > 0 { road.acknowledge(road.localDist + arc) }
                road.localDist += direction * d
                road.lastUpdateTime = lastFrame
                road.displayedSpeed = direction > 0 ? currentSpeed : 0
                return road
            }

            var position: SIMD2<Float> {
                if done { return target }
                if elapsed <= 0 { return origin }
                let d = travelled
                if let path, d < arc {
                    return path.sample(atDist: path.localDist + direction * d).pos
                }
                guard length > arc else { return target }
                return join + (target - join) * min(1, max(0, (d - arc) / (length - arc)))
            }

            @discardableResult
            mutating func advance(to now: Double, playing: Bool) -> Double {
                let dt = MarchFrame.elapsed(now - lastFrame)
                guard dt > 0 else { return 0 }
                lastFrame = now
                guard playing || manualStep else { return 0 }
                let prior = travelled
                elapsed = min(duration, elapsed + dt)
                travelled = max(prior, distanceAtElapsedTime)
                currentSpeed = (travelled - prior) / Float(max(0.001, dt))
                return dt
            }
        }

        // Unlike extrapolation, confirmed travel must finish even after
        // updates go quiet. Allow for Float rounding on long routes.
        var needsConfirmedStep: Bool {
            confirmedDist - localDist > max(0.0005, 8 * confirmedDist.ulp)
        }

        mutating func advance(to now: CFTimeInterval, simDaysPerSec: Double, scale: Double = 1) {
            let dt = MarchFrame.elapsed(now - lastUpdateTime)
            guard dt > 0 else { return }
            guard simDaysPerSec.isFinite, simDaysPerSec > 0.001 else {
                resetClock(now)
                return
            }
            lastUpdateTime = now
            let prior = localDist
            let baseVel = Double(speedPerSimDay) * simDaysPerSec
            // Re-evaluate silence and phase along a 15/24 Hz frame. A long
            // pause consumes just the final safe step, never its backlog.
            let count = dt <= MarchFrame.step ? 1 : (dt <= 2 * MarchFrame.step ? 2 : 3)
            let interval = dt / Double(count)
            for i in 0..<count {
                let end = now - Double(count - 1 - i) * interval
                advanceStep(dt: interval, baseVel: baseVel, end: end)
            }
            // Bound only the extra catch-up distance. Never slow the chosen
            // game rate. On slow displays keep the previous limited stride
            // as the gap shrinks so even multi-screen corrections can finish.
            let gap = confirmedDist - prior
            let previousStride = limitedStride
            limitedStride = 0
            if gap > 0 {
                let nominal = Float(baseVel * 1.50)
                let floor = max(nominal, Float(510 / max(0.20, scale)))
                var ceiling: Float
                if dt > MarchFrame.step + 0.000001 && gap > floor {
                    // Keep at least 60% of the proportional correction and
                    // leave room to gain on a continuously moving target.
                    let stride = gap * Float(max(MarchFrame.step, dt * 0.60))
                    limitedStride = min(gap * Float(dt), max(previousStride, stride))
                    ceiling = max(floor, limitedStride / Float(dt), min(gap, Float(2 * baseVel)))
                } else {
                    ceiling = max(floor, gap)
                }
                if recoverySpeed > 0 || gap > floor * 3 {
                    // Enter progressively across three to seven seconds of
                    // ordinary correction. Keep that pace in world units.
                    if gap > floor * 3 {
                        let u = min(1, (gap / floor - 3) / 4)
                        recoveryBlend = max(recoveryBlend, u * u * (3 - 2 * u))
                    }
                    if recoverySpeed == 0 { recoverySpeed = 2 * floor }
                    recoverySpeed = max(recoverySpeed, gap / Self.correctionSeconds)
                    let accel = recoverySpeed / Self.rampSeconds
                    let accelerating = displayedSpeed + accel * Float(dt)
                    // Reserve enough road to brake *after* this step. A
                    // continuous stopping distance alone spends a full extra
                    // stride on 15 Hz frames, then slams on the brakes.
                    let step = accel * Float(dt)
                    let braking = (step * step + 2 * accel * gap).squareRoot() - step
                    let pace = max(nominal, min(recoverySpeed, accelerating, braking))
                    ceiling += recoveryBlend * (pace - ceiling)
                }
                let budget = ceiling * Float(dt)
                localDist = min(localDist, prior + budget)
                catchUpVelocity = min(catchUpVelocity, ceiling)
                // Keep the first leg beyond ordinary forward motion visible
                // when a correction would skip multiple turns in one frame.
                if localDist - prior > nominal * Float(dt), points.count > 2 {
                    let leg = sample(atDist: prior + nominal * Float(dt)).leg
                    if leg + 2 < cumDist.count, cumDist[leg + 2] <= localDist,
                       cumDist[leg + 1] > prior + 0.0001 {
                        localDist = cumDist[leg + 1]
                    }
                }
                if localDist < confirmedDist && !needsConfirmedStep {
                    localDist = confirmedDist
                    catchUpVelocity = 0
                }
            }
            if recoverySpeed > 0 && !needsConfirmedStep {
                recoverySpeed = 0
                recoveryBlend = 0
            }
            displayedSpeed = (localDist - prior) / max(0.001, Float(dt))
        }

        private mutating func advanceStep(dt: Double, baseVel: Double, end: Double) {
            // v17.8.0（#216 根治弱网走过头）：严禁 6.0s 盲目狂奔！
            // 超过 0.12s 静默即指数减速，超过 0.35s 平滑悬停等待服务端，绝不冲过头再被拉回！
            let age = max(0.0, end - lastServerTime)
            let silence = age >= MotionSmoothingV178.WeakNetMotion.maxExtrapolationSec
                ? age : max(0.0, age - 0.5 * dt)
            let step = Float(dt)
            // Integrate the decaying phase offset over the step. Its initial
            // value would otherwise bias a slower display toward overshoot.
            var meanOffset = phaseAdjustment
            if phaseAdjustment != 0 {
                let decay = exp(-step * 3.8)
                if step > 0.0001 { meanOffset *= (1 - decay) / (step * 3.8) }
                phaseAdjustment *= decay
                if abs(phaseAdjustment) < 0.0001 { phaseAdjustment = 0 }
            }
            let nextDist = MotionSmoothingV178.WeakNetMotion.advanceMonotonic(
                currentDist: Double(localDist),
                totalDist: Double(totalDist),
                baseVel: baseVel,
                phaseRate: 1 + Double(meanOffset),
                silenceSec: silence,
                dt: dt
            )
            // 只对已确认的缺口做临界阻尼。补走从当前速度起步，不能越过确认点后继续滑行。
            let prior = localDist
            let gap = confirmedDist - prior
            if gap > 0 {
                let frequency: Float = 18
                let decay = exp(-frequency * step)
                let slope = frequency * gap - catchUpVelocity
                let remaining = max(0, (gap + slope * step) * decay)
                catchUpVelocity = max(0, (catchUpVelocity + frequency * slope * step) * decay)
                localDist = max(prior, confirmedDist - remaining)
            }
            localDist = min(totalDist, max(Float(nextDist), localDist))
            if localDist >= confirmedDist { catchUpVelocity = 0 }
        }

        func sample(atDist d: Float) -> (pos: SIMD2<Float>, tangent: SIMD2<Float>, reachedEnd: Bool, leg: Int) {
            let clamped = min(totalDist, max(0, d))
            let n = points.count
            if n < 2 { return (points.first ?? .zero, SIMD2(1, 0), true, 0) }
            if clamped >= totalDist - 1e-4 {
                let a = points[n - 2], b = points[n - 1]
                let delta = b - a
                let len = hypot(delta.x, delta.y)
                let tan = len > 1e-4 ? (delta / len) : SIMD2(1, 0)
                return (b, tan, true, n - 2)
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
            return (pos, tan, false, seg)
        }

        func project(point p: SIMD2<Float>, near progress: Float? = nil) -> (dist: Float, perpErr: Float) {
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
                // At a ford or an out-and-back, the same point belongs to
                // multiple legs. Only break true geometric ties by progress.
                let along = cumDist[i] + t * (cumDist[i + 1] - cumDist[i])
                let better: Bool
                if let progress, abs(errSq - bestErrSq) <= 1e-8 {
                    let delta = abs(along - progress), prior = abs(bestDist - progress)
                    better = delta < prior || (delta == prior && along > bestDist)
                } else {
                    better = errSq < bestErrSq
                }
                if better {
                    bestErrSq = errSq
                    bestDist = along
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
            flights.suspend()
            for key in Array(cityMarches.keys) { cityMarches[key]?.resetClock(instant) }
            for key in Array(arriving.keys) { arriving[key]?.lastFrame = instant }
            for key in Array(pathMotions.keys) { pathMotions[key]?.resetClock(instant) }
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
    private var scratchTargetSpreadVec: [SIMD2<Float>] = []
    private var scratchSpreadVec: [SIMD2<Float>] = []
    private var scratchClusterHead: [Int64: Int] = [:]
    private var scratchClusterNext: [Int] = []
    private var scratchClusterScratch: [Int] = []
    private var formationCandidates = FormationCandidates()
    /// v42.0.6：每军团静态渲染元数据预索引缓存（仅在兵团列表/时代/图集变化时重建，120Hz 行军/交战帧循环零字符串开关、零样式查表、零稳定种子哈希）。
    private struct SpriteStaticMeta {
        let isGhost: Bool
        let isFresh: Bool
        let deathDelay: Double
        let role: String
        let resolvedRole: String
        let isNaval: Bool
        let isPort: Bool
        let color: RGB
        let pieceColor: RGB
        let tokenEligible: Bool
        let seed: Float
        let sizeFactor: Float
        let baseTier: Int
        let defaultFigurine: FieldMiniatures.Key?
        let landingFigurine: FieldMiniatures.Key?
        let defaultSlot: Int
        let landingSlot: Int
        let defaultStudyKind: StudyKind?
        let landingStudyKind: StudyKind?
    }
    private var spriteMetaCache: [SpriteStaticMeta] = []
    private var spriteMetaSignature: (rev: UInt64, dyingCount: Int, era: String, drawFig: Bool, colors: Int, styles: Int, hasPlate: Bool, hasWake: Bool) = (UInt64.max, -1, "", false, -1, -1, false, false)
    private var fieldSlotByKey: [FieldMiniatures.Key: Int] = [:]
    private var fieldSlotKeys: [FieldMiniatures.Key] = []
    private var fieldSlotBuckets: [[PalaceAssets.Placement]] = []
    private var fieldSlotStudyKinds: [StudyKind?] = []
    private var fieldSlotStudyCounts: [Int] = []
    private var fieldActiveSlots: [Int] = []
    var compactArmies = false
    private var markerGroups = MapMarkerGroups()
    var groupsOrdinaryUnits = false {
        didSet {
            if oldValue != groupsOrdinaryUnits {
                armyFramePending = true
                submittedTroops = nil
            }
        }
    }
    private var canGroupMarkers: Bool {
        groupsOrdinaryUnits && portraitOverview.stage.rawValue >= PortraitMapOverview.Stage.units.rawValue
    }
    var markerGroupingChanged: Bool {
        markerGroups.needsUpdate(enabled: canGroupMarkers, zoom: camera.scale)
    }
    // 保留完整名册供镜头追踪。仅在换档或换编制时重新判定是否有需要绘制的军标。
    var portraitOverview = PortraitMapOverview.normal {
        didSet {
            guard oldValue != portraitOverview else { return }
            metalLabels?.portraitOverview = portraitOverview
            submittedTroops = nil
            submittedHarbours = nil
            armyFramePending = !armySprites.isEmpty
            hasOverviewMarker = portraitOverview.compactUnits && armySprites.contains(where: showsMarker)
        }
    }
    func showsMarker(_ s: ArmySprite) -> Bool {
        guard portraitOverview.compactUnits else { return true }
        return portraitOverview.showsMarker(army: s.army, port: s.army <= -100_000 && s.unit == "Port",
            selected: s.selected, manual: s.manual, watched: s.watched, fighting: s.fighting,
            retreating: s.retreating, besieging: s.siege != nil, banner: s.banner)
    }
    private var hasOverviewMarker = false
    private var needsArmyPresentation: Bool { !portraitOverview.compactUnits || hasOverviewMarker }
    private var armyLOD: ArmyMapLOD {
        let fit = min(Double(lastViewportSize.width) / max(1, Double(map.width)),
                      Double(lastViewportSize.height) / max(1, Double(map.height)))
        return ArmyMapLOD(fit: fit)
    }
    var usesCompactArmies: Bool {
        portraitOverview.compactUnits || (lastViewportSize.width > 1 && lastViewportSize.height > 1 &&
            armyLOD.compact(scale: camera.scale, wasCompact: compactArmies))
    }
    var pathMotions: [String: PathMotionState] = [:]
    private var finishingConfirmedMarch = false
    var hasActivePathMotions: Bool {
        guard needsArmyPresentation else { return false }
        if gateAnimating && simDaysPerSecond > 0.001 { return true }
        if !arriving.isEmpty &&
            (simDaysPerSecond > 0.001 || arriving.values.contains(where: { $0.manualStep })) { return true }
        guard simDaysPerSecond > 0.001, !pathMotions.isEmpty else { return false }
        if finishingConfirmedMarch { return true }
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
    var lastViewportSize: CGSize = .zero
    var culledWorldRect: CGRect = .null

    func currentVisibleWorldRect(paddingMultiplier: Double = 1.0, includeMarkerMargin: Bool = true) -> CGRect {
        guard lastViewportSize.width > 1, lastViewportSize.height > 1, camera.scale.isFinite, camera.scale > 0.001 else {
            return .null
        }
        let e = camera.halfExtents(width: Double(lastViewportSize.width), height: Double(lastViewportSize.height))
        let halfW = e.x * paddingMultiplier
        let halfH = e.y * paddingMultiplier
        let minPad = includeMarkerMargin ? max(48.0, 140.0 / camera.scale) : 0
        return CGRect(
            x: camera.centerX - halfW - minPad,
            y: camera.centerY - halfH - minPad,
            width: (halfW + minPad) * 2.0,
            height: (halfH + minPad) * 2.0
        )
    }

    var unitTextures: [String: MTLTexture] = [:]
    /// v39.1.9 AI 战术调试目标连线条目（kind: 1=进攻/登陆朱印红, 2=护航/防御青玉绿, 3=集结/修整/空援鎏金棕）。
    struct AIDebugSegment: Equatable {
        let x0: Float
        let y0: Float
        let x1: Float
        let y1: Float
        let kind: Int
    }
    var route: (buffer: MTLBuffer, count: Int)?
    var aiDebugMesh: (buffer: MTLBuffer, count: Int)?
    var lastAIDebugSegments: [AIDebugSegment] = []
    var lastAIDebugEnabled = false
    private(set) var armySprites: [ArmySprite] = []
    var dying: [ArmySprite] = []
    var deathDelays: [String: Double] = [:]
    private var routePoints: [SIMD2<Float>] = []
    /// v14.0.0：每军 4 点时间戳轨迹环 + Render-Behind Fritsch-Carlson 单调三次 Hermite 插值 + 平滑航向/散开阻尼 + 稳定 FNV1a 动画相位种子！
    // One playout clock for presentation, route handoff and hit testing.
    // Jitter estimates can move in either direction, the sampled time cannot.
    struct TrajectoryClock {
        private(set) var frame: Double?
        private(set) var sample: Double = 0

        func time(_ now: Double, delay: Double) -> Double {
            guard now.isFinite else { return sample }
            let target = now - min(0.30, max(0, delay))
            guard let frame else { return target }
            let elapsed = max(0, now - frame)
            if elapsed > 0.65 { return max(sample, target) }
            return min(now < frame ? sample : now,
                       min(sample + elapsed*1.22, max(sample + elapsed*0.46, target)))
        }

        mutating func advance(_ now: Double, delay: Double) -> Double {
            let t = time(now, delay: delay)
            if now.isFinite, now > (frame ?? -.infinity) {
                frame = now
                sample = t
            }
            return t
        }
    }
    private var trajectoryClock = TrajectoryClock()
    private struct TrajectorySample {
        let t: CFTimeInterval
        let pos: SIMD2<Float>
    }
    private var trajectories: [String: [TrajectorySample]] = [:]
    private var stableSeeds: [String: Float] = [:]
    private var smoothSpread: [String: SIMD2<Float>] = [:]
    private var nextSmoothSpread: [String: SIMD2<Float>] = [:]
    var arrowMeshScratch: [GPUArrowVertex] = []
    private var scratchSiegeIndices = [Int]()
    private var contactMarkers = ContactMarkerLayout()
    private(set) var siegeProjections = [SiegeMarker.Projection]()
    private var siegeView: SiegeMarker.View?

    func siegeLayoutChanged() -> Bool {
        if contactMarkers.needsLayout(camera: camera) { return true }
        guard !siegeProjections.isEmpty else { return false }
        if let previous = siegeView, previous.camera == camera, previous.viewport == lastViewportSize { return false }
        let view = SiegeMarker.View(camera: camera, viewport: lastViewportSize, icon: Float(mapIconPoints))
        siegeView = view
        return siegeProjections.contains { $0.needsLayout(in: view) }
    }
    private var smoothHeading: [String: SIMD2<Float>] = [:]
    private var combatOpponent = [String: String]()
    private var marchGaits: [String: MarchGait] = [:]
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
    var lastEvaluatedSprites: [(spriteIdx: Int, sprite: ArmySprite, pos: SIMD2<Float>, spread: SIMD2<Float>)] = []

    // A gesture can advance the live camera before a drawable is available.
    // Keep the projection of the submitted pass, without copying the roster.
    struct TroopProjection {
        let camera: MapCamera
        let viewport: CGSize
        let icon: Double
        let markers: Bool
        let badges: Bool
    }
    var submittedTroops: TroopProjection?

    func recordTroopProjection(viewport: CGSize, markers: Bool, badges: Bool) {
        guard showArmies, markers || badges, !lastEvaluatedSprites.isEmpty,
              viewport.width > 1, viewport.height > 1 else {
            submittedTroops = nil
            return
        }
        submittedTroops = TroopProjection(camera: camera, viewport: viewport, icon: mapIconPoints,
                                          markers: markers, badges: badges)
    }

    /// Use the same last submitted city position and per-army separation for
    /// both box selection and taps. The controller resolves current live IDs.
    func renderedArmies(in rect: CGRect) -> Set<String> {
        guard showArmies, reveal >= 0.99, let frame = submittedTroops, frame.markers,
              frame.viewport == lastViewportSize else { return [] }
        let vp = (width: Double(frame.viewport.width), height: Double(frame.viewport.height))
        let camera = frame.camera, icon = frame.icon
        var hits = Set<String>()
        for item in lastEvaluatedSprites where item.sprite.army >= 0 && !item.sprite.key.isEmpty {
            let screen = camera.toScreen(x: Double(item.pos.x), y: Double(item.pos.y), viewport: vp)
            let size = item.sprite.selected ? icon * 1.3 : icon
            let x = screen.x + Double(item.spread.x) * size, y = screen.y + Double(item.spread.y) * size
            if x.isFinite && y.isFinite && rect.contains(CGPoint(x: x, y: y)) { hits.insert(item.sprite.key) }
        }
        return hits
    }

    /// 只认本帧实际显示的陆军或舰队单牌及驻军合计牌。成员变化后绝不按旧数组下标选军。
    func renderedTroopGroup(at point: CGPoint) -> [ArmySprite]? {
        guard showArmies, showTroopBadges, reveal >= 0.99, !badgeCacheDirty,
              let frame = submittedTroops, frame.badges, frame.viewport == lastViewportSize,
              let ids = metalLabels?.troopGroup(at: point, camera: frame.camera, viewport: frame.viewport) else { return nil }
        var found = [ArmySprite]()
        found.reserveCapacity(ids.count)
        guard Set(ids).count == ids.count else { return nil }
        for key in ids {
            guard let index = badgeIndex[key], index >= 0 else { return nil }
            // Usually a direct lookup. A roster can be re-ordered between
            // presentation and the tap. Never select the replacement at its slot.
            let match = armySprites.indices.contains(index) && armySprites[index].key == key
                ? armySprites[index] : armySprites.first { $0.key == key }
            guard let sprite = match,
                  sprite.army >= 0 || (ids.count == 1 && sprite.army > -100_000) else { return nil }
            found.append(sprite)
        }
        return found
    }

    /// 点按才投影最后实际绘出的军标。保留同点各队的稳定标识，阵亡残影、港口与商船不参与点选。
    func renderedArmies(at point: CGPoint) -> [ArmySprite] {
        guard showArmies, reveal >= 0.99, point.x.isFinite, point.y.isFinite,
              let frame = submittedTroops, frame.markers, frame.viewport == lastViewportSize else { return [] }
        let vp = (width: Double(frame.viewport.width), height: Double(frame.viewport.height))
        let camera = frame.camera, icon = frame.icon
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
            // Only ordinary stacks can also be expanded at their original
            // anchor. Split land contacts leave that point free for the city.
            let landContact = item.sprite.army >= 0 && item.sprite.unit != "Fleet" && item.sprite.fighting
            if squared <= limit * limit || (item.sprite.siege == nil && !landContact && tx * tx + ty * ty <= limit * limit) {
                hits.append((squared, item.sprite))
            }
        }
        hits.sort { $0.distance == $1.distance ? $0.sprite.key < $1.sprite.key : $0.distance < $1.distance }
        return hits.map(\.sprite)
    }

    /// 只展开已绘出的锚，沿用附近部队面板。按稳定标识找回成员，
    /// 不会把前一帧的下标套在增援或阵亡后的新名册上。
    func inspectedMarkers(at point: CGPoint) -> [ArmySprite] {
        let hits = renderedArmies(at: point)
        guard !hits.isEmpty, !markerGroups.followers.isEmpty else { return hits }
        var ids: Set<String> = []
        for hit in hits {
            if let others = markerGroups.followers[hit.key] { ids.formUnion(others) }
        }
        guard !ids.isEmpty else { return hits }
        return hits + armySprites.filter { ids.contains($0.key) }
    }

    private var legFrom: [String: SIMD2<Float>] = [:]
    private var legTo: [String: SIMD2<Float>] = [:]
    var legStart: CFTimeInterval = 0
    private var legLength: CFTimeInterval = 0.3
    private var fresh = Set<String>()
    var chasing = false
    var armyFramePending = false
    var tweenDuration: CFTimeInterval = 0.3
    var tweenEase = true
    /// v16.10.0：将高频运动动画（行军/漂移/淡隐/晕染/标签）与低频氛围着色器（天气/战场火花）分离，
    /// 使仅剩纯大气特效时自动降至 15–30Hz，暂停且画面静止时彻底归零 0% GPU 休眠！
    var isMotionAnimating: Bool {
        if CACurrentMediaTime() < lampStart + 0.88 || baseBlend.animating ||
            ((wantsLandscape && landscape != nil) != (baseBlend.target == 1)) { return true }
        if showArmies && needsArmyPresentation && (chasing || (!armySprites.isEmpty && armyFramePending) || hasActivePathMotions) { return true }
        if fading || metalLabels?.isAnimating == true { return true }
        // Match drawWashes. A thematic fill hides these layers, so its render
        // pass never ticks a sweep. Don't let that sweep keep the link alive.
        guard fills == nil, display.battleGround != false, reveal >= 1 else { return false }
        return washesAnimating || (simDaysPerSecond > 0.001 && marchInk.animating(at: combatClock.phase))
    }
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

    // Keep the active segment and its preceding tangent during packet bursts.
    // Four samples at 60 Hz span only 50 ms; presentation may lag by 280 ms.
    private static func pruneTrajectory(_ ring: inout [TrajectorySample], sampledThrough t: Double) {
        var drop = max(0, ring.count - 48)
        while drop+3 < ring.count && ring[drop+2].t <= t { drop += 1 }
        if drop > 0 { ring.removeFirst(drop) }
    }

    /// A turn can have positive vector dot product but an opposite component.
    /// Limit each component separately to keep an axial stop exactly still.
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
                func slope(_ x: Float, _ y: Float) -> Float {
                    guard (x > 0 && y > 0) || (x < 0 && y < 0) else { return 0 }
                    let cap = min(abs(x),abs(y)) * 1.35
                    return min(cap,max(-cap,0.5*(x+y)))
                }
                return SIMD2(slope(a.x,b.x), slope(a.y,b.y))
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

    func progress(_ now: CFTimeInterval) -> Float {
        guard now.isFinite, legStart.isFinite, legLength.isFinite, legLength > 1e-6 else { return 1 }
        return Float(max(0.0, min(1.0, (now - legStart) / legLength)))
    }
    private func displayed(_ s: ArmySprite) -> SIMD2<Float> {
        if let walk = cityMarches[s.key] { return walk.position }
        if let tail = arriving[s.key] { return tail.position }
        let now = pinnedFrameTime ?? CACurrentMediaTime()
        if !s.key.isEmpty, let pm = pathMotions[s.key] {
            return pm.sample(atDist: pm.localDist).pos
        }
        if !s.key.isEmpty, let samples = trajectories[s.key] {
            if s.unit == "Merchant" { return sampleLinear(samples, at: trajectoryClock.time(now, delay: renderDelay)) }
            return sampleTrajectory(samples, at: trajectoryClock.time(now, delay: renderDelay)).pos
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
    func advanceChase(at time: CFTimeInterval) -> Float {
        let t = progress(time)
        chasing = needsArmyPresentation && (time < activeUntilTime || hasActivePathMotions || (!dying.isEmpty && t < 1.0))
        return t
    }

    // At full extent, dozens of historical forces can cover a small
    // peninsula. Keep the chosen artwork and user multiplier. The same
    // factor drives Metal positions, hit testing, spread and selection.
    var regionalIconFactor: Double {
        guard camera.scale < 1, map.meta.regionalMapRegion != nil else { return 1 }
        return 0.58 + 0.42 * min(1, max(0, (camera.scale - 0.22) / 0.78))
    }

    var mapIconPoints: Double {
        Self.iconPoints(camera.scale, iconScale: Double(iconScale)) * regionalIconFactor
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
        let evalT = trajectoryClock.time(now, delay: renderDelay)
        let result = armySprites.map { s -> (sprite: ArmySprite, x: Float, y: Float) in
            if let walk = cityMarches[s.key] { return (s, walk.position.x, walk.position.y) }
            if let tail = arriving[s.key] {
                let p = tail.position
                return (s, p.x, p.y)
            }
            if !s.key.isEmpty, let pm = pathMotions[s.key] {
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
    func updateGangways(_ sprites: [ArmySprite]) {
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
            hasOverviewMarker = portraitOverview.compactUnits && sprites.contains(where: showsMarker)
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
                        next.manual == s.manual && next.watched == s.watched && next.banner == s.banner &&
                        next.fighting == s.fighting && next.facing == s.facing && next.reorganizing == s.reorganizing &&
                        next.retreating == s.retreating && next.siege == s.siege &&
                        next.cityGate == s.cityGate && next.cityProvince == s.cityProvince && next.travel == s.travel &&
                        next.passenger == s.passenger && next.crossing == s.crossing && next.transfer == s.transfer
                }
                if s.siege != nil && (!sprites.indices.contains(index) || sprites[index].key != s.key || sprites[index].siege == nil) {
                    // A lifting siege must not drag a departing unit after its old slot.
                    smoothSpread.removeValue(forKey: s.key)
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
            if snap { trajectoryClock = TrajectoryClock() }
            let evalTNow = trajectoryClock.time(now, delay: renderDelay)

            settlementDependencies.beginRoster()
            for s in sprites where !s.key.isEmpty {
                if s.cityGate != nil, let province = s.cityProvince, s.allowsCityMarch {
                    settlementDependencies.bindGate(in: province)
                }
                let target = SIMD2(s.x, s.y)
                if !showsMarker(s) {
                    if portraitOverview.active && canBloom && s.fighting && contacts.count < 96 &&
                        (!previousFighting.contains(s.key) || awaitingContact.contains(s.key)) {
                        contacts.insert(s.key)
                    }
                    // 远景没有逐帧推进这些单位的插值。保留最新确认位置，放大时从此处接续，
                    // 避免先显示缩远之前的旧位置，再把隐藏期间的行程补跑一遍。
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = target
                    to[s.key] = target
                    continue
                }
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
                if !snap && !s.fighting && s.travel == "moving" && s.unit != "Merchant" &&
                    s.pathHash != 0 && clampedSpeed > 0.001 && !s.pathPoints.isEmpty {
                    if var existing = pathMotions[s.key], existing.hash == s.pathHash {
                        // 同一绘制帧可能收到多份战况。这里只更新路线与确认里程，
                        // 进度统一在 rebuildArmies 中按画面时钟推进一次。
                        let anchorMoved = existing.anchorChanged(target, at: now)
                        let tailExtended: Bool = {
                            guard let newTail = s.pathPoints.last, let oldTail = existing.points.last else { return false }
                            return hypot(newTail.x - oldTail.x, newTail.y - oldTail.y) > 4.0
                        }()
                        existing.speedPerSimDay = clampedSpeed
                        if tailExtended {
                            let curPos = existing.sample(atDist: existing.localDist).pos
                            if let rebuilt = PathMotionState.joined(hash: s.pathHash, visible: curPos, anchor: target,
                                                                    waypoints: s.pathPoints, speed: clampedSpeed, now: now,
                                                                    overland: overland, previous: existing) {
                                existing = rebuilt
                            }
                        } else if anchorMoved {
                            let proj = existing.project(point: target, near: max(existing.confirmedDist, existing.localDist))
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
                                existing.confirmAnchor(target, distance: proj.dist, at: now)
                                let baseVel = Double(existing.speedPerSimDay) * max(0.5, simDaysPerSecond)
                                let mult = MotionSmoothingV178.WeakNetMotion.phaseRateMultiplier(phaseErr: Double(phaseErr), baseVel: baseVel)
                                existing.phaseAdjustment = Float(mult - 1.0)
                            }
                        }
                        nextPaths[s.key] = existing
                    } else {
                        // 新起步或改道：从当前视觉位置无缝接轨新路径（零瞬移、零停顿）
                        var startPt = target
                        if let tail = arriving[s.key] {
                            startPt = tail.position
                        } else if let oldPath = pathMotions[s.key] {
                            startPt = oldPath.sample(atDist: oldPath.localDist).pos
                        } else if let ring = trajectories[s.key] {
                            let curVis = sampleTrajectory(ring, at: evalTNow).pos
                            startPt = curVis
                        }
                        let points = landed.map { [$0.land, target] + s.pathPoints } ?? s.pathPoints
                        if let pm = PathMotionState.joined(hash: s.pathHash, visible: startPt, anchor: target,
                                                           waypoints: points, speed: clampedSpeed, now: now,
                                                           overland: overland,
                                                           previous: pathMotions[s.key] ?? arriving[s.key]?.remainingRoute) {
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
                    nextTraj[s.key] = [TrajectorySample(t: evalTNow, pos: origin), TrajectorySample(t: now, pos: target)]
                    from[s.key] = origin; to[s.key] = target
                    continue
                }
                let justReformed = s.reorganizing && !previousReorg.contains(s.key)
                let contact = s.fighting && !previousFighting.contains(s.key)
                if canBloom && s.fighting && (contact || awaitingContact.contains(s.key)) && contacts.count < 96 {
                    contacts.insert(s.key)
                }
                if nextPaths[s.key] == nil && (landed != nil || contact || justReformed || pathMotions[s.key] != nil ||
                    arriving[s.key] != nil || (overland && s.army >= 0 && simDaysPerSecond > 0.001 &&
                        PathMotionState.needsApproach(from: trajectories[s.key]?.last?.pos, to: target, scale: camera.scale))) {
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
                                                                      manualStep: simDaysPerSecond <= 0.001,
                                                                      previous: previousTail)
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
                                Self.pruneTrajectory(&ring, sampledThrough: trajectoryClock.frame == nil ? evalTNow : trajectoryClock.sample)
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
            if !snap && !portraitOverview.compactUnits && simDaysPerSecond <= 20.0 {
                let keys = Set(sprites.lazy.map(\.key))
                let evalT = trajectoryClock.time(now, delay: renderDelay)
                for s in armySprites where !s.key.isEmpty && !keys.contains(s.key) && s.fighting && s.army >= 0 && s.unit != "Merchant" && s.unit != "Port" && gone.count < 12 {
                    guard !sprites.contains(where: { $0.passenger == s.key }) else { continue }
                    var g = s
                    let p: SIMD2<Float>
                    if let tail = arriving[s.key] {
                        p = tail.position
                    } else if let oldPm = pathMotions[s.key] {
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
                marchGaits.removeAll(keepingCapacity: true)
                stationarySince.removeAll(keepingCapacity: true)
                smoothSpread.removeAll(keepingCapacity: true)
                stableSeeds.removeAll(keepingCapacity: true)
            } else {
                for previous in armySprites where nextTraj[previous.key] == nil {
                    smoothHeading.removeValue(forKey: previous.key)
                    combatOpponent.removeValue(forKey: previous.key)
                    marchGaits.removeValue(forKey: previous.key)
                    stationarySince.removeValue(forKey: previous.key)
                    stableSeeds.removeValue(forKey: previous.key)
                }
                for ghost in dying {
                    smoothHeading.removeValue(forKey: ghost.key)
                    marchGaits.removeValue(forKey: ghost.key)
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
            chasing = needsArmyPresentation && (!snap || hasActivePathMotions)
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
        var sizePad: SIMD4<Float>     // y = stern (1), vessel (0), land (-1 - phase), still (-10)
    }

    private let armyRoleBuffers = SpriteBatchStore<SpriteInstance>()
    // Apply the local street once, after evaluating the actual order but before
    // separation, ink, selection, badges and GPU instances consume the point.
    private func projectCityMarches(_ sprites: [ArmySprite], now: Double, dt: Double, playing: Bool) {
        let reduced = UIAccessibility.isReduceMotionEnabled
        formationBasis = camera.basis
        nextCityMarches.removeAll(keepingCapacity: true)
        gateAnimating = false
        for (i, a) in sprites.enumerated() where a.allowsCityMarch && !scratchGhosts.contains(a.key) {
            let prior = cityMarches[a.key]
            guard a.cityGate != nil || prior != nil,
                  var walk = SettlementMarch.project(previous: prior, sites: marchSites, nation: a.nation,
                    province: a.cityProvince, gate: a.cityGate, travel: a.travel, raw: scratchEvalPos[i],
                    waypoints: a.pathPoints, closingTail: arriving[a.key] != nil, now: now, playing: playing,
                    reduced: reduced || (!playing && a.travel == "arrived" && prior?.pending != true), fighting: a.fighting)
            else { continue }
            let followsApproach = a.travel == "moving" && !walk.exiting &&
                a.cityGate != nil && a.cityProvince == walk.province
            settlementDependencies.recordMarch(in: walk.province, followsApproach: followsApproach)
            if followsApproach, let routes = visibleRoutes, let gate = a.cityGate {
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

    func invalidateSpriteMeta() {
        spriteMetaSignature.rev = UInt64.max
    }

    private func ensureFieldSlot(_ key: FieldMiniatures.Key) -> Int {
        if let existing = fieldSlotByKey[key] { return existing }
        let slot = fieldSlotKeys.count
        fieldSlotByKey[key] = slot
        fieldSlotKeys.append(key)
        fieldSlotBuckets.append([])
        fieldSlotStudyKinds.append(nil)
        fieldSlotStudyCounts.append(0)
        return slot
    }

    private func ensureSpriteMeta(_ sprites: [ArmySprite], ghosts: Set<String>) {
        let hasPlate = unitTextures["0plate"] != nil
        let hasWake = unitTextures["0fleetwake"] != nil
        let sig = (armySpritesRevision, dying.count, fieldEra, drawFigures && fieldAtlas != nil, nationColors.count, openingStyles.count, hasPlate, hasWake)
        if spriteMetaCache.count == sprites.count &&
            spriteMetaSignature.rev == sig.0 &&
            spriteMetaSignature.dyingCount == sig.1 &&
            spriteMetaSignature.era == sig.2 &&
            spriteMetaSignature.drawFig == sig.3 &&
            spriteMetaSignature.colors == sig.4 &&
            spriteMetaSignature.styles == sig.5 &&
            spriteMetaSignature.hasPlate == sig.6 &&
            spriteMetaSignature.hasWake == sig.7 {
            return
        }
        spriteMetaSignature = sig
        spriteMetaCache.removeAll(keepingCapacity: true)
        spriteMetaCache.reserveCapacity(sprites.count)
        let ranges = (drawFigures ? fieldAtlas?.ranges : nil)
        let hasGhosts = !ghosts.isEmpty
        let hasFresh = !fresh.isEmpty
        for a in sprites {
            let isGhost = hasGhosts && ghosts.contains(a.key)
            let isFresh = hasFresh && fresh.contains(a.key)
            let delay: Double = isGhost ? (deathDelays[String(a.key.dropFirst())] ?? 0) : 0
            let role = UnitArt.role(a.unit)
            let isPort = (role == "Port")
            let isMerchant = (role == "Merchant")
            let resolvedRole = (a.embarked || a.unit == "Transport") ? "Transport" : role
            let isNaval = (resolvedRole == "Fleet" || resolvedRole == "Transport")
            let c = a.selected ? RGB(1, 0.93, 0.55) : nationColors.indices.contains(a.nation) ? nationColors[a.nation] : RGB(1, 1, 1)
            let token = !isNaval && !isPort && !isMerchant && a.army > -100_000 && hasPlate
            let piece: RGB = token
                ? RGB(0.86 + c.r * 0.14, 0.86 + c.g * 0.14, 0.86 + c.b * 0.14)
                : (isNaval ? RGB(min(1, c.r * 1.10 + 0.12), min(1, c.g * 1.10 + 0.12), min(1, c.b * 1.10 + 0.12)) : c)
            let seed = stableSeed(for: a.key)
            let sizeFactor: Float = (a.unit == "Port" ? 0.7 : a.unit == "Merchant" ? 0.75 : 1) * (a.selected ? 1.3 : 1)
            let baseTier = max(1, min(3, a.tier))

            var defFig: FieldMiniatures.Key? = nil
            var landFig: FieldMiniatures.Key? = nil
            var defSlot = -1
            var landSlot = -1
            var defStudy: StudyKind? = nil
            var landStudy: StudyKind? = nil
            if let ranges, !isGhost {
                let province = isPort ? -100_000 - a.army : -1
                let fallback = map.meta.nations.indices.contains(a.nation) ? map.meta.nations[a.nation].culture : ""
                let style = openingStyles.indices.contains(province) ? openingStyles[province]
                    : SettlementLayout.style(for: a.culture.isEmpty ? fallback : a.culture)
                let modelRole = a.unit == "Fleet" && a.passenger != nil ? "Transport" : resolvedRole
                let k0 = FieldMiniatures.choose(style: style, era: fieldEra, role: modelRole, unit: a.unit, landing: false)
                if ranges[k0] != nil {
                    defFig = k0
                    defSlot = ensureFieldSlot(k0)
                    // Ships, trade vessels and harbours use a separate negative ID space.
                    // Only classify an actual non-ghost figure from the current atlas.
                    if (a.army >= 0 && !a.crossing) || isNaval || isMerchant || isPort {
                        defStudy = StudyKind.miniature(for: k0, unit: a.unit, era: fieldEra)
                    }
                }
                if isPort {
                    let k1 = FieldMiniatures.choose(style: style, era: fieldEra, role: modelRole, unit: a.unit, landing: true)
                    if ranges[k1] != nil {
                        landFig = k1
                        landSlot = ensureFieldSlot(k1)
                        landStudy = StudyKind.miniature(for: k1, unit: a.unit, era: fieldEra)
                    }
                }
            }
            spriteMetaCache.append(SpriteStaticMeta(
                isGhost: isGhost,
                isFresh: isFresh,
                deathDelay: delay,
                role: role,
                resolvedRole: resolvedRole,
                isNaval: isNaval,
                isPort: isPort,
                color: c,
                pieceColor: piece,
                tokenEligible: token,
                seed: seed,
                sizeFactor: sizeFactor,
                baseTier: baseTier,
                defaultFigurine: defFig,
                landingFigurine: landFig,
                defaultSlot: defSlot,
                landingSlot: landSlot,
                defaultStudyKind: defStudy,
                landingStudyKind: landStudy
            ))
        }
    }

    func rebuildArmies(at frameNow: CFTimeInterval = CACurrentMediaTime()) {
        // A roster rebuild may run outside a draw. Its new positions cannot
        // be hit using an older submission until the next frame is encoded.
        submittedTroops = nil
        troopBadgeRevision &+= 1
        armyFramePending = false
        markerGroups.begin(enabled: canGroupMarkers, zoom: camera.scale)
        marchInk.beginContacts()
        defer { if marchInk.active { projectCombatInk() } }
        if portraitOverview.active && allowsMarchInk {
            for sprite in armySprites where sprite.fighting && sprite.army > -100_000 && !showsMarker(sprite) {
                let onset = awaitingContact.remove(sprite.key) != nil
                let color = nationColors.indices.contains(sprite.nation) ? nationColors[sprite.nation] : nil
                let pigment = color.map { SIMD3<Float>($0.r, $0.g, $0.b) }
                if let facing = sprite.facing {
                    facing.forEachReady(excluding: { arriving[$0] != nil }) { contact in
                        marchInk.track(sprite.key, against: contact.opponent, at: contact.midpoint, onset: onset, color: pigment)
                    }
                } else if onset {
                    marchInk.sample(sprite.key, point: SIMD2(sprite.x, sprite.y), now: combatClock.phase,
                                    scale: Float(camera.scale), moving: false, controlled: false, contact: true, color: pigment)
                }
            }
        }
        if !needsArmyPresentation {
            // 整幅山海没有选中或关注的单位时，不更新每军朝向、聚类、队列或上传精灵。
            compactArmies = usesCompactArmies
            chasing = false
            culledWorldRect = .null
            lastEvaluatedSprites.removeAll(keepingCapacity: true)
            siegeProjections.removeAll(keepingCapacity: true)
            units.removeAll(keepingCapacity: true)
            dying.removeAll(keepingCapacity: true)
            cityMarches.removeAll(keepingCapacity: true)
            gateAnimating = false
            return
        }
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
        let wall = lastEvalFrameTime > 0 ? frameNow - lastEvalFrameTime : (1.0 / 120.0)
        let dt = min(0.05, max(0.001, wall))
        let marchInterval = MarchFrame.elapsed(wall)
        if frameNow.isFinite && frameNow > lastEvalFrameTime { lastEvalFrameTime = frameNow }
        let dampFactor = Float(1.0 - exp(-dt * 12.0))
        let gaitDamping = marchInterval == dt ? dampFactor : Float(1.0 - exp(-marchInterval * 12.0))
        let evalT = trajectoryClock.advance(frameNow, delay: renderDelay)

        // 双向限斜率流速平滑：单日推演偶发尖刺不再引起全图军队集体急刹再猛冲。
        let rawRate = (simDaysPerSecond.isFinite && simDaysPerSecond > 0) ? simDaysPerSecond : 0.0
        let rate = PathMotionState.presentationRate(previous: smoothedSimDaysPerSecond,
                                                    requested: rawRate, dt: wall)
        smoothedSimDaysPerSecond = rate.end
        let simRate = rate.mean

        let showWake = !portraitOverview.compactUnits && rawRate > 0.001 && display.reducedMapFX != true && display.ambientMapFX != false &&
            display.mapDetail != false && !Energy.hot && !UIAccessibility.isReduceMotionEnabled && unitTextures["0stern"] != nil
        let hasFleetWakeTex = !portraitOverview.compactUnits && unitTextures["0fleetwake"] != nil
        // Release the dictionary's shared references before resetting the
        // owner buckets. Mutating both copies would allocate on every frame.
        fieldBatches.removeAll(keepingCapacity: true)
        fieldOrder.removeAll(keepingCapacity: true)
        for slot in fieldActiveSlots {
            fieldSlotBuckets[slot].removeAll(keepingCapacity: true)
            fieldSlotStudyCounts[slot] = 0
            fieldSlotStudyKinds[slot] = nil
        }
        fieldActiveSlots.removeAll(keepingCapacity: true)
        studyMiniatureCounts.removeAll(keepingCapacity: true)
        studyMiniatureTotal = 0
        var modelWeight: Float = 0
        var gaitMode: Float = 0
        var terrainBudget = 8
        armyRoleBuffers.begin()
        func quad(_ role: String, _ at: SIMD2<Float>, _ c: RGB, _ fade: Float, _ size: Float, _ dir: SIMD2<Float>, _ sx: Float, _ sy: Float, _ moveBlend: Float, _ seed: Float, anchored: Bool = false) {
            let inst = SpriteInstance(
                centerShift: SIMD4(at.x, at.y, sx, sy),
                tint: SIMD4(c.r, c.g, c.b, fade),
                dirAnim: SIMD4(dir.x, dir.y, role == "Port" ? -1 : moveBlend, seed),
                sizePad: SIMD4(size, anchored ? -10 : (role == "0stern" ? 1 : gaitMode), modelWeight, (role == "0stern" || role == "0fleetwake") ? 0 : 1)
            )
            armyRoleBuffers.append(inst, role: role)
        }

        ensureSpriteMeta(sprites, ghosts: ghosts)
        let metaList = spriteMetaCache
        let hasArriving = !arriving.isEmpty
        let hasPathMotions = !pathMotions.isEmpty
        let hasTrajectories = !trajectories.isEmpty
        var pendingMarch = false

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
            if hasArriving, var tail = arriving[a.key] {
                let previous = tail.position
                let interval = tail.advance(to: frameNow, playing: rawRate > 0.001)
                let point = tail.position
                let delta = point - previous
                scratchEvalPos.append(point)
                scratchEvalVel.append(delta / Float(max(0.001, interval)))
                scratchEvalMoving.append(delta.x * delta.x + delta.y * delta.y > 1e-8)
                if tail.done { arriving.removeValue(forKey: a.key) }
                else { arriving[a.key] = tail }
            } else if hasPathMotions, !a.key.isEmpty, var pm = pathMotions[a.key] {
                pm.advance(to: frameNow, simDaysPerSec: simRate, scale: camera.scale)
                if pm.needsConfirmedStep { pendingMarch = true }
                let sampled = pm.sample(atDist: pm.localDist)
                pm.visibleLeg = sampled.leg
                pathMotions[a.key] = pm
                let moving = simRate > 0.001 && !sampled.reachedEnd && pm.displayedSpeed > 0.01
                scratchEvalPos.append(sampled.pos)
                scratchEvalVel.append(moving ? sampled.tangent * pm.displayedSpeed : .zero)
                scratchEvalMoving.append(moving)
            } else if hasTrajectories, let ring = trajectories[a.key] {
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
        finishingConfirmedMarch = pendingMarch
        settlementDependencies.beginArmyFrame()
        if !cityMarches.isEmpty || (settlementDependencies.hasGates && !marchSites.isEmpty) {
            projectCityMarches(sprites, now: frameNow, dt: max(0.001, marchInterval), playing: rawRate > 0.001)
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

        // Position/arrival/gate clocks above still advance for every unit.
        // Reuse the padded visible set for the presentation passes only.
        formationCandidates.prepare(evaluatedPos, rect: cullRect) { i in
            sprites[i].selected || sprites[i].fighting || sprites[i].crossing
        }
        let candidates = formationCandidates
        compactArmies = usesCompactArmies
        if markerGroups.scale > 0 {
            for i in candidates where i < armySprites.count {
                let a = sprites[i]
                guard a.army > -100_000, a.nation >= 0, !a.key.isEmpty, !metaList[i].isGhost,
                      !a.selected, !a.manual, !a.watched, !a.fighting, !a.retreating,
                      !a.crossing, !a.reorganizing, a.siege == nil, a.army < 0 || a.banner == 0 else { continue }
                let e = evaluatedPos[i]
                markerGroups.add(i, nation: a.nation, naval: a.army < 0, position: e)
            }
            let icon = Self.iconPoints(markerGroups.scale, iconScale: Double(iconScale)) * regionalIconFactor
            markerGroups.finish(icon: Float(icon)) { sprites[$0].key }
        }

        scratchSiegeIndices.removeAll(keepingCapacity: true)
        contactMarkers.begin()
        siegeProjections.removeAll(keepingCapacity: true)
        siegeView = nil

        // 2. 平滑阻尼散开偏移 + 稳定锚槽（v42.0.6 扁平数组索引取代每帧数百次 String 字典哈希）
        if scratchTargetSpreadVec.count < sprites.count {
            scratchTargetSpreadVec = [SIMD2<Float>](repeating: .zero, count: sprites.count)
            scratchSpreadVec = [SIMD2<Float>](repeating: .zero, count: sprites.count)
        } else {
            for i in candidates {
                scratchTargetSpreadVec[i] = .zero
                scratchSpreadVec[i] = .zero
            }
        }
        do {
            let cell = max(0.001, iconSize * iconScale * 0.6)
            let invCell = 1.0 / cell
            scratchClusterHead.removeAll(keepingCapacity: true)
            if scratchClusterNext.count < sprites.count {
                scratchClusterNext = [Int](repeating: -1, count: sprites.count)
            }
            // Only the entries linked from this frame's empty head table are
            // visited. Every link is assigned on insertion, including -1.
            for i in candidates {
                let a = sprites[i]
                if a.army <= -100_000 || metaList[i].isGhost || !showsMarker(a) || markerGroups.hidden.contains(i) { continue }
                let e = evaluatedPos[i]
                guard e.x.isFinite && e.y.isFinite else { continue }
                if !cullRect.isNull && !a.selected &&
                    (e.x < cullMinX || e.x > cullMaxX || e.y < cullMinY || e.y > cullMaxY) { continue }
                if a.siege != nil || a.fighting, a.army >= 0, a.unit != "Fleet",
                   !a.crossing, !a.embarked, !a.retreating, !a.reorganizing,
                   !evaluatedMoving[i], (!hasArriving || arriving[a.key] == nil),
                   (cityMarches[a.key]?.progress ?? 1) >= 1 {
                    // Keep a stable ordinary stack slot while the city formation
                    // expands or contracts. Never reshuffle its neighbours on pan.
                    if a.siege != nil { scratchSiegeIndices.append(i) }
                    contactMarkers.add(index: i, key: a.key, position: e, selected: a.selected)
                } else if evaluatedMoving[i] {
                    if !stationarySince.isEmpty { stationarySince.removeValue(forKey: a.key) }
                } else {
                    let since = stationarySince[a.key] ?? frameNow
                    if stationarySince[a.key] == nil { stationarySince[a.key] = frameNow }
                    if !a.crossing && frameNow - since < 0.22 && simRate > 0.01 && !compactArmies { continue }
                }
                let gx = Int32(max(-1_000_000, min(1_000_000, (e.x * invCell).rounded())))
                let gy = Int32(max(-1_000_000, min(1_000_000, (e.y * invCell).rounded())))
                let ck = (Int64(gx) << 32) ^ Int64(UInt32(bitPattern: gy))
                scratchClusterNext[i] = scratchClusterHead[ck] ?? -1
                scratchClusterHead[ck] = i
            }
            for head in scratchClusterHead.values {
                if scratchClusterNext[head] < 0 { continue }
                scratchClusterScratch.removeAll(keepingCapacity: true)
                var cur = head
                while cur >= 0 {
                    scratchClusterScratch.append(cur)
                    cur = scratchClusterNext[cur]
                }
                scratchClusterScratch.sort { sprites[$0].key < sprites[$1].key }
                for (index, i) in scratchClusterScratch.enumerated() where index > 0 {
                    scratchTargetSpreadVec[i] = ArmyMapLOD.offset(index)
                }
            }
        }
        contactMarkers.resolve(camera: camera, icon: Float(mapIconPoints), offsets: &scratchTargetSpreadVec)
        if !scratchSiegeIndices.isEmpty {
            let view = SiegeMarker.View(camera: camera, viewport: lastViewportSize, icon: Float(mapIconPoints))
            siegeView = view
            for i in scratchSiegeIndices {
                let a = sprites[i]
                guard let siege = a.siege else { continue }
                let projected = SiegeMarker.Projection(marker: siege, position: evaluatedPos[i],
                    selected: a.selected, view: view, fallback: scratchTargetSpreadVec[i])
                siegeProjections.append(projected)
                if let offset = projected.offset { scratchTargetSpreadVec[i] = offset }
            }
        }
        contactMarkers.settle(offsets: &scratchTargetSpreadVec, sieges: scratchSiegeIndices, projections: &siegeProjections)
        // Leave the hull at its true berth. The gangway follows the projected
        // coast direction, even after a rotation or a change in tabletop pitch.
        if !gangways.isEmpty {
            gangwayBasis = camera.basis
            gangwayScale = camera.scale
            let points = mapIconPoints
            for i in candidates where sprites[i].crossing {
                let a = sprites[i]
                if let transfer = gangways[a.key] {
                    scratchTargetSpreadVec[i] = transfer.offset(at: evaluatedPos[i], camera: camera,
                                                                size: a.selected ? points * 1.3 : points)
                } else if a.unit == "Fleet" {
                    scratchTargetSpreadVec[i] = .zero
                }
            }
        }
        let calmCombat = display.reducedMapFX == true || UIAccessibility.isReduceMotionEnabled
        let snapFormation = calmCombat || rawRate <= 0.001
        let hadSmoothSpread = !smoothSpread.isEmpty
        nextSmoothSpread.removeAll(keepingCapacity: true)
        if hadSmoothSpread { nextSmoothSpread.reserveCapacity(smoothSpread.count) }
        for i in candidates {
            let a = sprites[i]
            if a.army <= -100_000 || metaList[i].isGhost || !showsMarker(a) { continue }
            let tgt = scratchTargetSpreadVec[i]
            if !hadSmoothSpread && tgt == .zero { continue }
            let blended = MarchFrame.separate(previous: hadSmoothSpread ? smoothSpread[a.key] : nil,
                                              destination: tgt, weight: gaitDamping,
                                              immediate: snapFormation || a.crossing || a.siege != nil)
            if (blended.x * blended.x + blended.y * blended.y) > 1e-5 {
                scratchSpreadVec[i] = blended
                nextSmoothSpread[a.key] = blended
            }
        }
        swap(&smoothSpread, &nextSmoothSpread)
        self.spread = smoothSpread

        lastEvaluatedSprites.removeAll(keepingCapacity: true)
        lastEvaluatedSprites.reserveCapacity(sprites.count)
        let drawingInk = allowsMarchInk
        let inkScale = Float(max(0.001, camera.scale))
        let hasCityMarches = !cityMarches.isEmpty
        let hasPierOffsets = !pierOffsets.isEmpty
        let hasAwaiting = !awaitingContact.isEmpty
        let hasCombatOpp = !combatOpponent.isEmpty
        let cityIconsVisible = display.cityIcons
        let invLegLen = 1.0 / max(0.05, legLength)
        let baseIconScale = iconSize * iconScale

        for idx in candidates {
            let a = sprites[idx]
            let m = metaList[idx]
            let isGhost = m.isGhost
            if portraitOverview.compactUnits && (isGhost || !showsMarker(a)) { continue }
            if markerGroups.hidden.contains(idx) { continue }
            let prior = hasCombatOpp ? combatOpponent[a.key] : nil
            let ready = a.facing?.ready(preferred: prior) { hasArriving && arriving[$0] != nil }
            let engaged = a.fighting && !isGhost && (!hasArriving || arriving[a.key] == nil) && (a.facing == nil || ready != nil)
            let opponent = engaged ? ready?.opponent : nil
            if prior != opponent { combatOpponent[a.key] = opponent }
            let c = m.color
            let inkColor = a.selected && nationColors.indices.contains(a.nation) ? nationColors[a.nation] : c
            let nationInk = SIMD3<Float>(inkColor.r, inkColor.g, inkColor.b)
            let bloom = engaged && hasAwaiting && awaitingContact.remove(a.key) != nil
            if drawingInk && engaged && a.army > -100_000, let facing = a.facing {
                facing.forEachReady(excluding: { hasArriving && arriving[$0] != nil }) { contact in
                    marchInk.track(a.key, against: contact.opponent, at: contact.midpoint, onset: bloom, color: nationInk)
                }
            }
            let at = evaluatedPos[idx]
            if !cullRect.isNull && !a.selected {
                if at.x < cullMinX || at.x > cullMaxX || at.y < cullMinY || at.y > cullMaxY { continue }
            }
            let fade: Float = isGhost ? -2 - Float(min(0.85, max(0, m.deathDelay * invLegLen))) : m.isFresh ? -1 : engaged && !calmCombat ? 2 : a.retreating ? 0.55 : a.army <= -100_000 ? 0.99 : 1
            let o = scratchSpreadVec[idx]
            let vel = evaluatedVel[idx]
            let speedSq = vel.x * vel.x + vel.y * vel.y
            let speed = speedSq > 0 ? speedSq.squareRoot() : 0
            var dir = smoothHeading[a.key] ?? SIMD2(1, 0)
            if engaged, let facing = ready {
                dir = BattleFronts.combatTurn(from: smoothHeading[a.key], to: facing.direction,
                                              elapsed: dt, immediate: calmCombat || rawRate <= 0.001)
                if dir != facing.direction { armyFramePending = true }
                smoothHeading[a.key] = dir
            } else if speed > 0.15 {
                let targetDir = vel / speed
                let step: Float = calmCombat || rawRate <= 0.001 ? 1 : min(1, dampFactor * 1.15)
                dir = BattleFronts.turn(from: smoothHeading[a.key], to: targetDir, step: step)
                smoothHeading[a.key] = dir
            } else if !isGhost && a.army >= 0 && smoothHeading[a.key] == nil {
                smoothHeading[a.key] = dir
            }
            let walking = a.army >= 0 && !m.isNaval && !a.embarked && !a.crossing && !engaged && !isGhost
            let moving = evaluatedMoving[idx] && !isGhost && !engaged
            var gait = marchGaits[a.key] ?? MarchGait()
            if (moving || gait.blend > 0) && rawRate > 0.001 && !calmCombat {
                var slope: Float = 0
                if walking && moving && !compactArmies,
                   let path = pathMotions[a.key], path.visibleLeg + 1 < path.points.count,
                   let picker = settlementPicker {
                    let i = path.visibleLeg
                    slope = gait.terrain(from: path.points[i], to: path.points[i + 1],
                                         revision: proceduralReliefGen, budget: &terrainBudget) { p in
                        guard let cell = picker.cell(atX: p.x, y: p.y), map.elevation.indices.contains(cell),
                              map.isLand(cell) else { return nil }
                        return map.elevation[cell]
                    }
                }
                gait.advance(position: at, speed: moving ? speed : 0, dt: marchInterval, damping: gaitDamping,
                             walking: walking, playing: true, slope: slope)
                if moving || gait.blend > 0.0001 { marchGaits[a.key] = gait }
                else { marchGaits.removeValue(forKey: a.key) }
            }
            let moveBlend: Float = calmCombat ? 0 : gait.blend
            gaitMode = calmCombat ? -10 : (walking ? -1 - gait.phase : 0)
            let seed = m.seed

            if !isGhost {
                lastEvaluatedSprites.append((idx, a, at, o))
                if drawingInk && a.army > -100_000 && (a.selected || a.manual || bloom || (hasArriving && arriving[a.key] != nil)) {
                    let tail = hasArriving && arriving[a.key] != nil && marchInk.trails[a.key] != nil
                    marchInk.sample(a.key, point: at, now: combatClock.phase, scale: inkScale,
                                    moving: evaluatedMoving[idx], controlled: a.selected || a.manual || tail,
                                    contact: bloom && a.facing == nil, color: nationInk)
                }
            }

            let size = baseIconScale * m.sizeFactor
            let resolvedRole = m.resolvedRole
            let isNavalPiece = m.isNaval

            modelWeight = 0
            if a.banner > 0 && (a.army >= 0 || !portraitOverview.compactUnits || a.selected || engaged) {
                let k: Float = 0.62
                quad("banner", at, a.banner == 2 ? RGB(0.95, 0.76, 0.24) : RGB(0.78, 0.20, 0.14), fade, size * k, dir, (0.52 + o.x) / k, (-0.42 + o.y) / k, moveBlend, seed, anchored: true)
            }
            if isNavalPiece && showWake && !isGhost && a.travel == "moving" && evaluatedMoving[idx] &&
                speed > 0.05 && moveBlend > 0.015 {
                let k: Float = 1.35
                quad("0stern", at, RGB(0.90, 0.98, 0.95), 1, size * k, vel / speed, o.x / k, o.y / k, moveBlend, seed)
            }
            var figurineSlot = -1
            var figurineKey: FieldMiniatures.Key?
            var candidateStudy: StudyKind?
            if drawFigures && !isGhost && (!m.isPort || cityIconsVisible) {
                if m.isPort { settlementDependencies.recordPort(at, offset: pierOffsets[at]) }
                if m.isPort && hasPierOffsets && pierOffsets[at] != nil && m.landingSlot >= 0 {
                    figurineSlot = m.landingSlot
                    figurineKey = m.landingFigurine
                    candidateStudy = m.landingStudyKind
                } else if m.defaultSlot >= 0 {
                    figurineSlot = m.defaultSlot
                    figurineKey = m.defaultFigurine
                    candidateStudy = m.defaultStudyKind
                }
                if figurineSlot >= 0 {
                    modelWeight = 1
                }
            }
            if isNavalPiece && hasFleetWakeTex {
                quad("0fleetwake", at, RGB(0.95, 0.98, 1.0), fade, size * 1.24, dir, o.x / 1.24, (0.22 + o.y) / 1.24, moveBlend, seed, anchored: true)
            }
            if markerGroups.leaders.contains(idx) {
                // 双底托提示这里有多支部队，保留现有军种轮廓，不叠加数字。
                quad("0plate", at, c, fade, size * 0.92, dir, (o.x + 0.22) / 0.92, (o.y - 0.06) / 0.92, moveBlend, seed, anchored: true)
            }
            if m.tokenEligible {
                quad("0plate", at, c, fade, size * 0.98, dir, o.x / 0.98, (0.14 + o.y) / 0.98, moveBlend, seed, anchored: true)
            }
            let piece = m.pieceColor
            let n = m.isPort || a.army <= -100_000 || ((compactArmies || markerGroups.scale > 0) && !a.selected) ? 1 : m.baseTier
            let layout: [(Float, Float, Float)] = {
                if hasCityMarches, let walk = cityMarches[a.key], walk.progress < 1, let site = marchSites[walk.province] {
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
            let studyKind: StudyKind? = {
                guard figurineSlot >= 0, let kind = candidateStudy else { return nil }
                let existing = fieldSlotStudyCounts[figurineSlot]
                guard existing + layout.count <= StudyKind.maxFigures,
                      studyMiniatureTotal + layout.count <= StudyKind.maxTotalFigures else { return nil }
                return kind
            }()
            if figurineSlot >= 0, let key = figurineKey {
                if fieldSlotBuckets[figurineSlot].isEmpty {
                    fieldActiveSlots.append(figurineSlot)
                    fieldOrder.append(key)
                }
                let port = m.isPort
                let extra: Float = port ? 1.54 : (key.kind.water ? 0.88 : 1.18)
                for (i, (dx, dy, k)) in layout.enumerated() {
                    let shift = port ? (hasPierOffsets ? (pierOffsets[at] ?? .zero) : .zero) : SIMD2(dx + o.x, dy + o.y)
                    let axis: SIMD2<Float>
                    if port, hypot(shift.x, shift.y) > 0.0001 { axis = shift / hypot(shift.x, shift.y) }
                    else { axis = dir }
                    let model = PalaceAssets.Placement(scene: SIMD4(at.x, at.y, c.b, size),
                        basis: SIMD4(axis.x, axis.y, c.r, c.g), offset: SIMD4(shift.x, shift.y, k * extra, port ? -2 : (key.kind.water ? -1 : -0.75)))
                    fieldSlotBuckets[figurineSlot].append(model)
                    if let kind = studyKind {
                        let current = fieldSlotStudyCounts[figurineSlot]
                        let last = fieldSlotBuckets[figurineSlot].count - 1
                        if current != last {
                            fieldSlotBuckets[figurineSlot].swapAt(current, last)
                        }
                        fieldSlotStudyCounts[figurineSlot] = current + 1
                        fieldSlotStudyKinds[figurineSlot] = kind
                        studyMiniatureTotal += 1
                    }
                    let shade: Float = i < layout.count - 1 && n > 1 ? 0.90 : 1
                    quad(resolvedRole, at, RGB(piece.r * shade, piece.g * shade, piece.b * shade), fade, size * k, dir, (dx + o.x) / k, (dy + o.y) / k, moveBlend, seed)
                }
            } else {
                for (i, (dx, dy, k)) in layout.enumerated() {
                    let shade: Float = i < layout.count - 1 && n > 1 ? 0.90 : 1
                    quad(resolvedRole, at, RGB(piece.r * shade, piece.g * shade, piece.b * shade), fade, size * k, dir, (dx + o.x) / k, (dy + o.y) / k, moveBlend, seed)
                }
            }
        }
        // 仅同步本次有兵团的 5–12 个槽位回 `fieldBatches` / `studyMiniatureCounts`，彻底消除帧内数千次字典 CoW 拷贝。
        for slot in fieldActiveSlots {
            let key = fieldSlotKeys[slot]
            fieldBatches[key] = fieldSlotBuckets[slot]
            if let kind = fieldSlotStudyKinds[slot], fieldSlotStudyCounts[slot] > 0 {
                studyMiniatureCounts[key] = (kind, fieldSlotStudyCounts[slot])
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
            units.append((texture: texture, buffer: buffer, count: data.count, pool: pool, port: role == "Port"))
        }
    }
    private var unitBufferPool: [String: MapBufferPool] = [:]
    var mipmapFollowUpScheduled = false
    var grainBudget = ZoomRenderBudget()
    var lastGrainCamera: MapCamera?
    var grainRestorePending = false
    var lastLightGrainAt: CFTimeInterval = 0

    var showArmies = true
    var iconScale: Float = 1 { didSet { if iconScale != oldValue { rebuildArmies() } } }
    static var prepared: MapLayers.Prepared?

    func buffer(_ data: [Float], stride: Int) -> (MTLBuffer, Int)? {
        guard stride > 0, !data.isEmpty, let b = device.makeBuffer(bytes: data, length: data.count * 4, options: .storageModeShared) else { return nil }
        return (b, data.count / stride)
    }
    func chunkedBuffer(_ data: [Float], stride: Int, vertsPerPrimitive: Int, width: Float, height: Float) -> ChunkedVertexLayer? {
        ChunkedVertexLayer.build(device: device, vertices: data, stride: stride, vertsPerPrimitive: vertsPerPrimitive, mapWidth: width, mapHeight: height)
    }
    var washViewSwitch = false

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
