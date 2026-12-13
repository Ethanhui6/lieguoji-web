import SwiftUI
import UIKit
import simd
import LieguojiCore

/// The whole app's state: the launch sequence, the title screen, world generation and the running
/// game, driven by the web engine (EngineHost). Speeds follow the web: 1倍速 ≈ 10 days a second when
/// the device keeps up, 2 / 4 倍速 proportionally faster.
@MainActor final class GameModel: ObservableObject {
    enum Phase: Equatable { case splash, title, generating, founding, playing, editing }
    @Published var phase: Phase = .splash { didSet { if phase == .title { unitOrderLedger.reset() } } }
    /// CI tour only. "settings" or "new-world" holds that title sheet open.
    @Published var tourTitle: String?
    /// CI tour only. Forces `.compact` verticalSizeClass in headless simctl mode so landscape layout (`landscapeRail` + `sidePage`) is rendered and verified.
    @Published var tourLandscape = false
    @Published var map: WorldMap? { didSet { rebuildCityByProvCache() } }
    private var cityByProvCache: [Int: WorldMeta.City] = [:]
    private var cityByProvSignature: (Int, String, String) = (-1, "", "")
    private func rebuildCityByProvCache() {
        guard let cities = map?.meta.cities else {
            cityByProvCache.removeAll(keepingCapacity: true)
            cityByProvSignature = (-1, "", "")
            return
        }
        let sig = (cities.count, cities.first?.id ?? "", cities.last?.id ?? "")
        guard sig != cityByProvSignature else { return }
        cityByProvSignature = sig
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
    private var launchTask: Task<Void, Never>?
    private var activeCancelFlag: CancellationFlag?
    private var nextLaunchToken: UInt64 = 0
    private(set) var lastAttemptedNewWorld: NewWorld?
    private var publishGeneration: UInt64 = 0

    private(set) var state: GameState? {
        didSet {
            hudClock.sync(from: state)
            publishState()
        }
    }
    /// A page is open over the map: its numbers refresh twice a second instead of with every step.
    /// 打开任意页面/抽屉时立即停止并清空后台传报队列，杜绝背景事件继续弹报与视频解码拖卡！
    var pageOpen = false {
        didSet {
            if pageOpen && !ShotTour.on {
                dismissHerald()
            }
        }
    }
    private var lastPublish = 0.0, publishPending = false, publishDeferredByGesture = false
    private var cloudConnectInFlight = false
    private var lastEffectsRefreshAt: CFTimeInterval = 0
    private var lastTelemetryPublishAt: CFTimeInterval = 0
    private var lastRouteQueryAt: CFTimeInterval = 0
    private var lastRouteQueryTargetId: String = ""
    private var streamConfigGen: UInt64 = 0
    private var merchantClock: Float = 0
    private var lastMerchantWallTime: CFTimeInterval = 0
    private func publishState() {
        // v10.0.0：手势拖屏/双指缩放/惯性滑行期间暂缓 SwiftUI 视图树全量 diff，松手刹那立即补齐一次刷新，彻底杜绝滑屏闪动与卡顿！
        if controller.isInteracting && state != nil {
            publishDeferredByGesture = true
            return
        }
        // v38.1.2：高频 HUD 已全面接入细粒度 @Observable（hudClock/cloudLink/selectionRTS/bannerToast），
        // 播放期把旧版全树 objectWillChange 兜底间隔从 0.34s 放宽至 1.15s，削减 70%+ 无效 SwiftUI 全树 Diff！
        let now = Date().timeIntervalSinceReferenceDate
        let playGap = ShotTour.on ? 0.34 : 1.15
        let gap = pageOpen ? 1.85 : (playing ? playGap : 0.08)
        if now - lastPublish >= gap || state == nil { lastPublish = now; objectWillChange.send(); return }
        guard !publishPending else { return }
        publishPending = true
        let gen = publishGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + gap) { [weak self] in
            guard let self, self.publishGeneration == gen else { return }
            self.publishPending = false
            if self.controller.isInteracting && self.state != nil {
                self.publishDeferredByGesture = true
                return
            }
            self.lastPublish = Date().timeIntervalSinceReferenceDate
            self.objectWillChange.send()
        }
    }
    /// 手势与惯性滑行完全静稳后立即把期间暂缓的 HUD 数值补齐上屏。
    private func flushDeferredGesturePublish() {
        guard publishDeferredByGesture else { return }
        publishDeferredByGesture = false
        publishPending = false
        lastPublish = Date().timeIntervalSinceReferenceDate
        objectWillChange.send()
    }
    /// 二级弹窗内玩家明确触发操作时立即刷新视图，兼顾平时 1.85s 低开销节流与交互 0ms 反馈。
    func forcePublishForAction() {
        publishPending = false
        lastPublish = Date().timeIntervalSinceReferenceDate
        objectWillChange.send()
    }
    @Published private(set) var playing = false {
        didSet { if hudClock.playing != playing { hudClock.playing = playing } }
    }
    @Published var speed = 1 {
        didSet {
            if hudClock.speed != speed { hudClock.speed = speed }
            if oldValue != speed, remoteAddress != nil, playing {
                Task { [weak self] in await self?.syncRemoteStream(resetEpoch: false) }
            }
        }
    }
    /// 远程计算: the computer simulating this world (nil: the phone does).
    @Published private(set) var remoteAddress: String? {
        didSet { if cloudLink.address != remoteAddress { cloudLink.address = remoteAddress } }
    }
    /// 当前远程链路形态（局域网直连推流 / 专属云服推流 / 云端推流 / 云端中转）。
    @Published private(set) var remoteTransport: String = "" {
        didSet { if cloudLink.transport != remoteTransport { cloudLink.transport = remoteTransport } }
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
    @Published private(set) var remotePushActive = false {
        didSet { if cloudLink.pushActive != remotePushActive { cloudLink.pushActive = remotePushActive } }
    }
    /// 正在静默/自动重连服务器（界面展示重连态，不惊动用户）。
    @Published private(set) var remoteReconnecting = false {
        didSet { if cloudLink.reconnecting != remoteReconnecting { cloudLink.reconnecting = remoteReconnecting } }
    }
    /// 自动重连累计尝试次数（供在线 HUD 展示）。
    var remoteReconnectAttempt: Int {
        get { cloudLink.reconnectAttempt }
        set { if cloudLink.reconnectAttempt != newValue { cloudLink.reconnectAttempt = newValue } }
    }
    /// 是否由玩家手动切至本地离线模式（绝不因断线自动置真）。
    @Published private(set) var remoteOfflineManual: Bool = false {
        didSet { if cloudLink.offlineManual != remoteOfflineManual { cloudLink.offlineManual = remoteOfflineManual } }
    }
    /// 简短在线链路状态说明（迁入 CloudLinkStore 零广播）。
    var remoteConnectionDetail: String {
        get { cloudLink.connectionDetail }
        set { if cloudLink.connectionDetail != newValue { cloudLink.connectionDetail = newValue } }
    }
    /// 4 条内置推流专线实时测速与活跃状态（8765 原生主线 / 8443 容灾专线 / 443 穿透备用 / 局域网电脑端）。
    @Published var computeRoutes: [ComputeRouteInfo] = ComputeRouteInfo.builtInRoutes
    /// 是否正在并发竞速探测全部推流专线延迟。
    @Published var probingRoutes = false {
        didSet { if cloudLink.probingRoutes != probingRoutes { cloudLink.probingRoutes = probingRoutes } }
    }
    /// 最近一次已触发地图核爆闪光的模拟天数与目标州（世界切换时重置为 -1，非 UI 观察态）。
    var lastHandledNukeDay: Int = -1
    var lastHandledNukeProvince: Int = -1
    private var routeProbeTask: Task<Void, Never>? { didSet { lifecycle.setRouteProbeTask(routeProbeTask) } }
    private var wasPlayingBeforeBackground = false
    private var wasRemoteBeforeBackground = false
    private var pendingResumePlayAfterReconnect = false
    private var appInBackground = false
    private var resignedActive = false
    private var foregroundRecovering = false
    private var lastForegroundHandledAt: CFTimeInterval = 0
    /// v8.0.0 待玩家抉择的真实历史大事件弹窗（如德奥合并、九一八事变、闪击波兰、西安事变）
    @Published var pendingHistoricalModal: HistoricalEvents.PendingModal? = nil {
        didSet { if oldValue?.id != pendingHistoricalModal?.id { eventReader.replace(with: pendingHistoricalModal?.id) } }
    }
    var eventReader = EventReadingState()
    @Published var eventRetryGeneration = 0
    /// v14.0.0 玩家点击「暂隐看图 / 定位战区」后将事件弹窗折叠为顶部续阅条并解冻地图镜头
    @Published var eventModalMinimized: Bool = false
    /// v9.0.0 快讯不暂停模式下的顶部历史事件浮条（零打断看海）
    @Published var expressEventToast: HistoricalEvents.PendingModal? = nil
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
    @Published var recentUndoOrder: RecentMilitaryOrder? = nil
    var recentUndoTask: Task<Void, Never>?
    /// v8.0.0 当前对局的历史剧本推演路线（`"historical"` 史实路线 / `"sandbox"` 架空路线）
    @Published var activeHistoricalRoute: String = "historical"
    /// v17.4.0 史实自由度三档（`"strict"` 严格史实 / `"dynamic"` 动态推演 / `"sandbox"` 彻底沙盒）
    @Published var activeHistoricalFreedom: String = "dynamic"
    /// v34.0.0 阶段 E2：钢铁雄心级快捷编组 1/2/3（槽位 -> 稳定军团 ID 列表，严格按 worldEpoch 隔离）。
    @Published var rtsControlGroups: [Int: [String]] = [:]
    var rtsControlGroupsEpoch: Int = -1
    /// v16.0.0 / v38.5.4 事件主导权（默认 `"historical"` 流畅史实自动不打断，可随时一键切 `"decide"` 亲手抉择或 `"random"` 自由演义）
    @Published var activeEventControl: String = "historical" {
        didSet { if hudClock.activeEventControl != activeEventControl { hudClock.activeEventControl = activeEventControl } }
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
    @Published var notice: String?

    private func connectionDetailForTransport(_ transport: String) -> String {
        if transport.contains("局域网") { return "局域网高速直连" }
        if transport.contains("专属云服") { return "九州云服直连" }
        if transport.contains("云端") { return "云端推流中继" }
        return "九州云服直连"
    }

    private func syncActiveRouteState(activeId: String?, rttMs: Int? = nil) {
        let cleanActive: String? = (activeId?.isEmpty == false) ? activeId : nil
        var next = computeRoutes
        for i in next.indices {
            let isMatch = (cleanActive != nil && next[i].id == cleanActive)
            next[i].active = isMatch
            if isMatch, let rttMs {
                next[i].rttMs = rttMs
            }
        }
        computeRoutes = next
    }

    /// App 启动时即刻并行预热 5 路推流线路测速，玩家进入任意世界前最优线路即已就绪。
    func prewarmCloudRoutes() {
        guard !probingRoutes else { return }
        routeProbeTask?.cancel()
        routeProbeTask = Task { @MainActor [weak self] in
            await self?.probeAllRoutes()
        }
    }

    /// 并行竞速测速全部 5 条推流专线（1.4s 超时），回填每条线路实时 `rttMs` 并将最快直连与局域网节点注入 `NativeHost`。
    func probeAllRoutes() async {
        guard !probingRoutes else { return }
        probingRoutes = true
        defer { probingRoutes = false }

        let roomCode = NativeHost.activeRoomCode
        let currentActiveId = await native.activeRouteId
        let currentConnected = (remoteAddress != nil)

        struct ProbeResult: Sendable {
            let id: String
            let rttMs: Int?
            let addressOverride: String?
        }

        let results: [ProbeResult] = await withTaskGroup(of: ProbeResult.self) { group in
            for route in ComputeRouteInfo.builtInRoutes {
                group.addTask {
                    switch route.id {
                    case "tencent-443", "tencent-8765", "tencent-8443":
                        let rtt = await NativeHost.probeDirectTCP(route.address, timeout: 1.4)
                        return ProbeResult(id: route.id, rttMs: rtt, addressOverride: nil)
                    case "lan-udp":
                        if let lanAddr = await LANDiscovery.discover(roomCode: roomCode, timeoutSeconds: 0.95) {
                            let rtt = await NativeHost.probeDirectTCP(lanAddr, timeout: 0.9)
                            return ProbeResult(id: route.id, rttMs: rtt, addressOverride: lanAddr)
                        }
                        return ProbeResult(id: route.id, rttMs: nil, addressOverride: nil)
                    default:
                        return ProbeResult(id: route.id, rttMs: nil, addressOverride: nil)
                    }
                }
            }
            var out: [ProbeResult] = []
            for await item in group { out.append(item) }
            return out
        }

        var byId: [String: ProbeResult] = [:]
        for r in results { byId[r.id] = r }

        var updated: [ComputeRouteInfo] = []
        updated.reserveCapacity(ComputeRouteInfo.builtInRoutes.count)
        for base in ComputeRouteInfo.builtInRoutes {
            let probed = byId[base.id]
            let addr = probed?.addressOverride ?? base.address
            let isActive = currentConnected && !currentActiveId.isEmpty && base.id == currentActiveId
            let rtt = probed?.rttMs ?? (isActive ? remoteRTTMs : nil)
            updated.append(ComputeRouteInfo(
                id: base.id,
                name: base.name,
                address: addr,
                tag: base.tag,
                rttMs: rtt,
                active: isActive
            ))
        }
        computeRoutes = updated

        let directCandidates = updated.filter { ["tencent-443", "tencent-8765", "tencent-8443"].contains($0.id) && $0.rttMs != nil }
        let fastestDirect = directCandidates.min(by: { ($0.rttMs ?? Int.max) < ($1.rttMs ?? Int.max) })?.address
        let lanFound = byId["lan-udp"]?.addressOverride
        await native.setRouteProbeHints(fastestDirect: fastestDirect, lanAddress: lanFound)

        if currentConnected, let activeRow = updated.first(where: { $0.active }), let ms = activeRow.rttMs {
            remoteRTTMs = ms
        }
    }

    @Published var lastRouteSwitchError: String? = nil
    @Published private(set) var routeSwitchBusy = false

    /// 手动或自动切换至指定 ID 的推流专线（`tencent-8765` / `tencent-8443` / `tencent-443` / `lan-udp`）。返回是否切换成功。
    @discardableResult
    func switchComputeRoute(_ routeId: String) async -> Bool {
        guard !routeSwitchBusy else {
            lastRouteSwitchError = "正在切换算力线路，请稍候…"
            return false
        }
        routeSwitchBusy = true
        lastRouteSwitchError = nil
        defer { routeSwitchBusy = false }

        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")

        let target = computeRoutes.first(where: { $0.id == routeId })
            ?? ComputeRouteInfo.builtInRoutes.first(where: { $0.id == routeId })
        guard let target else { return false }

        // v12.0.0：若处于本机推演中，切线上传期间先暂挂本地步进，彻底杜绝边传边跑触发二次上传与 10s step 超时自杀！
        let wasPlayingLocal = playing && remoteAddress == nil
        if wasPlayingLocal {
            pause(saving: false, fetchFullState: false)
        }
        defer {
            if wasPlayingLocal && !playing && phase == .playing && !appInBackground {
                play()
            }
        }

        switch routeId {
        case "tencent-443", "tencent-8765", "tencent-8443":
            UserDefaults.standard.set(false, forKey: "remote.directAddressCleared")
            UserDefaults.standard.set(target.address, forKey: "remote.directAddress")
            let err = await connectRemote(target.address)
            if let err {
                lastRouteSwitchError = "连接「\(target.name)」失败：\(err)"
                notice = lastRouteSwitchError
                return false
            } else {
                lastRouteSwitchError = nil
                syncActiveRouteState(activeId: routeId, rttMs: remoteRTTMs)
                let msText = remoteRTTMs.map { " · \($0)ms" } ?? ""
                notice = "已切换至「\(target.name)」\(msText)"
                return true
            }
        case "lan-udp":
            var lanAddr = await native.cachedLANAddress()
            if lanAddr == nil, target.address.contains(":") {
                lanAddr = target.address
            }
            if lanAddr == nil {
                lanAddr = await LANDiscovery.discover(roomCode: NativeHost.activeRoomCode, timeoutSeconds: 1.2)
            }
            guard let lanAddr, !lanAddr.isEmpty else {
                lastRouteSwitchError = "同 Wi-Fi 下未检测到电脑端列国纪服务器"
                notice = lastRouteSwitchError
                return false
            }
            await native.setRouteProbeHints(fastestDirect: nil, lanAddress: lanAddr)
            let err = await connectRemote(lanAddr)
            if let err {
                lastRouteSwitchError = "局域网直连失败：\(err)"
                notice = lastRouteSwitchError
                return false
            } else {
                lastRouteSwitchError = nil
                syncActiveRouteState(activeId: "lan-udp", rttMs: remoteRTTMs)
                let msText = remoteRTTMs.map { " · \($0)ms" } ?? ""
                notice = "已切换至局域网毫秒直连\(msText)"
                return true
            }
        default:
            return false
        }
    }

    /// 玩家点击顶栏延迟胶囊或「一键重连」时触发：立即清除离线态、并发竞速选出最快可用线路并秒连！
    func reconnectFastestRoute() {
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        UserDefaults.standard.set(true, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.autoAll")

        guard phase == .playing else {
            prewarmCloudRoutes()
            return
        }
        guard !appInBackground else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.computeRoutes.allSatisfy({ $0.rttMs == nil }) {
                await self.probeAllRoutes()
            }
            let ranked = self.computeRoutes
                .filter { $0.rttMs != nil }
                .sorted { a, b in
                    // 同局域网低延迟优先，其余按真实 RTT 从低到高择优直连
                    (a.rttMs ?? Int.max) < (b.rttMs ?? Int.max)
                }
            if let best = ranked.first {
                let curId = await self.native.activeRouteId
                if self.remoteAddress != nil && curId == best.id {
                    let ms = await self.refreshRemoteRTT()
                    if ms != nil {
                        self.syncActiveRouteState(activeId: best.id, rttMs: ms)
                        return
                    }
                }
                await self.switchComputeRoute(best.id)
                if self.remoteAddress != nil { return }
            }
            self.reconnectCloudNow(detail: "正在竞速重连最优专线")
        }
    }

    func connectRemote(_ address: String) async -> String? {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        remoteConnectionDetail = "正在连接九州云服"
        do {
            let a = try await native.connect(address)
            let transport = await native.remoteTransport
            let routeId = await native.activeRouteId
            let liveRtt = native.liveRTTMs
            let lastRtt = await native.lastRTTMs
            let pushCapable = await native.serverSupportsPush
            let resumedData = await native.consumeResumedState()

            remoteAddress = a
            remoteTransport = transport
            remoteRTTMs = liveRtt ?? lastRtt
            remotePushActive = pushCapable
            remoteReconnecting = false
            remoteReconnectAttempt = 0
            wasRemoteBeforeBackground = false
            pendingResumePlayAfterReconnect = false
            remoteConnectionDetail = connectionDetailForTransport(transport)
            syncActiveRouteState(activeId: routeId.isEmpty ? NativeHost.routeId(forAddress: address, transport: transport) : routeId, rttMs: remoteRTTMs)
            if let resumedData, let fresh = await Self.decode(GameState.self, from: resumedData) {
                apply(fresh)
            }
            UserDefaults.standard.set(address, forKey: "remote.address")
            if playing { restartPlayForRemoteHandoff() }
            return nil
        } catch {
            remoteConnectionDetail = remoteAddress == nil ? "连接失败，待命重试" : connectionDetailForTransport(remoteTransport)
            return error.localizedDescription
        }
    }
    /// 绑定并连接专属云服务器或固定局域网地址（永久记住，打开游戏优先毫秒直连，跳过海外中转）。
    func connectDirectServer(_ address: String) async -> String? {
        let clean = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "请输入服务器地址（例如 192.168.1.5:8765 或 云服务器IP:443）" }
        UserDefaults.standard.set(false, forKey: "remote.directAddressCleared")
        UserDefaults.standard.set(clean, forKey: "remote.directAddress")
        UserDefaults.standard.set(true, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.autoAll")
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        remoteOfflineManual = false
        return await connectRemote(clean)
    }
    func clearDirectServer() {
        UserDefaults.standard.set(true, forKey: "remote.directAddressCleared")
        UserDefaults.standard.removeObject(forKey: "remote.directAddress")
    }
    func disconnectRemote() async {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        remoteReconnecting = false
        remoteReconnectAttempt = 0
        remoteOfflineManual = true
        pendingResumePlayAfterReconnect = false
        await native.disconnect()
        remoteAddress = nil
        remoteTransport = ""
        remoteRTTMs = nil
        remoteFrameKB = nil
        remotePushActive = false
        wasRemoteBeforeBackground = false
        remoteConnectionDetail = "已手动切至离线"
        syncActiveRouteState(activeId: nil)
        UserDefaults.standard.set(false, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.offlineManual")
        if playing { restartPlayForRemoteHandoff() }
    }
    /// v14.0.0 零时间回退弹性重连：绝不静默切回本机旧档导致日期倒跳，保持当前显示日并多端口竞速续连！
    func reconnectCloudNow() {
        reconnectCloudNow(detail: "正在立即重连九州云服")
    }
    private func reconnectCloudNow(detail: String) {
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        UserDefaults.standard.set(true, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.autoAll")
        guard phase == .playing, !appInBackground else { return }
        let shouldResume = playing || pendingResumePlayAfterReconnect
        if remoteAddress != nil {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ms = await self.refreshRemoteRTT()
                if ms == nil && self.remoteAddress != nil && !self.appInBackground && !self.remoteOfflineManual {
                    self.remoteConnectionDetail = detail
                    await self.native.dropRemoteForReconnect()
                    self.remoteAddress = nil
                    self.remoteTransport = ""
                    self.remoteRTTMs = nil
                    self.remoteFrameKB = nil
                    self.remotePushActive = false
                    self.syncActiveRouteState(activeId: nil)
                    self.startResilientCloudReconnect(detail: detail, resumePlay: shouldResume)
                }
            }
            return
        }
        startResilientCloudReconnect(detail: detail, resumePlay: shouldResume)
    }
    private func startResilientCloudReconnect(detail: String, resumePlay: Bool) {
        if resumePlay { pendingResumePlayAfterReconnect = true }
        if playing {
            loopToken = nil
            loop?.cancel()
            loop = nil
            playing = false
            controller.highSpeed = false
        }
        reconnectTask?.cancel()
        reconnecting = true
        remoteReconnecting = true
        remoteReconnectAttempt = 1
        remoteConnectionDetail = detail
        reconnectTask = Task { @MainActor [weak self] in
            defer {
                if let self {
                    self.reconnecting = false
                    self.remoteReconnecting = false
                }
            }
            // 指数退避（0s → 0.6s → 1.2s → 2.0s → 3.2s → 4.5s → 6.0s → 8.0s），期间网络恢复事件可瞬时唤醒重试
            let delaysNs: [UInt64] = [
                0, 600_000_000, 1_200_000_000, 2_000_000_000,
                3_200_000_000, 4_500_000_000, 6_000_000_000, 8_000_000_000
            ]
            let total = delaysNs.count
            for (idx, waitNs) in delaysNs.enumerated() {
                guard let self, !Task.isCancelled, self.phase == .playing, !self.appInBackground, !self.remoteOfflineManual else { return }
                if waitNs > 0 { try? await Task.sleep(nanoseconds: waitNs) }
                guard !Task.isCancelled, self.phase == .playing, !self.appInBackground, !self.remoteOfflineManual else { return }
                if self.remoteAddress != nil { return }
                self.remoteReconnectAttempt = idx + 1
                self.remoteConnectionDetail = "\(detail)（第 \(idx + 1)/\(total) 次）"
                if await self.findComputerNow() {
                    return
                }
            }
            guard let self, !Task.isCancelled, self.remoteAddress == nil else { return }
            self.remoteReconnectAttempt = 0
            self.remoteConnectionDetail = "云服暂失联 · 已锁定当前进度"
            let lockedDay = self.state?.day ?? 0
            self.notice = "暂未连上九州云服（已保留第 \(lockedDay) 日进度不回退），网络恢复将自动续连，也可点顶栏切回本机"
        }
    }
    /// 仅由玩家主动触发的离线本地模式切换：取消自动重连，若当前仍在线先无损拉回云端最新进度，再回落本机引擎并按需恢复推演。
    func switchToOfflineLocal() {
        let wasConnected = (remoteAddress != nil)
        let shouldResume = playing || pendingResumePlayAfterReconnect
        let prevDisplayedDay = state?.day ?? 0
        if playing { loopToken = nil; loop?.cancel(); loop = nil; playing = false }
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        remoteReconnecting = false
        remoteReconnectAttempt = 0
        remoteOfflineManual = true
        UserDefaults.standard.set(true, forKey: "remote.offlineManual")
        UserDefaults.standard.set(false, forKey: "remote.auto")
        UserDefaults.standard.set(false, forKey: "remote.autoAll")
        remoteAddress = nil
        remoteTransport = ""
        remoteRTTMs = nil
        remoteFrameKB = nil
        remotePushActive = false
        wasRemoteBeforeBackground = false
        remoteConnectionDetail = "已手动切至本机"
        pendingResumePlayAfterReconnect = false
        syncActiveRouteState(activeId: nil)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if wasConnected {
                await self.native.disconnect()
            } else {
                await self.native.fallbackLocal()
            }
            if let data = await self.native.state(), let next = await Self.decode(GameState.self, from: data) {
                self.state = nil
                self.controller.snapArmies = true
                self.apply(next)
                if !wasConnected && prevDisplayedDay > next.day + 2 {
                    self.notice = "已手动切至本机第 \(next.day) 日；恢复网络后重连云服可续推云端第 \(prevDisplayedDay) 日进度"
                } else {
                    self.notice = "已切至本机 0ms 演算，随时可点顶栏重连云服"
                }
            } else {
                self.notice = "已切至本机 0ms 演算，随时可点顶栏重连云服"
            }
            if shouldResume && !self.playing && self.phase == .playing {
                self.play()
            }
        }
    }
    private func handleNetworkPathRecovered(interfaceSig: String) {
        guard phase == .playing, !appInBackground, !remoteOfflineManual else { return }
        if remoteReconnecting || (remoteAddress == nil && autoRemote) {
            reconnectCloudNow(detail: "网络已恢复，自动重连中")
        } else if remoteAddress != nil {
            // Wi-Fi ↔ 5G 切换瞬间立即轻探活，若旧 TCP 已半开僵死则 0ms 触发零回退重连。
            Task { @MainActor [weak self] in
                guard let self, self.remoteAddress != nil, !self.appInBackground, !self.remoteOfflineManual else { return }
                let ms = await self.native.measureRTT()
                if ms == nil && self.remoteAddress != nil && !self.appInBackground && !self.remoteOfflineManual {
                    self.remoteConnectionDetail = "网络切换重连中"
                    await self.native.dropRemoteForReconnect()
                    self.remoteLost(resumePlay: self.playing)
                } else if let ms {
                    self.remoteRTTMs = ms
                    let curId = await self.native.activeRouteId
                    self.syncActiveRouteState(activeId: curId, rttMs: ms)
                }
            }
        }
    }
    func refreshRemoteRTT() async -> Int? {
        let ms = await native.measureRTT()
        remoteRTTMs = ms
        if let ms {
            let curId = await native.activeRouteId
            syncActiveRouteState(activeId: curId, rttMs: ms)
        }
        return ms
    }
    private func streamParams() -> (days: Int, intervalMs: Int) {
        let farRelay = remoteAddress.map { $0.contains("云端") || $0.contains("配对码") } ?? false
        let base: (days: Int, intervalMs: Int)
        if farRelay {
            let wanted = [1: 2, 2: 4, 4: 8, 8: 14, 16: 22, 32: 32, 64: 48][speed] ?? 2
            let intervalMs = [1: 110, 2: 115, 4: 120, 8: 130, 16: 145, 32: 160, 64: 175][speed] ?? 110
            base = (wanted, intervalMs)
        } else {
            // v18.0.0 清晰可读 + 丝滑渐进速度档（1×=6.25日/秒 清晰观摩每场会战，64×=888日/秒 极速看海）：
            switch speed {
            case 1: base = (1, 160)
            case 2: base = (1, 85)
            case 4: base = (2, 70)
            case 8: base = (4, 56)
            case 16: base = (8, 46)
            case 32: base = (16, 40)
            default: base = (32, 36)
            }
        }
        if let rtt = remoteRTTMs, rtt > 220 {
            let factor = rtt > 700 ? 1.75 : (rtt > 450 ? 1.45 : 1.22)
            let adapted = min(850, Int((Double(base.intervalMs) * factor).rounded()))
            return (base.days, adapted)
        }
        return base
    }
    private func syncRemoteStream(resetEpoch: Bool = true) async {
        guard remoteAddress != nil else { return }
        streamConfigGen &+= 1
        let myGen = streamConfigGen
        let isPlayingNow = playing && phase == .playing && !replayActive
        let p = streamParams()
        guard myGen == streamConfigGen else { return }
        await native.configureRemoteStream(playing: isPlayingNow, days: p.days, intervalMs: p.intervalMs, resetEpoch: resetEpoch)
    }
    /// 即将失活（锁屏/切换器/下拉控制中心）：先记录在线与推演态，防 iOS 直接挂起漏掉 `.background` 通知。
    func handleAppWillResignActive() async {
        guard phase == .playing else { return }
        resignedActive = true
        if !appInBackground {
            if playing || pendingResumePlayAfterReconnect {
                wasPlayingBeforeBackground = true
            }
            if !remoteOfflineManual && (remoteAddress != nil || reconnecting || remoteReconnecting) {
                wasRemoteBeforeBackground = true
            }
        }
    }
    /// 退入后台（幂等）：仅发送 ~30 字节轻量 park 通知云端热备（30ms 完成），并暂停自动重连任务，返回前台即刻秒连。
    func handleAppBackground() async {
        if appInBackground { return }
        appInBackground = true
        resignedActive = true
        wasPlayingBeforeBackground = wasPlayingBeforeBackground || playing || pendingResumePlayAfterReconnect
        let nativeActive = await native.isRemoteActiveOrParked
        wasRemoteBeforeBackground = !remoteOfflineManual && (wasRemoteBeforeBackground || remoteAddress != nil || reconnecting || remoteReconnecting || nativeActive)
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        if playing { pause(saving: false) }
        if wasRemoteBeforeBackground {
            _ = await native.parkForBackground()
            remotePushActive = false
            remoteReconnecting = false
            remoteConnectionDetail = "后台热挂起，返回即续连"
        } else if state != nil {
            save()
        }
    }
    /// 回到前台（幂等）：只要处于战局且未手动切离线，且已启用云服或曾在线，一律立刻 1.2s 极速探活并在僵尸断链时秒切 `resumeWorld` 重连！
    func handleAppForeground() async {
        let now = CACurrentMediaTime()
        if foregroundRecovering { return }
        let cameFromBackground = appInBackground
        let hadResigned = resignedActive
        if !cameFromBackground && !hadResigned && (now - lastForegroundHandledAt) < 1.2 {
            return
        }
        guard phase == .playing, state != nil else {
            appInBackground = false
            resignedActive = false
            return
        }
        foregroundRecovering = true
        lastForegroundHandledAt = now
        defer {
            foregroundRecovering = false
            lastForegroundHandledAt = CACurrentMediaTime()
        }

        let shouldResumePlay = wasPlayingBeforeBackground
        let nativeActive = await native.isRemoteActiveOrParked
        // v10.1.0 仅当退入后台前确实连接了云服（或底层远程通道仍挂起）时才触发续连；纯本机游玩切后台回来绝不弹红条重连！
        let shouldReconnect = phase == .playing && !remoteOfflineManual && (
            wasRemoteBeforeBackground || remoteAddress != nil || nativeActive
        )
        appInBackground = false
        resignedActive = false
        wasPlayingBeforeBackground = false

        if shouldReconnect {
            let showReconnectBanner = cameFromBackground || remoteAddress == nil
            if showReconnectBanner {
                remoteReconnecting = true
                remoteReconnectAttempt = 1
                remoteConnectionDetail = "返回前台秒速续连"
                notice = "正在无缝续连云服…"
            }
            let res = await native.resumeFromForeground()
            if res.connected, let label = res.label {
                let pushCapable = await native.serverSupportsPush
                let activeId = await native.activeRouteId
                remoteAddress = label
                remoteTransport = res.transport
                remoteRTTMs = res.rttMs
                remotePushActive = pushCapable
                remoteReconnecting = false
                reconnecting = false
                remoteReconnectAttempt = 0
                wasRemoteBeforeBackground = false
                pendingResumePlayAfterReconnect = false
                remoteConnectionDetail = connectionDetailForTransport(res.transport)
                syncActiveRouteState(activeId: activeId.isEmpty ? NativeHost.routeId(forAddress: label, transport: res.transport) : activeId, rttMs: res.rttMs)
                if let data = res.state, let fresh = await Self.decode(GameState.self, from: data) {
                    apply(fresh)
                }
                if showReconnectBanner {
                    let msText = res.rttMs.map { " \($0)ms" } ?? ""
                    notice = "已无缝续连云服（\(res.transport.isEmpty ? "在线" : res.transport)\(msText)）"
                }
                if shouldResumePlay && !playing { play() }
                return
            }
            // 首次探活未命中（如解锁瞬间蜂窝/Wi-Fi 仍在唤醒）：直接转入持久化抖动退避重连，绝不自动切本地！
            remoteReconnecting = false
            remoteLost(resumePlay: shouldResumePlay || playing)
            return
        }

        if autoRemote && !remoteOfflineManual && remoteAddress == nil {
            Task { [weak self] in _ = await self?.findComputerNow() }
        }
        if shouldResumePlay && !playing { play() }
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
    /// 云端/本机算力切换时若正在推演，先吊销旧循环与在途本地 `ahead` 任务再以新令牌重启 `play()`，
    /// 彻底杜绝本地 `ahead` 回包与云端 `MUX_PUSH` 竞态乱序导致军队拉回。
    private func restartPlayForRemoteHandoff() {
        guard playing else { return }
        _ = advanceOwnership.begin(world: worldEpoch)
        loopToken = nil
        loop?.cancel()
        loop = nil
        playing = false
        lastApplied = nil
        play()
    }
    private var autoTask: Task<Void, Never>? { didSet { lifecycle.setAutoTask(autoTask) } }
    private var reconnectTask: Task<Void, Never>? { didSet { lifecycle.setReconnectTask(reconnectTask) } }
    /// v14.0.0 零时间回退云服容灾：云服波动或断链时**绝不**静默切回本机旧档造成日期倒跳，
    /// 保持屏幕当前日序与战局画面不变，非阻塞顶部重连横幅自动多端口（8765 → 8443 → 443）+ `resumeWorld` 秒续！
    private var reconnecting = false
    func remoteLost(resumePlay: Bool? = nil) {
        let wasPlaying = resumePlay ?? (playing || pendingResumePlayAfterReconnect)
        if playing {
            loopToken = nil
            loop?.cancel()
            loop = nil
            playing = false
            controller.highSpeed = false
        }
        remoteAddress = nil
        remoteTransport = ""
        remoteRTTMs = nil
        remoteFrameKB = nil
        remotePushActive = false
        syncActiveRouteState(activeId: nil)

        if appInBackground {
            wasPlayingBeforeBackground = wasPlayingBeforeBackground || wasPlaying
            wasRemoteBeforeBackground = !remoteOfflineManual
            remoteConnectionDetail = "后台热挂起，返回即续连"
            return
        }

        if remoteOfflineManual || phase != .playing {
            reconnectTask?.cancel()
            reconnectTask = nil
            reconnecting = false
            remoteReconnecting = false
            remoteReconnectAttempt = 0
            pendingResumePlayAfterReconnect = false
            remoteConnectionDetail = "本机 Apple Silicon 0ms"
            return
        }

        pendingResumePlayAfterReconnect = wasPlaying
        startResilientCloudReconnect(detail: "云服链路波动，正在自动重连", resumePlay: wasPlaying)
    }
    func findComputerNow() async -> Bool {
        guard !ShotTour.on else { return false }
        guard remoteAddress == nil, !cloudConnectInFlight else { return remoteAddress != nil }
        cloudConnectInFlight = true
        defer { cloudConnectInFlight = false }
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        remoteConnectionDetail = "正在并发竞速连接九州云服 v20"
        guard let found = await native.connectAuto() else {
            if !reconnecting {
                remoteConnectionDetail = "云服待命 · 可随时重连"
            }
            return false
        }
        let pushCapable = await native.serverSupportsPush
        let routeId = await native.activeRouteId
        let resumedData = await native.consumeResumedState()
        let shouldResume = playing || pendingResumePlayAfterReconnect
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        pendingResumePlayAfterReconnect = false
        remoteAddress = found.label
        remoteTransport = found.transport
        remoteRTTMs = found.rttMs
        remotePushActive = pushCapable
        remoteReconnecting = false
        remoteReconnectAttempt = 0
        remoteConnectionDetail = connectionDetailForTransport(found.transport)
        syncActiveRouteState(activeId: routeId.isEmpty ? NativeHost.routeId(forAddress: found.label, transport: found.transport) : routeId, rttMs: found.rttMs)
        if let resumedData, let fresh = await Self.decode(GameState.self, from: resumedData) {
            let curDay = state?.day ?? 0
            if curDay == 0 || fresh.day >= curDay - 60 {
                apply(fresh)
            }
        }
        let msText = found.rttMs.map { " · \($0)ms" } ?? ""
        notice = "已接入九州云服 v20（\(found.transport)\(msText)）"
        if playing {
            restartPlayForRemoteHandoff()
        } else if shouldResume && phase == .playing && !appInBackground && pendingHistoricalModal == nil {
            play()
        }
        return true
    }
    /// v10.0.0：仅当玩家主动开启云端托管（`autoRemote == true`）时发起单次并发竞速连接，
    /// 彻底根除旧版同时启动 `autoConnect()` 与 `findComputerNow()` 引发的双连接竞态！
    func ensureCloudConnectedNow() {
        // CI 离线实机巡览（ShotTour.on）严格保持本机封闭环境，避免连入线上正式云服干扰本地冻结校验。
        guard !ShotTour.on, autoRemote, !remoteOfflineManual, !appInBackground, !reconnecting, !cloudConnectInFlight, remoteAddress == nil else { return }
        Task { @MainActor [weak self] in
            guard let self, !ShotTour.on, self.phase == .playing, self.autoRemote, !self.remoteOfflineManual, self.remoteAddress == nil else { return }
            _ = await self.findComputerNow()
        }
    }

    func autoConnect() {
        ensureCloudConnectedNow()
    }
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
    @Published var herald: Herald?
    private var heraldQueue: [Herald] = []
    private var heraldTask: Task<Void, Never>? { didSet { lifecycle.setHeraldTask(heraldTask) } }
    /// Bumped whenever a different world is opened, so the map view rebuilds.
    @Published private(set) var worldID = UUID() {
        didSet {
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
            Task { [weak self] in
                guard let self else { return }
                await self.refreshCustom()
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
    @Published var checkpoints: [WorldCheckpoint] = []
    @Published var legacyCheckpoints: [WorldCheckpoint] = []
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
    @Published var legendSpotlightColor: String? = nil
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
    private var loop: Task<Void, Never>? { didSet { lifecycle.setLoop(loop) } }
    private var loopToken: UUID?
    var advanceOwnership = AdvanceOwnership()
    var nativeRevision: UInt64 = 0
    private var singleStep: (world: Int, task: Task<Void, Never>)?
    var onAdvanceApplied: (@MainActor (Int) -> Void)?
    private var lastSavedDay = 0
    private var lastSaveTime = Date()
    private var lastMapUpdate: CFTimeInterval = 0
    /// v38.0.2：追踪已提交至渲染层的各州归属数组，使 `TerritoryDelta` 零拷贝快路径不会因未覆写 `controller.world` 而重复发包。
    private var lastSubmittedOwners: [Int] = []
    private var pendingLabels: [WorldMeta.LabelBox]?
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
    @Published private(set) var previewInputsRevision: Int = 0
    private var previewInputsTier: MapResolutionTier = .standard20K
    private var previewMeshes = WorldSetupMeshSelection()

    /// v17.1.1：使「标准架空」预览网格始终与 `NativeHost.selectedResolutionTier`（20K / 60K / 120K）100% 一致，
    /// 彻底修复已装热更包（默认 60K）时预览图用 20K 生成导致进图大陆完全不符的严重错位！
    func refreshPreviewInputsForActiveTier() {
        guard let url = Bundle.main.url(forResource: "World", withExtension: nil) else { return }
        let wanted = NativeHost.selectedResolutionTier
        guard let request = previewMeshes.request(wanted, loaded: previewInputs == nil ? nil : previewInputsTier) else { return }
        let hotRoot = HotPackManager.rootURL
        Task { [weak self] in
            let loaded = try? await Task.detached(priority: .userInitiated) {
                try MeshCatalog.loadPreviewInputs(tier: wanted, hotPackRoot: hotRoot, bundleWorldURL: url)
            }.value
            guard let self, self.previewMeshes.finish(request, current: NativeHost.selectedResolutionTier,
                                                       actual: loaded?.actualTier), let loaded else { return }
            self.previewInputs = loaded.inputs
            self.previewInputsTier = loaded.actualTier
            self.previewInputsRevision &+= 1
        }
    }
    /// 自绘地图: the open map editor and the world options chosen for it.
    @Published private(set) var editor: MapEditor?
    private var editorOptions = NewWorld()

    /// 统一原子切换世界：先推进 `controller.activeWorldID` 并静默/清理旧地图重型瞬态资源，再发布新 `map` 与 `worldID`，
    /// 彻底杜绝切换瞬间 `flushSync()` / `scheduleSync()` 将新世界状态喂给濒死旧渲染器。
    @discardableResult
    private func switchWorld(to nextMap: WorldMap) -> UUID {
        let nextID = UUID()
        controller.prepareForWorldSwitch(to: nextID)
        armyRoutes = VisibleRouteCache()
        fleetRoutes = VisibleRouteCache()
        clearLanes()
        map = nextMap
        worldID = nextID
        return nextID
    }

    /// Opens the map editor on a template terrain (drawn over, or replaced by open sea).
    func openEditor(_ options: NewWorld) {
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
        pause()
        worldEpoch &+= 1
        state = nil; lastSubmittedOwners.removeAll(keepingCapacity: true); controller.world = nil; controller.armies = []; controller.effects = MapEffects(); controller.viewFills = nil; controller.viewLabels = nil
        controller.activeHistoricalRegion = ""
        editorOptions = options
        let seed = options.seed.isEmpty ? String(UInt32.random(in: 0...UInt32.max)) : options.seed
        // v38.7.3：零主线程地形阻塞开窗——先以极轻量占位底图进入编辑器，再离主线程生成地形/水系与空间桶；
        // 若由历史剧本唤起（调用方紧接着 `applyHistoricalScenario`），直接跳过多余的随机高程生成。
        let placeholderHeights = [UInt8](repeating: 6, count: activeInputs.grid.points.count)
        let ed = MapEditor(inputs: activeInputs, heights: placeholderHeights, seed: seed, template: options.template, controller: controller, deferInitialRecompute: true)
        ed.nations = min(ed.maxNations, options.nations)
        ed.provinces = min(ed.maxProvinces, options.provinceCount)
        if options.historicalScenario == nil {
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
            await rise(epoch)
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

    func launchHistoricalScenarioAfterSheetDismiss(_ scenario: HistoricalScenario, preview: UIImage? = nil) {
        guard !launchStore.launchInFlight else { return }
        launchTask?.cancel()
        launchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 240_000_000)
            guard let self, !Task.isCancelled else { return }
            self.launchHistoricalScenario(scenario, preview: preview)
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

    func launchHistoricalScenario(_ scenario: HistoricalScenario, preview: UIImage? = nil) {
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
            await self?.generateHistorical(scenario, preview: preview)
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
        publishGeneration &+= 1
        publishPending = false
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
        guard let world = map else { return nil }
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
            eraName: era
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
        let cacheKey = HistoricalThumbnailCache.cacheKey(for: sc)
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
        if resolvedPreview == nil, let inputs = previewInputs, let previewID = launchingBackdrop?.previewID {
            Task { @MainActor [weak self] in
                let img = await Task.detached(priority: .userInitiated) {
                    HistoricalThumbnailCache.renderScenario(sc, inputs: inputs)
                }.value
                guard let self, let img else { return }
                HistoricalThumbnailCache.shared.store(img, for: cacheKey)
                if self.phase == .founding, !self.launchStore.revealStarted, let cur = self.launchingBackdrop, cur.previewID == previewID, cur.image == nil {
                    self.launchingBackdrop?.image = img
                }
            }
        }
    }

    /// 一键开局历史剧本或创意工坊地图（v19.0.0 严格尊重剧本自身州郡规模，不再按全局区间硬截断）。
    func generateHistorical(_ scenario: HistoricalScenario, preview: UIImage? = nil) async {
        var nw = NewWorld()
        nw.historicalScenario = scenario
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
        controller.troopBarColors = [:]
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
                .filter { $0.scenarioIds.contains(sc.id) }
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
        let scenarioCacheKey: String? = {
            guard options.seed.isEmpty, let sc = options.historicalScenario else { return nil }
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
            do {
                if let cacheKey = scenarioCacheKey,
                   let cachedData = await Task.detached(priority: .userInitiated, operation: { ScenarioSnapshotCache.load(key: cacheKey) }).value {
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
                    MapLabelsView.clearImages()
                    BundleArt.clearCache()
                    InkPlayerHostView.clearCache()
                    MapRenderer.prepared = loaded.2
                    mountBefore = controller.mapMountToken
                    state = nil; controller.world = nil; controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]; controller.effects = MapEffects(); controller.seaPorts = []
                    controller.reveal = openingReveal
                    switchWorld(to: loaded.0)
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
                    CrashBreadcrumb.mark("gen.decoded")
                    if let layers = loaded.layers { MapRenderer.prepared = layers }
                    mountBefore = controller.mapMountToken
                    state = nil; controller.world = nil; controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]; controller.effects = MapEffects(); controller.seaPorts = []
                    controller.reveal = openingReveal
                    switchWorld(to: loaded.world)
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
            let shouldCacheSnapshot = !ShotTour.on && !loadedFromScenarioCache && scenarioCacheKey != nil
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
                    let actualMeshTag = world.cellCount >= 90_000 ? "120K 史诗" : (world.cellCount >= 40_000 ? "60K 高精" : "20K 标准")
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
            await rise(epoch)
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
                if let snapData = await self.native.save() {
                    guard self.worldEpoch == epoch, self.phase == .playing else { return }
                    if shouldCacheSnapshot, let key = scenarioCacheKey,
                       (self.state?.day ?? openingDay) == openingDay,
                       !ScenarioSnapshotCache.exists(key: key) {
                        ScenarioSnapshotCache.storeAsync(key: key, rawSaveData: snapData)
                    }
                    let dayNow = self.state?.day ?? 0
                    guard let info = self.currentCard(),
                          await self.commitCurrent(snapData, card: info, ticket: WorldSaveStore.nextTicket()) else { return }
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
    private func rise(_ epoch: Int) async {
        guard epoch == worldEpoch, !Task.isCancelled,
              let presentation = launchStore.ceremony.begin(reduceMotion: UIAccessibility.isReduceMotionEnabled) else { return }
        launchStore.mode = .revealing
        controller.interactive = false
        if !ShotTour.on {
            switch presentation {
            case .skipped, .dissolve:
                // 同步显出真实地图。宿主只淡出一层底纸，不移动相机。
                controller.reveal = 1
                try? await Task.sleep(nanoseconds: UInt64(LaunchCeremony.reducedFade * 1_000_000_000))
            case .unfold:
                await playReveal(duration: LaunchCeremony.duration, push: controller.play.introCamera,
                                 while: { self.worldEpoch == epoch })
            }
            return
        }
        controller.reveal = 0
        if ShotTour.capturingScenario { controller.reveal = 1; return }
        // CI waits on these frames: the clock is pinned to each stage in turn while its shot is taken.
        let shots: [(at: Float, name: String)] = [(0.03, "02-founding"), (0.19, "02a-sea"), (0.42, "02b-rise"), (0.60, "02c-ink"), (0.75, "02d-states"), (0.90, "02e-borders")]
        for shot in shots {
            guard worldEpoch == epoch, !Task.isCancelled else { return }
            controller.reveal = shot.at
            await Task.yield()
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard worldEpoch == epoch, !Task.isCancelled else { return }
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

    @Published var palaceRecovery = PalaceRecovery.initial {
        didSet {
            if oldValue.busy != palaceRecovery.busy {
                UserDefaults.standard.set(palaceRecovery.busy, forKey: PalaceRecovery.key)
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
                controller.troopBarColors = [:]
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

    private func open(_ text: String) async throws -> WorldMap {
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
    private func reveal(_ world: WorldMap, mountBefore: Int, visit: PalaceVisit?) async throws {
        let epoch = worldEpoch
        controller.interactive = false
        controller.reveal = openingReveal
        try await waitForMapMount(after: mountBefore)
        try checkWorld(epoch)
        try Task.checkCancellation()
        restoreVisit(visit, in: world)
        await rise(epoch)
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
            save()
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
        controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]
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
    func togglePlay() { playing ? pause() : play() }
    private func owns(_ ticket: AdvanceOwnership.Ticket) -> Bool {
        phase == .playing && advanceOwnership.owns(ticket, world: worldEpoch)
    }
    private func requestStep(days: Int, ticket: AdvanceOwnership.Ticket, revision: UInt64) -> Task<NativeHost.Step?, Never> {
        Task { [weak self] in
            guard let self, self.owns(ticket), self.playing else { return nil }
            return await self.native.step(days: days, revision: revision, producer: ticket.producer)
        }
    }
    func play() {
        if let pending = pendingHistoricalModal {
            if pending.resolved == true {
                pendingHistoricalModal = nil
                eventModalMinimized = false
                controller.modalOpen = false
            } else {
                restoreHistoricalEventModal()
                notice = "请先批阅当前历史事件后再继续推演"
                return
            }
        }
        if replayActive || replayReturnPoint != nil {
            notice = "正在山河回放中，请先退出回放再继续推演"
            return
        }
        guard state != nil, phase == .playing else { return }
        if playing && loop != nil { return }
        if loop != nil {
            loop?.cancel()
            loop = nil
            loopToken = nil
        }
        if !pageOpen {
            controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
        }
        controller.wakeForPlay(clearModal: pendingHistoricalModal == nil)
        let epoch = worldEpoch
        let manual = singleStep?.world == worldEpoch ? singleStep?.task : nil
        let token = UUID()
        loopToken = token
        playing = true
        loop = Task { [weak self] in
            defer {
                if let self, self.loopToken == token {
                    self.loopToken = nil
                    self.loop = nil
                    self.playing = false
                    self.controller.highSpeed = false
                    self.controller.simDaysPerSecond = 0
                }
            }
            if let manual { await manual.value }
            guard let self, !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
            if self.remoteAddress == nil {
                await self.native.clearStaleRemoteFlagsForLocalPlay()
            }
            let startupRevision = await self.native.currentRevision
            guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
            self.nativeRevision = startupRevision
            if self.remoteAddress != nil, await self.native.isRemoteStreamReady {
                let pushReady = await self.native.serverSupportsPush
                guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
                self.remotePushActive = pushReady
                await self.syncRemoteStream(resetEpoch: true)
            } else {
                self.remotePushActive = false
            }
            // v31.0.0：在任意 await 之后、认领 advanceOwnership.begin 之前再次强制验权，
            // 杜绝已取消的旧 play() 协程在恢复瞬间抢占 producer 票据，误杀随后发起的 stepOnce() 单步回包！
            guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
            var revision = self.nativeRevision
            var ticket = self.advanceOwnership.begin(world: epoch)
            var nilRetries = 0
            var pushTimeouts = 0
            var stagnantSteps = 0
            var ahead: Task<NativeHost.Step?, Never>?
            // Drain a real accepted tail, but never let a previous loop overwrite a resumed world.
            defer {
                if let ahead {
                    let tailTicket = ticket
                    Task { if let data = await ahead.value, self.owns(tailTicket) { try? await self.apply(step: data, ticket: tailTicket) } }
                }
            }
            while !Task.isCancelled {
                guard self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
                if let pending = self.pendingHistoricalModal, pending.resolved != true { return }
                if !self.owns(ticket) || self.nativeRevision != revision {
                    revision = self.nativeRevision
                    ticket = self.advanceOwnership.begin(world: epoch)
                    ahead = nil
                }
                let started = Date()
                var canPush = false
                if self.remoteAddress != nil {
                    let ready = await self.native.isRemoteStreamReady
                    if ready {
                        canPush = self.remotePushActive ? true : await self.native.serverSupportsPush
                    }
                }
                if canPush {
                    ahead = nil
                    if !self.remotePushActive {
                        self.remotePushActive = true
                        await self.syncRemoteStream(resetEpoch: true)
                    }
                    let p = self.streamParams()
                    self.lastDays = p.days
                    if let pushed = await self.native.streamBuffer.nextFrame(timeoutSeconds: 2.0) {
                        nilRetries = 0
                        pushTimeouts = 0
                        guard self.owns(ticket) else { continue }
                        let stats = self.native.streamBuffer.stats()
                        let telemetryNow = CACurrentMediaTime()
                        if stats.frameKB.isFinite && stats.frameKB > 0 && !self.controller.isInteracting && (telemetryNow - self.lastTelemetryPublishAt >= 1.0) {
                            self.lastTelemetryPublishAt = telemetryNow
                            if abs((self.remoteFrameKB ?? 0) - stats.frameKB) >= 0.05 { self.remoteFrameKB = stats.frameKB }
                            if let live = self.native.liveRTTMs, self.remoteRTTMs != live { self.remoteRTTMs = live }
                        }
                        do {
                            let packet = NativeHost.StepPacket(
                                result: .success(pushed),
                                lost: false,
                                isRemote: true,
                                serverSupportsLZ4: true,
                                rttMs: self.native.liveRTTMs
                            )
                            try await self.apply(step: packet, ticket: ticket)
                        } catch {
                            if self.owns(ticket) { self.failure = error.localizedDescription; self.pause() }; return
                        }
                        guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                        let spent = Date().timeIntervalSince(started)
                        let basePeriod = Double(p.intervalMs) / 1000.0
                        let scale: Double = stats.buffered >= 4 ? 0.76 : (stats.buffered == 3 ? 0.86 : (stats.buffered == 2 ? 0.96 : (stats.buffered == 1 ? 1.03 : 0.0)))
                        let targetPeriod = basePeriod * scale
                        let rest = max(0.0, targetPeriod - spent)
                        if rest > 0.003 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) }
                        else { await Task.yield() }
                        continue
                    } else {
                        guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                        if await self.native.lost { self.remoteLost(); return }
                        if let snapData = await self.native.state(), let snapState = await Self.decode(GameState.self, from: snapData) {
                            if let pendingEv = snapState.pendingHistoricalEvent, pendingEv.resolved == true {
                                _ = await self.native.resolveHistoricalEvent(eventId: pendingEv.id, choiceIndex: 0)
                            }
                            self.apply(snapState)
                            if self.pendingHistoricalModal != nil && self.pendingHistoricalModal?.resolved != true { return }
                        }
                        var stillPush = false
                        if self.remoteAddress != nil, await self.native.isRemoteStreamReady {
                            stillPush = await self.native.serverSupportsPush
                        }
                        if stillPush {
                            pushTimeouts += 1
                            if pushTimeouts >= 2 {
                                await self.native.detachRemoteForLocalFallback()
                                self.remotePushActive = false
                                self.remoteAddress = nil
                                self.remoteTransport = ""
                                self.remoteRTTMs = nil
                                self.remoteConnectionDetail = "已无缝转入本机 Apple Silicon 0ms 引擎"
                                self.notice = "云服响应超时，已自动无缝切回本机高速推演"
                                pushTimeouts = 0
                                continue
                            }
                            await self.syncRemoteStream(resetEpoch: true)
                            guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                            if await self.native.lost { self.remoteLost(); return }
                            try? await Task.sleep(nanoseconds: 25_000_000)
                            continue
                        }
                        self.remotePushActive = false
                    }
                } else if self.remotePushActive {
                    self.remotePushActive = false
                }

                let far = self.remoteAddress.map { $0.contains("云端") || $0.contains("配对码") } ?? false
                let wanted = [1: 1, 2: 1, 4: 2, 8: 4, 16: 8, 32: 16, 64: 32][self.speed] ?? 1
                let stepTime = [1: 0.160, 2: 0.085, 4: 0.070, 8: 0.056, 16: 0.046, 32: 0.040, 64: 0.036][self.speed] ?? 0.160
                let isRemoteNow = self.remoteAddress != nil
                let effectiveDuty = (self.speed >= 16 && !Energy.hot) ? max(Energy.duty, 0.90) : Energy.duty
                let affordable = isRemoteNow ? wanted : max(1, Int((max(0.060, stepTime) * effectiveDuty / max(0.0008, self.dayCost)).rounded(.down)))
                let pace = min(wanted, affordable)
                let days = far ? min(48, pace * 2) : pace
                self.lastDays = days
                let dayBeforeStep = self.state?.day ?? -1
                do {
                    let activeAhead = ahead ?? self.requestStep(days: days, ticket: ticket, revision: revision)
                    ahead = activeAhead
                    guard let data = await activeAhead.value else {
                        ahead = nil
                        nilRetries += 1
                        if nilRetries <= 6, !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch {
                            let latestRev = await self.native.currentRevision
                            guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
                            self.nativeRevision = latestRev
                            revision = latestRev
                            ticket = self.advanceOwnership.begin(world: epoch)
                            try? await Task.sleep(nanoseconds: 35_000_000)
                            continue
                        }
                        self.notice = "推演通道已重同步，请再次轻触开始"
                        return
                    }
                    nilRetries = 0
                    ahead = nil
                    guard self.owns(ticket) else { continue }
                    if !Task.isCancelled, self.playing { ahead = self.requestStep(days: days, ticket: ticket, revision: revision) }
                    try await self.apply(step: data, ticket: ticket)
                }
                catch { if self.owns(ticket) { self.failure = error.localizedDescription; self.pause() }; return }
                guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                let dayAfterStep = self.state?.day ?? -1
                if dayAfterStep == dayBeforeStep {
                    stagnantSteps += 1
                    if stagnantSteps >= 2 {
                        stagnantSteps = 0
                        ahead = nil
                        if let snapData = await self.native.state(), let snap = await Self.decode(GameState.self, from: snapData) {
                            if let hidden = snap.pendingHistoricalEvent {
                                self.recentlyResolvedEventIds.removeValue(forKey: hidden.id)
                                if hidden.resolved == true {
                                    _ = await self.native.resolveHistoricalEvent(eventId: hidden.id, choiceIndex: 0)
                                    continue
                                } else {
                                    self.apply(snap)
                                    return
                                }
                            }
                        }
                    }
                } else {
                    stagnantSteps = 0
                }
                let spent = Date().timeIntervalSince(started)
                if !far { self.dayCost = self.dayCost * 0.7 + min(spent / Double(max(1, days)), self.dayCost * 2.5) * 0.3 }
                let thermalPenalty = (far || isRemoteNow) ? 0.0 : min(0.055, spent * max(0.0, 1.0 / max(0.25, Energy.duty) - 1.0))
                let rest = max(stepTime - spent, thermalPenalty)
                if rest > 0.003 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) } else { await Task.yield() }
            }
        }
    }
    func pause(saving: Bool = true, fetchFullState: Bool = true) {
        let was = playing
        loopToken = nil
        loop?.cancel()
        loop = nil
        playing = false
        controller.highSpeed = false
        controller.simDaysPerSecond = 0
        let wasRemote = remoteAddress != nil
        if wasRemote && !appInBackground {
            Task { [weak self] in
                guard let self else { return }
                await self.syncRemoteStream(resetEpoch: true)
                // 仅在普通手动暂停时拉回全量状态；历史事件弹窗轻量暂停跳过全量下载，彻底消除弹出卡顿！
                if fetchFullState, let data = await self.native.state(), let full = await Self.decode(GameState.self, from: data), !self.playing, !self.appInBackground {
                    self.apply(full)
                }
            }
        }
        if was, saving, let s = state { apply(s) }
        // v14.0.0：云端或断链重连期间绝不以本机旧态覆写本地磁盘存档！
        if !wasRemote && !remoteReconnecting && !reconnecting, saving, was, let day = state?.day { save(); lastSavedDay = day }
    }
    func cycleSpeed() {
        speed = speed == 1 ? 2 : speed == 2 ? 4 : speed == 4 ? 8 : speed == 8 ? 16 : speed == 16 ? 32 : speed == 32 ? 64 : 1
        controller.highSpeed = playing && speed >= 4
    }
    func stepOnce() {
        guard !replayActive, !playing, phase == .playing, state != nil else { return }
        let ticket = advanceOwnership.begin(world: worldEpoch), revision = nativeRevision
        let previous = singleStep?.world == worldEpoch ? singleStep?.task : nil
        let task = Task { [weak self] in
            if let previous { await previous.value }
            guard let self, self.phase == .playing, self.worldEpoch == ticket.world else { return }
            if let data = await self.native.step(days: 1, revision: revision, producer: ticket.producer), self.owns(ticket) {
                do { try await self.apply(step: data, ticket: ticket) }
                catch { if self.owns(ticket) { self.failure = error.localizedDescription } }
            }
        }
        singleStep = (worldEpoch, task)
    }

    /// The web engine's world goes to the Swift engine, which runs it from now on.
    private func handOver(applyNewWorldRules: Bool = false, rebelMode: String? = nil) async throws {
        let epoch = worldEpoch
        let webHost = ensureLegacyEngine()
        await Task.yield()
        let text = try await webHost.call("nativeWorld()", timeout: 90)
        try checkWorld(epoch)
        let opened = try await native.open(Data(text.utf8), world: epoch, requirePlayableMap: false)
        try checkWorld(epoch)
        nativeRevision = opened.revision
        try await finishHandOver(epoch, applyNewWorldRules: applyNewWorldRules, rebelMode: rebelMode)
    }
    /// 交接的后半段（网页世界交给 Swift 之后，或 Swift 建好之后）：云端调校、本作规则与 Swift 引擎的首个状态。
    private func finishHandOver(_ epoch: Int, applyNewWorldRules: Bool, rebelMode: String? = nil) async throws {
        await applyCloud()
        try checkWorld(epoch)
        await native.enableAppRules()
        try checkWorld(epoch)
        if applyNewWorldRules { try await applyNewWorldWarRules(epoch) }
        if let rebelMode, !rebelMode.isEmpty {
            _ = await native.setRebelMode(rebelMode)
            try checkWorld(epoch)
        }
        // The Swift engine's own first state (its army points, the arms by culture) replaces the web
        // engine's at once: otherwise the first step after 开始 slid every army from the web's
        // points to the engine's, a burst of "teleport" walks before the game began.
        if let data = await native.state(), let next = await Self.decode(GameState.self, from: data) {
            try checkWorld(epoch)
            controller.snapArmies = true
            state = nil   // no heralds for the web state's wars and events read again
            apply(next)
        }
    }

    /// Measured seconds one simulated day costs (step and apply), smoothed; the pace follows it.
    private var dayCost: Double = 0.03
    /// Days in the last step and the main-thread cost of applying it (for the metrics overlay).
    private var lastDays = 1, applyCost: Double = 0
    /// Colour views refresh at most this often while playing (each refresh queues on the engine).
    private var lastViewRefresh: CFTimeInterval = 0
    /// Smoothed time between two applied steps while playing; army icons glide over it.
    private var stepInterval: Double = 0.095
    private var lastApplied: CFTimeInterval?
    private func apply(step: NativeHost.Step, ticket: AdvanceOwnership.Ticket) async throws {
        // v11.0.0 零 await 流水线：状态元信息随 StepPacket 一次性携带，不再发 3 次 `await native.*` 抢占串行 actor 锁死 `ahead` 预取！
        guard owns(ticket) else { return }
        if step.lost { remoteLost(); return }
        let isRemote = step.isRemote
        let lz4Slim = step.serverSupportsLZ4
        let next = try step.result.get()
        guard owns(ticket) else { return }
        // 严格单调日序守卫：推演运行中若收到任何迟到/乱序旧帧，立即静默丢弃，绝不拉回军队或扰动插值节拍！
        if playing, let cur = state, next.day < cur.day { return }
        if remoteAddress != nil, !isRemote, !step.syncingToRemote { remoteAddress = nil; remoteTransport = ""; remoteRTTMs = nil }
        let now = CACurrentMediaTime()
        if isRemote, !controller.isInteracting, now - lastTelemetryPublishAt >= 1.0 {
            lastTelemetryPublishAt = now
            if let live = native.liveRTTMs ?? step.rttMs, remoteRTTMs != live { remoteRTTMs = live }
        }
        if playing, let last = lastApplied {
            let dt = now - last
            if dt.isFinite && dt > 0.005 && dt < 0.85 {
                let nextStep = stepInterval * 0.78 + dt * 0.22
                if nextStep.isFinite { stepInterval = nextStep }
            }
        }
        lastApplied = playing ? now : nil
        controller.highSpeed = playing && speed >= 4
        controller.tween = playing ? min(0.45, max(0.055, stepInterval * 1.12)) : 0.22
        let dayRate = playing ? Double(max(1, lastDays)) / max(0.025, stepInterval) : 0.0
        controller.simDaysPerSecond = dayRate.isFinite ? min(180.0, max(0.0, dayRate)) : 0.0
        let applying = CACurrentMediaTime()
        apply(next, fromSlimStream: isRemote && (remotePushActive || lz4Slim))
        onAdvanceApplied?(next.day)
        let applyElapsed = CACurrentMediaTime() - applying
        applyCost = applyCost * 0.7 + applyElapsed * 0.3
        PerfLog.stages.record(.apply, ms: applyElapsed * 1000)
        if controller.showMetrics {
            let kbTag = (isRemote && (remoteFrameKB ?? 0) > 0) ? String(format: " · %.1fKB/帧", remoteFrameKB ?? 0) : ""
            let netTag = isRemote ? " · \(remoteTransport.isEmpty ? "在线" : remoteTransport) \(remoteRTTMs.map { "\($0)ms" } ?? "")\(kbTag)" : ""
            controller.simText = String(format: "  推演 %.1f ms/日 · 每步 %d 日 · 界面 %.1f ms%@  ", dayCost * 1000, lastDays, applyCost * 1000, netTag)
        }
        // 本机推演按设定间隔自动存档；远程连接时由电脑/云服务器在服务端每 60 秒静默落盘热备，
        // 彻底杜绝旧版每 30 秒把 5–15 MB 全量存档拉回手机导致的周期性卡顿与断流！
        if remoteAddress == nil {
            let interval = Double(controller.play.autosave)
            if interval > 0, next.day != lastSavedDay, Date().timeIntervalSince(lastSaveTime) >= interval { save(); lastSavedDay = next.day; lastSaveTime = Date() }
        }
    }

    /// 战况飘字: each province's battle losses this step (and fleets' hull lost at sea) float up over the
    /// map, so a fight reads at a glance. Ten at most a step, the biggest first.
    private func battleHits(_ a: GameState, _ b: GameState) {
        guard controller.onHits != nil, controller.reveal >= 1, controller.play.showArmies,
              controller.play.showBattleFloats, !controller.sheetOpen else { return }
        var before: [String: Int]?
        var byProvince = [Int: (x: Float, y: Float, n: Int, loss: Int)]()
        for (i, x) in b.armies.enumerated() where x.province >= 0 && x.x.isFinite && x.y.isFinite {
            guard x.status == "fighting" || x.status == "retreating" else { continue }
            let prior: Int?
            if i < a.armies.count && a.armies[i].id == x.id {
                prior = a.armies[i].troops
            } else {
                if before == nil {
                    var lookup = [String: Int](minimumCapacity: a.armies.count)
                    for old in a.armies { lookup[old.id] = old.troops }
                    before = lookup
                }
                prior = before?[x.id]
            }
            guard let t = prior, t > x.troops else { continue }
            var e = byProvince[x.province] ?? (0, 0, 0, 0)
            e.x += x.x; e.y += x.y; e.n += 1; e.loss += t - x.troops
            byProvince[x.province] = e
        }
        var hits = byProvince.values.filter { $0.loss >= 20 && $0.n > 0 }.sorted { $0.loss > $1.loss }.prefix(8)
            .map { (x: $0.x / Float($0.n), y: $0.y / Float($0.n), text: "−" + Names.wan($0.loss), naval: false) }
        var hull = [String: (hull: Double, crew: Int, ships: Int)]()
        for f in a.fleets ?? [] { hull[f.id] = (f.hull, f.crew, f.ships) }
        for f in (b.fleets ?? []) where f.x.isFinite && f.y.isFinite {
            guard let old = hull[f.id] else { continue }
            let rawDrop = (old.hull - f.hull) * 100
            guard rawDrop.isFinite else { continue }
            let hullDrop = Int(min(100, max(-100, rawDrop.rounded())))
            let crewDrop = old.crew - f.crew
            guard hullDrop >= 2 || crewDrop >= 15 else { continue }
            if hits.count >= 10 { break }
            let text = hullDrop >= 3 ? "−\(hullDrop)%舰体" : "−\(crewDrop)水兵"
            hits.append((x: f.x, y: f.y, text: text, naval: true))
        }
        if !hits.isEmpty { controller.onHits?(hits) }
    }
    private var mergeHistorySession: (world: UUID, epoch: Int)?

    func apply(_ rawNext: GameState, fromSlimStream: Bool = false) {
        if replayActive { return }
        let previous = state
        // 严格单调日序守卫：推演中绝不允许任何迟到的 ahead / state() / syncRemoteStream / handoff 旧帧把世界和军队拉回！
        // 仅在暂停态（读档/继续/回溯）或首帧（previous == nil）允许日期回退。
        if playing, let previous, rawNext.day < previous.day { return }
        // v11 精简流增量合并：服务端在未变化时将静态低频数组置 nil、重复事件置 []、疆域发 ownersDelta，客户端自动平滑还原。
        var next = rawNext
        // Local fast steps and remote deltas both omit unchanged transfer history.
        // Never carry it across a reload, world switch, explicit empty list or rewind.
        if let previous, let session = mergeHistorySession, session.world == worldID,
           session.epoch == worldEpoch, next.day >= previous.day, next.mergeHistory == nil {
            next.mergeHistory = previous.mergeHistory
            if next.mergeArchiveThroughDay == nil { next.mergeArchiveThroughDay = previous.mergeArchiveThroughDay }
        }
        if let previous, fromSlimStream || (remotePushActive && playing) {
            if next.owners.isEmpty {
                if let delta = next.ownersDelta, !previous.owners.isEmpty {
                    var rebuilt = previous.owners
                    var i = 0
                    while i + 1 < delta.count {
                        let idx = delta[i]
                        let owner = delta[i + 1]
                        if idx >= 0 && idx < rebuilt.count { rebuilt[idx] = owner }
                        i += 2
                    }
                    next.owners = rebuilt
                } else if !previous.owners.isEmpty {
                    next.owners = previous.owners
                }
            }
            if next.nations.isEmpty && !previous.nations.isEmpty { next.nations = previous.nations }
            if next.fleets == nil && next.fleetDeltaMode != true { next.fleets = previous.fleets }
            if next.ports == nil { next.ports = previous.ports }
            if next.forts == nil { next.forts = previous.forts }
            if next.holy == nil { next.holy = previous.holy }
            if next.wonders == nil { next.wonders = previous.wonders }
            if next.ruins == nil { next.ruins = previous.ruins }
            if next.yards == nil { next.yards = previous.yards }
            if next.events.isEmpty && !previous.events.isEmpty { next.events = previous.events }
            next.resolveUnitUpdates(from: previous)
        }
        // v11.0.0：本机推演完全跳过 streamBuffer 基线拷贝；远程主动推流时严禁反向覆写后台解码队列基线！
        if remoteAddress != nil && !fromSlimStream && !remotePushActive {
            if !next.owners.isEmpty { native.streamBuffer.seedBaselineOwners(next.owners) }
            native.streamBuffer.seedBaselineArmies(next.armies)
        }
        native.noteDisplayedDay(next.day)
        // v11.0.0 关键性能修复：仅值变化时写入 @Published activeHistoricalRoute，根除每步 15–30Hz 无效全屏 SwiftUI diff 击穿节流与滑屏保护！
        if let hr = next.historicalRoute, !hr.isEmpty, activeHistoricalRoute != hr {
            activeHistoricalRoute = hr
        }
        var openedModalThisFrame = false
        if let modal = next.pendingHistoricalEvent {
            // v15.0.0：若该事件刚刚被玩家点完（云端在途缓冲帧尚未冲刷完），直接忽略，绝不反复重弹！
            let justResolved = recentlyResolvedEventIds[modal.id].map { Date().timeIntervalSince($0) < 6.5 } ?? false
            if !justResolved && pendingHistoricalModal?.id != modal.id {
                // v24.0.0 根治「游戏过程中频繁自动暂停」：
                // 1) 未批阅的多分支重大抉择（resolved != true）必须弹窗停表等待玩家亲手拍板；
                // 2) 已自动结算的历史快报/演义新闻（resolved == true）默认以顶部非阻塞快报横幅呈现并后台自动确认，绝不打断推演！（仅当玩家主动开启「大事暂停」`controller.play.pauseOnNews` 时才停表）。
                let isResolvedNews = (modal.resolved == true)
                let pauseForResolvedNews = controller.play.pauseOnNews && !UserDefaults.standard.bool(forKey: "events.expressBanner")
                if isResolvedNews && !pauseForResolvedNews && (!ShotTour.on || ShotTour.capturingScenario) {
                    recentlyResolvedEventIds[modal.id] = Date()
                    expressEventToast = modal
                    expressEventTask?.cancel()
                    expressEventTask = Task { @MainActor [weak self] in
                        guard let self else { return }
                        var res = await self.native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: 0)
                        if !res.ok {
                            try? await Task.sleep(nanoseconds: 240_000_000)
                            guard !Task.isCancelled else { return }
                            res = await self.native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: 0)
                        }
                        guard !Task.isCancelled else { return }
                        if let data = res.state, let resolved = await Self.decode(GameState.self, from: data),
                           !Task.isCancelled, !self.playing, self.pendingHistoricalModal == nil || self.pendingHistoricalModal?.id == modal.id {
                            self.apply(resolved)
                        }
                        try? await Task.sleep(nanoseconds: 4_800_000_000)
                        guard !Task.isCancelled else { return }
                        if self.expressEventToast?.id == modal.id { self.expressEventToast = nil }
                    }
                } else {
                    openedModalThisFrame = true
                    wasPlayingBeforeModal = playing
                    if playing && !ShotTour.on { pause(saving: false, fetchFullState: false) }
                    // v38.0.1 防误触与微操保护：
                    // 1) 若玩家正在拖屏、框选或微操调兵，默认先收入顶部「待批奏折」折叠条并停表，绝不暴力砸脸打断手势；
                    // 2) 若刚批阅完上一条事件不足 0.45 秒，缓冲 0.45 秒后再展开新弹窗，配合弹窗内 0.65 秒保护窗彻底根治连点误选！
                    let playerBusyMicro = !ShotTour.on && (
                        controller.isInteracting
                        || controller.boxSelecting
                        || controller.marchingArmy != nil
                        || controller.marchingFleet != nil
                    )
                    let sinceLastResolve = CACurrentMediaTime() - lastEventResolvedAt
                    deferredEventPresentTask?.cancel()
                    deferredEventPresentTask = nil
                    if playerBusyMicro {
                        eventModalMinimized = true
                        controller.modalOpen = false
                        pendingHistoricalModal = modal
                        GameFeel.shared.newsTap()
                    } else if !ShotTour.on && lastEventResolvedAt > 0 && sinceLastResolve < 0.45 {
                        eventModalMinimized = true
                        controller.modalOpen = false
                        pendingHistoricalModal = modal
                        let waitNs = UInt64(max(0.08, 0.45 - sinceLastResolve) * 1_000_000_000)
                        deferredEventPresentTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: waitNs)
                            guard !Task.isCancelled, let self, self.pendingHistoricalModal?.id == modal.id else { return }
                            self.eventModalMinimized = false
                            self.controller.modalOpen = true
                            GameFeel.shared.scrollOpen()
                        }
                    } else {
                        eventModalMinimized = false
                        controller.modalOpen = true
                        pendingHistoricalModal = modal
                        if !ShotTour.on { GameFeel.shared.scrollOpen() }
                    }
                }
            }
        } else if next.pendingHistoricalEvent == nil && pendingHistoricalModal != nil {
            // 若云端或引擎已自动收起该号外事件，同步解除本地弹窗遮罩，绝不遗留死模态
            if pendingHistoricalModal?.resolved == true, !eventReader.isReading {
                pendingHistoricalModal = nil
                eventModalMinimized = false
                controller.modalOpen = false
            }
        }
        mergeHistorySession = (worldID, worldEpoch)
        state = next
        // Keep the receipt selected, but never let a pending map tap target the replacement slot.
        if let index = controller.marchingArmy, let id = controller.selectedArmyId {
            let live = resolveArmy(id: id, fallback: index)?.index
            if live != index { controller.marchingArmy = live }
        }
        if let index = controller.marchingFleet, let id = controller.selectedFleetId {
            let live = resolveFleet(id: id, fallback: index)?.index
            if live != index { controller.marchingFleet = live }
        }
        // v12.0.0 根治事件弹出卡顿：事件模态刚弹出的这一帧直接让出主线程预算给弹窗动效，跳过同帧全图 WorldMap 深拷贝与 flushSync()！
        if openedModalThisFrame {
            return
        }
        if let nukeProv = next.lastNukeProvince, nukeProv >= 0,
           let nukeDay = next.lastNukeDay,
           (nukeDay > lastHandledNukeDay || (nukeDay == lastHandledNukeDay && nukeProv != lastHandledNukeProvince)) {
            lastHandledNukeDay = nukeDay
            lastHandledNukeProvince = nukeProv
            controller.nukeFlash = (id: UUID(), province: nukeProv)
            GameFeel.shared.cannon()
        }
        let dayOfYear = max(0, min(359, ((max(1, min(12, next.date.month)) - 1) * 30 + max(1, min(30, next.date.day)) - 1) % 360))
        controller.seasonPhase = Float(dayOfYear) / 360.0
        if let eraId = next.historicalEra, !eraId.isEmpty {
            if controller.activeHistoricalEra != eraId {
                controller.activeHistoricalEra = eraId
                GameFeel.shared.setHistoricalEra(eraId)
            }
        } else if !controller.activeHistoricalEra.isEmpty {
            controller.activeHistoricalEra = ""
            GameFeel.shared.setHistoricalEra("")
        }
        var newEvents: [GameState.Event] = []
        if let previous {
            newEvents = GameState.Event.additions(previous: previous.events, current: next.events)
            announce(previous, next, newEvents: newEvents)
            if let cur = herald, !ShotTour.on, !Self.isHeraldTimely(cur, state: next) {
                herald = nil
            }
            if playing { battleHits(previous, next) }
        }
        guard let currentWorld = controller.world ?? map else { return }
        // Install territory changes immediately for the conquest animation. Throttle label-only updates.
        if let labels = next.labels { pendingLabels = labels }
        let now = CACurrentMediaTime()
        let provinces = currentWorld.meta.provinces
        if lastSubmittedOwners.count != provinces.count {
            lastSubmittedOwners = provinces.map(\.nation)
        }
        let ownerChanged = next.owners.enumerated().contains { $0.offset < lastSubmittedOwners.count && lastSubmittedOwners[$0.offset] != $0.element }
        let labelsChanged: Bool = {
            guard let labels = pendingLabels else { return false }
            return currentWorld.meta.labels != labels
        }()
        // 推演期间疆域易主重绘保持丝滑灵敏（常规地图 0.18/0.32s；≥180 州大图 0.24/0.38s），
        // 且仅在 owners / labels / nation 元数据真实变化时才写回 controller.world，彻底消除无意义 WorldMap 拷贝！
        let hugeMap = provinces.count >= 180
        let gateSec: Double = hugeMap ? (speed < 4 ? 0.22 : (speed >= 16 ? 0.28 : 0.34)) : (speed < 4 ? 0.16 : (speed >= 16 ? 0.22 : 0.28))
        let ownerGate = (!playing || now - lastMapUpdate >= gateSec)
        let shouldApplyTerritory = (ownerChanged && ownerGate) || (labelsChanged && (!playing || now - lastMapUpdate >= 0.45))

        // States founded by rebellion or civil war, and renamed states, join the legend.
        let existingNations = currentWorld.meta.nations
        var legendChanged = false
        for (i, s) in next.nations.enumerated() {
            guard s.id != nil, let name = s.name, let color = s.color else { continue }
            let capital = s.capital ?? -1
            let polity = s.polity ?? ""
            if i < existingNations.count {
                let old = existingNations[i]
                if old.name != name || old.color != color || old.polity != polity || old.capital != capital {
                    legendChanged = true
                    break
                }
            } else {
                legendChanged = true
                break
            }
        }

        if shouldApplyTerritory || legendChanged {
            // v38.0.2 零整图拷贝快路径：当仅发生 ≤48 州局部易主且国名表/国名标注无变更时，
            // 直接走增量 `TerritoryDelta` 通道并跳过主线程整张 `WorldMap` CoW 拷贝！
            var deltaChanges: [(province: Int, owner: Int)] = []
            if ownerChanged && !legendChanged && !labelsChanged {
                deltaChanges.reserveCapacity(16)
                for (i, owner) in next.owners.enumerated() where i < lastSubmittedOwners.count && lastSubmittedOwners[i] != owner {
                    deltaChanges.append((i, owner))
                    if deltaChanges.count > 48 { break }
                }
            }
            if !deltaChanges.isEmpty && deltaChanges.count <= 48 && !legendChanged && !labelsChanged {
                lastMapUpdate = now
                for ch in deltaChanges where ch.province >= 0 && ch.province < lastSubmittedOwners.count {
                    lastSubmittedOwners[ch.province] = ch.owner
                }
                controller.enqueueTerritoryDelta(deltaChanges)
            } else {
                var world = currentWorld
                var changed = false
                if shouldApplyTerritory {
                    if ownerChanged {
                        for (i, owner) in next.owners.enumerated() where i < world.meta.provinces.count && (world.meta.provinces[i].nation != owner || (i < lastSubmittedOwners.count && lastSubmittedOwners[i] != owner)) {
                            world.meta.provinces[i].nation = owner
                            if i < lastSubmittedOwners.count { lastSubmittedOwners[i] = owner }
                            changed = true
                        }
                    }
                    if let labels = pendingLabels {
                        if world.meta.labels != labels { world.meta.labels = labels; changed = true }
                        pendingLabels = nil
                    }
                    if changed { lastMapUpdate = now }
                }
                if legendChanged {
                    for (i, s) in next.nations.enumerated() {
                        guard let id = s.id, let name = s.name, let color = s.color else { continue }
                        let entry = WorldMeta.Nation(id: id, name: name, color: color, line: s.line ?? color, capital: s.capital ?? -1, culture: s.culture ?? "", polity: s.polity ?? "", religion: s.religion ?? "")
                        if i < world.meta.nations.count {
                            let old = world.meta.nations[i]
                            if old.name != name || old.color != color || old.polity != entry.polity || old.capital != entry.capital {
                                world.meta.nations[i] = entry; changed = true
                            }
                        } else {
                            world.meta.nations.append(entry); changed = true
                        }
                    }
                    map?.meta.nations = world.meta.nations
                }
                if changed { controller.world = world }
            }
            refreshMaritimeOverlay(owners: next.owners, wars: next.wars, force: false)
            refreshStrategicFlows(force: false)
        } else if !labelsChanged {
            pendingLabels = nil
        }
        if previous == nil || previous?.wars.count != next.wars.count {
            refreshMaritimeOverlay(owners: next.owners, wars: next.wars, force: previous == nil)
            refreshStrategicFlows(force: previous == nil)
        }
        // v38.1.7：将实时合围断供军团坐标直传 GPU Instanced 红圈并更新隔离 Overlay Store
        var encircledPts = [SIMD2<Float>]()
        for a in next.armies where a.encircled == true && a.x.isFinite && a.y.isFinite {
            encircledPts.append(SIMD2<Float>(a.x, a.y))
            if encircledPts.count >= 32 { break }
        }
        if encircledPts != controller.encircledPoints {
            controller.encircledPoints = encircledPts
            controller.encircledRevision &+= 1
        }
        if mapOverlay.encircledArmyCount != encircledPts.count {
            mapOverlay.encircledArmyCount = encircledPts.count
        }
        // v38.5.5 / v39.2.9：仅空军机场或战机编队有变化时重建渲染条目，避免古代/和平每步主线程空转分配
        let airChanged = previous == nil || next.airbases != previous?.airbases || next.airSorties != previous?.airSorties
        if airChanged, let meta = map?.meta {
            let cityByProv = cityByProvCache
            func airPin(_ p: Int) -> SIMD2<Float>? {
                guard meta.provinces.indices.contains(p) else { return nil }
                if let c = cityByProv[p] { return SIMD2(c.x, c.y) }
                return SIMD2(meta.provinces[p].x, meta.provinces[p].y)
            }
            func airRGB(_ n: Int) -> SIMD4<Float> {
                let c = n >= 0 && n < meta.nations.count ? (RGB(css: meta.nations[n].color) ?? RGB(0.6, 0.6, 0.6)) : RGB(0.6, 0.6, 0.6)
                return SIMD4(Float(c.r), Float(c.g), Float(c.b), 1.0)
            }
            var airBaseItems = [MapRenderer.AirbaseRenderItem]()
            if let bases = next.airbases, !bases.isEmpty {
                airBaseItems.reserveCapacity(bases.count)
                for b in bases {
                    guard let pt = airPin(b.province), b.range.isFinite, b.range > 4 else { continue }
                    airBaseItems.append(MapRenderer.AirbaseRenderItem(
                        province: b.province,
                        pos: pt,
                        color: airRGB(b.nation),
                        level: b.level,
                        radar: b.radar,
                        rangeWorld: Float(b.range),
                        superiority: Float(b.superiority)
                    ))
                }
            }
            var airSortieItems = [MapRenderer.AirSortieRenderItem]()
            if let sorties = next.airSorties, !sorties.isEmpty {
                airSortieItems.reserveCapacity(sorties.count)
                for s in sorties {
                    guard let p0 = airPin(s.from), let p1 = airPin(s.to) else { continue }
                    let phase = Float((s.from &* 31 &+ s.to &* 17 &+ s.nation &* 7) & 0x3FF) / 160.0
                    airSortieItems.append(MapRenderer.AirSortieRenderItem(
                        nation: s.nation,
                        from: p0,
                        to: p1,
                        color: airRGB(s.nation),
                        kind: s.kind,
                        intensity: Float(s.intensity),
                        phase: phase
                    ))
                }
            }
            if airBaseItems != controller.airbases || airSortieItems != controller.airSorties {
                controller.airbases = airBaseItems
                controller.airSorties = airSortieItems
                controller.airRevision &+= 1
            }
        }
        // 海港、航线与地图命中统一使用当前海格锚点，避免同帧重复重建。
        let changedForts = next.forts != previous?.forts ? next.forts : nil
        let changedHoly = next.holy != previous?.holy ? next.holy : nil
        let changedWonders = next.wonders != previous?.wonders ? next.wonders : nil
        let changedRuins = next.ruins != previous?.ruins ? next.ruins : nil
        if let meta = map?.meta, changedForts != nil || changedHoly != nil || changedWonders != nil || changedRuins != nil {
            let cityByProv = cityByProvCache
            func pinPoint(_ p: Int) -> SIMD2<Float>? {
                guard meta.provinces.indices.contains(p) else { return nil }
                if let c = cityByProv[p] { return SIMD2(c.x, c.y) }
                return SIMD2(meta.provinces[p].x, meta.provinces[p].y)
            }
            if let list = changedForts {
                let forts = list.compactMap(pinPoint)
                if forts != controller.forts { controller.forts = forts }
            }
            if let list = changedHoly {
                let holy = list.compactMap { pinPoint($0.province) }
                if holy != controller.holy { controller.holy = holy }
            }
            if changedWonders != nil {
                let wonders = (next.wonders ?? []).compactMap(pinPoint)
                if wonders != controller.wonders { controller.wonders = wonders }
            }
            if changedRuins != nil {
                let ruins = (next.ruins ?? []).compactMap(pinPoint)
                if ruins != controller.ruins { controller.ruins = ruins }
            }
        }
        // v39.2.9：仅灾丰天时州郡有变化时重建天气渲染区，避免每步主线程重复扫描
        if (previous == nil || next.weatherZones != previous?.weatherZones), let meta = map?.meta {
            let baseRadius = max(22, Float(min(currentWorld.width, currentWorld.height)) * 0.058)
            var uiZones: [WeatherOverlayView.Zone] = []
            var gpuZones: [(x: Float, y: Float, radius: Float, kind: Float)] = []
            for wz in (next.weatherZones ?? []) where meta.provinces.indices.contains(wz.province) {
                let kindCode: Int
                switch wz.kind {
                case "snow": kindCode = 1
                case "drought", "famine": kindCode = 2
                case "flood": kindCode = 3
                case "plague": kindCode = 4
                case "harvest": kindCode = 5
                default: continue
                }
                let pr = meta.provinces[wz.province]
                uiZones.append(.init(province: wz.province, x: Double(pr.x), y: Double(pr.y), kind: kindCode))
                gpuZones.append((x: pr.x, y: pr.y, radius: baseRadius, kind: Float(kindCode)))
            }
            if uiZones != controller.weatherZones {
                controller.weatherZones = uiZones
                controller.weatherGPUZones = gpuZones
                controller.weatherRevision &+= 1
            }
        }
        refreshWashes(previous: previous, next: next)
        refreshArmies()
        // v10.0.0：高速推演（≥8×）时将战争特效图层重建限频至 6Hz（0.16s），避免每帧重建几十个 CoreAnimation 箭头引发闪动与主线程尖峰！
        let effectsGate: Double = (playing && speed >= 8) ? 0.16 : 0.0
        if effectsGate <= 0 || !newEvents.isEmpty || (now - lastEffectsRefreshAt >= effectsGate) {
            lastEffectsRefreshAt = now
            refreshEffects(previous: previous, newEvents: newEvents)
        }
        // 单步全部地图数据（疆域/墨晕/军团/特效/海港/天时）一次性原子合批提交至渲染层，彻底消除多轮重复 sync。
        controller.flushSync()
        if mapView != .state && mapView != .terrain, !playing || CACurrentMediaTime() - lastViewRefresh > 1.5 {
            lastViewRefresh = CACurrentMediaTime()
            Task { [weak self] in await self?.refreshView() }
        }
        maybeDirectorCruise(next)
        maybeRecordCheckpoint(next)
    }

    /// 大势观海台（观战巡弋导演镜头）：推演期间自动平滑运镜至合围歼灭饺子圈、焦灼主力会战、危急围城或海战前线；玩家触碰地图后自动礼让 12 秒。
    private func maybeDirectorCruise(_ next: GameState) {
        guard playing, controller.play.directorCruise, !pageOpen, !replayActive, let map else { return }
        let now = CACurrentMediaTime()
        guard now - controller.lastUserTouchTime > 12.0, now - lastDirectorCruiseTime > 7.0 else { return }
        var targets = [(x: Double, y: Double)]()
        // 1. 最高戏剧性焦点：深陷合围断供的敌我军团（饺子圈绞杀）
        for a in next.armies where a.encircled == true && a.troops > 0 && a.x.isFinite && a.y.isFinite {
            targets.append((Double(a.x), Double(a.y)))
            if targets.count >= 2 { break }
        }
        // 2. 规模最大的焦灼陆战主力会战
        var clashes = [(power: Int, x: Double, y: Double)]()
        for pair in (next.contacts ?? []) where pair.count == 2 && next.armies.indices.contains(pair[0]) && next.armies.indices.contains(pair[1]) {
            let a = next.armies[pair[0]], b = next.armies[pair[1]]
            if a.troops > 0 && b.troops > 0 {
                clashes.append((a.troops + b.troops, Double(a.x + b.x) * 0.5, Double(a.y + b.y) * 0.5))
            }
        }
        for c in clashes.sorted(by: { $0.power > $1.power }).prefix(3) {
            targets.append((c.x, c.y))
        }
        // 3. 危急围城攻坚
        for s in next.sieges.sorted(by: { $0.progress > $1.progress }).prefix(2) where map.meta.provinces.indices.contains(s.province) {
            let p = map.meta.provinces[s.province]
            targets.append((Double(p.x), Double(p.y)))
        }
        // 4. 海战前线
        for sb in (next.seaBattles ?? []).prefix(2) where sb.count >= 2 {
            targets.append((sb[0], sb[1]))
        }
        // 5. 兜底：当前最大交战强国都城
        if targets.isEmpty, let w = next.wars.first, map.meta.nations.indices.contains(w.defender) {
            let cap = map.meta.nations[w.defender].capital
            if map.meta.cities.indices.contains(cap) {
                let c = map.meta.cities[cap]
                targets.append((Double(c.x), Double(c.y)))
            }
        }
        guard !targets.isEmpty else { return }
        lastDirectorCruiseTime = now
        let pick = targets[directorCruiseStep % targets.count]
        directorCruiseStep &+= 1
        if pick.x.isFinite && pick.y.isFinite {
            controller.fly(x: pick.x, y: pick.y)
        }
    }

    /// 校验传报是否仍与当前推演时间、季节和战局一致：超时（>35日）或跨季（如春天事件拖到夏天）立即丢弃，绝不滞后乱弹。
    static func isHeraldTimely(_ h: Herald, state s: GameState) -> Bool {
        if ShotTour.on { return true }
        let age = s.day - h.day
        if age < -2 || age > 35 { return false }
        let curSeason = WorldSeason.of(month: s.date.month)
        let evSeason = WorldSeason.of(month: h.month)
        let isSeasonalKind = (h.kind == .blizzard || h.kind == .drought || h.kind == .flood || h.kind == .harvest || h.kind == .plague)
        let hasSeasonWord = h.text.contains("春") || h.text.contains("夏") || h.text.contains("秋") || h.text.contains("冬")
            || h.text.contains("暴雪") || h.text.contains("大雪") || h.text.contains("封山") || h.text.contains("梅雨")
        if (isSeasonalKind || hasSeasonWord) && evSeason != curSeason {
            return false
        }
        // 文案本身若与当前季节直接矛盾（例如春天文案却在盛夏触发）同样拦截
        if (h.text.contains("春耕") || h.text.contains("仲春") || h.text.contains("早春")) && curSeason != .spring { return false }
        if (h.text.contains("盛夏") || h.text.contains("梅雨") || h.text.contains("酷暑")) && curSeason != .summer { return false }
        if (h.text.contains("秋收") || h.text.contains("金秋")) && curSeason != .autumn { return false }
        if (h.text.contains("隆冬") || h.text.contains("暴雪") || h.text.contains("封山")) && curSeason != .winter { return false }
        if h.kind == .war, h.nations.count >= 2, !s.atWar(h.nations[0], h.nations[1]) {
            return false
        }
        return true
    }

    private static func formatHeraldDate(_ date: GameState.Date, displayYear: Int? = nil) -> String {
        let season = WorldSeason.of(month: date.month).name
        let y = displayYear ?? date.year
        let yearStr = y <= 0 ? "前\(y < 0 ? -y : 1)年" : "\(y)年"
        return "\(yearStr)\(date.month)月·\(season)"
    }

    /// Wars declared or ended and provinces taken since the last state, as banners.
    private func announce(_ old: GameState, _ next: GameState, newEvents: [GameState.Event]) {
        guard controller.play.showHeralds || controller.play.pauseOnNews else { return }
        guard !pageOpen || ShotTour.on else { return }
        guard let map else { return }
        let curDay = next.day
        let curMonth = next.date.month
        let curDateText = Self.formatHeraldDate(next.date, displayYear: next.displayYear)
        func makeHerald(_ kind: Herald.Kind, _ text: String, _ nations: [Int]) -> Herald {
            Herald(kind: kind, text: text, nations: nations, day: curDay, month: curMonth, dateText: curDateText)
        }
        let name = { (n: Int) in n >= 0 && n < map.meta.nations.count ? map.meta.nations[n].name : "" }
        func eventNations(_ e: GameState.Event) -> [Int] {
            if let p = e.province, next.owners.indices.contains(p), next.owners[p] >= 0 {
                return [next.owners[p]]
            }
            let matched = map.meta.nations.indices.filter { !map.meta.nations[$0].name.isEmpty && e.text.contains(map.meta.nations[$0].name) }
            if let best = matched.max(by: { map.meta.nations[$0].name.count < map.meta.nations[$1].name.count }) {
                return [best]
            }
            return []
        }
        let before = Set(old.wars.map(\.id)), after = Set(next.wars.map(\.id))
        for w in next.wars where !before.contains(w.id) {
            enqueue(makeHerald(.war, "\(name(w.attacker))以\(w.casusBelli.isEmpty ? "开战" : w.casusBelli)为由向\(name(w.defender))宣战", [w.attacker, w.defender]))
        }
        for w in old.wars where !after.contains(w.id) {
            enqueue(makeHerald(.peace, "\(name(w.attacker))与\(name(w.defender))议和", [w.attacker, w.defender]))
        }
        // Revolutions, coups, regime shifts, treaties, ultimatums, royal marriages and seasonal weather events are proclaimed with bespoke civilization-matched animations.
        var weatherAnnounced = ShotTour.on
        for e in newEvents {
            let nats = eventNations(e)
            if e.text.contains("最后通牒") {
                enqueue(makeHerald(.ultimatum, e.text, nats))
            } else if e.text.contains("政变") || e.text.contains("兵变") || e.text.contains("夺权") {
                enqueue(makeHerald(.coup, e.text, nats))
            } else if e.text.contains("篡位") || e.text.contains("削藩激变") {
                enqueue(makeHerald(.house, e.text, nats))
            } else if e.text.contains("联姻") || e.text.contains("结为秦晋之好") {
                enqueue(makeHerald(.marriage, e.text, nats))
            } else if e.text.contains("包围网") || e.text.contains("共同防御") || e.text.contains("通商协定") || e.text.contains("斡旋") || e.text.contains("统一战线") || e.text.contains("全面抗战") || e.text.contains("联军") {
                enqueue(makeHerald(.treaty, e.text, nats))
            } else if e.text.contains("革命") || e.text.contains("立宪") || e.text.contains("改称") || e.text.contains("改制") || e.text.contains("禅位") || e.text.contains("改建") || e.text.contains("改行") || e.text.contains("复辟") || e.text.contains("还政于民") {
                enqueue(makeHerald(.regime, e.text, nats))
            } else if !weatherAnnounced {
                let isEnding = e.text.contains("平息") || e.text.contains("缓解") || e.text.contains("已过") || e.text.contains("结束") || e.text.contains("消退")
                if !isEnding {
                    if e.text.contains("暴雪") || e.text.contains("大雪") || e.text.contains("雪灾") || e.text.contains("封山") {
                        enqueue(makeHerald(.blizzard, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("大旱") || e.text.contains("旱灾") || e.text.contains("赤地") || e.text.contains("饥荒") {
                        enqueue(makeHerald(.drought, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("洪涝") || e.text.contains("洪水") || e.text.contains("水患") || e.text.contains("梅雨") {
                        enqueue(makeHerald(.flood, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("瘟疫") || e.text.contains("大疫") {
                        enqueue(makeHerald(.plague, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("大稔") || e.text.contains("五谷丰登") || e.text.contains("春耕大兴") {
                        enqueue(makeHerald(.harvest, e.text, nats)); weatherAnnounced = true
                    }
                }
            }
        }
        // Rebellions, restorations, dynasties dying out, capitals moving and ruler death / succession: big news.
        var successionNations = Set<Int>()
        for e in newEvents where e.kind == "accession" {
            let nats = eventNations(e)
            for n in nats { successionNations.insert(n) }
            enqueue(makeHerald(.succession, e.text, nats))
        }
        for e in newEvents {
            let nats = eventNations(e)
            switch e.kind {
            case "uprising": enqueue(makeHerald(.uprising, e.text, nats))
            case "restoration": enqueue(makeHerald(.restoration, e.text, nats))
            case "extinction": enqueue(makeHerald(.extinction, e.text, nats))
            case "capital": enqueue(makeHerald(.capital, e.text, nats))
            case "diplomacy":
                // 君主/元首去世若当刻尚未产生继承人（未触发 accession），仍主动弹出大行崩逝/元首逝世传报
                let isDeath = e.text.contains("驾崩") || e.text.contains("崩逝") || e.text.contains("逝世") || e.text.contains("去世") || e.text.contains("圆寂") || e.text.contains("被处死")
                if isDeath && !nats.contains(where: { successionNations.contains($0) }) {
                    enqueue(makeHerald(.succession, e.text, nats))
                }
            default: break
            }
        }
        // Only a fallen capital is proclaimed (every captured province flooded the screen with banners).
        let capitals = Set(map.meta.nations.compactMap { map.meta.cities.indices.contains($0.capital) ? map.meta.cities[$0.capital].province : nil })
        var captures = 0
        for (p, owner) in next.owners.enumerated() where old.owners.indices.contains(p) && map.meta.provinces.indices.contains(p)
            && old.owners[p] != owner && owner >= 0 && capitals.contains(p) {
            captures += 1; if captures > 1 { break }
            enqueue(makeHerald(.capture, "\(name(owner))攻下\(map.meta.provinces[p].name)", [owner]))
        }
    }
    func dismissHerald() {
        herald = nil
        heraldQueue.removeAll()
        heraldTask?.cancel()
        heraldTask = nil
    }
    private func enqueue(_ h: Herald) {
        if controller.play.pauseOnNews, playing, [Herald.Kind.war, .uprising, .extinction].contains(h.kind) { pause(saving: false) }
        guard controller.play.showHeralds else { return }
        if !ShotTour.on {
            let style = controller.play.heraldStyle
            if style == "off" { return }
            if style == "major" && !h.isMajor { return }
        }
        guard !pageOpen || ShotTour.on else { return }
        if let s = state, !Self.isHeraldTimely(h, state: s) { return }
        if herald?.text == h.text || heraldQueue.contains(where: { $0.text == h.text }) { return }
        heraldQueue.append(h)
        // 严格控制队列深度至多 2 条，确保只弹当前时刻最新大事、杜绝旧事件积压跨季播放。
        while heraldQueue.count > 2 {
            if let low = heraldQueue.firstIndex(where: { $0.kind == .capture }) { heraldQueue.remove(at: low) }
            else { heraldQueue.removeFirst() }
        }
        guard heraldTask == nil else { return }
        heraldTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.heraldQueue.isEmpty {
                if self.pageOpen && !ShotTour.on {
                    self.herald = nil
                    self.heraldQueue.removeAll()
                    break
                }
                let h = self.heraldQueue.removeFirst()
                if let s = self.state, !Self.isHeraldTimely(h, state: s) { continue }
                self.herald = h
                switch h.kind {
                case .war, .uprising, .house, .coup, .ultimatum, .blizzard, .drought, .flood, .plague: GameFeel.shared.news(.warning)
                case .peace, .restoration, .marriage, .treaty, .regime, .harvest: GameFeel.shared.news(.success)
                case .capture, .extinction, .capital, .succession: GameFeel.shared.newsTap()
                }
                // 留足从容阅读时间，杜绝尚未看清便一闪而过；轻点或上滑可随时立即收起。
                let isMajor = [Herald.Kind.war, .coup, .ultimatum, .uprising, .extinction, .regime, .succession, .restoration].contains(h.kind)
                let baseSeconds: Double = isMajor ? 3.6 : (h.kind == .capture ? 2.5 : 3.0)
                let seconds: Double = (self.speed >= 4 && !ShotTour.on) ? max(2.2, baseSeconds * 0.78) : baseSeconds
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                // A host under load may take longer than the banner's normal lifetime to take the shot.
                if ShotTour.on {
                    while !Task.isCancelled, ShotTour.heldHeraldText == h.text {
                        try? await Task.sleep(nanoseconds: 100_000_000)
                    }
                }
                if Task.isCancelled { break }
                self.herald = nil
                try? await Task.sleep(nanoseconds: 260_000_000)
            }
            // A dismissed task can wake after a replacement banner has started.
            if !Task.isCancelled { self?.heraldTask = nil }
        }
    }

    /// 放置军队的动效: a burst of the state's colour where they land and how many rose there.
    func playMuster(nation n: Int, province p: Int, count: Int, at point: SIMD2<Double>? = nil) {
        guard let map else { return }
        let at: SIMD2<Float>
        if let point { at = SIMD2(Float(point.x), Float(point.y)) }
        else if let city = map.meta.cities.first(where: { $0.province == p }) { at = SIMD2(city.x, city.y) }
        else { return }
        let c = n >= 0 && n < map.meta.nations.count ? (RGB(css: map.meta.nations[n].color) ?? RGB(0.6, 0.6, 0.6)) : RGB(0.6, 0.6, 0.6)
        let cul = n >= 0 && n < map.meta.nations.count ? map.meta.nations[n].culture : ""
        var e = controller.effects
        e.bursts.append(.init(id: "muster-\(p)-\(UUID().uuidString)", x: Double(at.x), y: Double(at.y), kind: .founded, r: Double(c.r), g: Double(c.g), b: Double(c.b), culture: cul))
        controller.effects = e
        controller.onHits?([(x: at.x, y: at.y, text: "+\(count) 军", naval: false)])
    }
    /// One front per pair of nations at a location, even when a third joins.
    private var battleFronts = BattleFronts()

    private func refreshEffects(previous: GameState?, newEvents: [GameState.Event]) {
        guard let state, let map else { return }
        func rgb(_ n: Int) -> (Double, Double, Double) {
            let c = n >= 0 && n < map.meta.nations.count ? (RGB(css: map.meta.nations[n].color) ?? RGB(0.6, 0.6, 0.6)) : RGB(0.6, 0.6, 0.6)
            return (Double(c.r), Double(c.g), Double(c.b))
        }
        func cultureOf(_ n: Int) -> String {
            guard n >= 0, n < map.meta.nations.count else { return "" }
            return map.meta.nations[n].culture
        }
        var e = MapEffects()
        // The original BattleSword plays between every pair of armies in contact; pairs at one
        // spot share a single animation.
        var spots = [String: (x: Double, y: Double, n: Double)]()
        var sides = [String: (Int, Int)](), ends = [String: (Double, Double, Double, Double)]()
        var fighters = [String: [Int: Int]]()
        var navalStrengths = [String: (left: Int, right: Int)]()
        for pair in battleFronts.contacts {
            let a = state.armies[pair.left], b = state.armies[pair.right]
            let x = (Double(a.x) + Double(b.x)) / 2, y = (Double(a.y) + Double(b.y)) / 2
            let key = pair.key
            let old = spots[key] ?? (0, 0, 0)
            spots[key] = (old.x + x, old.y + y, old.n + 1)
            if sides[key] == nil {
                sides[key] = (a.nation, b.nation)
                ends[key] = (Double(a.x), Double(a.y), Double(b.x), Double(b.y))
            }
            fighters[key, default: [:]][pair.left] = a.nation
            fighters[key, default: [:]][pair.right] = b.nation
        }
        for p in state.seaBattles ?? [] where p.count >= 2 {
            guard let tileX = Int(exactly: (p[0] / 6).rounded(.towardZero)),
                  let tileY = Int(exactly: (p[1] / 6).rounded(.towardZero)) else { continue }
            var key = "s\(tileX):\(tileY)"
            if p.count >= 10, let na = Int(exactly: p[2]), let nb = Int(exactly: p[3]),
               let first = Int(exactly: p[4]), let second = Int(exactly: p[5]),
               p[6...9].allSatisfy(\.isFinite) {
                key += ":\(min(na, nb)):\(max(na, nb))"
                let sa = max(1, first), sb = max(1, second)
                if sides[key] == nil {
                    if na <= nb {
                        sides[key] = (na, nb); ends[key] = (p[6], p[7], p[8], p[9])
                    } else {
                        sides[key] = (nb, na); ends[key] = (p[8], p[9], p[6], p[7])
                    }
                }
                let cur = navalStrengths[key] ?? (0, 0)
                if sides[key]?.0 == na {
                    navalStrengths[key] = (cur.left + sa, cur.right + sb)
                } else {
                    navalStrengths[key] = (cur.left + sb, cur.right + sa)
                }
            }
            let old = spots[key] ?? (0, 0, 0)
            spots[key] = (old.x + p[0], old.y + p[1], old.n + 1)
        }
        func side(_ n: Int) -> MapEffects.Side? {
            guard n >= 0, n < map.meta.nations.count else { return nil }
            let c = rgb(n); return .init(name: map.meta.nations[n].name, r: c.0, g: c.1, b: c.2)
        }
        let isModernFirepower = ["ww1", "ww2", "modern"].contains(state.historicalEra ?? controller.activeHistoricalEra)
        for (key, v) in spots.sorted(by: { $0.key < $1.key }) {
            let s = sides[key]
            var battle = MapEffects.Battle(key: key, x: v.x / v.n, y: v.y / v.n, left: s.flatMap { side($0.0) }, right: s.flatMap { side($0.1) }, culture: s.map { cultureOf($0.0) } ?? "")
            battle.modern = isModernFirepower
            if let p = ends[key] { battle.ax = p.0; battle.ay = p.1; battle.bx = p.2; battle.by = p.3 }
            if let s, let f = fighters[key] {
                for (i, n) in f {
                    let a = state.armies[i]
                    let effP = a.effectivePower ?? Double(a.troops)
                    if n == s.0 {
                        battle.leftTroops += a.troops
                        battle.leftPower += effP
                    } else {
                        battle.rightTroops += a.troops
                        battle.rightPower += effP
                    }
                }
                if state.nations.indices.contains(s.0), state.nations.indices.contains(s.1) {
                    let nL = state.nations[s.0], nR = state.nations[s.1]
                    let tL = nL.milTech ?? 3, tR = nR.milTech ?? 3
                    let aL = nL.airPower ?? 0, aR = nR.airPower ?? 0
                    let tDiff = abs(tL - tR)
                    let aDiff = abs(aL - aR)
                    if tDiff >= 2 {
                        let ratio = max(1.3, min(3.5, 1.0 + Double(tDiff) * 0.42))
                        battle.gapSide = tL > tR ? -1 : 1
                        battle.gapTier = ratio >= 2.5 ? 3 : (ratio >= 1.8 ? 2 : 1)
                        battle.gapShort = String(format: "×%.1f", ratio)
                        battle.gapBadge = String(format: "装备×%.1f", ratio)
                    } else if isModernFirepower && aDiff >= 30 {
                        battle.gapSide = aL > aR ? -1 : 1
                        battle.gapTier = aDiff >= 70 ? 2 : 1
                        battle.gapShort = "空优"
                        battle.gapBadge = "制空压制"
                    } else if battle.leftTroops > 0 && battle.rightTroops > 0 && battle.leftPower.isFinite && battle.rightPower.isFinite && battle.leftPower > 0 && battle.rightPower > 0 {
                        let qL = battle.leftPower / Double(battle.leftTroops)
                        let qR = battle.rightPower / Double(battle.rightTroops)
                        let qRatio = max(qL, qR) / max(0.01, min(qL, qR))
                        if qRatio.isFinite && qRatio >= 1.45 {
                            let clamped = min(3.5, qRatio)
                            battle.gapSide = qL >= qR ? -1 : 1
                            battle.gapTier = clamped >= 2.5 ? 3 : (clamped >= 1.85 ? 2 : 1)
                            battle.gapShort = String(format: "×%.1f", clamped)
                            battle.gapBadge = String(format: "×%.1f", clamped)
                        }
                    }
                }
            }
            if let ns = navalStrengths[key] {
                battle.leftTroops += ns.left
                battle.rightTroops += ns.right
                battle.leftPower += Double(ns.left)
                battle.rightPower += Double(ns.right)
            }
            e.battles.append(battle)
        }
        // A new clash on the map is felt (once per step).
        if !Set(e.battles.map(\.key)).subtracting(controller.effects.battles.map(\.key)).isEmpty { GameFeel.shared.clash() }
        // One-shot bursts: an army destroyed, a state founded, a war declared (shockwave at the defender).
        e.bursts = controller.effects.bursts
        if let previous {
            // v38.9.9 军团离场原因精确分流 + 零跨战区延迟即时阵亡动效：
            // - merged（友军合编）：播鎏金收束脉冲 + 短飘字「并入XX」，绝不误播阵亡爆炸；
            // - disbanded（和平遣散）：播极轻中性提示「整编遣散」，不占阵亡池；
            // - starved（断粮溃散）/ sunk（渡海沉没）/ annexed（随国瓦解）/ combat / rebel / nuke：立即播放对应倒旗/沉船动效（取消 0.8s 跨战区人为延迟）。
            let alive = Set(state.armies.map(\.id))
            let prior = Dictionary(previous.armies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            // A busy step can evict a transfer from the short, mixed departure feed.
            // Consult the dedicated ledger only for units that actually disappeared.
            func departure(_ id: String, nation: Int, fleet: Bool) -> GameState.ArmyRemoval? {
                let matches: (GameState.ArmyRemoval) -> Bool = {
                    $0.id == id && $0.nation == nation && ($0.unit == "Fleet") == fleet &&
                    $0.day >= previous.day && $0.day <= state.day
                }
                return state.removedArmies?.last(where: matches) ?? state.mergeHistory?.last(where: matches)
            }
            let hasDeadOrReorg = previous.armies.contains(where: { !alive.contains($0.id) }) || state.armies.contains(where: { a in a.reorganizing == true && prior[a.id]?.reorganizing != true })
            var placed = [String: SIMD2<Float>]()
            if hasDeadOrReorg {
                for p in controller.renderer?()?.placedSprites() ?? [] where !p.sprite.key.isEmpty { placed[p.sprite.key] = SIMD2(p.x, p.y) }
            }
            var fallen = [(army: GameState.Army, id: String, at: SIMD2<Float>, reason: String)]()
            var noticeFloats = [(x: Float, y: Float, text: String, naval: Bool)]()
            func appendNotice(x: Float, y: Float, text: String, naval: Bool, cap: Int) {
                guard noticeFloats.count < cap else { return }
                let dup = noticeFloats.contains { $0.text == text && hypot($0.x - x, $0.y - y) < 24 }
                if !dup { noticeFloats.append((x: x, y: y, text: text, naval: naval)) }
            }
            for a in previous.armies where !alive.contains(a.id) {
                let at = placed[a.id] ?? SIMD2(a.x, a.y)
                let rec = departure(a.id, nation: a.nation, fleet: false)
                let reason = rec?.reason ?? "combat"
                switch reason {
                case "merged":
                    let c = rgb(a.nation)
                    e.bursts.append(.init(id: "m\(a.id)", x: Double(at.x), y: Double(at.y), kind: .merged, r: c.0, g: c.1, b: c.2, unit: a.unit, culture: cultureOf(a.nation)))
                    let shortTarget = (rec?.targetName ?? "").prefix(6)
                    let label = shortTarget.isEmpty ? "合编主力" : "并入\(shortTarget)"
                    appendNotice(x: at.x, y: at.y, text: label, naval: false, cap: 4)
                case "disbanded":
                    appendNotice(x: at.x, y: at.y, text: "整编遣散", naval: false, cap: 4)
                case "annexed":
                    let c = rgb(a.nation)
                    e.bursts.append(.init(id: "x\(a.id)", x: Double(at.x), y: Double(at.y), kind: .merged, r: c.0, g: c.1, b: c.2, unit: a.unit, culture: cultureOf(a.nation)))
                    appendNotice(x: at.x, y: at.y, text: "随国瓦解", naval: false, cap: 3)
                case "encircled":
                    let c = rgb(a.nation)
                    e.bursts.append(.init(id: "enc\(a.id)", x: Double(at.x), y: Double(at.y), kind: .encircled, r: c.0, g: c.1, b: c.2, unit: a.unit, culture: cultureOf(a.nation)))
                    appendNotice(x: at.x, y: at.y, text: "合围全歼", naval: false, cap: 5)
                case "starved":
                    fallen.append((a, "d\(a.id)", at, reason))
                    appendNotice(x: at.x, y: at.y, text: "断粮溃散", naval: false, cap: 5)
                case "sunk":
                    fallen.append((a, "d\(a.id)", at, reason))
                    appendNotice(x: at.x, y: at.y, text: "渡海沉没", naval: true, cap: 5)
                default:
                    fallen.append((a, "d\(a.id)", at, reason))
                }
            }
            for a in state.armies {
                guard let old = prior[a.id], a.reorganizing == true, old.reorganizing != true else { continue }
                fallen.append((old, "d\(a.id)-\(state.day)", placed[a.id] ?? SIMD2(old.x, old.y), "combat"))
            }
            fallen.sort { $0.army.troops != $1.army.troops ? $0.army.troops < $1.army.troops : $0.id < $1.id }
            var groups = [(key: SIMD2<Int32>, members: [Int])]()
            for (i, f) in fallen.enumerated() {
                guard let x = Int32(exactly: (f.at.x / 18).rounded(.down)),
                      let y = Int32(exactly: (f.at.y / 18).rounded(.down)) else { continue }
                let key = SIMD2(x, y)
                if let k = groups.firstIndex(where: { $0.key == key }) { groups[k].members.append(i) } else { groups.append((key, [i])) }
            }
            var delays = [String: Double]()
            for group in groups {
                let lead = fallen[group.members[0]]
                let at = group.members.reduce(SIMD2<Float>(0, 0)) { $0 + fallen[$1].at } / Float(group.members.count)
                let c = rgb(lead.army.nation)
                let unitKey = lead.reason == "sunk" ? "Fleet" : lead.army.unit
                var burst = MapEffects.Burst(id: lead.id, x: Double(at.x), y: Double(at.y), kind: .destroyed, r: c.0, g: c.1, b: c.2, unit: unitKey, culture: cultureOf(lead.army.nation))
                burst.delay = 0.0
                burst.count = group.members.count
                e.bursts.append(burst)
                for (mi, m) in group.members.enumerated() { delays[fallen[m].army.id] = min(0.06, Double(mi) * 0.02) }
            }
            controller.deathDelays = delays
            // 战舰覆没：舰队沉没时在海面绽开碎船与水柱波纹
            let aliveFleets = Set((state.fleets ?? []).filter { $0.status != "lost" }.map(\.id))
            for f in (previous.fleets ?? []) where f.status != "lost" && !aliveFleets.contains(f.id) {
                let c = rgb(f.nation)
                if let transfer = departure(f.id, nation: f.nation, fleet: true), transfer.reason == "merged" {
                    let position = placed[f.id] ?? SIMD2(f.x, f.y)
                    e.bursts.append(.init(id: "fm\(f.id)-\(transfer.day)", x: Double(position.x), y: Double(position.y),
                                          kind: .merged, r: c.0, g: c.1, b: c.2, unit: "Fleet", culture: cultureOf(f.nation)))
                    let target = (transfer.targetName ?? transfer.targetId ?? "主力舰队").prefix(8)
                    appendNotice(x: position.x, y: position.y, text: "并入\(target)", naval: true, cap: 4)
                    continue
                }
                var burst = MapEffects.Burst(id: "df-\(f.id)-\(state.day)", x: Double(f.x), y: Double(f.y), kind: .destroyed, r: c.0, g: c.1, b: c.2, unit: "Fleet", culture: cultureOf(f.nation))
                burst.count = max(1, f.ships / 2)
                e.bursts.append(burst)
            }
            if !noticeFloats.isEmpty && controller.play.showBattleFloats && !controller.highSpeed {
                controller.onHits?(noticeFloats)
            }
            for n in previous.nations.count..<max(previous.nations.count, state.nations.count) where n < map.meta.nations.count {
                let c = rgb(n), cap = map.meta.nations[n].capital
                if cap >= 0, cap < map.meta.cities.count { e.bursts.append(.init(id: "n\(n)-\(state.day)", x: Double(map.meta.cities[cap].x), y: Double(map.meta.cities[cap].y), kind: .founded, r: c.0, g: c.1, b: c.2, culture: cultureOf(n))) }
            }
            let before = Set(previous.wars.map(\.id))
            for w in state.wars where !before.contains(w.id) {
                if w.defender >= 0, w.defender < map.meta.nations.count {
                    let cap = map.meta.nations[w.defender].capital
                    if cap >= 0, cap < map.meta.cities.count { e.bursts.append(.init(id: "s\(w.id)", x: Double(map.meta.cities[cap].x), y: Double(map.meta.cities[cap].y), kind: .shock, r: 0.86, g: 0.12, b: 0.1, culture: cultureOf(w.attacker))) }
                }
            }
            // The chronicle's happenings play at the capital of the state they name.
            var ripples = [Int]()
            let kinds: [(String, MapEffects.Burst.Kind)] = [
                ("农民起义", .shock), ("军阀割据", .coup), ("藩镇独立", .coup), ("宗教起义", .regime), ("复国运动", .founded),
                ("复辟", .regime), ("改制", .regime), ("禅位", .regime), ("改建", .regime), ("推行", .talent),
                ("诗文", .talent), ("书院", .talent), ("文艺复兴", .talent), ("寺观", .talent),
                ("五谷丰登", .harvest), ("大稔", .harvest), ("春耕", .harvest), ("人丁兴旺", .harvest), ("婴戏盈门", .harvest),
                ("暴雪", .snow), ("大雪", .snow), ("雪灾", .snow), ("封山", .snow),
                ("大旱", .drought), ("旱灾", .drought), ("赤地", .drought), ("饥荒", .drought),
                ("洪水", .flood), ("洪涝", .flood), ("水患", .flood), ("梅雨", .flood),
                ("天灾", .disaster), ("蝗灾", .disaster), ("地震", .disaster), ("大火", .disaster),
                ("名臣辈出", .talent), ("开科", .talent), ("名医", .talent), ("学者", .talent),
                ("瘟疫", .plague), ("大疫", .plague),
                ("商路大开", .trade), ("互市", .trade), ("宝藏", .trade), ("矿藏", .trade), ("万国来朝", .trade),
                ("篡位", .coup), ("政变", .coup), ("夺权", .coup), ("革命", .coup),
                ("倒台", .regime), ("改称", .regime), ("改行", .regime), ("改奉", .regime), ("破产", .regime),
                ("总罢工", .shock), ("街头冲突", .shock), ("学潮", .shock)
            ]
            for ev in newEvents {
                guard let kind = kinds.first(where: { ev.text.contains($0.0) })?.1 else { continue }
                // Where it happened, when the chronicle knows the place.
                if let p = ev.province, let city = cityByProvCache[p] {
                    let owner = state.owners.indices.contains(p) ? state.owners[p] : -1
                    e.bursts.append(.init(id: "e\(ev.day)-\(ev.text.hashValue)", x: Double(city.x), y: Double(city.y), kind: kind, r: 0.86, g: 0.2, b: 0.12, culture: cultureOf(owner)))
                    if kind == .regime || kind == .coup, owner >= 0, !ripples.contains(owner) { ripples.append(owner) }
                    continue
                }
                let named = map.meta.nations.indices.filter { !map.meta.nations[$0].name.isEmpty && ev.text.hasPrefix(map.meta.nations[$0].name) }
                guard let n = named.max(by: { map.meta.nations[$0].name.count < map.meta.nations[$1].name.count }) else { continue }
                let cap = map.meta.nations[n].capital
                guard map.meta.cities.indices.contains(cap) else { continue }
                let c = rgb(n)
                e.bursts.append(.init(id: "e\(ev.day)-\(ev.text.hashValue)", x: Double(map.meta.cities[cap].x), y: Double(map.meta.cities[cap].y), kind: kind, r: c.0, g: c.1, b: c.2, culture: cultureOf(n)))
                // 改朝换代、政变、篡位：从首都扫过全国的一道墨圈（颜色因此变了的州按换色扫）。
                if kind == .regime || kind == .coup, !ripples.contains(n) { ripples.append(n) }
            }
            if !ripples.isEmpty, !controller.washDemo { controller.washes.ripples = ripples.sorted() }
            e.bursts = Array(e.bursts.suffix(56))
        }
        // Declarations, claimed provinces and peace (WarEffects47): one-shot, keyed by war.
        func pole(_ n: Int) -> (Double, Double)? {
            guard n >= 0, n < map.meta.nations.count else { return nil }
            let c = map.meta.nations[n].capital
            if c >= 0, c < map.meta.cities.count { return (Double(map.meta.cities[c].x), Double(map.meta.cities[c].y)) }
            if let p = state.owners.firstIndex(of: n), p < map.meta.provinces.count { return (Double(map.meta.provinces[p].x), Double(map.meta.provinces[p].y)) }
            return nil
        }
        e.declarations = controller.effects.declarations; e.claims = controller.effects.claims; e.peaces = controller.effects.peaces
        // Province battle arrows in the attacker's shallow → deep colour (MaterialManager.UpdateStateColor).
        // v38.5.5：按有向边去重并剔除极短重叠杂箭，让前线主攻箭线清爽锐利不遮挡军牌。
        var seenArrowEdges = Set<String>()
        for a in state.arrows ?? [] where a.count == 10 {
            guard let from = Int(exactly: a[0]), let to = Int(exactly: a[1]), let nation = Int(exactly: a[2]),
                  a[4...9].allSatisfy(\.isFinite) else { continue }
            let key = "\(from)>\(to)"
            guard seenArrowEdges.insert(key).inserted else { continue }
            let span = hypot(a[8] - a[4], a[9] - a[5])
            guard span >= 4.0 else { continue }
            let c = rgb(nation), shallow = NativeEngine.adjustColor(c, -0.05, -0.05), deep = NativeEngine.adjustColor(c, 0.1, 0.05)
            e.arrows.append(.init(key: key, sx: a[4], sy: a[5], cx: a[6], cy: a[7], ex: a[8], ey: a[9], shallow: shallow, deep: deep))
        }
        if let previous {
            let before = Set(previous.wars.map(\.id)), after = Set(state.wars.map(\.id))
            for w in state.wars where !before.contains(w.id) {
                if let a = pole(w.attacker), let b = pole(w.defender) { e.declarations.append(.init(id: "w\(w.id)", fromX: a.0, fromY: a.1, toX: b.0, toY: b.1)) }
                for (i, c) in (w.claims ?? []).prefix(30).enumerated() where c.province >= 0 && c.province < map.meta.provinces.count {
                    let p = map.meta.provinces[c.province], col = rgb(c.nation)
                    e.claims.append(.init(id: "w\(w.id)-\(c.province)", x: Double(p.x), y: Double(p.y), r: col.0, g: col.1, b: col.2, delay: Double(i) * 0.05))
                }
            }
            for w in previous.wars where !after.contains(w.id) {
                for n in Set(w.participants.map(\.nation) + [w.attacker, w.defender]) { if let p = pole(n) { e.peaces.append(.init(id: "p\(w.id)-\(n)", x: p.0, y: p.1)) } }
            }
            e.declarations = Array(e.declarations.suffix(8)); e.claims = Array(e.claims.suffix(60)); e.peaces = Array(e.peaces.suffix(24))
        }
        for s in state.sieges where s.province >= 0 && s.province < map.meta.provinces.count {
            let p = map.meta.provinces[s.province], c = rgb(s.nation)
            e.sieges.append(.init(key: "s\(s.province)", x: Double(p.x), y: Double(p.y), progress: s.progress, r: c.0, g: c.1, b: c.2))
        }
        // v39.0.0 清晰四态海港视觉：不再给已封锁/已占领海港误叠「烧城烈焰」；仅在港口正在被夺取途中显示进度，封锁/敌占分别使用拦港链与占领旗标。
        for port in state.ports ?? [] where port.blockaded == true || port.value < 99.5 || (port.occupier >= 0 && port.owner >= 0 && port.occupier != port.owner) {
            let isOccupied = (port.occupier >= 0 && port.owner >= 0 && port.occupier != port.owner)
            let isBlockaded = (port.blockaded == true)
            let attacker = isOccupied ? port.occupier : (state.fleets?.first(where: { ($0.blockading == true || $0.decision == "attacking") && hypot($0.x - port.x, $0.y - port.y) < 72 })?.nation ?? port.occupier)
            let c = rgb(attacker)
            if !isOccupied && !isBlockaded && port.value < 99.5 {
                let prog = max(0.08, 1.0 - port.value / 100.0)
                e.sieges.append(.init(key: "port-\(port.province)", x: Double(port.x), y: Double(port.y), progress: prog, r: c.0, g: c.1, b: c.2))
            }
            if isOccupied || isBlockaded {
                let stateKey = isOccupied ? "occ-\(port.province)-\(attacker)" : "blk-\(port.province)-\(attacker)"
                e.blockades.append(.init(key: stateKey, x: Double(port.x), y: Double(port.y), r: c.0, g: c.1, b: c.2, occupied: isOccupied, value: port.value))
            }
        }
        // 两栖抢滩登陆滩头阵地与近海舰炮岸轰弹道弧
        for a in state.armies where (a.landingDays ?? 0) > 0 && a.troops > 0 && a.status != "destroyed" {
            let c = rgb(a.nation)
            let supportFleet = (state.fleets ?? []).first { $0.status != "lost" && $0.nation == a.nation && hypot($0.x - a.x, $0.y - a.y) <= 120 }
            e.landings.append(.init(
                key: "lnd-\(a.id)",
                x: Double(a.x),
                y: Double(a.y),
                fx: Double(supportFleet?.x ?? a.x),
                fy: Double(supportFleet?.y ?? a.y),
                hasFire: supportFleet != nil,
                r: c.0, g: c.1, b: c.2
            ))
        }
        if playing && (!(state.seaBattles ?? []).isEmpty || e.landings.contains(where: \.hasFire)) {
            GameFeel.shared.cannon()
        }
        var flashes = controller.effects.flashes.suffix(6).map { $0 }
        if let previous {
            for (p, owner) in state.owners.enumerated() where p < previous.owners.count && previous.owners[p] != owner && p < map.meta.provinces.count {
                let c = rgb(owner), pr = map.meta.provinces[p]
                flashes.append(.init(id: "\(state.day)-\(p)", x: Double(pr.x), y: Double(pr.y), r: c.0, g: c.1, b: c.2, culture: cultureOf(owner)))
            }
        }
        e.flashes = flashes
        // 外交地缘视线弧线：打开某国详情或外交关系高亮时，从该国都城向敌国（朱红）、盟友（青玉）、附庸/宗主（鎏金）绘出丝绒弧线
        if let rn = controller.relationsNation, state.nations.indices.contains(rn), let src = pole(rn) {
            let sn = state.nations[rn]
            for enemy in sn.enemies.prefix(6) {
                if let dst = pole(enemy) {
                    e.geoArcs.append(.init(key: "gw-\(rn)-\(enemy)", fromX: src.0, fromY: src.1, toX: dst.0, toY: dst.1, kind: .war))
                }
            }
            for (other, hex) in controller.relations where other != rn {
                if hex == 0x0000ff, let dst = pole(other) {
                    e.geoArcs.append(.init(key: "ga-\(rn)-\(other)", fromX: src.0, fromY: src.1, toX: dst.0, toY: dst.1, kind: .ally))
                } else if (hex == 0x00ff00 || hex == 0xff00ff), let dst = pole(other) {
                    e.geoArcs.append(.init(key: "gv-\(rn)-\(other)", fromX: src.0, fromY: src.1, toX: dst.0, toY: dst.1, kind: .vassal))
                }
            }
        }
        // 海陆后勤补给脉络：选中某支军团时，连出其与最近本国实控州城/海港的后勤脉络（若孤悬敌境或粮草告急则呈朱砂断线警示）
        let pickedArmy: GameState.Army? = {
            if let sid = controller.selectedArmyId, !sid.isEmpty { return state.armies.first { $0.id == sid } }
            if let aid = controller.selectedArmy, state.armies.indices.contains(aid) { return state.armies[aid] }
            return nil
        }()
        if let a = pickedArmy {
            if a.troops > 0 {
                var bestPt: (Double, Double)? = nil
                var bestDist = Double.infinity
                if let oi = a.supplyOriginProvince, map.meta.provinces.indices.contains(oi) {
                    let pr = map.meta.provinces[oi]
                    bestPt = (Double(pr.x), Double(pr.y))
                    bestDist = hypot(Double(pr.x - a.x), Double(pr.y - a.y))
                } else {
                    for (pi, owner) in state.owners.enumerated() where owner == a.nation && map.meta.provinces.indices.contains(pi) {
                        let pr = map.meta.provinces[pi]
                        let d = hypot(Double(pr.x - a.x), Double(pr.y - a.y))
                        if d < bestDist { bestDist = d; bestPt = (Double(pr.x), Double(pr.y)) }
                    }
                }
                if let src = bestPt, bestDist > 4 {
                    let inOwn = a.province >= 0 && state.owners.indices.contains(a.province) && state.owners[a.province] == a.nation
                    let severed = (a.encircled == true) || (a.supplyState == "cut") || (!inOwn && (a.supplies < 25 || bestDist > 160))
                    e.geoArcs.append(.init(key: "gs-\(a.id)", fromX: src.0, fromY: src.1, toX: Double(a.x), toY: Double(a.y), kind: .supply, severed: severed))
                }
            }
        }
        // 友军水师护航连线：正在执行护航任务的舰队与其掩护的跨海运兵船队之间连出青蓝护航虚线
        if let fleets = state.fleets {
            let embarked = state.armies.filter { $0.troops > 0 && ($0.embarked == true || $0.province < 0) }
            for fl in fleets where fl.status != "lost" && fl.ships > 0 && fl.escorting == true {
                if let nearest = embarked.filter({ $0.nation == fl.nation }).min(by: {
                    hypot(Double($0.x - fl.x), Double($0.y - fl.y)) < hypot(Double($1.x - fl.x), Double($1.y - fl.y))
                }) {
                    let dist = hypot(Double(nearest.x - fl.x), Double(nearest.y - fl.y))
                    if dist > 4 && dist < 240 {
                        e.geoArcs.append(.init(key: "ge-\(fl.id)-\(nearest.id)", fromX: Double(fl.x), fromY: Double(fl.y), toX: Double(nearest.x), toY: Double(nearest.y), kind: .escort))
                    }
                }
            }
        }
        controller.effects = e
    }

    func save() {
        guard state != nil else { return }
        // Leaving the map clears the controls synchronously. Freeze the
        // inspection before yielding, and never pair it with a later world.
        let pose = captureVisit(), epoch = worldEpoch
        Task { [weak self] in
            guard let self, self.worldEpoch == epoch else { return }
            await self.saveNow(isAutosave: true, embedStatics: false, visit: pose)
        }
    }
    /// Saves and waits for the file (export needs a self-contained single-file archive on disk).
    @discardableResult func saveNow(isAutosave: Bool = false, embedStatics: Bool = false, visit: PalaceVisit? = nil) async -> Bool {
        guard let st = state, var info = currentCard(), !replayActive else { return false }
        info.visit = visit ?? captureVisit()
        let epoch = worldEpoch, ticket = WorldSaveStore.nextTicket()
        guard let data = await native.save(isAutosave: isAutosave, embedStatics: embedStatics,
                                           title: info.title, dateText: st.dateText,
                                           thumbnailMap: map), worldEpoch == epoch else {
            if epoch == worldEpoch { notice = "世界未能保存，已保留上一份存档。" }
            return false
        }
        return await commitCurrent(data, card: info, ticket: ticket)
    }

    private func commitCurrent(_ data: Data, card: ArchivedWorld, ticket: UInt64) async -> Bool {
        let url = Self.saveURL, backup = Self.backupSaveURL
        do {
            try await Task.detached(priority: .utility) {
                _ = try LocalWorldArchive.write(data, to: url, card: card, backup: backup, ticket: ticket)
            }.value
            return true
        } catch WorldSaveStore.Failure.outdated { return false }
        catch { notice = "存档写入失败，保留了旧档。\(error.localizedDescription)"; return false }
    }
    /// 导出存档: a dated copy of the current save for the share sheet (Files, AirDrop…), a backup
    /// against the 7-day expiry of a self-signed install.
    func exportCopy() async -> URL? {
        if state != nil { guard await saveNow(isAutosave: false, embedStatics: true) else { return nil } }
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
    private func refreshWashes(previous: GameState?, next: GameState) {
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

    func refreshArmies() {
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
        let groupSet = Set(controller.groupArmies)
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
        for i in groupSet where state.armies.indices.contains(i) {
            if let id = manifest.carrier(for: state.armies[i].id) { groupShips.insert(id) }
        }
        var sprites: [MapRenderer.ArmySprite] = state.armies.enumerated().compactMap { i, a in
            guard a.troops > 0, a.status != "destroyed", a.x.isFinite && a.y.isFinite,
                  manifest.carrier(for: a.id) == nil else { return nil }
            let isSel = i == selected || groupSet.contains(i)
            let crossing = manifest.crossing(a.id)
            let cult = state.nations.indices.contains(a.nation) ? (state.nations[a.nation].culture ?? "") : ""
            return MapRenderer.ArmySprite(army: i, x: a.x, y: a.y, unit: a.unit, nation: a.nation, selected: isSel, key: a.id,
                                          tier: a.troops < 2000 ? 1 : a.troops < 6000 ? 2 : 3,
                                          banner: a.banner == "ruler" ? 2 : a.banner == "general" ? 1 : 0,
                                          reorganizing: a.reorganizing ?? false,
                                          fighting: a.status == "fighting" || battleFronts.facing[a.id] != nil,
                                          facing: battleFronts.facing[a.id],
                                          retreating: a.status == "retreating",
                                          culture: cult,
                                          embarked: manifest.transportIcon(for: a),
                                          pathHash: crossing ? 0 : (a.pathHash ?? 0),
                                          pathSpeed: a.pathSpeed ?? 0,
                                          pathPoints: armyRoutes.points(id: a.id, flat: a.pathPoints), manual: a.manual,
                                          cityGate: a.cityGate, cityProvince: a.travel == "moving" ? a.destination : a.province,
                                          travel: a.travel, crossing: crossing,
                                          transfer: crossing ? manifest.transfer(for: a) : nil)
        }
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
        for (i, f) in (state.fleets ?? []).enumerated() where f.ships > 0 && f.status != "lost" {
            // One to three ships on the map for one, two to three, and four or more hulls.
            let cult = state.nations.indices.contains(f.nation) ? (state.nations[f.nation].culture ?? "") : ""
            sprites.append(MapRenderer.ArmySprite(army: -(i + 1), x: f.x, y: f.y, unit: "Fleet", nation: f.nation, selected: i == choosing || groupShips.contains(f.id), key: f.id,
                                                  tier: f.ships >= 4 ? 3 : f.ships >= 2 ? 2 : 1,
                                                  banner: (f.ships >= 4 || f.decision == "busy") ? 1 : 0,
                                                  fighting: f.decision == "busy",
                                                  culture: cult,
                                                  pathHash: f.pathHash ?? 0,
                                                  pathSpeed: f.pathSpeed ?? 0,
                                                  pathPoints: fleetRoutes.points(id: f.id, flat: f.pathPoints), manual: f.manual,
                                                  travel: f.travel, crossing: manifest.atBerth(f.id),
                                                  passenger: manifest.passenger(on: f.id)))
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
        // 兵力条与兵力字（预建国色查表，避免每步重复解析 200+ 次 CSS 十六进制字符串）。
        let badgeCount = state.armies.count + (state.fleets?.count ?? 0)
        var counts = [String: String](minimumCapacity: badgeCount)
        var ratios = [String: Float](minimumCapacity: badgeCount)
        var barColors = [String: RGB](minimumCapacity: badgeCount)
        let fallbackRGB = RGB(0.32, 0.56, 0.36)
        let nationPalette: [RGB] = map?.meta.nations.map { RGB(css: $0.color) ?? fallbackRGB } ?? []
        func nationRGB(_ n: Int) -> RGB {
            (n >= 0 && n < nationPalette.count) ? nationPalette[n] : fallbackRGB
        }
        // 兵力前加一字军情：战（交战）、退（撤退）、集（集结待发）、守（驻防）、援（回援本土）、征（出征）、行（行军）；驻扎不标。
        let showAIDebug = (controller.display.aiDebugOverlay == true)
        var debugSegs = [MapRenderer.AIDebugSegment]()
        if showAIDebug { debugSegs.reserveCapacity(state.armies.count + (state.fleets?.count ?? 0)) }
        for a in state.armies where a.troops > 0 && a.status != "destroyed" {
            guard manifest.carrier(for: a.id) == nil else { continue }
            let n = a.troops >= 10000 ? String(format: "%.1f万", Double(a.troops) / 10000) : "\(a.troops)"
            let baseText = (manifest.mark(for: a.id) ?? Self.stateMark(a)).map { $0 + " " + n } ?? n
            if showAIDebug {
                let stTag = a.aiStateLabel ?? (a.embarked == true ? "跨海航渡" : (a.status == "fighting" ? "交战中" : (a.status == "retreating" ? "撤退修整" : "待命")))
                let tPart = a.aiTalent.map { "·T\($0)" } ?? ""
                counts[a.id] = "\(baseText) [\(stTag)\(tPart)]"
                if let tx = a.aiTargetX, let ty = a.aiTargetY, tx.isFinite && ty.isFinite {
                    debugSegs.append(MapRenderer.AIDebugSegment(x0: a.x, y0: a.y, x1: tx, y1: ty, kind: a.aiLineKind ?? 1))
                }
            } else {
                counts[a.id] = baseText
            }
            let denom = max(a.troops, a.full ?? a.troops, 1)
            ratios[a.id] = Float(a.troops) / Float(denom)
            barColors[a.id] = nationRGB(a.nation)
        }
        for f in state.fleets ?? [] where f.ships > 0 && f.status != "lost" {
            let voyage = manifest.mark(on: f.id)
            let mark: String? = f.decision == "busy" ? "海战" : voyage ?? (f.decision == "attacking" ? "夺港" : f.decision == "resupply" ? "补粮" : f.travel == "moving" ? "巡航" : nil)
            let baseText = (mark.map { $0 + " " } ?? "") + "\(f.ships)艘"
            if showAIDebug {
                let rolePrefix = f.aiRoleTag.map { "\($0)·" } ?? ""
                let stTag = f.aiStateLabel ?? (mark ?? "外环警戒")
                let tPart = f.aiTalent.map { "·T\($0)" } ?? ""
                counts[f.id] = "\(baseText) [\(rolePrefix)\(stTag)\(tPart)]"
                if let tx = f.aiTargetX, let ty = f.aiTargetY, tx.isFinite && ty.isFinite {
                    debugSegs.append(MapRenderer.AIDebugSegment(x0: f.x, y0: f.y, x1: tx, y1: ty, kind: f.aiLineKind ?? 2))
                }
            } else {
                counts[f.id] = baseText
            }
            ratios[f.id] = Float(min(1, max(0.05, f.hull)))
            barColors[f.id] = nationRGB(f.nation)
        }
        if showAIDebug || !controller.aiDebugSegments.isEmpty {
            controller.aiDebugSegments = showAIDebug ? debugSegs : []
            controller.aiDebugRevision &+= 1
        }
        controller.troopTexts = counts
        controller.troopRatios = ratios
        controller.troopBarColors = barColors
        controller.armies = sprites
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
        let epoch = worldEpoch
        let result = await native.order(armyId: a.id, province: province ?? -1)
        guard epoch == worldEpoch else { return "已切换对局。" }
        let err = await finish(result)
        guard epoch == worldEpoch else { return "已切换对局。" }
        if err != nil {
            controller.route = prevRoute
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
        let err = await finish(native.fleetOrder(id: id, province: province))
        if err != nil { controller.route = prevRoute }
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
    @Published var viewLegend: [MapViewData.Entry] = []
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

    // MARK: - 存储属性（由 GameModel+MapOverlayAndActions.swift 扩展方法读写）
    @Published var customImages: [MapImage] = []
    @Published var customLabels: [MapLabel] = []
    @Published var catalog = Catalog()
    let baseCulture = Names.culture, baseReligion = Names.religion, baseCultureIds = Names.cultureIds
    var nationInfoCache: [String: (day: Int, info: NationInfo)] = [:]
    var nationalSpiritsCache: [String: (day: Int, snap: NationalSpirits.NationSpiritsSnapshot)] = [:]
    var financeInfoCache: [String: (day: Int, overview: FinanceOverview)] = [:]
    var prefetchingNations: Set<String> = []
}
