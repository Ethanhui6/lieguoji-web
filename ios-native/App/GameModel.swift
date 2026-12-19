import SwiftUI
import UIKit
import simd
import LieguojiCore

/// The whole app's state: the launch sequence, the title screen, world generation and the running
/// game, driven by the web engine (EngineHost). Speeds follow the web: 1倍速 ≈ 10 days a second when
/// the device keeps up, 2 / 4 倍速 proportionally faster.
@MainActor final class GameModel: ObservableObject {
    enum Phase: Equatable { case splash, title, generating, founding, playing, editing }
    @Published var phase: Phase = .splash {
        didSet {
            if phase == .title {
                unitOrderLedger.reset()
                bookmarks.resetAll()
            }
        }
    }
    /// CI tour only. "settings" or "new-world" holds that title sheet open.
    @Published var tourTitle: String?
    /// CI tour only. Forces `.compact` verticalSizeClass in headless simctl mode so landscape layout (`landscapeRail` + `sidePage`) is rendered and verified.
    @Published var tourLandscape = false
    @Published var map: WorldMap? { didSet { rebuildCityByProvCache() } }
    var cityByProvCache: [Int: WorldMeta.City] = [:]
    // Different scenarios routinely reuse the same city count and c-0…c-N
    // identifiers. Retain the original COW array so an address cannot be
    // recycled while it is the source of the current lookup.
    private var indexedCities: [WorldMeta.City] = []
    private func rebuildCityByProvCache() {
        guard let cities = map?.meta.cities else {
            cityByProvCache.removeAll(keepingCapacity: true)
            indexedCities = []
            return
        }
        if cities.count == indexedCities.count {
            let unchanged = indexedCities.withUnsafeBufferPointer { indexed in
                cities.withUnsafeBufferPointer { $0.baseAddress == indexed.baseAddress }
            }
            if unchanged { return }
        }
        indexedCities = cities
        cityByProvCache.removeAll(keepingCapacity: true)
        cityByProvCache.reserveCapacity(cities.count)
        for c in cities where cityByProvCache[c.province] == nil { cityByProvCache[c.province] = c }
    }
    /// v16.2.0 / v38.1.2 iOS 17 @Observable 细粒度隔离状态域（高频遥测/时钟/选区/横幅/专题层不再触发 GameModel 全屏 86 视图广播）
    let cloudLink = CloudLinkStore()
    let hudClock = HUDClockStore()
    let unitOrderLedger = UnitOrderLedger()
    let launchStore = LaunchStore()
    let bookmarks = TheaterBookmarkStore()
    let selectionRTS = SelectionRTSStore()
    let bannerToast = BannerToastStore()
    let mapOverlay = MapOverlayStore()
    let eventHUD = EventHUDStore()
    let archiveHUD = ArchiveHUDStore()
    private var launchTask: Task<Void, Never>?
    private var activeCancelFlag: CancellationFlag?
    private var nextLaunchToken: UInt64 = 0
    private(set) var lastAttemptedNewWorld: NewWorld?
    private var panelGate = PanelPublishGate()
    private var panelSnapshots = PanelSnapshots()
    var recentBoards: [String: (request: StatisticsRead, revision: UInt64, board: StatisticsSheet.Result)] = [:]
    var recentChronicle: (key: StatisticsRead.OpeningBudget.SnapshotKey, entries: [ChronicleEntry])?
    var recentRebelMode: (key: StatisticsRead.OpeningBudget.SnapshotKey, mode: String)?

    func panelSnapshotKey(tab: String) -> StatisticsRead.OpeningBudget.SnapshotKey {
        .init(world: worldID, epoch: worldEpoch, edit: panelEditRevision,
              revision: stateRevision, day: state?.day ?? 0, tab: tab)
    }

    private func clearOpeningCaches() {
        recentBoards.removeAll()
        recentChronicle = nil
        recentRebelMode = nil
    }

    private func releasePanelSnapshots() {
        panelSnapshots = PanelSnapshots()
        clearOpeningCaches()
    }
    let entityPanelIdentity = EntityPanelIdentity()
    let statisticsSheetVM = StatisticsSheetVM()
    var statisticsPublication: StatisticsRead.Publication {
        .init(world: worldID, epoch: worldEpoch, edit: panelEditRevision, day: panelReadDay)
    }
    private var publishedPanelDay: Int?
    /// A refresh key only. Never use this value to date a newly read report.
    var panelReadDay: Int { publishedPanelDay ?? state?.day ?? 0 }
    /// Identifies the exact value handed to an army sheet, including same-day edits.
    private(set) var stateRevision: UInt64 = 0
    private(set) var panelEditRevision: UInt64 = 0

    var state: GameState? {
        didSet {
            stateRevision &+= 1
            clearOpeningCaches()
            if StatisticsRead.invalidatesBoard(previous: oldValue?.day, next: state?.day) {
                panelEditRevision &+= 1
            }
            hudClock.sync(from: state)
            if !controller.replayLocked, oldValue?.displayYear != state?.displayYear {
                controller.regionalLabelYear = RegionalFeatureLabels.labelYear(state?.displayYear)
            }
            publishState()
        }
    }
    /// While a page is open, coalesce model changes and publish player actions immediately.
    /// 打开任意页面/抽屉时立即停止并清空后台传报队列，杜绝背景事件继续弹报与视频解码拖卡！
    var pageOpen = false {
        didSet {
            if pageOpen && !ShotTour.on {
                dismissHerald()
            }
        }
    }
    var cloudConnectInFlight = false
    var lastEffectsRefreshAt: CFTimeInterval = 0
    var lastTelemetryPublishAt: CFTimeInterval = 0
    private var lastRouteQueryAt: CFTimeInterval = 0
    private var lastRouteQueryTargetId: String = ""
    var streamConfigGen: UInt64 = 0
    private var merchantClock: Float = 0
    private var lastMerchantWallTime: CFTimeInterval = 0
    private var cachedNationPaletteCSS: [String] = []
    private var cachedNationPalette: [RGB] = []

    /// 复用国色 RGB 调色板缓存，消除每推演步重复解析 200+ 次 CSS 十六进制字符串。
    private func resolvedNationPalette() -> [RGB] {
        guard let nations = map?.meta.nations else { return [] }
        if cachedNationPaletteCSS.count == nations.count {
            var same = true
            for i in nations.indices where cachedNationPaletteCSS[i] != nations[i].color {
                same = false
                break
            }
            if same { return cachedNationPalette }
        }
        let fallbackRGB = RGB(0.32, 0.56, 0.36)
        var css = [String](); css.reserveCapacity(nations.count)
        var rgb = [RGB](); rgb.reserveCapacity(nations.count)
        for n in nations {
            css.append(n.color)
            rgb.append(RGB(css: n.color) ?? fallbackRGB)
        }
        cachedNationPaletteCSS = css
        cachedNationPalette = rgb
        return rgb
    }
    /// The deadline stays anchored to the last publication. UIKit can
    /// coalesce timers, so check the ticket again on the main actor.
    private func publishState() {
        let playGap = ShotTour.on ? 0.34 : 1.15
        let gap = pageOpen ? 1.85 : (playing ? playGap : 0.08)
        let decision = panelGate.update(now: CACurrentMediaTime(), gap: gap,
                                        interacting: controller.isInteracting, hasState: state != nil)
        handlePublication(decision)
    }

    private func handlePublication(_ decision: PanelPublishGate.Decision) {
        switch decision {
        case .quiet: return
        case .publish:
            publishedPanelDay = state?.day
            statisticsSheetVM.publish(statisticsPublication)
            objectWillChange.send()
        case let .schedule(ticket, delay):
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                let next = self.panelGate.fire(ticket: ticket, now: CACurrentMediaTime(),
                                               interacting: self.controller.isInteracting)
                self.handlePublication(next)
            }
        }
    }

    private func flushDeferredGesturePublish() {
        let decision = panelGate.settled(now: CACurrentMediaTime())
        handlePublication(decision)
    }

    func forcePublishForAction() {
        let decision = panelGate.force(now: CACurrentMediaTime())
        handlePublication(decision)
    }

    private func resetPanelPublication() {
        releasePanelSnapshots()
        panelGate.reset()
        publishedPanelDay = nil
        statisticsSheetVM.publish(statisticsPublication)
    }

    var playing: Bool {
        get { hudClock.playing }
        set { if hudClock.playing != newValue { hudClock.playing = newValue } }
    }
    var speed: Int {
        get { hudClock.speed }
        set {
            let oldValue = hudClock.speed
            if oldValue != newValue {
                hudClock.speed = newValue
                if remoteAddress != nil, playing {
                    Task { [weak self] in await self?.syncRemoteStream(resetEpoch: false) }
                }
            }
        }
    }
    /// 远程计算: the computer simulating this world (nil: the phone does).
    var remoteAddress: String? {
        get { cloudLink.address }
        set { if cloudLink.address != newValue { cloudLink.address = newValue } }
    }
    /// 当前远程链路形态（局域网直连推流 / 专属云服推流 / 云端推流 / 云端中转）。
    var remoteTransport: String {
        get { cloudLink.transport }
        set { if cloudLink.transport != newValue { cloudLink.transport = newValue } }
    }
    /// 实测平滑往返延迟（毫秒）—— v16.2.0 迁入 @Observable CloudLinkStore，消除每秒全屏 88 视图广播！
    var remoteRTTMs: Int? {
        get { cloudLink.rttMs }
        set { if cloudLink.rttMs != newValue { cloudLink.rttMs = newValue } }
    }
    /// 实时推流单帧 LZ4 压缩体积（KB）—— v16.2.0 迁入 @Observable CloudLinkStore，零 objectWillChange 广播！
    var remoteFrameKB: Double? {
        get { cloudLink.frameKB }
        set {
            let clean = newValue.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            if cloudLink.frameKB != clean { cloudLink.frameKB = clean }
        }
    }
    /// 当前是否正处于服务器主动推流模式（零问答停顿）。
    var remotePushActive: Bool {
        get { cloudLink.pushActive }
        set { if cloudLink.pushActive != newValue { cloudLink.pushActive = newValue } }
    }
    /// 正在静默/自动重连服务器（界面展示重连态，不惊动用户）。
    var remoteReconnecting: Bool {
        get { cloudLink.reconnecting }
        set { if cloudLink.reconnecting != newValue { cloudLink.reconnecting = newValue } }
    }
    /// 自动重连累计尝试次数（供在线 HUD 展示）。
    var remoteReconnectAttempt: Int {
        get { cloudLink.reconnectAttempt }
        set { if cloudLink.reconnectAttempt != newValue { cloudLink.reconnectAttempt = newValue } }
    }
    /// 是否由玩家手动切至本地离线模式（绝不因断线自动置真）。
    var remoteOfflineManual: Bool {
        get { cloudLink.offlineManual }
        set { if cloudLink.offlineManual != newValue { cloudLink.offlineManual = newValue } }
    }
    /// 简短在线链路状态说明（迁入 CloudLinkStore 零广播）。
    var remoteConnectionDetail: String {
        get { cloudLink.connectionDetail }
        set { if cloudLink.connectionDetail != newValue { cloudLink.connectionDetail = newValue } }
    }
    /// 4 条内置推流专线实时测速与活跃状态（8765 原生主线 / 8443 容灾专线 / 443 穿透备用 / 局域网电脑端）。
    var computeRoutes: [ComputeRouteInfo] {
        get { cloudLink.computeRoutes }
        set { cloudLink.computeRoutes = newValue }
    }
    /// 是否正在并发竞速探测全部推流专线延迟。
    var probingRoutes: Bool {
        get { cloudLink.probingRoutes }
        set { if cloudLink.probingRoutes != newValue { cloudLink.probingRoutes = newValue } }
    }
    /// 最近一次已触发地图核爆闪光的模拟天数与目标州（世界切换时重置为 -1，非 UI 观察态）。
    var lastHandledNukeDay: Int = -1
    var lastHandledNukeProvince: Int = -1
    var routeProbeTask: Task<Void, Never>? { didSet { lifecycle.setRouteProbeTask(routeProbeTask) } }
    var wasPlayingBeforeBackground = false
    var wasRemoteBeforeBackground = false
    var pendingResumePlayAfterReconnect = false
    var appInBackground = false
    var resignedActive = false
    var foregroundRecovering = false
    var lastForegroundHandledAt: CFTimeInterval = 0
    /// v8.0.0 待玩家抉择的真实历史大事件弹窗（如德奥合并、九一八事变、闪击波兰、西安事变）
    var pendingHistoricalModal: HistoricalEvents.PendingModal? {
        get { eventHUD.pendingHistoricalModal }
        set {
            let oldId = eventHUD.pendingHistoricalModal?.id
            eventHUD.pendingHistoricalModal = newValue
            if oldId != newValue?.id { eventReader.replace(with: newValue?.id) }
        }
    }
    var eventReader = EventReadingState()
    var eventRetryGeneration: Int {
        get { eventHUD.eventRetryGeneration }
        set { eventHUD.eventRetryGeneration = newValue }
    }
    /// v14.0.0 玩家点击「暂隐看图 / 定位战区」后将事件弹窗折叠为顶部续阅条并解冻地图镜头
    var eventModalMinimized: Bool {
        get { eventHUD.eventModalMinimized }
        set { if eventHUD.eventModalMinimized != newValue { eventHUD.eventModalMinimized = newValue } }
    }
    /// v9.0.0 快讯不暂停模式下的顶部历史事件浮条（零打断看海）
    var expressEventToast: HistoricalEvents.PendingModal? {
        get { eventHUD.expressEventToast }
        set { eventHUD.expressEventToast = newValue }
    }
    var expressEventTask: Task<Void, Never>?
    var wasPlayingBeforeModal = false
    /// v15.0.0：已决议事件去重守卫（6 秒内阻断云端在途旧帧把刚刚点完的事件重新弹出导致卡死或重复暂停）。
    var recentlyResolvedEventIds: [String: Date] = [:]
    /// v38.0.1：最近一次批阅完事件的单调时间戳，确保连续事件间留足呼吸间隔、绝不刚关一个下一毫秒直接砸脸误触。
    var lastEventResolvedAt: CFTimeInterval = 0
    var deferredEventPresentTask: Task<Void, Never>?
    /// v38.0.1：最近一次玩家手动调兵令（3.5 秒内可一键撤销叫停，根治手滑点错州让主力乱跑）。
    struct RecentMilitaryOrder: Identifiable, Equatable {
        let id: UUID
        let summary: String
        let armyIds: [String]
        let nation: Int
    }
    var recentUndoOrder: RecentMilitaryOrder? {
        get { selectionRTS.recentUndoOrder }
        set { selectionRTS.recentUndoOrder = newValue }
    }
    var recentUndoTask: Task<Void, Never>?
    /// v8.0.0 当前对局的历史剧本推演路线（`"historical"` 史实路线 / `"sandbox"` 架空路线）
    var activeHistoricalRoute: String {
        get { eventHUD.activeHistoricalRoute }
        set { if eventHUD.activeHistoricalRoute != newValue { eventHUD.activeHistoricalRoute = newValue } }
    }
    /// v17.4.0 史实自由度三档（`"strict"` 严格史实 / `"dynamic"` 动态推演 / `"sandbox"` 彻底沙盒）
    var activeHistoricalFreedom: String {
        get { eventHUD.activeHistoricalFreedom }
        set { if eventHUD.activeHistoricalFreedom != newValue { eventHUD.activeHistoricalFreedom = newValue } }
    }
    /// v34.0.0 阶段 E2：钢铁雄心级快捷编组 1/2/3（槽位 -> 稳定军团 ID 列表，严格按 worldEpoch 隔离）。
    var rtsControlGroups: [Int: [String]] {
        get { selectionRTS.rtsControlGroups }
        set { selectionRTS.rtsControlGroups = newValue }
    }
    var rtsControlGroupsEpoch: Int = -1
    /// v16.0.0 / v38.5.4 事件主导权（默认 `"historical"` 流畅史实自动不打断，可随时一键切 `"decide"` 亲手抉择或 `"random"` 自由演义）
    var activeEventControl: String {
        get { hudClock.activeEventControl }
        set { if hudClock.activeEventControl != newValue { hudClock.activeEventControl = newValue } }
    }
    /// v19.0.0 无缝开卷与「卷首史话」剧本导览信息（迁入 @Observable LaunchStore，彻底隔离建世期状态广播）
    struct LaunchingBackdrop {
        // 预览可能先于 worldEpoch 创建，独立标识能区分取消后立即重开的同名剧本。
        let previewID = UUID()
        var image: UIImage?
        let title: String
        let subtitle: String
        let seal: String
        var badge: String
        var overview: String = ""
        var keyFocus: String = ""
        var highlights: [String] = []
    }
    var launchingBackdrop: LaunchingBackdrop? {
        get { launchStore.backdrop }
        set { launchStore.backdrop = newValue }
    }
    /// A one-line notice for the game screen (e.g. the computer's link broke).
    var notice: String? {
        get { bannerToast.notice }
        set { if bannerToast.notice != newValue { bannerToast.notice = newValue } }
    }

    var lastRouteSwitchError: String? {
        get { cloudLink.lastRouteSwitchError }
        set { if cloudLink.lastRouteSwitchError != newValue { cloudLink.lastRouteSwitchError = newValue } }
    }
    var routeSwitchBusy: Bool {
        get { cloudLink.routeSwitchBusy }
        set { if cloudLink.routeSwitchBusy != newValue { cloudLink.routeSwitchBusy = newValue } }
    }

    /// v19.0.0 默认回归「纯本机原生算力优先（0ms 零延迟）」，彻底告别 3Mbps 云服带宽整形与 RTT 抖动卡顿；
    /// 远程计算降级为显式手动开启的实验项（使用独立 v19 键，确保旧版本自动升上来立刻恢复丝滑本机推演）。
    var autoRemote: Bool {
        get {
            if remoteOfflineManual { return false }
            return UserDefaults.standard.object(forKey: "remote.v19.experimentalAuto") as? Bool ?? false
        }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: "remote.v19.experimentalAuto")
            UserDefaults.standard.set(newValue, forKey: "remote.autoAll")
            UserDefaults.standard.set(newValue, forKey: "remote.auto")
            UserDefaults.standard.set(!newValue, forKey: "remote.offlineManual")
            remoteOfflineManual = !newValue
            if newValue {
                ensureCloudConnectedNow()
            }
        }
    }
    private var autoTask: Task<Void, Never>? { didSet { lifecycle.setAutoTask(autoTask) } }
    var reconnectTask: Task<Void, Never>? { didSet { lifecycle.setReconnectTask(reconnectTask) } }
    /// v14.0.0 零时间回退云服容灾：云服波动或断链时**绝不**静默切回本机旧档造成日期倒跳，
    /// 保持屏幕当前日序与战局画面不变，非阻塞顶部重连横幅自动多端口（8765 → 8443 → 443）+ `resumeWorld` 秒续！
    var reconnecting = false
    struct LaunchFailureContext {
        let tier: MapResolutionTier
        let stageCode: String
        let message: String
        let options: NewWorld
    }
    @Published var failure: String?
    @Published var lastLaunchFailure: LaunchFailureContext?
    var generationNote: String {
        get { launchStore.note }
        set { if launchStore.note != newValue { launchStore.note = newValue } }
    }
    /// A war declared, a peace made, a royal marriage, house coup, regime shift, treaty, ultimatum, or seasonal weather event: shown as a banner for a moment.
    struct Herald: Equatable, Identifiable {
        let id = UUID()
        let kind: Kind
        let text: String
        let nations: [Int]
        var day: Int = 0
        var month: Int = 1
        var dateText: String = ""
        enum Kind { case war, peace, capture, uprising, restoration, extinction, capital, marriage, house, coup, regime, succession, treaty, ultimatum, blizzard, drought, flood, harvest, plague }
        /// 重大历史转折（宣战、亡国、改朝、政变、复辟、起义、最后通牒、统一战线）展开双轴御卷；其余常规简报走 32pt 宣纸细条。
        var isMajor: Bool {
            switch kind {
            case .war, .extinction, .regime, .coup, .restoration, .uprising, .ultimatum:
                return true
            case .treaty:
                return text.contains("抗战") || text.contains("统一战线") || text.contains("包围网") || text.contains("联军")
            default:
                return false
            }
        }
    }
    var herald: Herald? {
        get { bannerToast.herald }
        set { bannerToast.herald = newValue }
    }
    var heraldQueue: [Herald] = []
    var heraldTask: Task<Void, Never>? { didSet { lifecycle.setHeraldTask(heraldTask) } }
    /// Bumped whenever a different world is opened, so the map view rebuilds.
    @Published private(set) var worldID = UUID() {
        didSet {
            if oldValue != worldID {
                entityPanelIdentity.changeWorld()
                bookmarks.resetAll()
            }
            resetPanelPublication()
            discardReplaySession()
            battleFronts = BattleFronts()
            unitOrderLedger.reset()
            dismissHerald()
            routeTask?.cancel()
            routeTask = nil
            lastRouteQueryKey = ""
            pendingLabels = nil
            lastMapUpdate = 0
            lastHandledNukeDay = -1
            lastHandledNukeProvince = -1
            eventModalMinimized = false
            pendingHistoricalModal = nil
            wasPlayingBeforeModal = false
            recentlyResolvedEventIds.removeAll()
            expressEventTask?.cancel()
            expressEventTask = nil
            expressEventToast = nil
            controller.modalOpen = false
            controller.weatherZones = []
            controller.weatherGPUZones = []
            controller.weatherRevision &+= 1
            strategicFlowTask?.cancel()
            strategicFlowTask = nil
            lastStrategicFlowKey = ""
            renderPrep.reset()
            controller.strategicFlowVertices = []
            controller.strategicFlowKey = ""
            controller.encircledPoints = []
            controller.encircledRevision &+= 1
            controller.airbases = []
            controller.airSorties = []
            controller.airRevision &+= 1
            selectionRTS.reset()
            bannerToast.reset()
            mapOverlay.reset()
            resetEditorContent()
            let id = worldID, epoch = worldEpoch
            Task { [weak self] in
                guard let self, self.worldID == id, self.worldEpoch == epoch else { return }
                await self.refreshCustom()
                guard self.worldID == id, self.worldEpoch == epoch else { return }
                self.loadCheckpoints()
            }
        }
    }
    /// v38.2.6：山河回放状态迁入独立 @Observable ReplayHUDStore（移除 9 个 @Published，30Hz 回放拖轴零触发全屏重绘）
    let replayHUD = ReplayHUDStore()
    var replayActive: Bool { get { replayHUD.active } set { replayHUD.active = newValue } }
    var replayTimelineData: ReplayTimelineData? { get { replayHUD.timelineData } set { replayHUD.timelineData = newValue } }
    var replayIndex: Int { get { replayHUD.index } set { replayHUD.index = newValue } }
    var replayPlaying: Bool { get { replayHUD.playing } set { replayHUD.playing = newValue } }
    var replayReversing: Bool { get { replayHUD.reversing } set { replayHUD.reversing = newValue } }
    var replaySpeed: Int { get { replayHUD.speed } set { replayHUD.speed = newValue } }
    var replayLoop: Bool { get { replayHUD.loop } set { replayHUD.loop = newValue } }
    var replayAutoFocus: Bool { get { replayHUD.autoFocus } set { replayHUD.autoFocus = newValue } }
    var replayComparingOpening: Bool { get { replayHUD.comparingOpening } set { replayHUD.comparingOpening = newValue } }
    var checkpoints: [WorldCheckpoint] {
        get { archiveHUD.checkpoints }
        set { archiveHUD.checkpoints = newValue }
    }
    var legacyCheckpoints: [WorldCheckpoint] {
        get { archiveHUD.legacyCheckpoints }
        set { archiveHUD.legacyCheckpoints = newValue }
    }
    var checkpointBranch = UUID()
    var branchParent: UUID?
    var branchSourceDay: Int?
    var replayPreviewTask: Task<Void, Never>?
    var pendingPreviewIndex: Int?
    var lastCheckpointDay = -9999
    var checkpointBusy = false
    var replayReturnPoint: ReplayReturnPoint?
    var replayRestoredProvince: Int?
    var savedLiveWorld: WorldMap?
    var savedLiveArmies: [MapRenderer.ArmySprite]?
    var savedLiveEffects: MapEffects?
    var savedLiveMapView: MapViewMode = .state
    var replayTimer: Task<Void, Never>? { didSet { lifecycle.setReplayTimer(replayTimer) } }
    var lastReplayOwners: [Int] = []
    var cachedReplayNations: [[WorldMeta.Nation]] = []
    var cachedReplayMajorIndices: [Int] = []
    var cachedReplayLabelBoxes: [Int: (count: Int, cx: Float, cy: Float, box: WorldMeta.LabelBox)] = [:]
    var cachedReplayStartCounts: [Int: Int] = [:]
    var cachedReplayStartAlive: Int = 0
    var cachedReplayCurrentCounts: [Int: Int] = [:]
    var cachedReplayTopPowers: [(nation: Int, count: Int)] = []
    var cachedReplayCurrentCentroids: [Int: (x: Float, y: Float)] = [:]
    var cachedReplayChangedProvinces: Int = 0
    var lastReplayScrubTime: CFTimeInterval = 0
    /// 回放中各州最近易主时刻与帧序号（用于抑制拉锯战反复易主时的闪烁与高速跳帧节流）
    var replayFlipTimes: [Int: CFTimeInterval] = [:]
    var replayFrameTick: Int = 0
    /// 观战巡弋导演镜头上次运镜时刻与轮换序号
    var lastDirectorCruiseTime: CFTimeInterval = 0
    var directorCruiseStep: Int = 0
    /// 专题视图点图例聚光高亮颜色（nil 为全部正常显示）
    var legendSpotlightColor: String? {
        get { mapOverlay.legendSpotlightColor }
        set { if mapOverlay.legendSpotlightColor != newValue { mapOverlay.legendSpotlightColor = newValue } }
    }
    var cachedViewRawFills: [String] = []
    /// 后备网页引擎：纯 Swift 已接管全部建世、推演、指令与存档，启动与日常游玩零 WKWebView 实例；
    /// 仅在读取极早期旧版 JSON 存档、远程气候回退或 CI 对照计时时按需创建并挂载。
    @Published private(set) var legacyEngine: EngineHost?
    func ensureLegacyEngine() -> EngineHost {
        if let legacyEngine { return legacyEngine }
        let host = EngineHost()
        host.onProgress = { [weak self] stage in self?.noteFoundingStage(stage) }
        legacyEngine = host
        return host
    }
    /// 线程安全的生命周期任务句柄盒：允许 nonisolated `deinit` 安全取消全部异步任务与 NWPathMonitor，完全兼容 Swift 5.9 / Swift 6 严格并发隔离。
    private final class LifecycleHandles: @unchecked Sendable {
        private let lock = NSLock()
        private var autoTask: Task<Void, Never>?
        private var reconnectTask: Task<Void, Never>?
        private var loop: Task<Void, Never>?
        private var heraldTask: Task<Void, Never>?
        private var routeTask: Task<Void, Never>?
        private var routeProbeTask: Task<Void, Never>?
        private var replayTimer: Task<Void, Never>?
        private var pathWatcher: NetworkPathWatcher?
        private var pressureObserver: NSObjectProtocol?

        func monitorPressure(_ token: NSObjectProtocol) {
            lock.lock()
            let old = pressureObserver
            pressureObserver = token
            lock.unlock()
            if let old { NotificationCenter.default.removeObserver(old) }
        }

        func setAutoTask(_ t: Task<Void, Never>?) { lock.lock(); autoTask = t; lock.unlock() }
        func setReconnectTask(_ t: Task<Void, Never>?) { lock.lock(); reconnectTask = t; lock.unlock() }
        func setLoop(_ t: Task<Void, Never>?) { lock.lock(); loop = t; lock.unlock() }
        func setHeraldTask(_ t: Task<Void, Never>?) { lock.lock(); heraldTask = t; lock.unlock() }
        func setRouteTask(_ t: Task<Void, Never>?) { lock.lock(); routeTask = t; lock.unlock() }
        func setRouteProbeTask(_ t: Task<Void, Never>?) { lock.lock(); routeProbeTask = t; lock.unlock() }
        func setReplayTimer(_ t: Task<Void, Never>?) { lock.lock(); replayTimer = t; lock.unlock() }
        func setPathWatcher(_ w: NetworkPathWatcher?) { lock.lock(); pathWatcher = w; lock.unlock() }

        func cancelAll() {
            lock.lock()
            let tasks = [autoTask, reconnectTask, loop, heraldTask, routeTask, routeProbeTask, replayTimer]
            let watcher = pathWatcher
            let observer = pressureObserver
            pressureObserver = nil
            autoTask = nil; reconnectTask = nil; loop = nil; heraldTask = nil; routeTask = nil; routeProbeTask = nil; replayTimer = nil
            pathWatcher = nil
            lock.unlock()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            for t in tasks { t?.cancel() }
            watcher?.stop()
        }
    }
    private nonisolated let lifecycle = LifecycleHandles()
    private var routeTask: Task<Void, Never>? { didSet { lifecycle.setRouteTask(routeTask) } }
    private var lastRouteQueryKey: String = ""

    /// 纯 Swift 核心引擎：建世、每日推演、指令、外交、政令与存档全部在本机 Swift（或远程 LieguojiServer）运行。
    let native = NativeHost()
    /// v38.6.4 多对象「竖签卷宗」工作台状态（默认空，零界面占用；钉入国家/州郡后悬浮左侧可快速横切对比）。
    let dossierDock = DossierDockStore()
    let controller = MapController()
    var loop: Task<Void, Never>? { didSet { lifecycle.setLoop(loop) } }
    var loopToken: UUID?
    var advanceOwnership = AdvanceOwnership()
    var nativeRevision: UInt64 = 0
    var singleStep: (world: Int, task: Task<Void, Never>)?
    var onAdvanceApplied: (@MainActor (Int) -> Void)?
    var lastSavedDay = 0
    var lastSaveTime = Date()
    var lastMapUpdate: CFTimeInterval = 0
    /// v38.0.2：追踪已提交至渲染层的各州归属数组，使 `TerritoryDelta` 零拷贝快路径不会因未覆写 `controller.world` 而重复发包。
    var lastSubmittedOwners: [Int] = []
    var pendingLabels: [WorldMeta.LabelBox]?
    /// 上一次建世界所走的路（swift / web）与耗时（秒）。
    var lastFounding: (path: String, seconds: Double)?

    init() {
        controller.onAIDebugOverlayChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshArmies()
            }
        }
        // v14.0.0：恢复 Cloud-First 弹性默认接入九州云服 v18（断链零时间回退自动续连）+ 持续关闭所有跑马灯横幅
        if !UserDefaults.standard.bool(forKey: "v1400.cloudFirstResilient") {
            UserDefaults.standard.set(true, forKey: "remote.auto")
            UserDefaults.standard.set(true, forKey: "remote.autoAll")
            UserDefaults.standard.set(false, forKey: "remote.offlineManual")
            UserDefaults.standard.set(true, forKey: "v1010.localFirstNoMarquee")
            UserDefaults.standard.set(true, forKey: "v1400.cloudFirstResilient")
        }
        // 顶部事件传报开关交由 PlaySettings.load() 持久化管理（v38.9.8 恢复双轨事件传报默认开启）。
        if UserDefaults.standard.object(forKey: "remote.auto") == nil {
            UserDefaults.standard.set(true, forKey: "remote.auto")
        }
        if UserDefaults.standard.object(forKey: "remote.autoAll") == nil {
            UserDefaults.standard.set(true, forKey: "remote.autoAll")
        }
        remoteOfflineManual = UserDefaults.standard.object(forKey: "remote.offlineManual") as? Bool ?? false
        remoteConnectionDetail = remoteOfflineManual ? "本机 Apple Silicon 0ms" : "准备接入九州云服 v20"
        // v16.9.0：全局统一内存预警清理中枢（一键释放非必需详情缓存、瓦片纹理、字图与兵模缓存，防 4GB/6GB 机 Jetsam 闪退）
        let pressureObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.releasePanelSnapshots()
                self?.nationInfoCache.removeAll(keepingCapacity: false)
                self?.nationalSpiritsCache.removeAll(keepingCapacity: false)
                self?.financeInfoCache.removeAll(keepingCapacity: false)
                self?.armyRoutes = VisibleRouteCache()
                self?.fleetRoutes = VisibleRouteCache()
                MapLayers.clearStaticCaches()
                EventScrollImageCache.releaseMemory()
                // MapTileStreamer has its own observer. Never dispose its new requests twice.
                UnitArt.clearCache()
                MapLabelsView.clearImages()
                BundleArt.clearCache()
                InkPlayerHostView.clearCache()
            }
        }
        lifecycle.monitorPressure(pressureObserver)
        controller.onInteractionEnded = { [weak self] in
            self?.flushDeferredGesturePublish()
        }
        let watcher = NetworkPathWatcher { [weak self] interfaceSig in
            Task { @MainActor [weak self] in
                self?.handleNetworkPathRecovered(interfaceSig: interfaceSig)
            }
        }
        watcher.start()
        lifecycle.setPathWatcher(watcher)
        Task { [weak self] in
            guard let self else { return }
            await self.native.setOnLinkLost { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.phase == .playing && !self.remoteOfflineManual && !self.reconnecting && !self.appInBackground {
                        self.remoteLost(resumePlay: self.playing)
                    }
                }
            }
            await self.native.setOnRemoteWorldSynced { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.phase == .playing, self.remoteAddress != nil else { return }
                    if self.playing {
                        self.restartPlayForRemoteHandoff()
                    }
                }
            }
            await self.native.setOnRemoteSyncFallback { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.remoteAddress = nil
                    self.remoteTransport = ""
                    self.remoteRTTMs = nil
                    self.remoteFrameKB = nil
                    self.remotePushActive = false
                    self.syncActiveRouteState(activeId: nil)
                }
            }
        }
    }

    deinit {
        lifecycle.cancelAll()
    }

    /// The bundled world, used as the title backdrop before a game exists.
    /// The original grid geometry and the ported generators, for worlds built on the device.
    private(set) var previewInputs: PreviewWorld.Inputs?
    var previewInputsRevision: Int {
        get { mapOverlay.previewInputsRevision }
        set { mapOverlay.previewInputsRevision = newValue }
    }
    private var previewInputsTier: MapResolutionTier = .standard20K
    private var previewGISFingerprint: String?
    private var requestedGISFingerprint: String?
    private var previewMeshes = WorldSetupMeshSelection()

    /// v17.1.1：使「标准架空」预览网格始终与 `NativeHost.selectedResolutionTier`（20K / 60K / 120K）100% 一致，
    /// 彻底修复已装热更包（默认 60K）时预览图用 20K 生成导致进图大陆完全不符的严重错位！
    func refreshPreviewInputsForActiveTier() {
        guard let url = Bundle.main.url(forResource: "World", withExtension: nil) else { return }
        let wanted = NativeHost.selectedResolutionTier
        let fingerprint = HotPackManager.activeGISFingerprint(for: wanted)
        if requestedGISFingerprint != fingerprint {
            previewMeshes.cancel()
            requestedGISFingerprint = fingerprint
        }
        // 同档位替换高清几何时，旧 inputs 不可再给新缩略图键供图。
        if previewInputs != nil, previewInputsTier == wanted, previewGISFingerprint != fingerprint {
            previewInputs = nil
            previewInputsRevision &+= 1
        }
        guard let request = previewMeshes.request(wanted, loaded: previewInputs == nil ? nil : previewInputsTier) else { return }
        let hotRoot = HotPackManager.rootURL
        Task { [weak self] in
            let loaded = try? await Task.detached(priority: .userInitiated) {
                try MeshCatalog.loadPreviewInputs(tier: wanted, hotPackRoot: hotRoot, bundleWorldURL: url)
            }.value
            guard let self, self.previewMeshes.finish(request, current: NativeHost.selectedResolutionTier,
                                                       actual: loaded?.actualTier), let loaded else { return }
            guard fingerprint == HotPackManager.activeGISFingerprint(for: loaded.actualTier) else {
                self.refreshPreviewInputsForActiveTier()
                return
            }
            self.previewInputs = loaded.inputs
            self.previewInputsTier = loaded.actualTier
            self.previewGISFingerprint = fingerprint
            self.previewInputsRevision &+= 1
        }
    }
    /// 自绘地图: the open map editor and the world options chosen for it.
    @Published private(set) var editor: MapEditor?
    private var editorOptions = NewWorld()
    private var editorPreparation: CancellationFlag?

    /// 统一原子切换世界：先推进 `controller.activeWorldID` 并静默/清理旧地图重型瞬态资源，再发布新 `map` 与 `worldID`，
    /// 彻底杜绝切换瞬间 `flushSync()` / `scheduleSync()` 将新世界状态喂给濒死旧渲染器。
    @discardableResult
    private func switchWorld(to nextMap: WorldMap, openingSite: SIMD2<Double>? = nil) -> UUID {
        let nextID = UUID()
        controller.prepareForWorldSwitch(to: nextID, openingSite: openingSite)
        armyRoutes = VisibleRouteCache()
        fleetRoutes = VisibleRouteCache()
        clearLanes()
        map = nextMap
        worldID = nextID
        return nextID
    }

    /// Opens the map editor on a template terrain (drawn over, or replaced by open sea).
    func openEditor(_ options: NewWorld) {
        editorPreparation?.cancel()
        editorPreparation = nil
        let tier = NativeHost.selectedResolutionTier
        let activeInputs: PreviewWorld.Inputs
        if previewInputsTier == tier, let ready = previewInputs {
            activeInputs = ready
        } else if let worldURL = Bundle.main.url(forResource: "World", withExtension: nil),
                  let loaded = try? MeshCatalog.loadPreviewInputs(tier: tier, hotPackRoot: HotPackManager.rootURL, bundleWorldURL: worldURL),
                  loaded.actualTier == tier {
            activeInputs = loaded.inputs
        } else {
            failure = "缺少原作地图网格，无法绘制"
            return
        }
        guard let scenario = options.historicalScenario else {
            installEditor(options, inputs: activeInputs, prepared: nil)
            return
        }
        // Keep the current world alive until the new canvas has been validated.
        let epoch = worldEpoch, oldPhase = phase
        let flag = CancellationFlag()
        editorPreparation = flag
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                MapEditor.prepareHistoricalScenario(scenario, inputs: activeInputs, cancelFlag: flag)
            }.value
            guard let self, self.editorPreparation === flag, !flag.isCancelled else { return }
            self.editorPreparation = nil
            guard self.worldEpoch == epoch, self.phase == oldPhase,
                  NativeHost.selectedResolutionTier == tier else { return }
            switch result {
            case .success(let ready):
                self.installEditor(options, inputs: activeInputs, prepared: ready)
            case .failure(let error):
                self.failure = error.localizedDescription
            }
        }
    }

    private func installEditor(_ options: NewWorld, inputs activeInputs: PreviewWorld.Inputs,
                               prepared: MapEditor.PreparedHistoricalScenario?) {
        pause()
        worldEpoch &+= 1
        state = nil; lastSubmittedOwners.removeAll(keepingCapacity: true); controller.world = nil; controller.armies = []; controller.effects = MapEffects(); controller.viewFills = nil; controller.viewLabels = nil
        controller.activeHistoricalRegion = ""
        editorOptions = options
        let seed = options.seed.isEmpty ? String(UInt32.random(in: 0...UInt32.max)) : options.seed
        // Never add a placeholder ocean to a historical canvas's undo stack.
        let placeholderHeights = prepared?.heights ?? [UInt8](repeating: 6, count: activeInputs.grid.points.count)
        let ed = MapEditor(inputs: activeInputs, heights: placeholderHeights, seed: seed, template: options.template, controller: controller, deferInitialRecompute: true)
        ed.nations = min(ed.maxNations, options.nations)
        ed.provinces = min(ed.maxProvinces, options.provinceCount)
        if let prepared {
            ed.installHistoricalScenario(prepared, initial: true)
        } else {
            ed.loadSeedHeightsAsync(citiesHint: options.provinceCount)
        }
        editor = ed; switchWorld(to: ed.map)
        controller.drifting = false; controller.mode = .terrain; controller.reveal = 1; controller.interactive = true
        controller.terrainBrush = true
        controller.onTerrainStroke = { [weak ed] x, y in ed?.stamp(x: x, y: y) }
        controller.onTerrainStrokeEnd = { [weak ed] in ed?.endStroke() }
        phase = .editing
    }
    private func detachEditor() {
        controller.terrainBrush = false; controller.onTerrainStroke = nil; controller.onTerrainStrokeEnd = nil; editor?.releasePaint()
        editor = nil
    }
    func closeEditor() { detachEditor(); controller.editorMap = nil; controller.activeHistoricalRegion = ""; controller.mode = .political; phase = .title }

    /// Founds the world on the drawn terrain: the engine runs its climate, rivers, settlement and
    /// opening on these heights; the drawn map stays on screen while it does.
    func foundCustomWorld(_ ed: MapEditor) async {
        failure = nil
        worldEpoch &+= 1
        let epoch = worldEpoch
        guard await archiveCurrent(), worldEpoch == epoch else { return }
        beginCheckpointBranch()
        nextLaunchToken &+= 1
        launchStore.activeToken = nextLaunchToken
        launchStore.reset()
        controller.interactive = false
        launchStore.mode = .founding
        launchStore.currentTier = NativeHost.selectedResolutionTier
        launchStore.startedAt = Date()
        let o = editorOptions
        o.climate.apply()
        var json: [String: Any] = ["climate": o.climate.json, "template": ed.template, "count": ed.nations, "cityCount": max(ed.nations, ed.provinces), "seed": ed.seed,
                                   "relations": o.relations, "naming": o.naming, "cultures": Names.cultureIds.filter { o.cultures.contains($0) },
                                   "heights": Data(ed.heights).base64EncodedString()]
        // 划定列国: the drawn states (their land and capitals) found the world as laid out.
        if let layout = ed.layout { json["layout"] = layout; json["count"] = layout["seeds"]?.count ?? ed.nations }
        guard let encoded = try? JSONSerialization.data(withJSONObject: json),
              let text = String(data: encoded, encoding: .utf8) else {
            launchStore.reset()
            controller.interactive = true
            failure = "自绘地图参数无法编码，请检查地形与划界后重试。"
            return
        }
        detachEditor()
        // v38.9.6：自绘编辑器处于 .terrain 地形模式，开世建图必须重置回政区视图并清空叠加标签/色块，防止开局不显示国名。
        controller.mode = .political
        mapView = .state
        controller.viewLabels = nil
        controller.viewFills = nil
        controller.viewKey = ""
        map = ed.map
        phase = .founding
        let mountBefore = controller.mapMountToken
        var made = Self.nativeOptions(seed: ed.seed, template: ed.template, nations: ed.nations, provinces: max(ed.nations, ed.provinces), relations: o.relations,
                                      naming: o.naming, cultures: o.cultures, climate: o.climate)
        made.heights = ed.heights
        made.customProvinces = ed.customProvinceCells
        if let layout = ed.layout, let seeds = layout["seeds"], let owners = layout["owners"] { made.layout = (seeds, owners); made.count = seeds.count }
        do {
            activeCancelFlag?.cancel()
            let editorCancel = CancellationFlag()
            activeCancelFlag = editorCancel
            let founded = try await found(made, webOptions: text, epoch: epoch, cancelFlag: editorCancel)
            guard epoch == worldEpoch else { return }
            let world: WorldMap
            switch founded {
            case .native(let made):
                world = try await adoptNative(made, rebelMode: o.rebelMode)
            case .web(let built):
                world = try await open(built)
                try checkWorld(epoch)
                launchStore.foundingStage = 3
                launchStore.stageIndex = max(0, launchStore.stageTotal - 1)
                try await handOver(applyNewWorldRules: true, rebelMode: o.rebelMode)
            }
            guard epoch == worldEpoch else { return }
            try await waitForMapMount(after: mountBefore)
            try checkWorld(epoch)
            await rise(epoch, entrance: .newWorld)
            try checkWorld(epoch)
            try Task.checkCancellation()
            activeCancelFlag = nil
            launchStore.mode = .idle
            controller.mode = .political
            mapView = .state
            controller.viewLabels = nil
            controller.viewFills = nil
            controller.viewKey = ""
            phase = .playing; controller.interactive = true
            controller.wakeForPlay(clearModal: true)
            ensureCloudConnectedNow()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self, self.worldEpoch == epoch, self.phase == .playing else { return }
                // v39.2.0：自动将刚生成的自绘地图烘焙为高清 16:9 封面图并收录为「我的自建副本」，玩家可随时重进编辑文字与封面
                let owners = self.state?.owners
                let customTitle = o.historicalScenario?.title ?? "自建山河副本 · \(world.meta.nations.count)国"
                let customSub = o.historicalScenario?.subtitle ?? "由我亲手勘绘并生成的专属世界"
                let customYear = o.historicalScenario?.year ?? 1
                let customEra = o.historicalScenario?.eraName ?? "自定纪元"
                let heightsSnap = made.heights
                let provCellsSnap = made.customProvinces
                _ = CustomScenarioCoverRenderer.captureAsCustomScenario(
                    world: world,
                    owners: owners,
                    title: customTitle,
                    subtitle: customSub,
                    year: customYear,
                    eraName: customEra,
                    heights: heightsSnap,
                    customProvinceCells: provCellsSnap,
                    existingId: o.historicalScenario?.isOfficial == false ? o.historicalScenario?.id : nil
                )
                guard self.worldEpoch == epoch, self.phase == .playing else { return }
                self.save()
            }
        } catch {
            guard epoch == worldEpoch else { return }
            failure = error.localizedDescription
            toTitle()
        }
    }

    /// Longest the engine may take to found a world before it is replaced (a phone needs well under a minute).
    static let foundingLimit: Double = 180
    /// Bumped when another world is begun: whatever the last one still had under way is dropped.
    var worldEpoch = 0 {
        didSet {
            if oldValue != worldEpoch { entityPanelIdentity.changeWorld() }
            resetPanelPublication()
            editorPreparation?.cancel()
            editorPreparation = nil
            discardReplaySession()
            unitOrderLedger.reset()
            recentUndoTask?.cancel()
            recentUndoTask = nil
            recentUndoOrder = nil
        }
    }

    func resumeAfterReplay() {
        guard phase == .playing, !playing else { return }
        if appInBackground || resignedActive { wasPlayingBeforeBackground = true }
        else { play() }
    }
    func checkWorld(_ epoch: Int) throws {
        guard epoch == worldEpoch else { throw CancellationError() }
    }
    /// v39.3.9：从已呈现的模态抽屉触发开局时，先让 UIKit 完成抽屉退场再切换 `phase`，杜绝弹窗未退尽便销毁宿主视图引发的真机闪退。
    func launchNewWorldAfterSheetDismiss(_ options: NewWorld) {
        guard !launchStore.launchInFlight else { return }
        launchTask?.cancel()
        launchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 240_000_000)
            guard let self, !Task.isCancelled else { return }
            self.launchNewWorld(options)
        }
    }

    func launchHistoricalScenarioAfterSheetDismiss(_ scenario: HistoricalScenario, preview: UIImage? = nil,
                                                  focusNationID: String? = nil) {
        guard !launchStore.launchInFlight else { return }
        launchTask?.cancel()
        let epoch = worldEpoch
        launchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 240_000_000)
            guard let self, !Task.isCancelled, self.worldEpoch == epoch else { return }
            self.launchHistoricalScenario(scenario, preview: preview, focusNationID: focusNationID)
        }
    }

    func openArchivedAfterSheetDismiss(_ world: ArchivedWorld) {
        guard !launchStore.launchInFlight else { return }
        launchTask?.cancel()
        launchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 240_000_000)
            guard let self, !Task.isCancelled else { return }
            self.prepareLaunch(
                title: world.title,
                subtitle: "\(world.date) · \(world.nations) 国",
                seal: "续",
                badge: "世界卷宗",
                preview: nil,
                phase: .generating
            )
            await self.openArchived(world)
            if !Task.isCancelled, self.phase == .generating, self.failure != nil {
                self.toTitle()
            }
        }
    }

    /// v16.2.0 / v38.9.2 由 GameModel 统一托管开局协程，绑定单调 `launchToken`，杜绝旧任务退出误清新一轮 `launchInFlight`。
    func launchNewWorld(_ options: NewWorld) {
        guard !launchStore.launchInFlight else { return }
        var options = options
        if options.seed.isEmpty && options.historicalScenario == nil {
            options.seed = String(UInt32.random(in: 0...UInt32.max))
        }
        nextLaunchToken &+= 1
        let token = nextLaunchToken
        launchStore.activeToken = token
        launchStore.launchInFlight = true
        launchStore.currentTier = NativeHost.selectedResolutionTier
        launchStore.startedAt = Date()
        prepareLaunch(for: options)
        activeCancelFlag?.cancel()
        launchTask?.cancel()
        launchTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.launchStore.activeToken == token {
                    self.launchStore.launchInFlight = false
                }
            }
            await self?.generate(options)
        }
    }

    func launchHistoricalScenario(_ scenario: HistoricalScenario, preview: UIImage? = nil,
                                  focusNationID: String? = nil) {
        guard !launchStore.launchInFlight else { return }
        nextLaunchToken &+= 1
        let token = nextLaunchToken
        launchStore.activeToken = token
        launchStore.launchInFlight = true
        launchStore.currentTier = NativeHost.selectedResolutionTier
        launchStore.startedAt = Date()
        prepareLaunch(forScenario: scenario, preview: preview)
        activeCancelFlag?.cancel()
        launchTask?.cancel()
        launchTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.launchStore.activeToken == token {
                    self.launchStore.launchInFlight = false
                }
            }
            guard let self, !Task.isCancelled, self.launchStore.activeToken == token else { return }
            await self.generateHistorical(scenario, preview: preview, focusNationID: focusNationID)
        }
    }

    /// v24.0.0 副本导览等待句柄：地图就绪后允许玩家细览副本背景，轻触「启卷展图」或倒计时结束即刻进入经典生宣墨晕展开。
    private var briefingContinuation: CheckedContinuation<Void, Never>?
    private var briefingAutoTask: Task<Void, Never>?

    private func releaseBriefingContinuation() {
        briefingAutoTask?.cancel()
        briefingAutoTask = nil
        if let cont = briefingContinuation {
            briefingContinuation = nil
            cont.resume()
        }
    }

    func beginInkReveal() {
        guard launchStore.mode == .briefing else { return }
        launchStore.autoCountdown = 0
        releaseBriefingContinuation()
    }

    /// 只跳过表演。读档、校验和首帧交接永远由原来的启动任务完成。
    func requestLaunchSkip(token: UInt64) {
        guard token == launchStore.activeToken, phase == .founding || phase == .generating,
              launchStore.ceremony.requestSkip() else { return }
        if launchStore.mode == .briefing {
            beginInkReveal()
        } else if launchStore.revealStarted && controller.revealClock != nil {
            controller.skipReveal()
        }
    }

    /// v38.9.3：慢加载或建世失败时一键切换较低地图精度并安全重启本次开局。
    func retryLaunchWithDowngradedTier(_ targetTier: MapResolutionTier) {
        guard targetTier != .ultra120K else { return }
        let savedOptions = lastLaunchFailure?.options ?? lastAttemptedNewWorld
        failure = nil
        lastLaunchFailure = nil
        cancelGeneration()
        NativeHost.selectedResolutionTier = targetTier
        NativeHost.invalidateCreationInputsCache()
        HotPackManager.invalidateGISFingerprintCache()
        HistoricalBasemaps.evictNonActiveTiers(keeping: targetTier)
        guard var opts = savedOptions else { return }
        if opts.historicalScenario == nil, let num = Int(opts.provinces), num > targetTier.maxProvinces {
            opts.provinces = String(targetTier.maxProvinces)
        }
        CrashBreadcrumb.mark("gen.downgrade.\(targetTier.rawValue)")
        launchNewWorld(opts)
    }

    func pinLaunchBriefing() {
        launchStore.briefingPinned = true
        launchStore.autoCountdown = 0
        briefingAutoTask?.cancel()
        briefingAutoTask = nil
    }

    /// 放弃: the founding is abandoned, the busy engine replaced, and the title comes back.
    func cancelGeneration() {
        CrashBreadcrumb.mark("gen.cancel")
        releaseBriefingContinuation()
        nextLaunchToken &+= 1
        launchStore.activeToken = nextLaunchToken
        worldEpoch &+= 1
        activeCancelFlag?.cancel()
        activeCancelFlag = nil
        launchTask?.cancel()
        launchTask = nil
        MapRenderer.prepared = nil
        MapLayers.clearStaticCaches()
        launchStore.reset()
        hudClock.reset()
        pendingHistoricalModal = nil
        eventModalMinimized = false
        recentlyResolvedEventIds.removeAll()
        legacyEngine?.reset(EngineError.message("已放弃这次开创。"))
        controller.endReveal()
        toTitle()
    }
    private func toTitle() {
        releaseBriefingContinuation()
        MapRenderer.prepared = nil
        launchStore.reset()
        pendingHistoricalModal = nil
        eventModalMinimized = false
        controller.modalOpen = false
        controller.endReveal()
        controller.interactive = false; controller.drifting = false; controller.reveal = 1
        phase = .title
        if map == nil && !ShotTour.on {
            Task { @MainActor [weak self] in
                guard let self, self.phase == .title, self.map == nil else { return }
                await self.loadBackdrop()
            }
        }
    }

    /// 将当前正在游玩的任意世界一键烘焙真实地图作封面并收录为可编辑的自定义副本。
    @discardableResult
    func saveCurrentWorldAsCustomScenario(title: String? = nil) -> HistoricalScenario? {
        guard let world = map, world.cellCount > 0, world.cellCount == world.province.count,
              world.sites.count == world.cellCount * 2 else { return nil }
        let nCount = state?.nations.filter(\.alive).count ?? world.meta.nations.count
        let yr = state?.displayYear ?? 1
        let era = (state?.era?.isEmpty == false ? state?.era : nil) ?? "自定纪元"
        let resolvedTitle = title ?? "我的自建副本 · \(era)\(yr)年（\(nCount)国）"
        let resolvedSub = "\(nCount) 国并立 · \(world.meta.provinces.count) 州山河 · 真实生成版图"
        return CustomScenarioCoverRenderer.captureAsCustomScenario(
            world: world,
            owners: state?.owners,
            title: resolvedTitle,
            subtitle: resolvedSub,
            year: yr,
            eraName: era,
            heights: world.elevation.map { UInt8(clamping: $0) },
            customProvinceCells: world.province.map { max(-1, Int($0)) }
        )
    }

    /// 标题页黄金山河背景生成：严选高陆地比例与多国层次模板，并双重校验全图与中央视口陆地覆盖率，彻底杜绝开屏满屏皆海。
    func loadBackdrop() async {
        guard map == nil, let url = Bundle.main.url(forResource: "World", withExtension: nil) else { return }
        let built = try? await Task.detached(priority: .userInitiated) { () throws -> (PreviewWorld.Inputs, WorldMap) in
            let base = try WorldMap.load(directory: url)
            let inputs = PreviewWorld.Inputs(base: base, grid: try TerrainGraph(data: Data(contentsOf: url.appendingPathComponent("grid20k.bin"))),
                                             document: try TerrainDocument(data: Data(contentsOf: url.appendingPathComponent("doc20k.bin"))))
            let scenicTemplates = ["pangea", "continents"]
            var bestWorld: WorldMap? = nil
            var bestScore: Double = -1.0
            for attempt in 0..<2 {
                let tpl = scenicTemplates[(Int.random(in: 0..<scenicTemplates.count) + attempt) % scenicTemplates.count]
                let cand = PreviewWorld.build(inputs, seed: String(UInt32.random(in: 0...UInt32.max)), template: tpl, nations: 10, cities: 96)
                let eval = CustomScenarioCoverRenderer.landscapeScore(of: cand)
                let distGlobal = abs(eval.landRatio - 0.58)
                let distCenter = abs(eval.centerLandRatio - 0.64)
                let score = max(0, 1.0 - distGlobal * 2.2) + max(0, 1.2 - distCenter * 2.4) + (eval.centerLandRatio >= 0.48 ? 0.8 : 0.0)
                if score > bestScore {
                    bestScore = score
                    bestWorld = cand
                }
                if eval.landRatio >= 0.42 && eval.landRatio <= 0.80 && eval.centerLandRatio >= 0.44 { break }
            }
            let chosen = bestWorld ?? PreviewWorld.build(inputs, seed: String(UInt32.random(in: 0...UInt32.max)), template: "pangea", nations: 10, cities: 96)
            return (inputs, chosen)
        }.value
        // 低速设备上，用户可能已越过开屏并选择了另一幅地图。
        guard !Task.isCancelled, map == nil, phase == .splash || phase == .title else { return }
        if let built {
            if previewInputs == nil && NativeHost.selectedResolutionTier == .standard20K {
                previewInputs = built.0
                previewInputsTier = .standard20K
                previewGISFingerprint = HotPackManager.activeGISFingerprint(for: .standard20K)
                previewInputsRevision &+= 1
            }
            NativeHost.seedSharedInputs(base: built.0.base, grid: built.0.grid, document: built.0.document)
            switchWorld(to: built.1)
            // 若已安装 60K/120K 热更精图，后台立即将标准架空预览网格对齐到当前活跃精图档位，保证所见即所得！
            refreshPreviewInputsForActiveTier()
        } else if let world = try? WorldMap.load(directory: url) {
            switchWorld(to: world)
        }
    }

    static var saveURL: URL {
        let baseDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let dir = baseDir.appendingPathComponent("列国纪", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("当前世界.lgj")
    }
    var hasSave: Bool { FileManager.default.fileExists(atPath: Self.saveURL.path) }
    // Phase publication exposes the pending state. Only finishing the exit
    // save refreshes the title, never the normal autosaves during play.
    private var returningSaveEpoch: Int?
    var titleSavePending: Bool { returningSaveEpoch == worldEpoch }
    @Published private(set) var titleSaveRevision = 0

    // MARK: worlds

    /// 气候: percent of the original's rainfall, degrees of temperature, and the latitude bounds × 100.
    struct ClimateSettings: Equatable {
        var rain = 80, temperature = 0, north = 90, south = -90
        var previewConfiguration: CreationClimateConfig {
            CreationClimateConfig(north: Double(north) / 100, south: Double(min(south, north - 10)) / 100,
                                  precipitationInput: Double(rain), temperatureOffset: Double(temperature))
        }
        var json: [String: Any] { ["precipitation": rain, "temperatureOffset": temperature, "north": Double(north) / 100, "south": Double(min(south, north - 10)) / 100] }
        func apply() { Climate.precipitationInput = Double(rain); Climate.temperatureOffset = Double(temperature); Climate.north = Double(north) / 100; Climate.south = Double(min(south, north - 10)) / 100 }
    }
    private struct WorldBinary: Decodable { let bin: String }
    /// 重算气候: new biomes and rivers on the same land.
    func reclimate(_ c: ClimateSettings) async -> String? {
        guard let text = String(data: (try? JSONSerialization.data(withJSONObject: c.json)) ?? Data(), encoding: .utf8), let current = controller.world ?? map else { return "世界尚未载入" }
        do {
            // 本机世界由 Swift 重算；不行（远程计算等）再交给网页引擎。
            let bin: Data
            if let local = try? await native.reclimate(precipitation: Double(c.rain), temperatureOffset: Double(c.temperature), north: Double(c.north) / 100, south: Double(min(c.south, c.north - 10)) / 100) {
                bin = local
            } else {
                let webHost = ensureLegacyEngine()
                await Task.yield()
                let out = try await webHost.call("reclimate(options)", ["options": text])
                let decoded = try JSONDecoder().decode(WorldBinary.self, from: Data(out.utf8))
                guard let web = Data(base64Encoded: decoded.bin) else { return "地图数据损坏" }
                bin = web
            }
            let next = try WorldMap(binary: bin, meta: current.meta)
            c.apply(); map = next; lastSubmittedOwners = next.meta.provinces.map(\.nation); controller.world = next
            // New land colours, rivers and sea: the terrain path, not the ownership one.
            controller.editorMap = next; controller.editorSeaDirty = true; controller.editorRevision += 1
            return nil
        } catch { return error.localizedDescription }
    }
    struct NewWorld {
        var template = "continents"; var nations = 8; var seed = ""; var provinces = "80"
        /// 开局关系 (peace / war), the cultures that appear, and real or generated names.
        var relations = "peace"; var naming = "historical-names"
        var climate = ClimateSettings()
        var cultures: Set<String> = Set(Names.cultureIds)
        /// 叛乱规则模式（`"off"` 关闭叛乱 / `"historical"` 历史拟真默认 / `"classic"` 经典乱世）。
        var rebelMode: String = "historical"
        /// 真实历史剧本或创意工坊自定义地图（非空时跳过随机模板并直接按剧本山河/列国开局）。
        var historicalScenario: HistoricalScenario? = nil
        /// 剧本馆的观察对象。只跟随本次开局和降精度重试，不写入推演参数或快照。
        var focusNationID: String? = nil
        /// v16.0.0 建世前预览缩略图（同步带入加载页背景，杜绝切屏闪回随机标题地图）。
        var launchPreview: UIImage? = nil
        /// 每州一城，标准架空数量上限取自当前地图网格的统一配置。
        var provinceCount: Int {
            let cap = NativeHost.selectedResolutionTier.maxProvinces
            return max(nations, min(cap, Int(provinces) ?? nations * 10))
        }
    }

    /// v19.0.0 同步预热并锁定与所选模板/剧本完全一致的「卷首史话」加载底图，0ms 彻底消除旧图闪现并让等待期可阅史话！
    func prepareLaunch(
        title: String,
        subtitle: String,
        seal: String,
        badge: String,
        preview: UIImage?,
        phase targetPhase: Phase = .founding,
        overview: String = "",
        keyFocus: String = "",
        highlights: [String] = []
    ) {
        launchStore.ceremony = LaunchCeremony()
        launchStore.readyToEnter = false
        controller.interactive = false
        launchingBackdrop = LaunchingBackdrop(
            image: preview,
            title: title,
            subtitle: subtitle,
            seal: seal,
            badge: badge,
            overview: overview,
            keyFocus: keyFocus,
            highlights: highlights
        )
        controller.drifting = false
        if targetPhase == .founding {
            launchStore.mode = .founding
            launchStore.foundingStage = 0
            launchStore.stageIndex = 0
            // 标题底图仍在退场。新世界挂载时才重置显影，避免旧图先闪成空白纸面。
            generationNote = "正在勘测所选山河模板"
        } else {
            launchStore.mode = .generating
            generationNote = "正在展开历史卷宗"
        }
        phase = targetPhase
    }

    func prepareLaunch(for options: NewWorld) {
        if let sc = options.historicalScenario {
            prepareLaunch(forScenario: sc, preview: options.launchPreview)
            return
        }
        let tplName = Names.templates.first(where: { $0.id == options.template })?.name ?? options.template
        let badge = "\(options.nations) 国 · \(options.provinceCount) 州"
        let tplNote: String
        switch options.template {
        case "pangea": tplNote = "苍茫超大陆居中延展，大川奔流分疆而治，中原逐鹿一触即发。"
        case "continents": tplNote = "数座独立大洲隔海相望，陆权争霸与跨海远征并举。"
        case "archipelago": tplNote = "群岛星罗棋布，深水航道纵横交错，舟师与海权决定天下兴衰。"
        case "highIsland": tplNote = "雪岭高原雄踞中央，天然关隘扼守要冲，得关中者得天下。"
        case "inlandSea": tplNote = "四境环陆抱一泓内海，沿岸名港林立，控制咽喉海峡即握霸权。"
        case "twinStrait": tplNote = "东西双陆隔峡对峙，海防与登陆破局决定两强胜负。"
        default: tplNote = "正在依原作地质算法生成有机山脉、流域水系与列国疆域。"
        }
        prepareLaunch(
            title: "\(tplName) · 架空新世",
            subtitle: options.relations == "war" ? "群雄混战 · 四方争霸" : "列国并立 · 渐起争端",
            seal: "新",
            badge: badge,
            preview: options.launchPreview,
            phase: .founding,
            overview: tplNote,
            keyFocus: "山川形势",
            highlights: []
        )
        if options.launchPreview == nil, previewInputsTier == NativeHost.selectedResolutionTier,
           let inputs = previewInputs, let previewID = launchingBackdrop?.previewID {
            let seed = options.seed.isEmpty ? String(UInt32.random(in: 0...UInt32.max)) : options.seed
            let tpl = options.template
            let n = options.nations
            let cities = options.provinceCount
            let climate = options.climate.previewConfiguration
            Task { @MainActor [weak self] in
                let res = await Task.detached(priority: .userInitiated) {
                    terrainThumbnail(inputs, seed: seed, template: tpl, previewNations: n, cities: cities, showNations: true, climate: climate)
                }.value
                guard let self, self.phase == .founding, let img = res?.image else { return }
                if !self.launchStore.revealStarted, let cur = self.launchingBackdrop, cur.previewID == previewID, cur.image == nil {
                    self.launchingBackdrop?.image = img
                }
            }
        }
    }

    func prepareLaunch(forScenario sc: HistoricalScenario, preview: UIImage? = nil) {
        let activeTier = NativeHost.selectedResolutionTier
        let effectiveGranularity = sc.provinceGranularity ?? NativeHost.selectedProvinceGranularity.rawValue
        let activeFP = HotPackManager.activeGISFingerprint(for: activeTier)
        let cacheKey = HistoricalThumbnailCache.cacheKey(
            for: sc,
            tier: activeTier,
            granularity: effectiveGranularity,
            gisFingerprint: activeFP
        )
        let customCover = LocalWorkshopStore.loadCoverImage(for: sc)
        let resolvedPreview = preview ?? customCover ?? HistoricalThumbnailCache.shared.image(for: cacheKey)
        let routeTag = (sc.eventControl == "decide") ? "亲手抉择" : ((sc.historicalRoute == "sandbox") ? "架空演义" : "史实路线")
        let brief = HistoricalScenarios.briefing(for: sc.id)

        // 拼接详尽的卷首长篇史话（融合自定义长导读、史实前言、开局战火、阵营同盟与宗藩格局）
        var paragraphs = [String]()
        if let lp = sc.longPreface?.trimmingCharacters(in: .whitespacesAndNewlines), !lp.isEmpty {
            paragraphs.append(lp)
        } else {
            if let bp = brief?.preface, !bp.isEmpty { paragraphs.append(bp) }
            if !sc.description.isEmpty && sc.description != brief?.preface {
                paragraphs.append(sc.description)
            }
        }
        let nationNameById = Dictionary(sc.nations.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        if !sc.openingWars.isEmpty {
            let warPairs = sc.openingWars.prefix(4).map { w -> String in
                let a = nationNameById[w.attackerId] ?? w.attackerId
                let b = nationNameById[w.defenderId] ?? w.defenderId
                return "\(a) ⚔ \(b)"
            }.joined(separator: "；")
            let more = sc.openingWars.count > 4 ? " 等共 \(sc.openingWars.count) 场战事" : ""
            paragraphs.append("【开局烽火】\(warPairs)\(more)。")
        } else {
            paragraphs.append("【天下初局】全境暂处和平对峙，各国正整军经武、纵横外交，大战一触即发。")
        }
        if !sc.openingAlliances.isEmpty {
            let camps = sc.openingAlliances.prefix(3).map { al -> String in
                let members = al.memberIds.prefix(4).map { nationNameById[$0] ?? $0 }.joined(separator: "、")
                return "\(al.name)（\(members)\(al.memberIds.count > 4 ? "等" : "")）"
            }.joined(separator: "；")
            paragraphs.append("【阵营格局】\(camps)。")
        }
        if let vassals = sc.openingVassals, !vassals.isEmpty {
            let vList = vassals.prefix(3).map { v in
                "\(nationNameById[v.overlordId] ?? v.overlordId)宗主→\(nationNameById[v.vassalId] ?? v.vassalId)"
            }.joined(separator: "；")
            paragraphs.append("【宗藩体系】\(vList)。")
        }
        let overviewText = paragraphs.isEmpty ? sc.subtitle : paragraphs.joined(separator: "\n")
        let focusText = (sc.strategicFocus?.isEmpty == false ? sc.strategicFocus! : nil) ?? brief?.keyFocus ?? sc.subtitle

        let highlightLines: [String] = {
            if let customNotes = sc.factionNotes, !customNotes.isEmpty {
                let mapped = sc.nations.prefix(5).compactMap { n -> String? in
                    if let note = customNotes[n.id], !note.isEmpty {
                        return "\(n.name)（都\(n.capitalName) · \(n.rulerName)）：\(note)"
                    }
                    return "\(n.name) · 都\(n.capitalName) · \(n.rulerTitle)\(n.rulerName)"
                }
                if !mapped.isEmpty { return mapped }
            }
            if let rec = brief?.recommended, !rec.isEmpty {
                return rec.prefix(5).map { r -> String in
                    let stars = String(repeating: "★", count: max(1, min(5, r.difficulty)))
                    return "\(r.name)（\(r.tag) · 难度\(stars)）：\(r.tip)"
                }
            }
            return sc.nations.prefix(5).map { "\($0.name) · 都\($0.capitalName) · \($0.rulerTitle)\($0.rulerName)" }
        }()
        let granTitle = (sc.provinceGranularity.flatMap(AuthoredProvinceTopology.ProvinceGranularity.init(rawValue:)) ?? NativeHost.selectedProvinceGranularity).title
        let tierTag = NativeHost.selectedResolutionTier == .ultra120K ? "120K 史诗" : (NativeHost.selectedResolutionTier == .high60K ? "60K 高精" : "20K 标准")
        prepareLaunch(
            title: sc.title,
            subtitle: "\(sc.yearDisplayText) · \(sc.eraName) · \(routeTag)",
            seal: sc.isOfficial ? "史" : "自",
            badge: "\(sc.nations.count) 政权 · \(sc.openingWars.count) 战 · \(tierTag) · \(granTitle)",
            preview: resolvedPreview,
            phase: .founding,
            overview: overviewText,
            keyFocus: focusText,
            highlights: highlightLines
        )
        if resolvedPreview == nil, previewInputsTier == activeTier, previewGISFingerprint == activeFP,
           let inputs = previewInputs, let previewID = launchingBackdrop?.previewID {
            Task { @MainActor [weak self] in
                let img = await Task.detached(priority: .userInitiated) {
                    HistoricalThumbnailCache.renderScenario(sc, inputs: inputs)
                }.value
                guard let self, let img, activeTier == NativeHost.selectedResolutionTier,
                      activeFP == HotPackManager.activeGISFingerprint(for: activeTier) else { return }
                HistoricalThumbnailCache.shared.store(img, for: cacheKey)
                if self.phase == .founding, !self.launchStore.revealStarted, let cur = self.launchingBackdrop, cur.previewID == previewID, cur.image == nil {
                    self.launchingBackdrop?.image = img
                }
            }
        }
    }

    /// 一键开局历史剧本或创意工坊地图（v19.0.0 严格尊重剧本自身州郡规模，不再按全局区间硬截断）。
    func generateHistorical(_ scenario: HistoricalScenario, preview: UIImage? = nil,
                            focusNationID: String? = nil) async {
        var nw = NewWorld()
        nw.historicalScenario = scenario
        nw.focusNationID = focusNationID
        nw.launchPreview = preview
        nw.rebelMode = scenario.rebelMode ?? "historical"
        nw.nations = max(2, min(100, scenario.nations.count))
        nw.provinces = String(max(nw.nations, scenario.provinceCount))
        await generate(nw)
    }

    /// 新建与读档共享交接条件。仅算前台等待时间，迟到的上一幅地图不能解锁。
    private func waitForMapMount(after token: Int) async throws {
        let expected = worldID
        let epoch = worldEpoch
        var gate = OpeningFrameWait()
        var last = CACurrentMediaTime()
        while controller.activeWorldID == expected && worldID == expected {
            try Task.checkCancellation()
            try checkWorld(epoch)
            let now = CACurrentMediaTime()
            let submitted = controller.submittedWorldID == expected
            let visible = (controller.mapMountToken != token || submitted) && controller.openingFrame?.id == expected
            switch gate.poll(delta: now - last,
                             active: UIApplication.shared.applicationState == .active,
                             submitted: submitted, visible: visible) {
            case .ready:
                CrashBreadcrumb.mark("map.open.visible")
                return
            case .redraw:
                controller.scheduleSync()
            case .timedOut:
                throw NSError(domain: "Lieguoji.Map", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "舆图尚未完成首帧绘制，请重新进入。"
                ])
            case .wait: break
            }
            last = now
            try await Task.sleep(nanoseconds: 12_000_000)
        }
        throw CancellationError()
    }

    /// 新世界由 Swift 本机一次性建成，并在开卷动画前就启用本作规则（名号多样与国色分明），
    /// 令开卷阶段浮现的每一处版图色块、国号与疆界和进入推演后完全一致，彻底杜绝生成途中变名变色。
    func generate(_ options: NewWorld) async {
        let activeTier = NativeHost.selectedResolutionTier
        CrashBreadcrumb.mark("gen.start.\(options.historicalScenario?.id ?? options.template).\(activeTier.rawValue)")
        pause(saving: false, fetchFullState: false)
        releaseBriefingContinuation()
        failure = nil
        lastLaunchFailure = nil
        lastAttemptedNewWorld = options
        activeCancelFlag?.cancel()
        let cancelFlag = CancellationFlag()
        activeCancelFlag = cancelFlag
        pendingHistoricalModal = nil
        eventModalMinimized = false
        wasPlayingBeforeModal = false
        recentlyResolvedEventIds.removeAll()
        expressEventTask?.cancel()
        expressEventTask = nil
        expressEventToast = nil
        controller.modalOpen = false
        launchStore.readyToEnter = false
        launchStore.briefingPinned = false
        launchStore.autoCountdown = 0
        launchStore.currentTier = activeTier
        launchStore.stageIndex = 0
        launchStore.stageTotal = CreationProgress.totalStages
        launchStore.stageCode = CreationProgress.loadInputs.code
        if launchStore.startedAt == nil { launchStore.startedAt = Date() }
        worldEpoch &+= 1
        let epoch = worldEpoch
        guard await archiveCurrent() else { if worldEpoch == epoch { toTitle() }; return }
        guard worldEpoch == epoch else { return }
        beginCheckpointBranch()
        launchStore.mode = .founding
        launchStore.foundingStage = 0
        generationNote = CreationProgress.loadInputs.note
        controller.drifting = false
        controller.mode = .political
        mapView = .state
        controller.viewLabels = nil
        controller.viewFills = nil
        controller.viewKey = ""
        controller.armies = []
        controller.troopTexts = [:]
        controller.troopRatios = [:]
        controller.troopBarColors = [:]; controller.garrisons = [:]
        controller.effects = MapEffects()
        if let sc = options.historicalScenario, sc.region != .custom, sc.customHeightsBase64 == nil {
            controller.activeHistoricalRegion = sc.region.rawValue
        } else {
            controller.activeHistoricalRegion = ""
        }
        activeHistoricalRoute = options.historicalScenario?.historicalRoute ?? "historical"
        activeHistoricalFreedom = (activeHistoricalRoute == "sandbox") ? "sandbox" : "dynamic"
        activeEventControl = options.historicalScenario?.eventControl ?? "historical"
        if launchingBackdrop == nil {
            prepareLaunch(for: options)
        }
        if let eraOverride = options.historicalScenario?.eraOverride, !eraOverride.isEmpty {
            controller.activeHistoricalEra = eraOverride
            GameFeel.shared.setHistoricalEra(eraOverride)
        }
        if let sc = options.historicalScenario {
            // v12.0.0：后台静默预拉取该剧本即将触发的前 8 张战史画卷（18KB/张），事件弹出 0ms 亮图！
            let upcomingIllustrations = HistoricalEvents.allEvents
                .filter { $0.scenarioIds.contains(sc.id) && HistoricalEvents.illustrationFits(eventId: $0.id, key: $0.illustration) }
                .prefix(8)
                .map(\.illustration)
            EventScrollImageCache.prewarm(keys: upcomingIllustrations)
        }
        phase = .founding
        // v38.9.2：进入 120K 史诗冷建图前先释放标题页 20K 背景底图与静态边界缓存，压低真机内存峰值。
        if activeTier == .ultra120K && state == nil && launchingBackdrop != nil {
            MapRenderer.prepared = nil
            MapLayers.clearStaticCaches()
            controller.world = nil
            map = nil
            previewMeshes.cancel()
            previewInputs = nil
        }
        let seed = options.seed.isEmpty ? String(UInt32.random(in: 0...UInt32.max)) : options.seed
        // v16.3.0 / v38.9.2 官方历史剧本 LZFSE 磁盘快照秒载快路径（附带热更包 GIS 指纹，热更升级后自动失效旧快照）。
        let sourceRevision = HotPackManager.shared.gisIdentityRevision
        let scenarioCacheKey: String? = {
            guard options.seed.isEmpty, let sc = options.historicalScenario,
                  !HotPackManager.shared.isMountingGIS else { return nil }
            let fp = HotPackManager.activeGISFingerprint(for: activeTier)
            return ScenarioSnapshotCache.cacheKey(
                scenario: sc,
                tier: activeTier,
                rebelMode: options.rebelMode,
                relations: options.relations,
                hotPackFingerprint: fp
            )
        }()
        do {
            options.climate.apply()
            let json: [String: Any] = ["climate": options.climate.json, "template": options.template, "count": options.nations, "cityCount": options.provinceCount, "seed": seed,
                                       "relations": options.relations, "naming": options.naming, "cultures": Names.cultureIds.filter { options.cultures.contains($0) }]
            guard let text = String(data: try JSONSerialization.data(withJSONObject: json), encoding: .utf8) else {
                throw EngineError.message("建世参数编码失败")
            }
            let made = Self.nativeOptions(seed: seed, template: options.template, nations: options.nations, provinces: options.provinceCount, relations: options.relations,
                                          naming: options.naming, cultures: options.cultures, climate: options.climate, historicalScenario: options.historicalScenario)
            let world: WorldMap
            let mountBefore: Int
            var loadedFromScenarioCache = false
            func openingSite(_ map: WorldMap, _ state: GameState, revision: UInt64) async throws -> SIMD2<Double>? {
                guard let specID = options.focusNationID, let scenario = options.historicalScenario,
                      ScenarioOpeningFocus.accepts(specID, in: scenario) else { return nil }
                let id = await native.openingNationID(scenarioID: scenario.id, specID: specID, revision: revision)
                try checkWorld(epoch)
                try cancelFlag.throwIfCancelled()
                try Task.checkCancellation()
                return id.flatMap { ScenarioOpeningFocus.site(nationID: $0, map: map, state: state) }
            }
            do {
                if let cacheKey = scenarioCacheKey,
                   let cachedData = await Task.detached(priority: .userInitiated, operation: { ScenarioSnapshotCache.load(key: cacheKey) }).value,
                   sourceRevision == HotPackManager.shared.gisIdentityRevision,
                   activeTier == NativeHost.selectedResolutionTier {
                    generationNote = "命中高精剧本快照 · 极速展卷"
                    launchStore.foundingStage = 2
                    launchStore.stageIndex = 4
                    let opened = try await native.open(cachedData, world: epoch)
                    try checkWorld(epoch)
                    nativeRevision = opened.revision
                    await applyCloud()
                    try checkWorld(epoch)
                    await native.enableAppRules()
                    try checkWorld(epoch)
                    try await applyNewWorldWarRules(epoch)
                    if !options.rebelMode.isEmpty {
                        _ = await native.setRebelMode(options.rebelMode)
                        try checkWorld(epoch)
                    }
                    guard let decodedMap = opened.map else { throw EngineError.message("剧本快照缺少地图") }
                    let finalStateData = (await native.state()) ?? opened.state
                    let loaded = try await Task.detached(priority: .userInitiated) { () throws -> (WorldMap, GameState, MapLayers.Prepared) in
                        try autoreleasepool {
                            var w = decodedMap
                            let st: GameState
                            if let directSt = EngineService.takeDirectState(finalStateData) { st = directSt }
                            else if let binSt = BinaryStateWire.decode(finalStateData) { st = binSt }
                            else { st = try JSONDecoder().decode(GameState.self, from: finalStateData) }
                            for (i, owner) in st.owners.enumerated() where i < w.meta.provinces.count { w.meta.provinces[i].nation = owner }
                            for (i, s) in st.nations.enumerated() {
                                guard let id = s.id, let name = s.name, let color = s.color else { continue }
                                let entry = WorldMeta.Nation(id: id, name: name, color: color, line: s.line ?? color, capital: s.capital ?? -1, culture: s.culture ?? "", polity: s.polity ?? "", religion: s.religion ?? "")
                                if i < w.meta.nations.count { w.meta.nations[i] = entry } else { w.meta.nations.append(entry) }
                            }
                            if let labels = st.labels { w.meta.labels = labels }
                            try cancelFlag.throwIfCancelled()
                            return (w, st, try MapLayers.prepare(w, cancelFlag: cancelFlag))
                        }
                    }.value
                    try checkWorld(epoch)
                    let site = try await openingSite(loaded.0, loaded.1, revision: opened.revision)
                    MapLabelsView.clearImages()
                    BundleArt.clearCache()
                    InkPlayerHostView.clearCache()
                    MapRenderer.prepared = loaded.2
                    mountBefore = controller.mapMountToken
                    state = nil; controller.world = nil; controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]; controller.garrisons = [:]; controller.effects = MapEffects(); controller.seaPorts = []
                    controller.reveal = openingReveal
                    switchWorld(to: loaded.0, openingSite: site)
                    controller.snapArmies = true
                    apply(loaded.1)
                    lastSavedDay = loaded.1.day
                    launchStore.foundingStage = 3
                    launchStore.stageIndex = max(0, launchStore.stageTotal - 1)
                    generationNote = ""
                    phase = .founding
                    world = loaded.0
                    loadedFromScenarioCache = true
                } else {
                let founded = try await found(made, webOptions: text, epoch: epoch, tier: activeTier, cancelFlag: cancelFlag)
                guard epoch == worldEpoch else { return }
                CrashBreadcrumb.mark("gen.founded")
                switch founded {
                case .native(let created):
                    MapLabelsView.clearImages()
                    BundleArt.clearCache()
                    InkPlayerHostView.clearCache()
                    let loaded = try await decodeFinalNative(created, epoch: epoch, prepareLayers: true, rebelMode: options.rebelMode, cancelFlag: cancelFlag)
                    guard epoch == worldEpoch else { return }
                    let site = try await openingSite(loaded.world, loaded.state, revision: created.revision)
                    CrashBreadcrumb.mark("gen.decoded")
                    if let layers = loaded.layers { MapRenderer.prepared = layers }
                    mountBefore = controller.mapMountToken
                    state = nil; controller.world = nil; controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]; controller.garrisons = [:]; controller.effects = MapEffects(); controller.seaPorts = []
                    controller.reveal = openingReveal
                    switchWorld(to: loaded.world, openingSite: site)
                    controller.snapArmies = true
                    apply(loaded.state)
                    lastSavedDay = loaded.state.day
                    launchStore.foundingStage = 3
                    launchStore.stageIndex = max(0, launchStore.stageTotal - 1)
                    generationNote = ""
                    phase = .founding
                    world = loaded.world
                case .web(let built):
                    MapLabelsView.clearImages()
                    BundleArt.clearCache()
                    InkPlayerHostView.clearCache()
                    mountBefore = controller.mapMountToken
                    world = try await open(built)
                    try checkWorld(epoch)
                    launchStore.foundingStage = 3
                    launchStore.stageIndex = max(0, launchStore.stageTotal - 1)
                    try await handOver(applyNewWorldRules: true, rebelMode: options.rebelMode)
                    guard epoch == worldEpoch else { return }
                    generationNote = ""
                }
                }
            }
            // `founded`（含约 10MB 建世 JSON 中间体）已在内层作用域释放，再挂载新 MapView 并进入副本导览 → 生宣墨晕展开。
            try await waitForMapMount(after: mountBefore)
            guard epoch == worldEpoch else { return }
            CrashBreadcrumb.mark("gen.mounted")
            // v38.7.2：趁卷首导览/墨晕展卷期间（此时仍在开局首日且未推演）在后台静默落盘纯净首日剧本快照，
            // 彻底修复此前等待 6 秒且要求 !playing 导致玩家一进图点开始便永不缓存的问题。
            let openingDay = self.state?.day ?? 0
            // 若建图时撤下高清包，不能把实际回落的标准世界写入高清档。
            let actualTier = ScenarioMapInputIdentity.tier(forMeshCellCount: world.cellCount)
            let shouldCacheSnapshot = !ShotTour.on && !loadedFromScenarioCache && scenarioCacheKey != nil
                && activeTier == actualTier && sourceRevision == HotPackManager.shared.gisIdentityRevision
            if shouldCacheSnapshot, let key = scenarioCacheKey, self.remoteAddress == nil {
                Task { @MainActor [weak self] in
                    guard let self, self.worldEpoch == epoch, self.remoteAddress == nil else { return }
                    guard !self.playing, (self.state?.day ?? openingDay) == openingDay else { return }
                    if let snapData = await self.native.save() {
                        guard self.worldEpoch == epoch, (self.state?.day ?? openingDay) == openingDay else { return }
                        ScenarioSnapshotCache.storeAsync(key: key, rawSaveData: snapData)
                    }
                }
            }
            // 导览停留是独立偏好，不影响之后的展卷时长。
            if !ShotTour.on, !launchStore.ceremony.skipRequested, GameFeel.shared.showLaunchBriefing, launchingBackdrop != nil {
                launchStore.mode = .briefing
                launchStore.readyToEnter = true
                generationNote = "山河舆图已就绪"
                if launchingBackdrop != nil {
                    let actualProvCount = world.meta.provinces.count
                    let actualMeshTag = actualTier == .ultra120K ? "120K 史诗" : (actualTier == .high60K ? "60K 高精" : "20K 标准")
                    let updatedBadge: String
                    if let sc = options.historicalScenario {
                        updatedBadge = "\(sc.nations.count) 政权 · \(actualProvCount) 州郡 · \(actualMeshTag)"
                    } else {
                        updatedBadge = "\(world.meta.nations.count) 国 · \(actualProvCount) 州郡 · \(actualMeshTag)"
                    }
                    launchingBackdrop?.badge = updatedBadge
                }
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    guard self.worldEpoch == epoch else { cont.resume(); return }
                    if self.launchStore.revealStarted || ShotTour.capturingScenario { cont.resume(); return }
                    self.briefingContinuation = cont
                    self.briefingAutoTask?.cancel()
                    self.briefingAutoTask = Task { @MainActor [weak self] in
                        let dwellSeconds = options.historicalScenario != nil ? 5 : 2
                        for rem in stride(from: dwellSeconds, through: 1, by: -1) {
                            guard let self, !Task.isCancelled, self.worldEpoch == epoch, !self.launchStore.revealStarted else { return }
                            if self.launchStore.briefingPinned { return }
                            self.launchStore.autoCountdown = rem
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                        }
                        guard let self, !Task.isCancelled, self.worldEpoch == epoch, !self.launchStore.revealStarted, !self.launchStore.briefingPinned else { return }
                        self.beginInkReveal()
                    }
                }
                guard epoch == worldEpoch else { return }
            }
            await rise(epoch, entrance: .newWorld)
            guard epoch == worldEpoch else { return }
            try Task.checkCancellation()
            if activeCancelFlag === cancelFlag { activeCancelFlag = nil }
            CrashBreadcrumb.mark("play.enter")
            launchStore.mode = .idle
            generationNote = ""
            launchingBackdrop = nil
            launchStore.readyToEnter = false
            // 离场的 SwiftUI 视图仍可能读取它，下一次开局才重置遮罩。
            launchStore.briefingPinned = false
            launchStore.autoCountdown = 0
            merchantClock = 0
            lastMerchantWallTime = CACurrentMediaTime()
            pageOpen = false
            controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
            controller.modalOpen = false
            phase = .playing
            controller.interactive = true
            controller.wakeForPlay(clearModal: true)
            ensureCloudConnectedNow()
            // 开局 6 秒后静默补写主存档；首日剧本快照已于展卷阶段提前异步落盘，若仍处首日未命中则顺带兜底。
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard let self, self.worldEpoch == epoch, self.phase == .playing else { return }
                guard self.worldEpoch == epoch, self.phase == .playing, self.remoteAddress == nil else { return }
                guard !self.playing else { return }
                if let info = self.currentCard(),
                   let snapData = await self.native.save(title: info.title, dateText: info.date) {
                    guard self.worldEpoch == epoch, self.phase == .playing else { return }
                    if shouldCacheSnapshot, let key = scenarioCacheKey,
                       (self.state?.day ?? openingDay) == openingDay,
                       !ScenarioSnapshotCache.exists(key: key) {
                        ScenarioSnapshotCache.storeAsync(key: key, rawSaveData: snapData)
                    }
                    let dayNow = self.state?.day ?? 0
                    guard await self.commitCurrent(snapData, card: info, ticket: WorldSaveStore.nextTicket()) else { return }
                    self.lastSavedDay = dayNow
                    self.lastSaveTime = Date()
                }
                CrashBreadcrumb.mark("play.autosave")
            }
        } catch {
            if activeCancelFlag === cancelFlag { activeCancelFlag = nil }
            guard epoch == worldEpoch else { return }
            MapRenderer.prepared = nil
            if error is CancellationError || cancelFlag.isCancelled {
                toTitle()
                return
            }
            let failedStage = launchStore.stageCode.isEmpty ? "unknown" : launchStore.stageCode
            CrashBreadcrumb.mark("gen.error.\(failedStage)")
            let msg = error.localizedDescription
            lastLaunchFailure = LaunchFailureContext(tier: activeTier, stageCode: failedStage, message: msg, options: options)
            failure = msg
            toTitle()
        }
    }

    /// 预先跳过或减少动态效果时，首帧直接呈现完成的地图。
    private var openingReveal: Float {
        if ShotTour.on { return 0 }
        return launchStore.ceremony.skipRequested || UIAccessibility.isReduceMotionEnabled ? 1 : 0
    }

    /// 预览退场和地图着色并行，截图仍采集同一条时间线。
    private func rise(_ epoch: Int, entrance: LaunchCeremony.Entrance) async {
        guard epoch == worldEpoch, !Task.isCancelled,
              let presentation = launchStore.ceremony.begin(reduceMotion: UIAccessibility.isReduceMotionEnabled) else { return }
        launchStore.mode = .revealing
        controller.interactive = false
        if !ShotTour.on {
            switch presentation {
            case .skipped:
                // Generation and the visible-frame check already completed.
                controller.reveal = 1
            case .dissolve:
                // 同步显出真实地图。宿主只淡出一层底纸，不移动相机。
                controller.reveal = 1
                try? await Task.sleep(nanoseconds: UInt64(LaunchCeremony.reducedFade * 1_000_000_000))
            case .unfold:
                await playReveal(duration: entrance.duration, push: controller.play.introCamera,
                                 while: { self.worldEpoch == epoch })
            }
            return
        }
        controller.reveal = 0
        if ShotTour.capturingScenario { controller.reveal = 1; return }
        // CI waits on these frames: the clock is pinned to each stage in turn while its shot is taken.
        let shots: [(at: Float, name: String)] = [(0.03, "02-founding"), (0.19, "02a-sea"), (0.42, "02b-rise"), (0.60, "02c-ink"), (0.75, "02d-states"), (0.90, "02e-borders")]
        ShotTour.openingCamera.removeAll(keepingCapacity: true)
        for shot in shots {
            guard worldEpoch == epoch, !Task.isCancelled else { return }
            let before = controller.renderer?()?.frameTime
            let pinned = CACurrentMediaTime()
            controller.reveal = shot.at
            await Task.yield()
            try? await Task.sleep(nanoseconds: 120_000_000)
            while let renderer = controller.renderer?(), let before,
                  (renderer.frameTime <= before || renderer.reveal != shot.at),
                  CACurrentMediaTime() - pinned < 1.2, worldEpoch == epoch, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            guard worldEpoch == epoch, !Task.isCancelled else { return }
            if let renderer = controller.renderer?() {
                let pose = renderer.camera
                let expected = OpeningCameraFlight.elapsed(at: shot.at, duration: entrance.duration,
                                                           eased: controller.play.easeReveal)
                ShotTour.openingCamera.append([
                    "shot": shot.name, "stage": shot.at, "expectedSeconds": expected,
                    "centre": [pose.centerX, pose.centerY], "scale": pose.scale,
                    "pinnedWaitMs": (CACurrentMediaTime() - pinned) * 1000,
                    "updated": renderer.reveal == shot.at && renderer.frameTime > (before ?? pinned)
                ])
            }
            await ShotTour.shoot(shot.name)
        }
        guard worldEpoch == epoch, !Task.isCancelled else { return }
        controller.reveal = 1
    }

    /// 判定一段磁盘存档字节是否为原生 Swift 存档（支持未压缩 JSON、`LGJ v3` LZ4 压缩头 `LGCZ`、紧凑二进制 `LGC2` 与 `v38.5.7` 增量二进制 `LGC4`）。
    private nonisolated static func isNativeSwiftSave(_ data: Data) -> Bool {
        if SaveFormatV4.isLGC4(data) || WireCodec.isCompressed(data) || NativeEngine.isCompactComputeFormat(data) { return true }
        let quote = "\""
        return data.starts(with: Array(("{" + quote + "format" + quote + ":" + quote + NativeEngine.saveFormat + quote).utf8))
    }

    var palaceRecovery: PalaceRecovery {
        get { archiveHUD.palaceRecovery }
        set {
            let oldBusy = archiveHUD.palaceRecovery.busy
            archiveHUD.palaceRecovery = newValue
            if oldBusy != newValue.busy {
                UserDefaults.standard.set(newValue.busy, forKey: PalaceRecovery.key)
            }
        }
    }
    var palaceUploadInFlight = false

    static var backupSaveURL: URL {
        saveURL.deletingLastPathComponent().appendingPathComponent("current.lgj.bak")
    }

    func continueGame(expectedFingerprint: String? = nil) async {
        guard !Task.isCancelled, !launchStore.launchInFlight else { return }
        nextLaunchToken &+= 1
        let token = nextLaunchToken
        launchStore.activeToken = token
        launchStore.launchInFlight = true
        defer {
            if launchStore.activeToken == token {
                launchStore.launchInFlight = false
            }
        }
        CrashBreadcrumb.mark("cont.start")
        pause(saving: false, fetchFullState: false)
        pendingHistoricalModal = nil
        eventModalMinimized = false
        wasPlayingBeforeModal = false
        recentlyResolvedEventIds.removeAll()
        expressEventTask?.cancel()
        expressEventTask = nil
        expressEventToast = nil
        controller.modalOpen = false
        controller.drifting = false
        controller.activeHistoricalRegion = ""
        worldEpoch &+= 1
        let epoch = worldEpoch
        // Stop any pending write from the old world before reading the slot.
        WorldSaveStore.nextTicket()
        // 从卷宗列表切到主档时沿用校验期间的跳过请求，直接续读则开启新一轮。
        if phase != .generating {
            launchStore.ceremony = LaunchCeremony()
            launchingBackdrop = nil
        }
        launchStore.readyToEnter = false
        controller.interactive = false
        phase = .generating; failure = nil; generationNote = "正在读取存档"
        launchStore.mode = .generating
        launchStore.startedAt = Date()
        let mountBefore = controller.mapMountToken
        do {
            let saveURL = Self.saveURL
            let backupURL = Self.backupSaveURL
            let cardURL = Self.currentCardURL
            let loadedSlot = try await Task.detached(priority: .userInitiated) { () throws -> (Data, ArchivedWorld?, Bool) in
                try WorldSaveStore.serialized {
                    if let primary = try? WorldSaveStore.data(saveURL), (try? WorldSaveCodec.validate(primary)) != nil {
                        if let expectedFingerprint, WorldSaveStore.fingerprint(primary) != expectedFingerprint {
                            throw WorldSaveStore.Failure.outdated
                        }
                        return (primary, LocalWorldArchive.readCard(at: cardURL, matching: primary), false)
                    }
                    let backup = try WorldSaveStore.data(backupURL)
                    try WorldSaveCodec.validate(backup)
                    if let expectedFingerprint, WorldSaveStore.fingerprint(backup) != expectedFingerprint {
                        throw WorldSaveStore.Failure.outdated
                    }
                    return (backup, nil, true)
                }
            }.value
            try checkWorld(epoch)
            let data = loadedSlot.0
            var bookmarkCard = loadedSlot.1
            var visit = loadedSlot.1?.visit ?? PalaceVisit.embedded(in: data)
            let world: WorldMap
            if Self.isNativeSwiftSave(data) {
                let opened: (map: WorldMap?, state: Data, revision: UInt64)
                var fromBackup = loadedSlot.2
                do {
                    opened = try await native.open(data, world: epoch)
                } catch {
                    // An explicit archive selection must not open a different world.
                    try checkWorld(epoch)
                    try Task.checkCancellation()
                    guard expectedFingerprint == nil, !fromBackup, error is NativeArchiveOpenError else { throw error }
                    let firstError = error
                    let fallback = await Task.detached(priority: .userInitiated) {
                        try? WorldSaveStore.backupAfterOpenFailure(data, primary: saveURL, backup: backupURL,
                                                                  validate: WorldSaveCodec.validate)
                    }.value
                    try checkWorld(epoch)
                    try Task.checkCancellation()
                    guard let backup = fallback, Self.isNativeSwiftSave(backup) else { throw firstError }
                    opened = try await native.open(backup, world: epoch)
                    fromBackup = true
                    bookmarkCard = nil
                    visit = PalaceVisit.embedded(in: backup)
                }
                try checkWorld(epoch)
                nativeRevision = opened.revision
                await applyCloud()
                try checkWorld(epoch)
                await native.enableAppRules()
                try checkWorld(epoch)
                guard let decodedMap = opened.map else { throw EngineError.message("存档缺少地图") }
                let loaded = try await Task.detached(priority: .userInitiated) { () throws -> (WorldMap, GameState, MapLayers.Prepared) in
                    try autoreleasepool {
                        let w = decodedMap
                        let openSt: GameState
                        if let directSt = EngineService.takeDirectState(opened.state) { openSt = directSt }
                        else if let binSt = BinaryStateWire.decode(opened.state) { openSt = binSt }
                        else { openSt = try JSONDecoder().decode(GameState.self, from: opened.state) }
                        return (w, openSt, MapLayers.prepare(w))
                    }
                }.value
                try checkWorld(epoch)
                CrashBreadcrumb.mark("cont.decoded")
                beginCheckpointBranch(card: fromBackup ? nil : loadedSlot.1)
                if fromBackup { notice = "主档或配套地形异常，已从上一次可读备份恢复。" }
                MapLabelsView.clearImages()
                BundleArt.clearCache()
                InkPlayerHostView.clearCache()
                MapRenderer.prepared = loaded.2
                state = nil
                controller.armies = []
                controller.troopTexts = [:]
                controller.troopRatios = [:]
                controller.troopBarColors = [:]; controller.garrisons = [:]
                controller.effects = MapEffects()
                controller.snapArmies = true
                controller.reveal = openingReveal
                controller.world = nil
                switchWorld(to: loaded.0)
                apply(loaded.1); lastSavedDay = loaded.1.day
                world = loaded.0
            } else {
                beginCheckpointBranch(card: loadedSlot.1)
                if loadedSlot.2 { notice = "主档或配套地形异常，已从上一次可读备份恢复。" }
                let saved = String(decoding: data, as: UTF8.self)
                let webHost = ensureLegacyEngine()
                await Task.yield()
                let restored = try await webHost.call("load(text)", ["text": saved])
                try checkWorld(epoch)
                world = try await open(restored)
                try checkWorld(epoch)
                try await handOver()
            }
            try checkWorld(epoch)
            bookmarks.apply(bookmarkCard?.savedBookmarks ?? [])
            try await reveal(world, mountBefore: mountBefore, visit: visit)
            try checkWorld(epoch)
            generationNote = ""
            launchingBackdrop = nil
            merchantClock = 0
            lastMerchantWallTime = CACurrentMediaTime()
            pageOpen = false
            controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
            controller.modalOpen = false
            controller.wakeForPlay(clearModal: true)
            CrashBreadcrumb.mark("cont.playing")
            ensureCloudConnectedNow()
        } catch {
            guard epoch == worldEpoch else { return }
            CrashBreadcrumb.mark("cont.error")
            if !(error is CancellationError) { failure = "存档无法读取：\(error.localizedDescription)" }
            toTitle()
        }
    }

    func open(_ text: String) async throws -> WorldMap {
        let epoch = worldEpoch
        let loaded = try await Task.detached(priority: .userInitiated) { () throws -> (WorldMap, GameState, MapLayers.Prepared) in
            let decoded = try JSONDecoder().decode(LoadedWorld.self, from: Data(text.utf8))
            guard let bin = Data(base64Encoded: decoded.bin) else { throw EngineError.message("地图数据损坏") }
            let world = try WorldMap(binary: bin, meta: decoded.meta)
            // A new map view will be built (a loaded save): its layers are prepared here, off the main thread.
            return (world, decoded.state, MapLayers.prepare(world))
        }.value
        try checkWorld(epoch)
        return show(loaded.0, loaded.1, layers: loaded.2)
    }
    /// 先启用云端调校与本作规则（NameVariety / NationColors / 兵种 / 叛乱模式），再将最终国名与国色写入 WorldMap，
    /// 保证开卷前后的国家名称与颜色 100% 统一，绝不中途跳变。
    private func decodeFinalNative(_ made: NativeHost.Made, epoch: Int, prepareLayers: Bool, rebelMode: String? = nil, cancelFlag: CancellationFlag? = nil) async throws -> (world: WorldMap, state: GameState, layers: MapLayers.Prepared?) {
        guard made.directMap != nil || made.map != nil else { throw EngineError.message("新世界缺少地图") }
        let directMap = made.directMap
        let mapData = made.map
        nativeRevision = made.revision
        await applyCloud()
        try checkWorld(epoch)
        await native.enableAppRules()
        try checkWorld(epoch)
        try await applyNewWorldWarRules(epoch)
        if let rebelMode, !rebelMode.isEmpty {
            _ = await native.setRebelMode(rebelMode)
            try checkWorld(epoch)
        }
        let fetchedState = await native.state()
        let finalStateData = fetchedState ?? made.state
        try checkWorld(epoch)
        return try await Task.detached(priority: .userInitiated) { () throws -> (WorldMap, GameState, MapLayers.Prepared?) in
            try autoreleasepool {
                var world: WorldMap
                if let direct = directMap {
                    world = direct
                } else if let mapData {
                    struct Saved: Decodable { let bin: String; let meta: WorldMeta }
                    let m = try JSONDecoder().decode(Saved.self, from: mapData)
                    guard let bin = Data(base64Encoded: m.bin) else { throw EngineError.message("地图数据损坏") }
                    world = try WorldMap(binary: bin, meta: m.meta)
                } else {
                    throw EngineError.message("新世界缺少地图")
                }
                let finalState: GameState
                if let directSt = EngineService.takeDirectState(finalStateData) { finalState = directSt }
                else if let binSt = BinaryStateWire.decode(finalStateData) { finalState = binSt }
                else { finalState = try JSONDecoder().decode(GameState.self, from: finalStateData) }
                // 将启用本作规则后的最终国号、国色、疆域与标签同步进地图元数据
                for (i, owner) in finalState.owners.enumerated() where i < world.meta.provinces.count {
                    world.meta.provinces[i].nation = owner
                }
                for (i, s) in finalState.nations.enumerated() {
                    guard let id = s.id, let name = s.name, let color = s.color else { continue }
                    let entry = WorldMeta.Nation(id: id, name: name, color: color, line: s.line ?? color, capital: s.capital ?? -1, culture: s.culture ?? "", polity: s.polity ?? "", religion: s.religion ?? "")
                    if i < world.meta.nations.count { world.meta.nations[i] = entry }
                    else { world.meta.nations.append(entry) }
                }
                if let labels = finalState.labels, !labels.isEmpty {
                    world.meta.labels = labels
                }
                // v38.9.6 兜底：若随机/自绘开局国名盒意外为空，按各存活国家实控州郡质心立即合成可见国名盒，绝不空白开局。
                if world.meta.labels.isEmpty && !world.meta.nations.isEmpty {
                    let unit = Float(MapLayers.fontUnit)
                    var provsByNation = [Int: [WorldMeta.Province]]()
                    for p in world.meta.provinces where p.nation >= 0 {
                        provsByNation[p.nation, default: []].append(p)
                    }
                    var fallback: [WorldMeta.LabelBox] = []
                    fallback.reserveCapacity(provsByNation.count)
                    for nIdx in 0..<world.meta.nations.count {
                        guard let list = provsByNation[nIdx], !list.isEmpty else { continue }
                        var sx: Float = 0, sy: Float = 0
                        var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
                        var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
                        for p in list {
                            sx += p.x; sy += p.y
                            minX = min(minX, p.x); maxX = max(maxX, p.x)
                            minY = min(minY, p.y); maxY = max(maxY, p.y)
                        }
                        let cx = sx / Float(list.count), cy = sy / Float(list.count)
                        // 锚定至最接近质心的实控州郡中心，避免弧形/群岛国名落海
                        var anchor = list[0], bestD = Float.greatestFiniteMagnitude
                        for p in list {
                            let dx = p.x - cx, dy = p.y - cy, d = dx * dx + dy * dy
                            if d < bestD { bestD = d; anchor = p }
                        }
                        let spanW = max(14.0, (maxX - minX) * 0.72 + 18.0) / unit
                        let spanH = max(5.0, (maxY - minY) * 0.45 + 10.0) / unit
                        fallback.append(WorldMeta.LabelBox(
                            nation: nIdx, x: anchor.x, y: anchor.y,
                            width: spanW, height: spanH, fontMax: 32, fontMin: 11
                        ))
                    }
                    if !fallback.isEmpty { world.meta.labels = fallback }
                }
                try cancelFlag?.throwIfCancelled()
                return (world, finalState, prepareLayers ? try MapLayers.prepare(world, cancelFlag: cancelFlag) : nil)
            }
        }.value
    }
    /// 本机 Swift 建好的世界（NativeHost.create）：先完成规则生效与国名国色同步，再一次性呈现在地图上。
    private func adoptNative(_ made: NativeHost.Made, rebelMode: String? = nil) async throws -> WorldMap {
        let epoch = worldEpoch
        let loaded = try await decodeFinalNative(made, epoch: epoch, prepareLayers: true, rebelMode: rebelMode)
        try checkWorld(epoch)
        controller.snapArmies = true
        state = nil
        let world = show(loaded.world, loaded.state, layers: loaded.layers)
        launchStore.foundingStage = 3
        launchStore.stageIndex = max(0, launchStore.stageTotal - 1)
        return world
    }
    /// The decoded world on screen (shared by open and adoptNative).
    private func show(_ world: WorldMap, _ first: GameState, layers: MapLayers.Prepared?) -> WorldMap {
        // 同样的顶点、州郡数量不代表是同一张地图。新卷不能沿用旧卷的显影场与首帧凭证。
        if let layers { MapRenderer.prepared = layers }
        controller.editorMap = nil
        controller.reveal = openingReveal
        controller.world = nil
        switchWorld(to: world)
        apply(first)
        lastSavedDay = first.day
        return world
    }

    /// 继续存档也沿用新地图的首帧门槛和辅助功能设置。
    func reveal(_ world: WorldMap, mountBefore: Int, visit: PalaceVisit?) async throws {
        let epoch = worldEpoch
        controller.interactive = false
        controller.reveal = openingReveal
        try await waitForMapMount(after: mountBefore)
        try checkWorld(epoch)
        try Task.checkCancellation()
        restoreVisit(visit, in: world)
        await rise(epoch, entrance: .savedWorld)
        try checkWorld(epoch)
        try Task.checkCancellation()
        launchStore.mode = .idle
        phase = .playing
        controller.interactive = true
    }

    /// Plays a reveal on the map's display link, smooth at the screen's rate.
    /// `publishProgress`: only publish intermediate `@Published reveal` ticks when a UI progress card (`FoundingView`)
    /// is reading it; on Title Screen & Continue reveal, the GPU display link drives reveal at 60fps with zero SwiftUI diffing!
    func playReveal(from start: Float = 0, duration: Double, push: Bool = false, publishProgress: Bool = false, while keep: () -> Bool = { true }) async {
        controller.reveal = start
        controller.animateReveal(from: start, to: 1, duration: duration, push: push)
        let serial = controller.revealClockSerial
        let sleepNs: UInt64 = publishProgress ? 100_000_000 : 32_000_000
        let deadline = CACurrentMediaTime() + max(0.5, duration) + 1.25
        while !controller.revealDone && keep() && !Task.isCancelled && CACurrentMediaTime() < deadline {
            try? await Task.sleep(nanoseconds: sleepNs)
            guard serial == controller.revealClockSerial, keep() else { return }
            if publishProgress { controller.reveal = controller.revealNow ?? 1 }
        }
        // 迟到的旧任务不能清除下一个世界正在使用的时钟。
        guard serial == controller.revealClockSerial, keep() else { return }
        controller.reveal = 1
        controller.endReveal()
    }

    func backToTitle() {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        remoteReconnecting = false
        remoteReconnectAttempt = 0
        pendingResumePlayAfterReconnect = false
        routeTask?.cancel()
        routeTask = nil
        lastRouteQueryKey = ""
        pause(saving: false, fetchFullState: false); dismissHerald()
        if remoteAddress == nil {
            save(returningToTitle: true)
        } else {
            Task { [weak self] in _ = await self?.native.parkForBackground() }
        }
        controller.activeHistoricalEra = ""
        GameFeel.shared.setHistoricalEra("")
        controller.interactive = false
        controller.drifting = false
        controller.isInteracting = false
        controller.selectedProvince = nil
        controller.selectedArmy = nil
        controller.selectedArmyId = nil
        controller.selectedFleet = nil
        controller.selectedFleetId = nil
        controller.marchingArmy = nil
        controller.marchingFleet = nil
        controller.paintNation = nil
        controller.pickPrompt = nil
        controller.terrainBrush = false
        controller.boxSelecting = false
        controller.clearGroupSelection()
        controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]; controller.garrisons = [:]
        phase = .title
    }

    // MARK: time

    /// 云更新: the cloud's balance numbers to the engine (before a world's rules are enabled, and again
    /// when a newer config arrives during play).
    func applyCloud() async { if let d = CloudConfig.shared.tuningData { await native.setTuning(d) } }
    /// Panel & state data decoded off the main thread: v25.0.0 本机指令/状态直取内存对象（0ms、零 JSON）；远端自动走 LGB3/LGB2 二进制快路径，向下兼容 JSON。
    nonisolated static func decode<T: Decodable>(_ type: T.Type, from data: Data) async -> T? {
        if T.self == GameState.self, let direct = EngineService.takeDirectState(data) as? T {
            return direct
        }
        return await Task.detached(priority: .userInitiated) {
            if T.self == GameState.self, let gs = BinaryStateWire.decode(data) as? T {
                return gs
            }
            return try? JSONDecoder().decode(T.self, from: data)
        }.value
    }
    /// 详情页只读查询：请求或解码期间若已换了世界（读档、新建、回标题），丢弃旧世界的结果，
    /// 免得族谱、国家页把上一个世界的人物与 ID 交给新世界的操作。
    func query<T: Decodable>(_ type: T.Type, _ fetch: () async -> Data?) async -> T? {
        guard state != nil else { return nil }
        let epoch = worldEpoch
        guard let data = await fetch(), epoch == worldEpoch else { return nil }
        let value = await Self.decode(T.self, from: data)
        return epoch == worldEpoch ? value : nil
    }

    /// Request a fresh reply before reusing any decoded value. Only value-type
    /// panel reports use this path. World snapshots retain their binary decoder.
    func panelQuery<T: Decodable>(_ type: T.Type, _ fetch: () async -> Data?) async -> T? {
        guard state != nil, !Task.isCancelled else { return nil }
        let world = worldID, epoch = worldEpoch
        guard let data = await fetch(), !Task.isCancelled, worldID == world, worldEpoch == epoch else { return nil }
        let value = await panelSnapshots.read(type, data: data)
        return !Task.isCancelled && worldID == world && worldEpoch == epoch ? value : nil
    }

    /// Measured seconds one simulated day costs (step and apply), smoothed; the pace follows it.
    var dayCost: Double = 0.03
    /// Days in the last step and the main-thread cost of applying it (for the metrics overlay).
    var lastDays = 1, applyCost: Double = 0
    /// Colour views refresh at most this often while playing (each refresh queues on the engine).
    var lastViewRefresh: CFTimeInterval = 0
    /// Smoothed time between two applied steps while playing; army icons glide over it.
    var stepInterval: Double = 0.095
    var lastApplied: CFTimeInterval?
    var mergeHistorySession: (world: UUID, epoch: Int)?
    /// One front per pair of nations at a location, even when a third joins.
    var battleFronts = BattleFronts()

    func save(returningToTitle: Bool = false) {
        guard state != nil, phase != .title else { return }
        // Leaving the map clears the controls synchronously. Freeze the
        // inspection before yielding, and never pair it with a later world.
        let pose = captureVisit(), epoch = worldEpoch, records = bookmarks.exportRecords()
        if returningToTitle { returningSaveEpoch = epoch }
        Task { [weak self] in
            guard let self, self.worldEpoch == epoch else { return }
            await self.saveNow(isAutosave: true, embedStatics: false, visit: pose, bookmarkSnapshot: records)
            guard returningToTitle, self.returningSaveEpoch == epoch else { return }
            self.returningSaveEpoch = nil
            // On failure the old primary still belongs to Continue.
            if self.worldEpoch == epoch, self.phase == .title { self.titleSaveRevision &+= 1 }
        }
    }
    /// Saves and waits for the file (export needs a self-contained single-file archive on disk).
    @discardableResult func saveNow(isAutosave: Bool = false, embedStatics: Bool = false, visit: PalaceVisit? = nil,
                                    bookmarkSnapshot: [QuickWheelReach.SavedBookmark]? = nil) async -> Bool {
        guard let st = state, var info = currentCard(), !replayActive else { return false }
        info.visit = visit ?? captureVisit()
        let epoch = worldEpoch, ticket = WorldSaveStore.nextTicket()
        guard let data = await native.save(isAutosave: isAutosave, embedStatics: embedStatics,
                                           title: info.title, dateText: st.dateText,
                                           thumbnailMap: map), worldEpoch == epoch else {
            if epoch == worldEpoch { notice = "世界未能保存，已保留上一份存档。" }
            return false
        }
        info.bookmarks = phase == .title ? (bookmarkSnapshot ?? info.bookmarks) : bookmarks.exportRecords()
        return await commitCurrent(data, card: info, ticket: ticket)
    }

    private func commitCurrent(_ data: Data, card: ArchivedWorld, ticket: UInt64) async -> Bool {
        let url = Self.saveURL, backup = Self.backupSaveURL
        do {
            try await Task.detached(priority: .utility) {
                _ = try LocalWorldArchive.write(data, to: url, card: card, backup: backup, ticket: ticket)
            }.value
            if card.branchID == checkpointBranch, card.bookmarks != bookmarks.exportRecords() { syncBookmarks() }
            return true
        } catch WorldSaveStore.Failure.outdated { return false }
        catch { notice = "存档写入失败，保留了旧档。\(error.localizedDescription)"; return false }
    }
    /// 导出存档: a dated copy of the current save for the share sheet (Files, AirDrop…), a backup
    /// against the 7-day expiry of a self-signed install.
    func exportCopy() async -> URL? {
        if state != nil, phase != .title { guard await saveNow(isAutosave: false, embedStatics: true) else { return nil } }
        guard hasSave else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmm"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("列国纪存档-\(f.string(from: Date())).lgj")
        try? FileManager.default.removeItem(at: url)
        let original = Self.saveURL
        return await Task.detached(priority: .utility) { () -> URL? in
            do {
                let full = try WorldSaveCodec.portable(WorldSaveStore.data(original))
                try WorldSaveStore.write(full, to: url)
                return url
            } catch { return nil }
        }.value
    }
    /// 导入存档: a chosen .lgj replaces the current save (the old one is kept as 导入前备份.lgj), then loads.
    func importSave(from url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), (data.first == UInt8(ascii: "{") || Self.isNativeSwiftSave(data)) else { failure = "这不是列国纪存档。"; return }
        let backup = Self.saveURL.deletingLastPathComponent().appendingPathComponent("导入前备份.lgj")
        let target = Self.saveURL, ticket = WorldSaveStore.nextTicket()
        let selected: String
        do {
            selected = try await Task.detached(priority: .utility) {
                try WorldSaveCodec.validate(data)
                let info = ArchivedWorld(id: UUID().uuidString, title: "导入的世界", date: "", nations: 0, day: 0, saved: Date(), branchID: UUID())
                return try LocalWorldArchive.write(data, to: target, card: info, backup: backup, ticket: ticket)
            }.value
        } catch { failure = "存档无法写入：\(error.localizedDescription)"; return }
        await continueGame(expectedFingerprint: selected)
    }

    // MARK: armies on the map

    /// The sea lanes between harbours (built off the main thread when the harbours change), with the
    /// running length along each, for the merchant ships.
    private var lanes: [(from: Int, to: Int, points: [SIMD2<Float>], cumulative: [Float])] = []
    private var laneKey: HarbourLaneKey?
    private var laneGeneration: UInt64 = 0

    private func clearLanes() {
        laneGeneration &+= 1
        laneKey = nil
        lanes.removeAll()
        if !controller.seaPorts.isEmpty { controller.seaPorts = [] }
        if !controller.seaLaneVertices.isEmpty { controller.seaLaneVertices = [] }
    }

    private func refreshLanes(_ anchors: [HarbourAnchor]) {
        guard let map else { clearLanes(); return }
        let key = HarbourLaneKey(world: worldID, anchors: anchors, sourceCount: state?.ports?.count ?? 0, elevation: map.elevation)
        guard key != laneKey else { return }
        laneGeneration &+= 1
        let generation = laneGeneration
        laneKey = key
        lanes.removeAll()
        if controller.seaPorts != anchors { controller.seaPorts = anchors }
        if !controller.seaLaneVertices.isEmpty { controller.seaLaneVertices = [] }
        // Never pass filtered endpoints as indices into the original fleet/port frame.
        guard anchors.count >= 2, anchors.count == key.sourceCount else { return }
        let world = worldID
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                let points = anchors.map { (x: $0.point.x, y: $0.point.y) }
                let routes = MapLayers.seaLanePaths(map, ports: points)
                var mesh = ColoredMesh()
                var built: [(from: Int, to: Int, points: [SIMD2<Float>], cumulative: [Float])] = []
                for lane in routes {
                    var run: Float = 0, cumulative = [Float]()
                    for (j, p) in lane.points.enumerated() {
                        if j > 0 { let v = p - lane.points[j - 1]; run += (v.x * v.x + v.y * v.y).squareRoot() }
                        cumulative.append(run)
                    }
                    built.append((lane.from, lane.to, lane.points, cumulative))
                    mesh.polyline(lane.points.flatMap { [$0.x, $0.y] }, width: MapLayers.seaLaneWidth,
                                  MapPalette.seaLane, alpha: 0.95)
                }
                return (built, mesh.vertices)
            }.value
            guard let self, self.worldID == world, self.laneGeneration == generation, self.state != nil else { return }
            self.lanes = result.0
            self.controller.seaLaneVertices = result.1
            self.refreshArmies()
        }
    }

    /// 战争晕染（墨场）的输入：本步的行军、守军、围城（权威进度）与攻占。攻占保留约两秒（界面合并几步时也不漏），
    /// 期间若又易手就作废。读档、换世界（没有上一步状态）时换代，渲染端清空旧墨。
    private var washSerial = 0
    private var recentCaptures: [Int: (input: WashInput, time: CFTimeInterval)] = [:]
    func refreshWashes(previous: GameState?, next: GameState) {
        if previous == nil { washSerial &+= 1; recentCaptures = [:] }
        var frame = WashFrame.from(previous: previous, next: next)
        let now = CACurrentMediaTime()
        for c in frame.inputs where c.kind == .capture { recentCaptures[c.province] = (c, now) }
        recentCaptures = recentCaptures.filter { now - $0.value.time < 2 && next.owners.indices.contains($0.key) && next.owners[$0.key] == $0.value.input.attacker }
        let fresh = Set(frame.inputs.filter { $0.kind == .capture }.map(\.province))
        frame.inputs += recentCaptures.keys.sorted().filter { !fresh.contains($0) }.compactMap { recentCaptures[$0]?.input }
        guard !controller.washDemo else { return }
        controller.washEpoch = washSerial
        controller.washes = frame
    }

    private var armyRoutes = VisibleRouteCache()
    private var fleetRoutes = VisibleRouteCache()

    // Army, fleet, group and sailing callbacks can describe one selection.
    // Read their final values once. A synchronous state update supersedes it.
    private var selectionRefresh = SelectionRefreshGate()

    func requestSelectionRefresh() {
        guard !replayActive, let ticket = selectionRefresh.request(world: worldID, epoch: worldEpoch) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.selectionRefresh.consume(ticket, world: self.worldID, epoch: self.worldEpoch),
                  !self.replayActive else { return }
            self.refreshArmies()
        }
    }

    func refreshArmies() {
        selectionRefresh.invalidate()
        guard !replayActive else { return }
        guard let state else {
            controller.armies = []
            battleFronts = BattleFronts()
            if laneKey != nil || !controller.seaPorts.isEmpty { clearLanes() }
            armyRoutes = VisibleRouteCache()
            fleetRoutes = VisibleRouteCache()
            return
        }
        armyRoutes.beginFrame()
        fleetRoutes.beginFrame()
        defer {
            armyRoutes.endFrame()
            fleetRoutes.endFrame()
        }
        // v16.10.0：按稳定军团 ID 自动重映射 RTS 多选下标，彻底修复军队阵亡/新募后误调他军的错位 Bug！
        if !controller.groupArmyIds.isEmpty {
            let idSet = Set(controller.groupArmyIds)
            var remapped = [Int]()
            var aliveIds = [String]()
            remapped.reserveCapacity(idSet.count)
            aliveIds.reserveCapacity(idSet.count)
            for (i, a) in state.armies.enumerated() where a.troops > 0 && a.status != "destroyed" && idSet.contains(a.id) {
                remapped.append(i)
                aliveIds.append(a.id)
            }
            if aliveIds != controller.groupArmyIds { controller.groupArmyIds = aliveIds }
            if remapped != controller.groupArmies { controller.groupArmies = remapped }
        }
        let groupSet = controller.groupArmies.isEmpty ? Set<Int>() : Set(controller.groupArmies)
        let selected = resolveArmy(id: controller.selectedArmyId,
                                   fallback: controller.marchingArmy ?? controller.selectedArmy)?.index
        let manifest = PassageManifest(state)
        battleFronts = BattleFronts(pairs: state.contacts, previous: battleFronts.facing) { index in
            guard state.armies.indices.contains(index) else { return nil }
            let army = state.armies[index]
            guard army.troops > 0, army.status != "destroyed", army.status != "retreating",
                  manifest.carrier(for: army.id) == nil else { return nil }
            return .init(id: army.id, nation: army.nation, point: SIMD2(army.x, army.y))
        }
        let selectedShip = selected.flatMap { manifest.carrier(for: state.armies[$0].id) }
        var groupShips = Set<String>()
        if !groupSet.isEmpty {
            for i in groupSet where state.armies.indices.contains(i) {
                if let id = manifest.carrier(for: state.armies[i].id) { groupShips.insert(id) }
            }
        }
        var siegeRoster = SiegeMarker.Roster()
        var besieged = Set<Int>()
        if !state.sieges.isEmpty, let provinces = map?.meta.provinces {
            besieged.reserveCapacity(state.sieges.count)
            for entry in state.sieges {
                besieged.insert(entry.province)
                guard let siege = entry.current(in: state), provinces.indices.contains(siege.province) else { continue }
                let site = provinces[siege.province]
                siegeRoster.add(province: siege.province, city: SIMD2(site.x, site.y),
                                defender: siege.nation, attacker: siege.attacker)
            }
        }
        let fleetList = state.fleets ?? []
        let badgeCount = state.armies.count + fleetList.count
        var counts = [String: String](minimumCapacity: badgeCount)
        var ratios = [String: Float](minimumCapacity: badgeCount)
        var barColors = [String: RGB](minimumCapacity: badgeCount)
        var garrisons = GarrisonRoster()
        let fallbackRGB = RGB(0.32, 0.56, 0.36)
        let nationPalette = resolvedNationPalette()
        @inline(__always) func nationRGB(_ n: Int) -> RGB {
            (n >= 0 && n < nationPalette.count) ? nationPalette[n] : fallbackRGB
        }
        let showAIDebug = (controller.display.aiDebugOverlay == true)
        var debugSegs = [MapRenderer.AIDebugSegment]()
        if showAIDebug { debugSegs.reserveCapacity(badgeCount) }
        var sprites = [MapRenderer.ArmySprite]()
        sprites.reserveCapacity(state.armies.count + fleetList.count + (state.ports?.count ?? 0) + 20)
        // 单趟融合遍历陆军：同步构造渲染军标、围城名册、驻军编组与兵牌字典，省去二次全军遍历与重复承运哈希查找。
        for (i, a) in state.armies.enumerated() {
            guard a.troops > 0, a.status != "destroyed", manifest.carrier(for: a.id) == nil else { continue }
            let facing = battleFronts.facing[a.id]
            if a.x.isFinite && a.y.isFinite {
                let isSel = i == selected || (!groupSet.isEmpty && groupSet.contains(i))
                let crossing = manifest.crossing(a.id)
                let embarked = manifest.transportIcon(for: a)
                if !state.sieges.isEmpty {
                    siegeRoster.consider(index: sprites.count, key: a.id, province: a.province, nation: a.nation,
                                         position: SIMD2(a.x, a.y), status: a.status, travel: a.travel,
                                         unavailable: crossing || embarked || a.embarked == true || a.reorganizing == true,
                                         contact: facing != nil)
                }
                let cult = state.nations.indices.contains(a.nation) ? (state.nations[a.nation].culture ?? "") : ""
                sprites.append(MapRenderer.ArmySprite(army: i, x: a.x, y: a.y, unit: a.unit, nation: a.nation, selected: isSel, key: a.id,
                                              tier: a.troops < 2000 ? 1 : a.troops < 6000 ? 2 : 3,
                                              banner: a.banner == "ruler" ? 2 : a.banner == "general" ? 1 : 0,
                                              reorganizing: a.reorganizing ?? false,
                                              fighting: a.status == "fighting" || facing != nil,
                                              facing: facing,
                                              retreating: a.status == "retreating",
                                              culture: cult,
                                              embarked: embarked,
                                              pathHash: crossing ? 0 : (a.pathHash ?? 0),
                                              pathSpeed: a.pathSpeed ?? 0,
                                              pathPoints: armyRoutes.points(id: a.id, flat: a.pathPoints), manual: a.manual, watched: a.watched == true,
                                              cityGate: a.cityGate, cityProvince: a.travel == "moving" ? a.destination : a.province,
                                              travel: a.travel, crossing: crossing,
                                              transfer: crossing ? manifest.transfer(for: a) : nil))
            }
            if showAIDebug {
                let stTag = a.aiStateLabel ?? (a.embarked == true ? "跨海航渡" : (a.status == "fighting" ? "交战中" : (a.status == "retreating" ? "撤退修整" : "待命")))
                let tPart = a.aiTalent.map { "·T\($0)" } ?? ""
                counts[a.id] = MapClutterPolicy.cleanTroopBadge(troops: a.troops, debugSuffix: "[\(stTag)\(tPart)]")
                if let tx = a.aiTargetX, let ty = a.aiTargetY, tx.isFinite && ty.isFinite {
                    debugSegs.append(MapRenderer.AIDebugSegment(x0: a.x, y0: a.y, x1: tx, y1: ty, kind: a.aiLineKind ?? 1))
                }
            } else {
                counts[a.id] = MapClutterPolicy.cleanTroopBadge(troops: a.troops)
            }
            let denom = max(a.troops, a.full ?? a.troops, 1)
            if !showAIDebug, a.status == "idle", a.travel == "arrived" || a.travel == "halted",
               !a.manual, a.watched != true, a.reorganizing != true, a.embarked != true,
               a.duty == nil || a.duty == "guarding", a.encircled != true,
               a.seaSupplyCut != true, (a.landingDays ?? 0) <= 0, manifest.trip(for: a.id) == nil,
               facing == nil, !besieged.contains(a.province) {
                garrisons.add(id: a.id, nation: a.nation, province: a.province, count: a.troops, capacity: denom)
            }
            ratios[a.id] = Float(a.troops) / Float(denom)
            barColors[a.id] = nationRGB(a.nation)
        }
        siegeRoster.assign { sprites[$0].siege = $1 }
        // 海格中心已经过引擎校验。两档港标、舰队、航线、封锁旗和点选不得各自另造坐标。
        let choosing = resolveFleet(id: selectedShip ?? controller.selectedFleetId,
                                    fallback: selectedShip == nil ? (controller.marchingFleet ?? controller.selectedFleet) : nil)?.index
        var anchors = [HarbourAnchor]()
        anchors.reserveCapacity(state.ports?.count ?? 0)
        for p in state.ports ?? [] {
            guard let anchor = HarbourAnchor(id: p.id, province: p.province, x: p.x, y: p.y),
                  map?.meta.provinces.indices.contains(p.province) == true else { continue }
            anchors.append(anchor)
            sprites.append(MapRenderer.ArmySprite(army: -100_000 - p.province, x: p.x, y: p.y, unit: "Port",
                                                   nation: p.occupier, selected: false, key: anchor.key))
        }
        refreshLanes(anchors)
        // 单趟融合遍历舰队：同步构造舰队精灵与血条/标牌字典。
        for (i, f) in fleetList.enumerated() where f.ships > 0 && f.status != "lost" {
            // One to three ships on the map for one, two to three, and four or more hulls.
            let cult = state.nations.indices.contains(f.nation) ? (state.nations[f.nation].culture ?? "") : ""
            sprites.append(MapRenderer.ArmySprite(army: -(i + 1), x: f.x, y: f.y, unit: "Fleet", nation: f.nation, selected: i == choosing || (!groupShips.isEmpty && groupShips.contains(f.id)), key: f.id,
                                                  tier: f.ships >= 4 ? 3 : f.ships >= 2 ? 2 : 1,
                                                  banner: (f.ships >= 4 || f.decision == "busy") ? 1 : 0,
                                                  fighting: f.decision == "busy",
                                                  culture: cult,
                                                  pathHash: f.pathHash ?? 0,
                                                  pathSpeed: f.pathSpeed ?? 0,
                                                  pathPoints: fleetRoutes.points(id: f.id, flat: f.pathPoints), manual: f.manual, watched: f.watched == true,
                                                  travel: f.travel, crossing: manifest.atBerth(f.id),
                                                  passenger: manifest.passenger(on: f.id)))
            if showAIDebug {
                let voyage = manifest.mark(on: f.id)
                let mark: String? = f.decision == "busy" ? "海战" : voyage ?? (f.decision == "attacking" ? "夺港" : f.decision == "resupply" ? "补粮" : f.travel == "moving" ? "巡航" : nil)
                let rolePrefix = f.aiRoleTag.map { "\($0)·" } ?? ""
                let stTag = f.aiStateLabel ?? (mark ?? "外环警戒")
                let tPart = f.aiTalent.map { "·T\($0)" } ?? ""
                counts[f.id] = MapClutterPolicy.cleanFleetBadge(ships: f.ships, debugSuffix: "[\(rolePrefix)\(stTag)\(tPart)]")
                if let tx = f.aiTargetX, let ty = f.aiTargetY, tx.isFinite && ty.isFinite {
                    debugSegs.append(MapRenderer.AIDebugSegment(x0: f.x, y0: f.y, x1: tx, y1: ty, kind: f.aiLineKind ?? 2))
                }
            } else {
                counts[f.id] = MapClutterPolicy.cleanFleetBadge(ships: f.ships)
            }
            ratios[f.id] = Float(min(1, max(0.05, f.hull)))
            barColors[f.id] = nationRGB(f.nation)
        }
        // v17.1.1 商船航速与零闪烁终极修复：
        // 1) 真实缓慢远洋航速（2.8 图格/秒，完全独立于 64× 倍速）；
        // 2) 过滤 < 42 图格的近邻微型抖动航线；
        // 3) 靠港余弦缓入缓出平滑调头，绝不突兀急刹反弹；
        // 4) 使用稳定港口对 ID（merchant-pA-pB）做键，新港建成或易手绝不瞬移跳线。
        if let ports = state.ports {
            let nowWall = CACurrentMediaTime()
            if playing {
                let dt = lastMerchantWallTime > 0 ? Float(min(0.15, max(0, nowWall - lastMerchantWallTime))) : 0.03
                merchantClock += dt * 2.8
            }
            lastMerchantWallTime = nowWall
            for (i, lane) in lanes.prefix(20).enumerated() {
                guard ports.indices.contains(lane.from), ports.indices.contains(lane.to), let total = lane.cumulative.last, total >= 42 else { continue }
                let a = ports[lane.from].occupier, b = ports[lane.to].occupier
                guard state.nations.indices.contains(a), state.nations.indices.contains(b), !state.nations[a].enemies.contains(b) else { continue }
                let pA = ports[lane.from].province, pB = ports[lane.to].province
                let stableKey = "merchant-\(min(pA, pB))-\(max(pA, pB))"
                let phaseOffset = Float((min(pA, pB) &* 73 &+ max(pA, pB) &* 31) % 360)
                let period = max(84.0, 2.0 * total)
                let rawPhase = (merchantClock + phaseOffset).truncatingRemainder(dividingBy: period)
                let norm = (rawPhase < 0 ? rawPhase + period : rawPhase) / period // 0..1 往返周期
                let eased = 0.5 - 0.5 * cos(norm * Float.pi * 2.0) // 0 -> 1 -> 0 靠港柔和减速起航
                let d = eased * total
                let k = lane.cumulative.firstIndex { $0 >= d } ?? lane.cumulative.count - 1
                let p0 = lane.points[max(0, k - 1)], p1 = lane.points[k], c0 = lane.cumulative[max(0, k - 1)], c1 = lane.cumulative[k]
                let f = c1 > c0 ? (d - c0) / (c1 - c0) : 0, at = p0 + (p1 - p0) * f
                sprites.append(MapRenderer.ArmySprite(army: -300_000 - i, x: at.x, y: at.y, unit: "Merchant", nation: a, selected: false, key: stableKey))
            }
        }
        // Fleet and land stacks already spread in screen space. Never translate their routes or berth positions.
        if showAIDebug || !controller.aiDebugSegments.isEmpty {
            controller.aiDebugSegments = showAIDebug ? debugSegs : []
            controller.aiDebugRevision &+= 1
        }
        controller.applyArmyFrame(
            armies: sprites,
            troopTexts: counts,
            troopRatios: ratios,
            troopBarColors: barColors,
            garrisons: garrisons.matches
        )
        let activeRouteId: String? = {
            if selectedShip == nil, let selected, state.armies.indices.contains(selected), state.armies[selected].travel == "moving" {
                return state.armies[selected].id
            }
            if let choosing, let fleets = state.fleets, fleets.indices.contains(choosing), fleets[choosing].travel == "moving" {
                return fleets[choosing].id
            }
            return nil
        }()
        if let id = activeRouteId {
            let nowRoute = CACurrentMediaTime()
            let targetChanged = (id != lastRouteQueryTargetId)
            if targetChanged && !controller.route.isEmpty { controller.route = [] }
            // v16.4.0：选中行军单位时立即用本地路径契约 0ms 绘制路线，不等远程 RPC 往返！
            if targetChanged || controller.route.isEmpty {
                if let selected, state.armies.indices.contains(selected), state.armies[selected].id == id {
                    let pts = armyRoutes.points(id: id, flat: state.armies[selected].pathPoints)
                    if !pts.isEmpty {
                        controller.route = [SIMD2(state.armies[selected].x, state.armies[selected].y)] + pts
                    }
                } else if let choosing, let fleets = state.fleets, fleets.indices.contains(choosing), fleets[choosing].id == id {
                    let pts = fleetRoutes.points(id: id, flat: fleets[choosing].pathPoints)
                    if !pts.isEmpty {
                        controller.route = [SIMD2(fleets[choosing].x, fleets[choosing].y)] + pts
                    }
                }
            }
            let queryKey = "\(worldEpoch):\(id):\(state.day)"
            // v11.0.0：推演期间把行军路线查询节流至 ≥0.9s，切换选中单位或暂停时立即刷新（根除 25 RPC/s 网络与寻路风暴）
            if queryKey != lastRouteQueryKey && (targetChanged || !playing || nowRoute - lastRouteQueryAt >= 0.9) {
                lastRouteQueryKey = queryKey
                lastRouteQueryTargetId = id
                lastRouteQueryAt = nowRoute
                routeTask?.cancel()
                let expectedEpoch = worldEpoch
                routeTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    let points = await self.native.route(armyId: id)
                    guard !Task.isCancelled, self.worldEpoch == expectedEpoch, self.lastRouteQueryKey == queryKey else { return }
                    let unpacked: [SIMD2<Float>] = points.compactMap { pt in
                        guard pt.count >= 2 else { return nil }
                        let x = Float(pt[0]), y = Float(pt[1])
                        return (x.isFinite && y.isFinite) ? SIMD2(x, y) : nil
                    }
                    if !unpacked.isEmpty { self.controller.route = unpacked }
                }
            }
        } else {
            routeTask?.cancel()
            routeTask = nil
            lastRouteQueryKey = ""
            lastRouteQueryTargetId = ""
            if !controller.route.isEmpty { controller.route = [] }
        }
    }

    /// 军队状态的一字标记（与军事页的分类一致）；驻扎不动的军队不标。
    static func stateMark(_ a: GameState.Army) -> String? {
        if a.status == "fighting" { return "战" }
        if a.status == "retreating" { return "退" }
        switch a.duty {
        case "staging": return "集"
        case "guarding": return "守"
        case "supporting": return "援"
        case "attacking": return "征"
        default: return a.travel == "moving" ? "行" : nil
        }
    }

    func fleet(_ index: Int?) -> GameState.Fleet? {
        guard let i = index, let fleets = state?.fleets, fleets.indices.contains(i) else { return nil }
        return fleets[i]
    }
    func army(_ index: Int?) -> GameState.Army? {
        guard let i = index, let armies = state?.armies, armies.indices.contains(i) else { return nil }
        return armies[i]
    }
    /// 按稳定 ID 找回军团（推演中数组顺序变更时不会错位，覆灭时返回 nil 以便界面优雅提示而非空白屏）。
    func resolveArmy(id: String?, fallback index: Int?) -> (index: Int, army: GameState.Army)? {
        guard let list = state?.armies else { return nil }
        let i: Int
        if let id, !id.isEmpty {
            if let index, list.indices.contains(index), list[index].id == id { i = index }
            else if let found = list.firstIndex(where: { $0.id == id }) { i = found }
            else { return nil }
        } else if let index, list.indices.contains(index) { i = index }
        else { return nil }
        guard list[i].troops > 0, list[i].status != "destroyed" else { return nil }
        return (i, list[i])
    }
    func resolveFleet(id: String?, fallback index: Int?) -> (index: Int, fleet: GameState.Fleet)? {
        guard let list = state?.fleets else { return nil }
        let i: Int
        if let id, !id.isEmpty {
            if let index, list.indices.contains(index), list[index].id == id { i = index }
            else if let found = list.firstIndex(where: { $0.id == id }) { i = found }
            else { return nil }
        } else if let index, list.indices.contains(index) { i = index }
        else { return nil }
        guard list[i].ships > 0, list[i].status != "lost" else { return nil }
        return (i, list[i])
    }

    // MARK: commands

    /// A player march to a province, or a halt (province nil).
    /// v16.8.0：0ms 乐观客户端回显——点击出征/止步瞬间即刻在地图绘制行军预演线，不等待 5G/云服往返延迟；若服务端驳回则自动回滚。
    func order(army index: Int, to province: Int?) async -> String? {
        guard let a = army(index) else { return "这支军队不存在或已失去战斗力。" }
        let prevRoute = controller.route
        if let p = province, let provs = map?.meta.provinces, provs.indices.contains(p),
           a.x.isFinite && a.y.isFinite && provs[p].x.isFinite && provs[p].y.isFinite {
            controller.route = [SIMD2(a.x, a.y), SIMD2(provs[p].x, provs[p].y)]
        } else if province == nil {
            controller.route = []
        }
        let epoch = worldEpoch, preview = controller.route
        let result = await native.order(armyId: a.id, province: province ?? -1)
        guard epoch == worldEpoch else { return "已切换对局。" }
        let err = await finish(result)
        guard epoch == worldEpoch else { return "已切换对局。" }
        if err != nil {
            if controller.route == preview { controller.route = prevRoute }
        } else if let p = province, p >= 0 {
            let pName = (map?.meta.provinces.indices.contains(p) == true) ? map!.meta.provinces[p].name : "目标州"
            recordUndoableMilitaryOrder(summary: "\(a.name) → \(pName)", armyIds: [a.id], nation: a.nation)
        }
        return err
    }

    /// v38.0.1：记录最近 3.5 秒内的玩家调兵指令，供底部轻量胶囊一键撤回叫停。
    func recordUndoableMilitaryOrder(summary: String, armyIds: [String], nation: Int) {
        guard !armyIds.isEmpty, !ShotTour.on else { return }
        recentUndoTask?.cancel()
        let entry = RecentMilitaryOrder(id: UUID(), summary: summary, armyIds: armyIds, nation: nation)
        recentUndoOrder = entry
        recentUndoTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            guard !Task.isCancelled, let self, self.recentUndoOrder?.id == entry.id else { return }
            self.recentUndoOrder = nil
        }
    }

    /// 一键撤回刚才下达的调兵/前线令：立即令涉及军团原地止步并清除预览线。
    func undoRecentMilitaryOrder(id: UUID) async {
        guard let order = recentUndoOrder, order.id == id, !replayActive else { return }
        let epoch = worldEpoch
        recentUndoTask?.cancel()
        recentUndoTask = nil
        recentUndoOrder = nil
        let out = await native.rtsHalt(order.armyIds, nation: order.nation)
        guard epoch == worldEpoch, !replayActive, recentUndoOrder == nil else { return }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch, !replayActive, recentUndoOrder == nil else { return }
            apply(next)
        }
        if out.ok {
            controller.route = []
            notice = out.reason.isEmpty ? "已撤回军令，部队就地止步。" : out.reason
        } else {
            notice = out.reason.isEmpty ? "这道军令未能撤回。" : out.reason
        }
        forcePublishForAction()
    }
    func fleetBreakBlockade(id: String) async -> (ok: Bool, reason: String) {
        let epoch = worldEpoch
        let out = await native.fleetBreakBlockade(id: id)
        guard epoch == worldEpoch else { return (false, "已切换对局。") }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return (false, "已切换对局。") }
            apply(next)
            if pageOpen { forcePublishForAction() }
        }
        refreshArmies()
        return (out.ok, out.reason)
    }

    // The command and its count must use exactly the same set of land units.
    func sameProvinceArmyIndices(province: Int, nation: Int) -> [Int] {
        guard province >= 0, nation >= 0, let state else { return [] }
        return state.armies.enumerated().compactMap { idx, a -> Int? in
            guard a.troops > 0, a.status != "destroyed", a.embarked != true,
                  a.nation == nation, a.province == province else { return nil }
            return idx
        }
    }

    func selectSameProvinceArmiesForRTS(province: Int, nation: Int) -> Int {
        guard let state else { return 0 }
        let matched = sameProvinceArmyIndices(province: province, nation: nation)
        guard !matched.isEmpty else { return 0 }
        controller.selectedArmy = nil
        controller.selectedArmyId = nil
        controller.selectedFleet = nil
        controller.selectedFleetId = nil
        controller.groupArmyIds = matched.map { state.armies[$0].id }
        controller.groupArmies = matched
        refreshArmies()
        return matched.count
    }

    func fleetOrder(id: String, province: Int?) async -> String? {
        let prevRoute = controller.route
        if let p = province, let fl = state?.fleets?.first(where: { $0.id == id }),
           let provs = map?.meta.provinces, provs.indices.contains(p),
           fl.x.isFinite && fl.y.isFinite && provs[p].x.isFinite && provs[p].y.isFinite {
            controller.route = [SIMD2(fl.x, fl.y), SIMD2(provs[p].x, provs[p].y)]
        } else if province == nil {
            controller.route = []
        }
        let epoch = worldEpoch, preview = controller.route
        let result = await native.fleetOrder(id: id, province: province)
        guard epoch == worldEpoch else { return "已切换对局。" }
        let err = await finish(result)
        guard epoch == worldEpoch else { return "已切换对局。" }
        if err != nil, controller.route == preview { controller.route = prevRoute }
        return err
    }
    func declareWar(_ a: Int, on b: Int) async -> String? { await finish(native.politics(declare: true, a, b)) }
    func makePeace(_ a: Int, _ b: Int) async -> String? { await finish(native.politics(declare: false, a, b)) }

    /// Returns nil on success, or the engine's reason.
    /// v16.1.0：将全部 71 处玩家指令回包的大体积 GameState JSON 解码移出 @MainActor 后台线程，彻底消除下令/宣战/划疆/颁诏瞬间的 15–50ms 主线程卡顿！
    func finish(_ result: (ok: Bool, reason: String, state: Data?)) async -> String? {
        let epoch = worldEpoch
        nationInfoCache.removeAll(keepingCapacity: true)
        financeInfoCache.removeAll(keepingCapacity: true)
        if let data = result.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return "已切换对局。" }
            apply(next)
            if pageOpen { forcePublishForAction() }
        }
        return result.ok ? nil : result.reason
    }

    /// v38.6.4 沙盘敕令/MOD 包修改 `NativeHost` 后立即刷新主界面状态与地图颜色缓存。
    func refreshLiveStateAfterSandboxEdit() async {
        nationInfoCache.removeAll(keepingCapacity: true)
        nationalSpiritsCache.removeAll(keepingCapacity: true)
        financeInfoCache.removeAll(keepingCapacity: true)
        if let data = await native.state(), let next = await Self.decode(GameState.self, from: data) {
            apply(next)
            if pageOpen { forcePublishForAction() }
        }
        await refreshView()
    }

    // MARK: map views and statistics

    /// The colour view on the map (国家、联盟、文化、家族、宗教、地形).
    @Published var mapView: MapViewMode = .state {
        didSet {
            if oldValue != mapView { legendSpotlightColor = nil; cachedViewRawFills = [] }
            Task { [weak self] in await self?.refreshView() }
        }
    }
    var viewLegend: [MapViewData.Entry] {
        get { mapOverlay.viewLegend }
        set { mapOverlay.viewLegend = newValue }
    }
    /// A colour view refresh is running / another was asked for meanwhile (refreshes coalesce, so
    /// fast play does not pile up view computations).
    var viewBusy = false, viewDirty = false
    /// v38.0.7：真实海上领土图层异步重建防抖任务与指纹，避免高速推演时每帧重建海域网格。
    var maritimeOverlayTask: Task<Void, Never>?
    var lastMaritimeKey: String = ""
    var lastMaritimeRefreshAt: TimeInterval = 0
    /// v38.1.6 / v38.1.9：后台双缓冲渲染预处理管线（实体海陆商路与补给断链流光图层）。
    let renderPrep = RenderPrepPipeline()
    var strategicFlowTask: Task<Void, Never>?
    var lastStrategicFlowKey: String = ""
    var lastStrategicFlowRefreshAt: TimeInterval = 0

    // MARK: - 隔离状态代理（由 GameModel+MapOverlayAndActions.swift 扩展方法读写，迁入 @Observable MapOverlayStore）
    var editorReads = EditorReadPolicy()
    var editorPending: [EditorReadPolicy.Part: EditorReadPolicy.Ticket] = [:]
    var editorLoaded: Set<EditorReadPolicy.Part> = []
    var customImages: [MapImage] {
        get { mapOverlay.customImages }
        set { mapOverlay.customImages = newValue }
    }
    var customLabels: [MapLabel] {
        get { mapOverlay.customLabels }
        set { mapOverlay.customLabels = newValue }
    }
    var catalog: Catalog {
        get { mapOverlay.catalog }
        set { mapOverlay.catalog = newValue }
    }
    let baseCulture = Names.culture, baseReligion = Names.religion, baseCultureIds = Names.cultureIds
    var nationInfoCache: [String: (day: Int, info: NationInfo)] = [:]
    var nationalSpiritsCache: [String: (day: Int, snap: NationalSpirits.NationSpiritsSnapshot)] = [:]
    var financeInfoCache: [String: (day: Int, overview: FinanceOverview)] = [:]
}
