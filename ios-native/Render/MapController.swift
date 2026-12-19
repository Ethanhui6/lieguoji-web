import SwiftUI
import UIKit
import MetalKit
import LieguojiCore

/// State shared between SwiftUI panels and the Metal map.
@MainActor final class MapController: ObservableObject {
    /// 4.2.9 严格世界代次隔离锁：
    /// 切换世界时 `prepareForWorldSwitch(to:)` 会先推进 `activeWorldID` 并静默旧 `MapView #1`，
    /// 彻底杜绝 `flushSync()` / `scheduleSync()` 在新 `MapView #2` 挂载前把新世界数据错投进旧渲染器引发的
    /// `terrain[v * 4 + j]` 越界 (`SIGTRAP`) 或 Metal GPU 越界读闪退。
    var activeWorldID = UUID()
    private var scenarioOpeningSite: SIMD2<Double>?

    func takeOpeningSite(for world: UUID) -> SIMD2<Double>? {
        guard world == activeWorldID else { return nil }
        defer { scenarioOpeningSite = nil }
        return scenarioOpeningSite
    }

    private weak var syncOwner: AnyObject?
    private var syncWorldID: UUID?
    private var onNeedsSync: (() -> Void)?
    private var onReleaseMap: (() -> Void)?
    // Only the current request may consume a pending map update. A Boolean
    // cannot distinguish a cancelled callback from a newer request.
    private var nextSyncTicket: UInt64 = 0
    private var scheduledSync: UInt64?
    private var deliveringSync = false

    func prepareForWorldSwitch(to nextWorldID: UUID, openingSite: SIMD2<Double>? = nil) {
        let changedWorld = activeWorldID != nextWorldID
        activeWorldID = nextWorldID
        scenarioOpeningSite = openingSite
        framePacing = MapFramePacing()
        lens.update(visible: false)
        // One-shot camera requests carry positions and zoom deltas in the old
        // world's coordinate system. Do not replay them on the next renderer.
        if changedWorld {
            zoomRequest = nil
            focus = nil
            seatSpotID = nil
            seats = nil
            focusPoint = nil
            directorFocusID = nil
            focusNation = nil
            panAboveSheet = nil
            spotlight = nil
            pendingTerritoryDelta = TerritoryUpdates()
            if relationsNation != nil { relationsNation = nil }
            if !relations.isEmpty { relations = [:] }
        }
        orientationRequest = nil
        replayCameraReturn = nil
        submittedWorldID = nil
        firstSubmitAt = nil
        openingFrame = nil
        endReveal()
        scheduledSync = nil
        onReleaseMap?()
    }
    func registerSync(owner: AnyObject, worldID: UUID, onRelease: (() -> Void)? = nil, handler: @escaping () -> Void) {
        guard worldID == activeWorldID else { return }
        if syncOwner !== owner || syncWorldID != worldID {
            scheduledSync = nil
            onReleaseMap = nil
        }
        syncOwner = owner
        syncWorldID = worldID
        onNeedsSync = handler
        if let onRelease { onReleaseMap = onRelease }
    }
    func unregisterSync(owner: AnyObject) {
        if syncOwner === owner {
            scheduledSync = nil
            syncOwner = nil
            syncWorldID = nil
            onNeedsSync = nil
            onReleaseMap = nil
            onRevealClock = nil
            onSkipReveal = nil
            onHits = nil
            onSheet = nil
            onFramingRequest = nil
            cameraScale = nil
            cameraInFlight = nil
            presentWheelProbe = nil
            presentSeaWheelProbe = nil
            nameFrame = nil
            renderer = nil
            onLensFrame = nil
            placed = nil
        }
    }
    func isSyncOwner(_ owner: AnyObject, worldID: UUID) -> Bool { syncOwner === owner && syncWorldID == worldID }
    func scheduleSync() {
        guard scheduledSync == nil, syncWorldID == activeWorldID,
              syncOwner != nil, onNeedsSync != nil else { return }
        nextSyncTicket &+= 1
        let ticket = nextSyncTicket
        scheduledSync = ticket
        DispatchQueue.main.async { [weak self] in
            guard let self, self.scheduledSync == ticket else { return }
            self.flushSync()
        }
    }
    /// SwiftUI may update the representable for a change confined to a panel.
    /// Direct simulation steps and explicit requests can still force a sync.
    func flushScheduledSync() {
        if scheduledSync != nil { flushSync() }
    }
    func flushSync() {
        // Changes made by the renderer belong to the next pass. Never
        // recurse into the renderer or clear work scheduled inside its handler.
        if deliveringSync {
            scheduleSync()
            return
        }
        scheduledSync = nil
        guard syncWorldID == activeWorldID, syncOwner != nil, let onNeedsSync else { return }
        deliveringSync = true
        defer { deliveringSync = false }
        onNeedsSync()
    }

    @Published var mode: MapMode = .political { didSet { if oldValue != mode { scheduleSync() } } }
    /// The selected state's relations on the map (StateRelationsHighlighter): nation → 0xRRGGBB.
    var relations: [Int: UInt32] = [:] { didSet { scheduleSync() } }
    /// A colour view's province fills (nil: the state view).
    var viewFills: [RGB]? { didSet { scheduleSync() } }
    /// The state whose relation colours are shown (its sheet page set them).
    var relationsNation: Int? { didSet { scheduleSync() } }
    /// A colour view's group names, shown instead of the state names (nil: state names).
    var viewLabels: [GroupLabel]? { didSet { scheduleSync() } }
    @Published var selectedProvince: Int? { didSet { if oldValue != selectedProvince { scheduleSync() } } }
    @Published var showMetrics = false { didSet { if oldValue != showMetrics { scheduleSync() } } }
    /// The next army update places every icon at once (a world just opened), with no walk or fade.
    var snapArmies = false
    /// v16.4.0：当前实时模拟速度（模拟日/秒，暂停时为 0），驱动 Metal 端 120Hz 路径参数化航位推演（Path Dead Reckoning）。
    var simDaysPerSecond: Double = 0 { didSet { if oldValue != simDaysPerSecond { scheduleSync() } } }
    /// The simulation's own costs for the metrics overlay (set by the game each step; not published).
    var simText = ""
    /// v10.0.0：手势拖屏/双指缩放/惯性滑行期间为真（非 @Published），供 GameModel 暂缓 SwiftUI 全树刷新，彻底消除滑屏闪动与卡顿。
    var isInteracting = false
    /// Local to this map and deliberately unpublished: frame feedback must not
    /// trigger SwiftUI updates, change settings, or carry across world loads.
    private var framePacing = MapFramePacing()
    func pacedMapFPS(_ requested: Int, interactive: Bool, maximum: Int = 60) -> Int {
        framePacing.target(requested: requested, maximum: maximum, interactive: interactive, at: CACurrentMediaTime())
    }
    func recordMapFrame(at time: CFTimeInterval, drawSeconds: CFTimeInterval, gpuSeconds: CFTimeInterval = 0, interactive: Bool, cruising: Bool) {
        guard !sheetOpen, !modalOpen, !drifting, revealClock == nil, reveal >= 0.99 else {
            framePacing = MapFramePacing()
            return
        }
        framePacing.record(at: time, drawSeconds: drawSeconds, gpuSeconds: gpuSeconds, interactive: interactive,
                           cruising: cruising && simDaysPerSecond > 0.001)
    }
    func deferLocalPrefetch(speed: Int, remote: Bool) -> Bool {
        guard isInteracting, speed > 0, !remote else { return false }
        let now = CACurrentMediaTime()
        if syncWorldID == activeWorldID, syncOwner != nil, !sheetOpen, !modalOpen,
           !drifting, revealClock == nil, reveal >= 0.99,
           renderer?()?.surface.delayingGesture(at: now) == true { return true }
        return framePacing.deferPrefetch(at: now, dragging: isInteracting, speed: speed, remote: remote)
    }
    /// 手势与惯性滑行彻底静稳后回调，通知 GameModel 立即补齐一次暂缓的 HUD 状态刷新。
    var onInteractionEnded: (() -> Void)?
    /// 显示设置 (web 0.5.40 map display options), kept between launches.
    @Published var display = DisplaySettings.load() {
        didSet {
            guard oldValue != display else { return }
            display.save()
            if oldValue.aiDebugOverlay != display.aiDebugOverlay {
                onAIDebugOverlayChanged?()
            }
            scheduleSync()
        }
    }
    /// 推演与画面 settings (armies shown, war arrows, icon size, frame rate, autosave).
    @Published var play = PlaySettings.load() {
        didSet {
            guard oldValue != play else { return }
            play.save()
            scheduleSync()
        }
    }
    /// Province to fly to; the id makes repeated requests for the same province animate again.
    var focus: (province: Int, id: UUID)? { didSet { scheduleSync() } }
    var resetRequest = UUID() { didSet { onFramingRequest?() } }
    /// 地图展开: the camera draws back until the whole map is on screen.
    var unrollRequest = UUID() { didSet { onFramingRequest?() } }
    var onFramingRequest: (() -> Void)?
    /// The camera's scale now and the scale at which the whole map fits (CI checks the map can be unrolled).
    var cameraInFlight: (() -> Bool)?
    var cameraScale: (() -> (scale: Double, fit: Double))?
    var replayCameraReturn: (world: UUID, camera: MapCamera)? {
        didSet { if replayCameraReturn != nil { scheduleSync() } }
    }
    /// 截图验收在当前可见地块走实际选点和开轮盘路径，随后直接取消。
    var presentWheelProbe: (() -> Bool)?
    var presentSeaWheelProbe: (() -> Bool)?
    /// CI 测量：当前的地图渲染器。
    var renderer: (() -> MapRenderer?)?
    var onLensFrame: ((CGRect?) -> Void)?
    /// Zoom by a factor around the screen centre (the + / − buttons).
    let lens = MapLensState()
    var orientationRequest: (angle: Double, id: UUID)? { didSet { scheduleSync() } }
    func face(_ angle: Double) { orientationRequest = (angle, UUID()) }
    var zoomRequest: (factor: Double, id: UUID)? { didSet { scheduleSync() } }
    /// Army icons and the selected army's remaining route, from the simulation (nil keeps the opening icons).
    private var batchingArmyFrame = false
    var armies: [MapRenderer.ArmySprite]? {
        didSet {
            guard !batchingArmyFrame else { return }
            armiesRevision &+= 1; troopsRevision &+= 1; scheduleSync()
        }
    }
    var route: [SIMD2<Float>] = [] {
        didSet {
            guard oldValue != route else { return }
            armiesRevision &+= 1; scheduleSync()
        }
    }
    private(set) var armiesRevision = 0
    /// Bumped whenever armies, troop counts/ratios/colors, or seaPorts change so pan frames never copy large troop dictionaries.
    var troopsRevision: UInt64 = 0

    /// 原子提交单步军标与兵牌帧：合并 5 次分散写入为 1 次版本推进与 1 次地图同步。
    func applyArmyFrame(
        armies nextArmies: [MapRenderer.ArmySprite],
        troopTexts nextTexts: [String: String],
        troopRatios nextRatios: [String: Float],
        troopBarColors nextColors: [String: RGB],
        garrisons nextGarrisons: [String: GarrisonRoster.Strength]
    ) {
        batchingArmyFrame = true
        troopTexts = nextTexts
        troopRatios = nextRatios
        troopBarColors = nextColors
        garrisons = nextGarrisons
        armies = nextArmies
        batchingArmyFrame = false
        armiesRevision &+= 1
        troopsRevision &+= 1
        scheduleSync()
    }
    @Published var selectedArmy: Int? { didSet { if oldValue != selectedArmy { scheduleSync() } } }
    /// 选中军队的稳定 ID（推演中数组下标变化或军队覆灭时仍能准确找回，避免点军团出现空白页）。
    let entityPanelIdentity = EntityPanelIdentity()
    @Published var selectedArmyId: String? {
        didSet { entityPanelIdentity.setArmy(selectedArmyId) }
    }
    /// A tapped fleet (index in the state's fleets); fleet sprites carry army −(index + 1).
    @Published var selectedFleet: Int? { didSet { if oldValue != selectedFleet { scheduleSync() } } }
    @Published var selectedFleetId: String? {
        didSet { entityPanelIdentity.setFleet(selectedFleetId) }
    }
    @Published var nearbyUnits: NearbyUnits?
    /// While set, the next tap on land is the march destination of this army.
    @Published var marchingArmy: Int? { didSet { if oldValue != marchingArmy { scheduleSync() } } }
    var onMarchTarget: ((Int) -> Void)?
    /// 即时战略模式: a one-finger drag draws a selection box instead of panning.
    @Published var boxSelecting = false { didSet { if oldValue != boxSelecting { scheduleSync() } } }
    /// The armies chosen by the box (indices into armies); a tap then picks their destination.
    @Published var groupArmies: [Int] = [] { didSet { if oldValue != groupArmies { scheduleSync() } } }
    /// v16.10.0 稳定军团 ID 集合：随推演自动重映射 `groupArmies`，彻底根治军队阵亡/新募引起下标错位乱调兵的 Bug！
    var groupArmyIds: [String] = []
    /// v34.0.0 阶段 E2：连点途经行军模式开关（开启后连续点选地图州郡可串接多段迂回行军路径）。
    @Published var rtsChainMode = false { didSet { if oldValue != rtsChainMode { scheduleSync() } } }
    func clearGroupSelection() {
        groupArmyIds = []
        if !groupArmies.isEmpty { groupArmies = [] }
        if rtsChainMode { rtsChainMode = false }
    }
    var onGroupTarget: ((Int) -> Void)?
    /// Battles, sieges and capture flashes over the map.
    var effects = MapEffects() { didSet { scheduleSync() } }
    /// The live world (ownership and nation labels follow the engine); nil keeps the opening map.
    var world: WorldMap? {
        didSet {
            // A complete snapshot supersedes deltas that precede it.
            if !pendingTerritoryDelta.isEmpty { pendingTerritoryDelta = TerritoryUpdates() }
            worldRevision &+= 1
            scheduleSync()
        }
    }
    /// 仅给地理标注使用的年代分段。游戏日期和城名仍用原始年份。
    var regionalLabelYear: Int? { didSet { if oldValue != regionalLabelYear { scheduleSync() } } }
    /// Bumped on every world change: the map compares this instead of every province.
    private(set) var worldRevision = 0
    /// v38.0.2 零整图拷贝增量领土易主队列（仅传变更州 ID 与新归属，主线程跳过整张 WorldMap 深拷贝）。
    var pendingTerritoryDelta = TerritoryUpdates()
    private(set) var territoryDeltaRevision: UInt64 = 0
    func enqueueTerritoryDelta(_ changes: [(province: Int, owner: Int)]) {
        guard !changes.isEmpty else { return }
        pendingTerritoryDelta.append(changes)
        territoryDeltaRevision &+= 1
        scheduleSync()
    }
    /// v38.0.7 真实海上领土网格渲染缓冲（领海填色 + 海上国界虚线）。
    var maritimeFillVertices: [Float] = []
    var maritimeBorderVertices: [Float] = []
    var maritimeOverlayKey: String = "" { didSet { if oldValue != maritimeOverlayKey { scheduleSync() } } }
    /// v38.1.9 实体海陆商路与后勤补给线流光图层（8-float stride SDF 折线缓冲）。
    var strategicFlowVertices: [Float] = []
    var strategicFlowKey: String = "" { didSet { if oldValue != strategicFlowKey { scheduleSync() } } }
    /// v38.1.7 被合围断补给的军团坐标与风险标记，供 GPU 实例化围困红圈直接渲染。
    var encircledPoints: [SIMD2<Float>] = []
    var encircledRevision: UInt64 = 0 { didSet { if oldValue != encircledRevision { scheduleSync() } } }
    /// v38.5.5 立体空军机场航程圈、预警雷达扫频与活跃出击编队，直传 Metal GPU Instanced 渲染。
    var airbases: [MapRenderer.AirbaseRenderItem] = []
    var airSorties: [MapRenderer.AirSortieRenderItem] = []
    var airRevision: UInt64 = 0 { didSet { if oldValue != airRevision { scheduleSync() } } }
    /// v39.1.9 AI 战术调试视图开关变更回调与目标连线缓存。
    var onAIDebugOverlayChanged: (() -> Void)?
    var aiDebugSegments: [MapRenderer.AIDebugSegment] = []
    var aiDebugRevision: UInt64 = 0 { didSet { if oldValue != aiDebugRevision { scheduleSync() } } }
    /// How long army icons glide to their next positions (the play step interval).
    var tween: Double = 0.3
    /// Troop / ship counts by army or fleet id, shown under the icons when zoomed in.
    var troopTexts: [String: String] = [:] { didSet { guard !batchingArmyFrame else { return }; troopsRevision &+= 1; scheduleSync() } }
    /// Per-army strength ratio (troops / full) or fleet hull (0…1), rendered as a crisp bar directly under each icon.
    var troopRatios: [String: Float] = [:] { didSet { guard !batchingArmyFrame else { return }; troopsRevision &+= 1; scheduleSync() } }
    var troopBarColors: [String: RGB] = [:] { didSet { guard !batchingArmyFrame else { return }; troopsRevision &+= 1; scheduleSync() } }
    var garrisons: [String: GarrisonRoster.Strength] = [:] { didSet { guard !batchingArmyFrame else { return }; troopsRevision &+= 1; scheduleSync() } }
    /// 战争晕染（墨场）：本步的行军、守军、围城与最近的攻占（GameModel.refreshWashes），与世界代次（读档、换世界时变）。
    var washes = WashFrame.empty { didSet { scheduleSync() } }
    /// 本步阵亡军队（军队标识 → 阵亡时刻，秒，自本步动画开始）：图标停到那一刻，阵亡动画同时开始。
    var deathDelays: [String: Double] = [:]
    var washEpoch = 0 { didSet { scheduleSync() } }
    /// CI 巡览演示占领晕染时为真：推演不覆盖演示输入。
    var washDemo = false
    var labelHUD = MapHUDLayout() { didSet { if oldValue != labelHUD { scheduleSync() } } }
    /// 当前着色视图的标识（同一视图里填色随推演刷新时渐变，换视图时瞬切）。
    var viewKey = "" { didSet { if oldValue != viewKey { scheduleSync() } } }
    /// 四时节气光影相位（0..1，由模拟日期驱动）。
    var seasonPhase: Float = -1 { didSet { if abs(oldValue - seasonPhase) > 0.0002 { scheduleSync() } } }
    /// 当前真实历史地理分区（用于流式加载 HotPack v6 8K–16K 卫星地貌瓦片 `ReliefTiles/{region}.lgtr`）。
    var activeHistoricalRegion: String = "" { didSet { if oldValue != activeHistoricalRegion { scheduleSync() } } }
    /// 当前历史时代标识（用于同步 HotPack v6 `EraUnits/{era}/` 时代高清兵模贴图）。
    var activeHistoricalEra: String = "" { didSet { if oldValue != activeHistoricalEra { scheduleSync() } } }
    /// 实时活跃天时与灾异州郡（暴雪/大旱/洪涝/瘟疫/丰年），同步驱动 GPU 地表着色与全屏/局部天气粒子层。
    var weatherZones: [WeatherOverlayView.Zone] = []
    var weatherGPUZones: [(x: Float, y: Float, radius: Float, kind: Float)] = []
    var weatherRevision: Int = 0 { didSet { scheduleSync() } }
    /// 玩家最近一次主动触碰地图的时刻（用于观战巡弋导演镜头自动礼让手动操作）。
    var lastUserTouchTime: CFTimeInterval = 0
    /// 沉浸式自适应 HUD 回调：玩家拖拽/双指缩放浏览地图时自动收起外围功能栏；轻点画布时唤回 HUD。
    var onMapBrowsing: ((Bool) -> Void)?
    var onMapTap: ((Bool) -> Void)?
    /// v9.0.0：点中剧本外无人之地（无归属不可通行陆地）时的轻提示回调。
    var onWastelandTap: (() -> Void)?
    /// Where the icon with this key is drawn now (set by the map view).
    var placed: ((String) -> (Double, Double)?)?
    /// CI 连续帧对比: the state names on screen in this frame and how opaque each is drawn.
    var nameFrame: (() -> [String: Float])?
    /// Harbour points in map units. The sea-route layer is rebuilt when this changes.
    var seaPorts: [HarbourAnchor] = [] { didSet { troopsRevision &+= 1; scheduleSync() } }
    private(set) var seaLaneRevision: UInt64 = 0
    var seaLaneVertices: [Float] = [] { didSet { seaLaneRevision &+= 1; scheduleSync() } }
    /// 要塞 marks: the cities of fortified provinces, in map units.
    var forts: [SIMD2<Float>] = [] { didSet { if oldValue != forts { scheduleSync() } } }
    /// 圣地 marks: the cities of holy provinces, in map units.
    var holy: [SIMD2<Float>] = [] { didSet { if oldValue != holy { scheduleSync() } } }
    /// 已建成天下奇观坐标（在地图上绘出重檐金顶古阁）。
    var wonders: [SIMD2<Float>] = [] { didSet { if oldValue != wonders { scheduleSync() } } }
    /// 已发掘四海古迹坐标（在地图上绘出古铜青玉星碑）。
    var ruins: [SIMD2<Float>] = [] { didSet { if oldValue != ruins { scheduleSync() } } }
    /// A fleet waiting for its port: the next province tap is its destination.
    @Published var marchingFleet: Int? { didSet { if oldValue != marchingFleet { scheduleSync() } } }
    /// 绘制疆域: provinces tapped or dragged over go to this state.
    @Published var paintNation: Int? { didSet { if oldValue != paintNation { scheduleSync() } } }
    @Published var placingArmy = false { didSet { if oldValue != placingArmy { scheduleSync() } } }
    /// 一次放置的军队数.
    @Published var placeCount = 1
    var placementBusy = false
    /// 自绘地图: one finger draws terrain (world point per move; nil = the stroke ended).
    var terrainBrush = false { didSet { if oldValue != terrainBrush { scheduleSync() } } }
    var onTerrainStroke: ((Double, Double) -> Void)?
    var onTerrainStrokeEnd: (() -> Void)?
    /// The drawn terrain to show; bump the revision to redraw (sea texture too when seaDirty).
    var editorMap: WorldMap?
    var editorSeaDirty = false
    var editorRevision = 0 { didSet { scheduleSync() } }
    /// The brush circle under the finger (map units), drawn while painting.
    var brushRadius: Double = 30
    var onPaint: ((Int, SIMD2<Double>) -> Void)?
    /// 世界编辑的笔刷: its name on the banner and what it does to a province.
    @Published var brushName: String? { didSet { if oldValue != brushName { scheduleSync() } } }
    var brushAction: ((Int) -> Void)?
    /// 地图标注.
    var customLabels: [GameModel.MapLabel] = [] { didSet { if oldValue != customLabels { scheduleSync() } } }
    var customImages: [GameModel.MapImage] = [] { didSet { if oldValue != customImages { scheduleSync() } } }
    var customRivers: [[Float]] = [] { didSet { if oldValue != customRivers { scheduleSync() } } }
    /// 连续长按拖拽阶段（v39.2.6：直通 120Hz 径向轮盘按住扫选，不走 `@Published` 避免重绘整棵 HUD）。
    enum LongPressPhase {
        case began, changed, ended, cancelled
    }
    /// 地块和军标都来自触点对应的地图，拖动只选择命令，不改写落点。
    var onLongPress: ((MapQuickPress) -> Void)?
    /// 长按不松手连续拖动轨迹回调。
    var onLongPressDrag: ((LongPressPhase, CGPoint) -> Void)?
    // SwiftUI may mount the wheel a frame after UIKit recognizes the hold. Preserve
    // the latest drag and the release so a quick swipe is never left hanging.
    private var pendingDrag: CGPoint?
    private var pendingRelease: (LongPressPhase, CGPoint)?
    func wheelGesture(_ phase: LongPressPhase, _ point: CGPoint) {
        if phase == .began { pendingDrag = nil; pendingRelease = nil }
        if let onLongPressDrag { onLongPressDrag(phase, point); return }
        if phase == .changed { pendingDrag = point }
        if phase == .ended || phase == .cancelled { pendingRelease = (phase, point) }
    }
    func flushWheelGesture() {
        if let point = pendingDrag { onLongPressDrag?(.changed, point) }
        if let (phase, point) = pendingRelease { onLongPressDrag?(phase, point) }
        pendingDrag = nil; pendingRelease = nil
    }
    /// 地图点选: a page asked for a province (a new capital…): the prompt on the banner and what the tap does.
    @Published var pickPrompt: String?
    var onPick: ((Int) -> Void)?
    /// A sheet covers the map: immediately pauses decorative effects and freezes Metal when covering ≥62% of the map.
    private var suppressSheetNotify = false
    var sheetOpen = false {
        didSet {
            if !suppressSheetNotify && oldValue != sheetOpen { onSheet?() }
        }
    }
    /// v9.0.0：历史事件全屏模态弹出时彻底冻结 Metal/Weather/Effects（0% GPU 争抢，UI 零卡顿）。
    var modalOpen = false { didSet { if oldValue != modalOpen { onSheet?() } } }
    /// v9.0.0：高速推演（≥4×）时静默装饰性天气粒子与海浪，将全部帧预算留给底图与行军。
    var highSpeed = false { didSet { if oldValue != highSpeed { scheduleSync() } } }
    /// 当前竖屏底部抽屉占据屏幕高度的比例（如高档 0.89、半屏 0.50、低档 0.38、收起 0），用于镜头聚焦自动上移至可视安全区正中央及后台零帧率冻结。
    var sheetBottomFraction: Double = 0 {
        didSet {
            if !suppressSheetNotify && abs(sheetBottomFraction - oldValue) > 1e-4 { onSheet?() }
        }
    }
    /// 当前横屏右侧边栏占据屏幕宽度的比例（如 0.44），用于横屏镜头聚焦自动左移至可视安全区正中央。
    var sheetTrailingFraction: Double = 0
    /// v16.1.0：原子更新抽屉显隐与占屏比例，合并为至多 1 次 `onSheet()` 回调，彻底杜绝开关抽屉时双次震荡 Metal 帧率。
    func setSheetPresentation(open: Bool, bottomFraction: Double, trailingFraction: Double) {
        let changed = (sheetOpen != open) || abs(sheetBottomFraction - bottomFraction) > 1e-4
        suppressSheetNotify = true
        sheetOpen = open
        sheetBottomFraction = bottomFraction
        sheetTrailingFraction = trailingFraction
        suppressSheetNotify = false
        if changed { onSheet?() }
    }
    /// 二级菜单/高抽屉或事件模态覆盖主画面（底部弹窗 ≥62% 或全屏模态）时彻底冻结后台 Metal 与粒子渲染，省电防发烫并把 100% 帧率留给列表与弹窗交互。
    public var sheetCoversMap: Bool { modalOpen || (sheetOpen && sheetBottomFraction >= 0.62) }
    /// v17.1.0：点击开始推演或进入地图时强制唤醒画布并清除残留抽屉/模态冻结位，彻底根除开局按开始键画面不动、需切后台再切回才动的问题。
    func wakeForPlay(clearModal: Bool = false) {
        if clearModal { modalOpen = false }
        if !sheetOpen && !modalOpen {
            onSheet?()
            scheduleSync()
        }
    }
    var onSheet: (() -> Void)?
    var onFleetTarget: ((Int) -> Void)?
    /// Generation reveal (title screen), 0…1; labels and markers appear at 1.
    @Published var reveal: Float = 1 {
        didSet { if reveal != oldValue && revealClock == nil { scheduleSync() } }
    }
    /// A reveal played on the map's display link (smooth, without a SwiftUI update each frame); the
    /// published `reveal` then only follows it coarsely for the panels. `push`: the camera eases in.
    private(set) var revealClock: (from: Float, to: Float, start: CFTimeInterval, duration: Double, push: Bool)?
    private(set) var revealClockSerial = 0
    private var openingTiming = OpeningFrameClock(requested: 0, serial: 0, moving: false)

    func submittedOverview(at time: CFTimeInterval, serial: Int) {
        guard revealClock != nil else { return }
        openingTiming.submitted(at: time, serial: serial)
    }
    var mapMountToken = 0
    var submittedWorldID: UUID?
    var firstSubmitAt: CFTimeInterval?
    var openingFrame: (id: UUID, timestamp: CFTimeInterval, presented: Bool)?
    var onMapMounted: (() -> Void)?
    var onRevealClock: (() -> Void)?
    var onSkipReveal: (() -> Void)?
    /// Battle losses to float over the map (map point, text, at sea).
    var onHits: (([(x: Float, y: Float, text: String, naval: Bool)]) -> Void)?
    func animateReveal(from: Float = 0, to: Float = 1, duration: Double, push: Bool = false) {
        revealClockSerial &+= 1
        let now = CACurrentMediaTime()
        openingTiming = OpeningFrameClock(requested: now, serial: revealClockSerial,
                                          moving: push && from == 0 && !UIAccessibility.isReduceMotionEnabled)
        revealClock = (from, to, now, max(0.05, duration), push)
        onRevealClock?()
    }
    func skipReveal() {
        revealClock = nil
        reveal = 1
        onSkipReveal?()
    }
    /// The clock's value now (nil when none runs); it clears itself at the end.
    var revealNow: Float? {
        guard let c = revealClock else { return nil }
        let x = max(0, min(1, openingTiming.elapsed(at: CACurrentMediaTime()) / max(0.05, c.duration)))
        // v12.0.0 柔和均匀成图曲线（避免 pow(1-x, 2.2) 把江河/州郡/分封压成 <100ms 瞬闪，确保每一笔细节清晰可赏）
        let e = play.easeReveal ? Float(0.76 * x + 0.24 * (1 - pow(1 - x, 2.0))) : Float(x)
        return c.from + (c.to - c.from) * e
    }
    var revealDone: Bool { revealClock.map { openingTiming.elapsed(at: CACurrentMediaTime()) >= $0.duration } ?? true }
    func endReveal() {
        guard revealClock != nil else { return }
        revealClock = nil
        scheduleSync()
    }
    /// Title screen: the map is a backdrop and takes no gestures (locked off by default until gameplay starts).
    @Published var interactive = false { didSet { if oldValue != interactive { scheduleSync() } } }
    /// 山河回放期间锁定地图单击与长按（允许自由拖拽缩放舆图，但不弹出州郡/军团/快捷面板干扰回放）。
    @Published var replayLocked = false { didSet { if oldValue != replayLocked { scheduleSync() } } }
    /// 山河回放单步／播放推进时开启墨晕扫色、战役箭头与行军军队动效（快速拖滑条时关闭以保持零延迟跟手）。
    var replayAnimate = false
    /// v38.9.6：山河回放战火/箭线/刀兵涟漪开关（默认开启，可在回放面板一键开关）。
    @Published var replayShowFX = true { didSet { scheduleSync() } }
    /// 山河回放快速拖拽时间轴期间为真：仅刷新各州颜色，延后重建国界与国名框，松手时一次性补齐。
    var replayScrubbing = false { didSet { if oldValue != replayScrubbing { scheduleSync() } } }
    /// Slow drift of the title backdrop.
    @Published var drifting = false { didSet { if oldValue != drifting { scheduleSync() } } }
    func fly(to province: Int) { focus = (province, UUID()) }

    private var seats: SeatLocatorIndex?
    private(set) var seatSpotID: UUID?

    func registerSeats(_ index: SeatLocatorIndex, owner: AnyObject, worldID: UUID) {
        guard worldID == activeWorldID, isSyncOwner(owner, worldID: worldID) else { return }
        seats = index
    }

    func seatAlternatives(in province: Int, worldID: UUID) -> [Int] {
        guard worldID == activeWorldID, syncWorldID == worldID else { return [] }
        return seats?.alternatives(in: province) ?? []
    }

    /// Send one camera request. A separate raw-point spotlight would override
    /// the zoom and shift the ring back to the province's terrain coordinate.
    func showSeat(_ province: Int) {
        guard !replayLocked, province >= 0 else { return }
        let id = UUID()
        seatSpotID = id
        panAboveSheet = nil
        spotlight = nil
        focus = (province, id)
    }
    /// 聚焦整个国家核心疆域与国名中心（避免国家大字被底部抽屉顶边截断）。
    var focusNation: (nation: Int, id: UUID)? { didSet { scheduleSync() } }
    func fly(toNation nation: Int) { focusNation = (nation, UUID()) }
    /// 点选州郡弹出底部半屏抽屉时，若目标恰好落在抽屉遮挡区内则平滑轻移至上方可视安全区正中（不突兀改缩放）。
    var panAboveSheet: (province: Int, id: UUID)? { didSet { scheduleSync() } }
    func panAboveSheetIfNeeded(province: Int) { panAboveSheet = (province, UUID()) }
    /// Flies to a map point and zooms in (an army or fleet), the point above the sheet.
    var focusPoint: (x: Double, y: Double, id: UUID)? { didSet { scheduleSync() } }
    func fly(x: Double, y: Double) { focusPoint = (x, y, UUID()) }
    // Sync is queued. A touch may arrive after the director asks for a flight
    // but before the map sees it. Keep explicit player requests independent.
    private(set) var directorFocusID: UUID?
    func allowsDirectorCruise(at now: CFTimeInterval) -> Bool {
        !isInteracting && now - lastUserTouchTime > 12
    }
    func flyForDirector(x: Double, y: Double) {
        let id = UUID()
        directorFocusID = id
        focusPoint = (x, y, id)
    }
    func zoom(_ factor: Double) { zoomRequest = (factor, UUID()) }
    /// 查看都城: the camera glides to the place, zooms in and a vermilion seal ring closes on it.
    var spotlight: (x: Double, y: Double, scale: Double?, id: UUID)? { didSet { scheduleSync() } }
    func showPlace(x: Double, y: Double) { spotlight = (x, y, nil, UUID()) }
    func revisitPlace(x: Double, y: Double, scale: Double, world: UUID) {
        guard world == activeWorldID, x.isFinite, y.isFinite, scale.isFinite, scale > 0 else { return }
        spotlight = (x, y, scale, UUID())
    }
    /// 战略核打击冲击波闪光（由 GPU CoreAnimation 呈现朱砂鎏金冲击波，1.1 秒后自动销毁零持续开销）。
    @Published public var nukeFlash: (id: UUID, province: Int)? = nil { didSet { scheduleSync() } }
}
