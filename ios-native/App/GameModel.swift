import SwiftUI
import UIKit
import simd
import LieguojiCore

/// The whole app's state: the launch sequence, the title screen, world generation and the running
/// game, driven by the web engine (EngineHost). Speeds follow the web: 1倍速 ≈ 10 days a second when
/// the device keeps up, 2 / 4 倍速 proportionally faster.
@MainActor final class GameModel: ObservableObject {
    enum Phase: Equatable { case splash, title, generating, founding, playing, editing }
    @Published var phase: Phase = .splash
    /// CI tour only. "settings" or "new-world" holds that title sheet open.
    @Published var tourTitle: String?
    /// CI tour only. Forces `.compact` verticalSizeClass in headless simctl mode so landscape layout (`landscapeRail` + `sidePage`) is rendered and verified.
    @Published var tourLandscape = false
    @Published private(set) var map: WorldMap? { didSet { rebuildCityByProvCache() } }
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
    let launchStore = LaunchStore()
    let bookmarks = TheaterBookmarkStore()
    let selectionRTS = SelectionRTSStore()
    let bannerToast = BannerToastStore()
    let mapOverlay = MapOverlayStore()
    private var launchTask: Task<Void, Never>?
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
    /// 5 条内置推流专线实时测速与活跃状态（443 运营商防限速 / 8765 原生主线 / 8443 容灾专线 / 局域网 / Cloudflare 边缘）。
    @Published var computeRoutes: [ComputeRouteInfo] = ComputeRouteInfo.builtInRoutes
    /// 是否正在并发竞速探测全 5 条推流专线延迟。
    @Published var probingRoutes = false {
        didSet { if cloudLink.probingRoutes != probingRoutes { cloudLink.probingRoutes = probingRoutes } }
    }
    /// 最近一次已触发地图核爆闪光的模拟天数与目标州（世界切换时重置为 -1，非 UI 观察态）。
    var lastHandledNukeDay: Int = -1
    private var lastHandledNukeProvince: Int = -1
    private var routeProbeTask: Task<Void, Never>? { didSet { lifecycle.setRouteProbeTask(routeProbeTask) } }
    private var wasPlayingBeforeBackground = false
    private var wasRemoteBeforeBackground = false
    private var pendingResumePlayAfterReconnect = false
    private var appInBackground = false
    private var resignedActive = false
    private var foregroundRecovering = false
    private var lastForegroundHandledAt: CFTimeInterval = 0
    /// v8.0.0 待玩家抉择的真实历史大事件弹窗（如德奥合并、九一八事变、闪击波兰、西安事变）
    @Published var pendingHistoricalModal: HistoricalEvents.PendingModal? = nil
    /// v14.0.0 玩家点击「暂隐看图 / 定位战区」后将事件弹窗折叠为顶部续阅条并解冻地图镜头
    @Published var eventModalMinimized: Bool = false
    /// v9.0.0 快讯不暂停模式下的顶部历史事件浮条（零打断看海）
    @Published var expressEventToast: HistoricalEvents.PendingModal? = nil
    private var expressEventTask: Task<Void, Never>?
    private var wasPlayingBeforeModal = false
    /// v15.0.0：已决议事件去重守卫（6 秒内阻断云端在途旧帧把刚刚点完的事件重新弹出导致卡死或重复暂停）。
    private var recentlyResolvedEventIds: [String: Date] = [:]
    /// v38.0.1：最近一次批阅完事件的单调时间戳，确保连续事件间留足呼吸间隔、绝不刚关一个下一毫秒直接砸脸误触。
    private var lastEventResolvedAt: CFTimeInterval = 0
    private var deferredEventPresentTask: Task<Void, Never>?
    /// v38.0.1：最近一次玩家手动调兵令（3.5 秒内可一键撤销叫停，根治手滑点错州让主力乱跑）。
    struct RecentMilitaryOrder: Identifiable, Equatable {
        let id: UUID
        let summary: String
        let armyIds: [String]
        let nation: Int
    }
    @Published var recentUndoOrder: RecentMilitaryOrder? = nil
    private var recentUndoTask: Task<Void, Never>?
    /// v8.0.0 当前对局的历史剧本推演路线（`"historical"` 史实路线 / `"sandbox"` 架空路线）
    @Published var activeHistoricalRoute: String = "historical"
    /// v17.4.0 史实自由度三档（`"strict"` 严格史实 / `"dynamic"` 动态推演 / `"sandbox"` 彻底沙盒）
    @Published var activeHistoricalFreedom: String = "dynamic"
    /// v34.0.0 阶段 E2：钢铁雄心级快捷编组 1/2/3（槽位 -> 稳定军团 ID 列表，严格按 worldEpoch 隔离）。
    @Published var rtsControlGroups: [Int: [String]] = [:]
    private var rtsControlGroupsEpoch: Int = -1
    /// v16.0.0 钢铁雄心级事件主导权（`"decide"` 亲手抉择 / `"historical"` 史实自动 / `"random"` 自由演义）
    @Published var activeEventControl: String = "decide" {
        didSet { if hudClock.activeEventControl != activeEventControl { hudClock.activeEventControl = activeEventControl } }
    }
    /// v19.0.0 无缝开卷与「卷首史话」剧本导览信息（迁入 @Observable LaunchStore，彻底隔离建世期状态广播）
    struct LaunchingBackdrop {
        let image: UIImage?
        let title: String
        let subtitle: String
        let seal: String
        let badge: String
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
                    case "cf-relay":
                        let rtt = await NativeHost.probeRelayRoute(roomCode: roomCode, timeout: 1.4)
                        return ProbeResult(id: route.id, rttMs: rtt, addressOverride: nil)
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
                    // 同局域网 <40ms 绝对优先，其次 443/8765/8443 直连优于中继
                    let penaltyA = a.id == "cf-relay" ? 60 : 0
                    let penaltyB = b.id == "cf-relay" ? 60 : 0
                    return ((a.rttMs ?? Int.max) + penaltyA) < ((b.rttMs ?? Int.max) + penaltyB)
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
    @Published var failure: String?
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
    }
    @Published var herald: Herald?
    private var heraldQueue: [Herald] = []
    private var heraldTask: Task<Void, Never>? { didSet { lifecycle.setHeraldTask(heraldTask) } }
    /// Bumped whenever a different world is opened, so the map view rebuilds.
    @Published private(set) var worldID = UUID() {
        didSet {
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
    /// 山河回放状态（正放、倒放、时间轴拖动与可续推历史节点）
    @Published var replayActive = false
    @Published var replayTimelineData: ReplayTimelineData?
    @Published var replayIndex = 0
    @Published var replayPlaying = false
    @Published var replayReversing = false
    @Published var replaySpeed = 1
    @Published var replayLoop = false
    @Published var replayAutoFocus = false
    @Published var replayComparingOpening = false
    @Published var checkpoints: [WorldCheckpoint] = []
    var lastCheckpointDay = -9999
    var checkpointBusy = false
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
    private var cachedViewRawFills: [String] = []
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
            autoTask = nil; reconnectTask = nil; loop = nil; heraldTask = nil; routeTask = nil; routeProbeTask = nil; replayTimer = nil
            pathWatcher = nil
            lock.unlock()
            for t in tasks { t?.cancel() }
            watcher?.stop()
        }
    }
    private nonisolated let lifecycle = LifecycleHandles()
    private var routeTask: Task<Void, Never>? { didSet { lifecycle.setRouteTask(routeTask) } }
    private var lastRouteQueryKey: String = ""

    /// 纯 Swift 核心引擎：建世、每日推演、指令、外交、政令与存档全部在本机 Swift（或远程 LieguojiServer）运行。
    let native = NativeHost()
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
    private(set) var lastFounding: (path: String, seconds: Double)?

    init() {
        // v14.0.0：恢复 Cloud-First 弹性默认接入九州云服 v18（断链零时间回退自动续连）+ 持续关闭所有跑马灯横幅
        if !UserDefaults.standard.bool(forKey: "v1400.cloudFirstResilient") {
            UserDefaults.standard.set(true, forKey: "remote.auto")
            UserDefaults.standard.set(true, forKey: "remote.autoAll")
            UserDefaults.standard.set(false, forKey: "remote.offlineManual")
            UserDefaults.standard.set(true, forKey: "v1010.localFirstNoMarquee")
            UserDefaults.standard.set(true, forKey: "v1400.cloudFirstResilient")
        }
        controller.play.showHeralds = false
        if UserDefaults.standard.object(forKey: "remote.auto") == nil {
            UserDefaults.standard.set(true, forKey: "remote.auto")
        }
        if UserDefaults.standard.object(forKey: "remote.autoAll") == nil {
            UserDefaults.standard.set(true, forKey: "remote.autoAll")
        }
        remoteOfflineManual = UserDefaults.standard.object(forKey: "remote.offlineManual") as? Bool ?? false
        remoteConnectionDetail = remoteOfflineManual ? "本机 Apple Silicon 0ms" : "准备接入九州云服 v20"
        // v16.9.0：全局统一内存预警清理中枢（一键释放非必需详情缓存、瓦片纹理、字图与兵模缓存，防 4GB/6GB 机 Jetsam 闪退）
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.nationInfoCache.removeAll(keepingCapacity: false)
                MapTileStreamer.shared.clearGPUCache()
                UnitArt.clearCache()
                MapLabelsView.clearImages()
                BundleArt.clearCache()
                InkPlayerHostView.clearCache()
            }
        }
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

    /// v17.1.1：使「标准架空」预览网格始终与 `NativeHost.selectedResolutionTier`（20K / 60K / 120K）100% 一致，
    /// 彻底修复已装热更包（默认 60K）时预览图用 20K 生成导致进图大陆完全不符的严重错位！
    func refreshPreviewInputsForActiveTier() {
        guard let url = Bundle.main.url(forResource: "World", withExtension: nil) else { return }
        let wanted = NativeHost.selectedResolutionTier
        if previewInputs != nil && previewInputsTier == wanted { return }
        let hotRoot = HotPackManager.rootURL
        Task { [weak self] in
            let loaded = try? await Task.detached(priority: .userInitiated) {
                try MeshCatalog.loadPreviewInputs(tier: wanted, hotPackRoot: hotRoot, bundleWorldURL: url)
            }.value
            guard let self, let loaded else { return }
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
        map = nextMap
        worldID = nextID
        return nextID
    }

    /// Opens the map editor on a template terrain (drawn over, or replaced by open sea).
    func openEditor(_ options: NewWorld) {
        let tier = NativeHost.selectedResolutionTier
        let activeInputs: PreviewWorld.Inputs
        if tier != .standard20K, let worldURL = Bundle.main.url(forResource: "World", withExtension: nil),
           let hd = try? MeshCatalog.loadPreviewInputs(tier: tier, hotPackRoot: HotPackManager.rootURL, bundleWorldURL: worldURL) {
            activeInputs = hd.inputs
        } else if let fallback = previewInputs {
            activeInputs = fallback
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
        let heights = PreviewWorld.cachedHeights(activeInputs, seed: seed, template: options.template, citiesHint: options.provinceCount)
        let ed = MapEditor(inputs: activeInputs, heights: heights, seed: seed, template: options.template, controller: controller)
        ed.nations = min(ed.maxNations, options.nations)
        ed.provinces = min(ed.maxProvinces, options.provinceCount)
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
    func closeEditor() { detachEditor(); controller.editorMap = nil; controller.mode = .political; phase = .title }

    /// Founds the world on the drawn terrain: the engine runs its climate, rivers, settlement and
    /// opening on these heights; the drawn map stays on screen while it does.
    func foundCustomWorld(_ ed: MapEditor) async {
        failure = nil
        worldEpoch &+= 1
        let epoch = worldEpoch
        controller.foundingStage = 0
        let o = editorOptions
        o.climate.apply()
        var json: [String: Any] = ["climate": o.climate.json, "template": ed.template, "count": ed.nations, "cityCount": max(ed.nations, ed.provinces), "seed": ed.seed,
                                   "relations": o.relations, "naming": o.naming, "cultures": Names.cultureIds.filter { o.cultures.contains($0) },
                                   "heights": Data(ed.heights).base64EncodedString()]
        // 划定列国: the drawn states (their land and capitals) found the world as laid out.
        if let layout = ed.layout { json["layout"] = layout; json["count"] = layout["seeds"]?.count ?? ed.nations }
        guard let text = String(data: (try? JSONSerialization.data(withJSONObject: json)) ?? Data(), encoding: .utf8) else { return }
        detachEditor()
        map = ed.map
        controller.reveal = 1
        phase = .founding
        let settled = Date()
        var made = Self.nativeOptions(seed: ed.seed, template: ed.template, nations: ed.nations, provinces: max(ed.nations, ed.provinces), relations: o.relations,
                                      naming: o.naming, cultures: o.cultures, climate: o.climate)
        made.heights = ed.heights
        made.customProvinces = ed.customProvinceCells
        if let layout = ed.layout, let seeds = layout["seeds"], let owners = layout["owners"] { made.layout = (seeds, owners); made.count = seeds.count }
        do {
            let founded = try await found(made, webOptions: text, epoch: epoch)
            guard epoch == worldEpoch else { return }
            let world: WorldMap
            switch founded {
            case .native(let made):
                world = try await adoptNative(made, rebelMode: o.rebelMode)
                controller.editorMap = world; controller.editorSeaDirty = true; controller.editorRevision &+= 1
            case .web(let built):
                world = try await open(built)
                try checkWorld(epoch)
                // The engine's world (rivers, cities, names) replaces the drawn preview in place.
                controller.editorMap = world; controller.editorSeaDirty = true; controller.editorRevision &+= 1
                controller.foundingStage = 3
                try await handOver(applyNewWorldRules: true, rebelMode: o.rebelMode)
            }
            guard epoch == worldEpoch else { return }
            let wait = 2.6 - Date().timeIntervalSince(settled)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard epoch == worldEpoch else { return }
            controller.editorMap = nil
            phase = .playing; controller.interactive = true
            ensureCloudConnectedNow()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self, self.worldEpoch == epoch, self.phase == .playing else { return }
                await self.archiveCurrent()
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
    private static let foundingLimit: Double = 180
    /// Bumped when another world is begun: whatever the last one still had under way is dropped.
    var worldEpoch = 0
    private func checkWorld(_ epoch: Int) throws {
        guard epoch == worldEpoch else { throw CancellationError() }
    }
    /// v16.2.0 由 GameModel 统一托管开局协程，彻底修复 TitleView.onDisappear 误杀刚触发的剧本加载任务，并防快速连点重入。
    func launchNewWorld(_ options: NewWorld) {
        guard !launchStore.launchInFlight else { return }
        launchStore.launchInFlight = true
        prepareLaunch(for: options)
        launchTask?.cancel()
        launchTask = Task { @MainActor [weak self] in
            defer { self?.launchStore.launchInFlight = false }
            await self?.generate(options)
        }
    }

    func launchHistoricalScenario(_ scenario: HistoricalScenario, preview: UIImage? = nil) {
        guard !launchStore.launchInFlight else { return }
        launchStore.launchInFlight = true
        prepareLaunch(forScenario: scenario, preview: preview)
        launchTask?.cancel()
        launchTask = Task { @MainActor [weak self] in
            defer { self?.launchStore.launchInFlight = false }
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
        launchStore.revealStarted = true
        launchStore.autoCountdown = 0
        releaseBriefingContinuation()
    }

    func pinLaunchBriefing() {
        launchStore.briefingPinned = true
        launchStore.autoCountdown = 0
        briefingAutoTask?.cancel()
        briefingAutoTask = nil
    }

    /// 放弃: the founding is abandoned, the busy engine replaced, and the title comes back.
    func cancelGeneration() {
        releaseBriefingContinuation()
        worldEpoch &+= 1
        publishGeneration &+= 1
        publishPending = false
        launchTask?.cancel()
        launchTask = nil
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
        launchStore.reset()
        pendingHistoricalModal = nil
        eventModalMinimized = false
        controller.modalOpen = false
        controller.interactive = false; controller.drifting = true; controller.reveal = 1
        phase = .title
    }

    /// A fresh random world for the title backdrop, generated on the device by the Swift ports.
    func loadBackdrop() async {
        guard map == nil, let url = Bundle.main.url(forResource: "World", withExtension: nil) else { return }
        let built = try? await Task.detached(priority: .userInitiated) { () throws -> (PreviewWorld.Inputs, WorldMap) in
            let base = try WorldMap.load(directory: url)
            let inputs = PreviewWorld.Inputs(base: base, grid: try TerrainGraph(data: Data(contentsOf: url.appendingPathComponent("grid20k.bin"))),
                                             document: try TerrainDocument(data: Data(contentsOf: url.appendingPathComponent("doc20k.bin"))))
            let template = Names.templates.randomElement()?.id ?? "continents"
            return (inputs, PreviewWorld.build(inputs, seed: String(UInt32.random(in: 0...UInt32.max)), template: template, nations: 8, cities: 80))
        }.value
        if let built {
            previewInputs = built.0
            previewInputsTier = .standard20K
            previewInputsRevision &+= 1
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
        /// One city per province; dynamically scales with selected mesh tier (20K=480, 60K=1200, 120K=2400).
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
            controller.foundingStage = 0
            controller.reveal = 0
            generationNote = "正在勘测所选山河模板"
        } else {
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
            keyFocus: "原作构造地质 · 树状水系 · 自由演义",
            highlights: []
        )
        if options.launchPreview == nil, let inputs = previewInputs {
            let seed = options.seed.isEmpty ? String(UInt32.random(in: 0...UInt32.max)) : options.seed
            let tpl = options.template
            let n = options.nations
            let cities = options.provinceCount
            Task { @MainActor [weak self] in
                let res = await Task.detached(priority: .userInitiated) {
                    terrainThumbnail(inputs, seed: seed, template: tpl, previewNations: n, cities: cities, showNations: true)
                }.value
                guard let self, self.phase == .founding, let img = res?.image else { return }
                if let cur = self.launchingBackdrop, cur.image == nil {
                    self.launchingBackdrop = LaunchingBackdrop(
                        image: img, title: cur.title, subtitle: cur.subtitle, seal: cur.seal, badge: cur.badge,
                        overview: cur.overview, keyFocus: cur.keyFocus, highlights: cur.highlights
                    )
                }
            }
        }
    }

    func prepareLaunch(forScenario sc: HistoricalScenario, preview: UIImage? = nil) {
        let customHash = (sc.customHeightsBase64?.count ?? 0) ^ (sc.customOwnerGridBase64?.count ?? 0)
        let cacheKey = "\(sc.id)|\(sc.region.rawValue)|\(sc.nations.count)|\(customHash)|1080"
        let resolvedPreview = preview ?? HistoricalThumbnailCache.shared.image(for: cacheKey)
        let routeTag = (sc.eventControl == "decide") ? "亲手抉择" : ((sc.historicalRoute == "sandbox") ? "架空演义" : "史实路线")
        let brief = HistoricalScenarios.briefing(for: sc.id)
        let overviewText = sc.description.isEmpty ? (brief?.preface ?? sc.subtitle) : sc.description
        let focusText = brief?.keyFocus ?? sc.subtitle
        let highlightLines: [String] = {
            if let rec = brief?.recommended, !rec.isEmpty {
                return rec.prefix(3).map { "\($0.name)（\($0.tag)）：\($0.tip)" }
            }
            return sc.nations.prefix(3).map { "\($0.name) · 都\($0.capitalName)" }
        }()
        let granTitle = (sc.provinceGranularity.flatMap(AuthoredProvinceTopology.ProvinceGranularity.init(rawValue:)) ?? .fine).title
        prepareLaunch(
            title: sc.title,
            subtitle: "\(sc.yearDisplayText) · \(sc.eraName) · \(routeTag)",
            seal: "史",
            badge: "\(sc.nations.count) 政权 · \(granTitle) · \(sc.region.title)",
            preview: resolvedPreview,
            phase: .founding,
            overview: overviewText,
            keyFocus: focusText,
            highlights: highlightLines
        )
        if resolvedPreview == nil, let inputs = previewInputs {
            Task { @MainActor [weak self] in
                let img = await Task.detached(priority: .userInitiated) {
                    HistoricalThumbnailCache.renderScenario(sc, inputs: inputs)
                }.value
                guard let self, let img else { return }
                HistoricalThumbnailCache.shared.store(img, for: cacheKey)
                if self.phase == .founding, let cur = self.launchingBackdrop, cur.image == nil {
                    self.launchingBackdrop = LaunchingBackdrop(
                        image: img, title: cur.title, subtitle: cur.subtitle, seal: cur.seal, badge: cur.badge,
                        overview: cur.overview, keyFocus: cur.keyFocus, highlights: cur.highlights
                    )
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

    /// 等待新挂载的 MapView 完成首帧布局与相机初始化，确保开卷动画与镜头推拉 100% 落在新地图上不跳帧、不闪屏。
    private func waitForMapMount(after token: Int) async {
        let deadline = CACurrentMediaTime() + 0.45
        while controller.mapMountToken == token && CACurrentMediaTime() < deadline {
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
    }

    /// 新世界由 Swift 本机一次性建成，并在开卷动画前就启用本作规则（名号多样与国色分明），
    /// 令开卷阶段浮现的每一处版图色块、国号与疆界和进入推演后完全一致，彻底杜绝生成途中变名变色。
    func generate(_ options: NewWorld) async {
        CrashBreadcrumb.mark("gen.start.\(options.template)")
        pause(saving: false, fetchFullState: false)
        releaseBriefingContinuation()
        failure = nil
        pendingHistoricalModal = nil
        eventModalMinimized = false
        wasPlayingBeforeModal = false
        recentlyResolvedEventIds.removeAll()
        expressEventTask?.cancel()
        expressEventTask = nil
        expressEventToast = nil
        controller.modalOpen = false
        launchStore.readyToEnter = false
        launchStore.revealStarted = false
        launchStore.briefingPinned = false
        launchStore.autoCountdown = 0
        worldEpoch &+= 1
        let epoch = worldEpoch
        controller.foundingStage = 0
        generationNote = "正在生成地形"
        controller.drifting = false
        controller.reveal = 0
        controller.armies = []
        controller.troopTexts = [:]
        controller.troopRatios = [:]
        controller.troopBarColors = [:]
        controller.effects = MapEffects()
        controller.activeHistoricalRegion = options.historicalScenario?.region.rawValue ?? ""
        activeHistoricalRoute = options.historicalScenario?.historicalRoute ?? "historical"
        activeHistoricalFreedom = (activeHistoricalRoute == "sandbox") ? "sandbox" : "dynamic"
        activeEventControl = options.historicalScenario?.eventControl ?? (options.historicalScenario != nil ? "decide" : "historical")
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
        let seed = options.seed.isEmpty ? String(UInt32.random(in: 0...UInt32.max)) : options.seed
        // v16.3.0 官方历史剧本 LZFSE 磁盘快照秒载快路径：命中本地快照跳过 100% 地形网格生成、4200 城投影匹配与路网构建（加载耗时直降 ≥80%）！
        let scenarioCacheKey: String? = {
            guard options.seed.isEmpty, let sc = options.historicalScenario else { return nil }
            return ScenarioSnapshotCache.cacheKey(
                scenario: sc,
                tier: NativeHost.selectedResolutionTier,
                rebelMode: options.rebelMode,
                relations: options.relations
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
                    controller.foundingStage = 2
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
                    guard let mapData = opened.map else { throw EngineError.message("剧本快照缺少地图") }
                    let finalStateData = (await native.state()) ?? opened.state
                    let loaded = try await Task.detached(priority: .userInitiated) { () throws -> (WorldMap, GameState, MapLayers.Prepared) in
                        try autoreleasepool {
                            struct Saved: Decodable { let bin: String; let meta: WorldMeta }
                            let m = try JSONDecoder().decode(Saved.self, from: mapData)
                            guard let bin = Data(base64Encoded: m.bin) else { throw EngineError.message("剧本快照损坏") }
                            var w = try WorldMap(binary: bin, meta: m.meta)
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
                            return (w, st, MapLayers.prepare(w))
                        }
                    }.value
                    try checkWorld(epoch)
                    MapLabelsView.clearImages()
                    BundleArt.clearCache()
                    InkPlayerHostView.clearCache()
                    MapRenderer.prepared = loaded.2
                    mountBefore = controller.mapMountToken
                    state = nil; controller.world = nil; controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]; controller.effects = MapEffects(); controller.seaPorts = []
                    controller.reveal = 0
                    switchWorld(to: loaded.0)
                    controller.snapArmies = true
                    apply(loaded.1)
                    lastSavedDay = loaded.1.day
                    controller.foundingStage = 3
                    generationNote = ""
                    phase = .founding
                    world = loaded.0
                    loadedFromScenarioCache = true
                } else {
                let founded = try await found(made, webOptions: text, epoch: epoch)
                guard epoch == worldEpoch else { return }
                CrashBreadcrumb.mark("gen.founded")
                switch founded {
                case .native(let created):
                    MapLabelsView.clearImages()
                    BundleArt.clearCache()
                    InkPlayerHostView.clearCache()
                    let loaded = try await decodeFinalNative(created, epoch: epoch, prepareLayers: true, rebelMode: options.rebelMode)
                    guard epoch == worldEpoch else { return }
                    CrashBreadcrumb.mark("gen.decoded")
                    if let layers = loaded.layers { MapRenderer.prepared = layers }
                    mountBefore = controller.mapMountToken
                    state = nil; controller.world = nil; controller.armies = []; controller.troopTexts = [:]; controller.troopRatios = [:]; controller.troopBarColors = [:]; controller.effects = MapEffects(); controller.seaPorts = []
                    controller.reveal = 0
                    switchWorld(to: loaded.world)
                    controller.snapArmies = true
                    apply(loaded.state)
                    lastSavedDay = loaded.state.day
                    controller.foundingStage = 3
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
                    controller.foundingStage = 3
                    try await handOver(applyNewWorldRules: true, rebelMode: options.rebelMode)
                    guard epoch == worldEpoch else { return }
                    generationNote = ""
                }
                }
            }
            // `founded`（含约 10MB 建世 JSON 中间体）已在内层作用域释放，再挂载新 MapView 并进入副本导览 → 生宣墨晕展开。
            await waitForMapMount(after: mountBefore)
            guard epoch == worldEpoch else { return }
            CrashBreadcrumb.mark("gen.mounted")
            // v24.0.0 加载前完整展示「副本卷首导览」：若非 CI 巡览且有副本导览卡片，先展示就绪状态，支持随时轻触「启卷展图」或 5 秒后自动墨晕展卷！
            if !ShotTour.on, launchingBackdrop != nil {
                launchStore.readyToEnter = true
                generationNote = "山河舆图已就绪"
                if let cur = launchingBackdrop {
                    let actualProvCount = world.meta.provinces.count
                    let updatedBadge: String
                    if let sc = options.historicalScenario {
                        updatedBadge = "\(sc.nations.count) 政权 · \(actualProvCount) 州郡 · \(sc.region.title)"
                    } else {
                        updatedBadge = "\(world.meta.nations.count) 国 · \(actualProvCount) 州郡"
                    }
                    launchingBackdrop = LaunchingBackdrop(
                        image: cur.image, title: cur.title, subtitle: cur.subtitle, seal: cur.seal,
                        badge: updatedBadge, overview: cur.overview, keyFocus: cur.keyFocus, highlights: cur.highlights
                    )
                }
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    guard self.worldEpoch == epoch else { cont.resume(); return }
                    if self.launchStore.revealStarted { cont.resume(); return }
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
            launchStore.revealStarted = true
            // 卷首导览轻柔淡出至空白温润生宣，再展开经典全屏水墨晕染（彻底杜绝遮挡前 25% 墨晕！）
            if !ShotTour.on {
                try? await Task.sleep(nanoseconds: 260_000_000)
                guard epoch == worldEpoch else { return }
            }
            await rise(epoch)
            guard epoch == worldEpoch else { return }
            CrashBreadcrumb.mark("play.enter")
            generationNote = ""
            launchingBackdrop = nil
            launchStore.readyToEnter = false
            launchStore.revealStarted = false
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
            // v24.0.0 根治开局 1.5s 双次 66MB 序列化堵死「开始」按钮：
            // 延后至开局 6 秒且仅在非推演态执行**单次**压缩落盘并复用同一份 Data 给快照缓存与主存档，0ms 绝不抢占玩家首次点击「开始」！
            let shouldCacheSnapshot = !loadedFromScenarioCache && scenarioCacheKey != nil
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard let self, self.worldEpoch == epoch, self.phase == .playing else { return }
                await self.archiveCurrent()
                guard self.worldEpoch == epoch, self.phase == .playing, self.remoteAddress == nil else { return }
                guard !self.playing else { return }
                if let snapData = await self.native.save() {
                    guard self.worldEpoch == epoch, self.phase == .playing else { return }
                    if shouldCacheSnapshot, let key = scenarioCacheKey {
                        ScenarioSnapshotCache.storeAsync(key: key, rawSaveData: snapData)
                    }
                    let url = Self.saveURL, card = Self.currentCardURL, info = self.currentCard()
                    let dayNow = self.state?.day ?? 0
                    await Task.detached(priority: .utility) {
                        if (try? snapData.write(to: url, options: .atomic)) != nil,
                           let info, let raw = try? JSONEncoder().encode(info) {
                            try? raw.write(to: card, options: .atomic)
                        }
                    }.value
                    self.lastSavedDay = dayNow
                    self.lastSaveTime = Date()
                }
                CrashBreadcrumb.mark("play.autosave")
            }
        } catch {
            guard epoch == worldEpoch else { return }
            CrashBreadcrumb.mark("gen.error")
            failure = error.localizedDescription
            toTitle()
        }
    }

    /// v24.0.0 经典生宣墨晕展开：3.2s 完整无遮挡水墨浸润海陆山川与列国色块，轻触屏幕任意位置或右上角「跳过展卷」即刻入局！
    private func rise(_ epoch: Int) async {
        controller.interactive = false
        controller.reveal = 0
        if !ShotTour.on { await playReveal(from: 0.01, duration: 3.2, push: true, publishProgress: false, while: { self.worldEpoch == epoch }); return }
        // CI waits on these frames: the clock is pinned to each stage in turn while its shot is taken.
        let shots: [(at: Float, name: String)] = [(0.03, "02-founding"), (0.10, "02a-sea"), (0.24, "02b-rise"), (0.36, "02c-ink"), (0.62, "02d-states"), (0.80, "02e-borders")]
        for shot in shots {
            controller.reveal = shot.at
            await Task.yield()
            try? await Task.sleep(nanoseconds: 120_000_000)
            await ShotTour.shoot(shot.name)
        }
        controller.reveal = 1
    }

    /// 判定一段磁盘存档字节是否为原生 Swift 存档（支持未压缩 JSON、`LGJ v3` LZ4 压缩头 `LGCZ` 与紧凑二进制 `LGC2`）。
    private nonisolated static func isNativeSwiftSave(_ data: Data) -> Bool {
        if WireCodec.isCompressed(data) || NativeEngine.isCompactComputeFormat(data) { return true }
        let quote = "\""
        return data.starts(with: Array(("{" + quote + "format" + quote + ":" + quote + NativeEngine.saveFormat + quote).utf8))
    }

    func continueGame() async {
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
        worldEpoch &+= 1
        let epoch = worldEpoch
        phase = .generating; failure = nil; generationNote = "正在读取存档"
        let mountBefore = controller.mapMountToken
        do {
            let saveURL = Self.saveURL
            let data = try await Task.detached(priority: .userInitiated) { try Data(contentsOf: saveURL) }.value
            let world: WorldMap
            if Self.isNativeSwiftSave(data) {
                // A Swift save: the full run and its geometry, no replay.
                let opened = try await native.open(data, world: epoch)
                try checkWorld(epoch)
                nativeRevision = opened.revision
                await applyCloud()
                try checkWorld(epoch)
                await native.enableAppRules()
                try checkWorld(epoch)
                guard let mapData = opened.map else { throw EngineError.message("存档缺少地图") }
                let loaded = try await Task.detached(priority: .userInitiated) { () throws -> (WorldMap, GameState, MapLayers.Prepared) in
                    try autoreleasepool {
                        struct Saved: Decodable { let bin: String; let meta: WorldMeta }
                        let m = try JSONDecoder().decode(Saved.self, from: mapData)
                        guard let bin = Data(base64Encoded: m.bin) else { throw EngineError.message("地图数据损坏") }
                        let w = try WorldMap(binary: bin, meta: m.meta)
                        let openSt: GameState
                        if let directSt = EngineService.takeDirectState(opened.state) { openSt = directSt }
                        else if let binSt = BinaryStateWire.decode(opened.state) { openSt = binSt }
                        else { openSt = try JSONDecoder().decode(GameState.self, from: opened.state) }
                        return (w, openSt, MapLayers.prepare(w))
                    }
                }.value
                try checkWorld(epoch)
                CrashBreadcrumb.mark("cont.decoded")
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
                controller.reveal = 0
                controller.world = nil
                switchWorld(to: loaded.0)
                apply(loaded.1); lastSavedDay = loaded.1.day
                world = loaded.0
            } else {
                let saved = String(decoding: data, as: UTF8.self)
                let webHost = ensureLegacyEngine()
                await Task.yield()
                let restored = try await webHost.call("load(text)", ["text": saved])
                try checkWorld(epoch)
                controller.reveal = 0
                world = try await open(restored)
                try checkWorld(epoch)
                try await handOver()
            }
            try checkWorld(epoch)
            generationNote = ""
            launchingBackdrop = nil
            await reveal(world, mountBefore: mountBefore)
            try checkWorld(epoch)
            merchantClock = 0
            lastMerchantWallTime = CACurrentMediaTime()
            pageOpen = false
            controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
            controller.modalOpen = false
            controller.wakeForPlay(clearModal: true)
            CrashBreadcrumb.mark("cont.playing")
            ensureCloudConnectedNow()
        } catch { if epoch == worldEpoch { CrashBreadcrumb.mark("cont.error"); launchingBackdrop = nil; failure = "存档无法读取：\(error.localizedDescription)"; phase = .title } }
    }

    private func open(_ text: String) async throws -> WorldMap {
        let epoch = worldEpoch
        let keeps = phase == .founding
        let loaded = try await Task.detached(priority: .userInitiated) { () throws -> (WorldMap, GameState, MapLayers.Prepared?) in
            let decoded = try JSONDecoder().decode(LoadedWorld.self, from: Data(text.utf8))
            guard let bin = Data(base64Encoded: decoded.bin) else { throw EngineError.message("地图数据损坏") }
            let world = try WorldMap(binary: bin, meta: decoded.meta)
            // A new map view will be built (a loaded save): its layers are prepared here, off the main thread.
            return (world, decoded.state, keeps ? nil : MapLayers.prepare(world))
        }.value
        try checkWorld(epoch)
        return show(loaded.0, loaded.1, layers: loaded.2)
    }
    /// 先启用云端调校与本作规则（NameVariety / NationColors / 兵种 / 叛乱模式），再将最终国名与国色写入 WorldMap，
    /// 保证开卷前后的国家名称与颜色 100% 统一，绝不中途跳变。
    private func decodeFinalNative(_ made: NativeHost.Made, epoch: Int, prepareLayers: Bool, rebelMode: String? = nil) async throws -> (world: WorldMap, state: GameState, layers: MapLayers.Prepared?) {
        guard let mapData = made.map else { throw EngineError.message("新世界缺少地图") }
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
                struct Saved: Decodable { let bin: String; let meta: WorldMeta }
                let m = try JSONDecoder().decode(Saved.self, from: mapData)
                guard let bin = Data(base64Encoded: m.bin) else { throw EngineError.message("地图数据损坏") }
                var world = try WorldMap(binary: bin, meta: m.meta)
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
                if let labels = finalState.labels { world.meta.labels = labels }
                return (world, finalState, prepareLayers ? MapLayers.prepare(world) : nil)
            }
        }.value
    }
    /// 本机 Swift 建好的世界（NativeHost.create）：先完成规则生效与国名国色同步，再一次性呈现在地图上。
    private func adoptNative(_ made: NativeHost.Made, rebelMode: String? = nil) async throws -> WorldMap {
        let epoch = worldEpoch
        let keeps = phase == .founding
        let loaded = try await decodeFinalNative(made, epoch: epoch, prepareLayers: !keeps, rebelMode: rebelMode)
        try checkWorld(epoch)
        controller.snapArmies = true
        state = nil
        let world = show(loaded.world, loaded.state, layers: loaded.layers)
        controller.foundingStage = 3
        return world
    }
    /// The decoded world on screen (shared by open and adoptNative).
    private func show(_ world: WorldMap, _ first: GameState, layers: MapLayers.Prepared?) -> WorldMap {
        let loaded = (world, first)
        if let layers { MapRenderer.prepared = layers }
        if phase == .founding, let shown = map, shown.vertices.count == loaded.0.vertices.count, shown.cellCount == loaded.0.cellCount, shown.province.count == loaded.0.province.count, shown.meta.provinces.count == loaded.0.meta.provinces.count {
            // The device-built preview has the same geometry: keep its map view (rebuilding the Metal
            // map and every label here was the hitch before entering the world); only states and names update.
            map = loaded.0; lastSubmittedOwners = loaded.0.meta.provinces.map(\.nation); controller.world = loaded.0
        } else {
            controller.world = nil
            switchWorld(to: loaded.0)
        }
        apply(loaded.1)
        lastSavedDay = loaded.1.day
        return loaded.0
    }

    /// Land rises from the sea, then the states' colours wash over it (seamless ~1.15s ink unroll after Metal map is mounted).
    private func reveal(_ world: WorldMap, mountBefore: Int? = nil) async {
        controller.interactive = false
        controller.reveal = 0.06
        if let token = mountBefore { await waitForMapMount(after: token) }
        else { try? await Task.sleep(nanoseconds: 32_000_000) }
        phase = .playing
        await playReveal(from: 0.06, duration: 1.15, push: controller.play.introCamera)
        controller.interactive = true
    }

    /// Plays a reveal on the map's display link, smooth at the screen's rate.
    /// `publishProgress`: only publish intermediate `@Published reveal` ticks when a UI progress card (`FoundingView`)
    /// is reading it; on Title Screen & Continue reveal, the GPU display link drives reveal at 60fps with zero SwiftUI diffing!
    func playReveal(from start: Float = 0, duration: Double, push: Bool = false, publishProgress: Bool = false, while keep: () -> Bool = { true }) async {
        controller.reveal = start
        controller.animateReveal(from: start, to: 1, duration: duration, push: push)
        let sleepNs: UInt64 = publishProgress ? 180_000_000 : 120_000_000
        // v17.1.1：硬截止壁钟兜底，即便展卷中途切后台或 CADisplayLink 暂停也绝不会永久卡死在 99%！
        let deadline = CACurrentMediaTime() + max(0.5, duration) + 1.25
        while !controller.revealDone && keep() && CACurrentMediaTime() < deadline {
            try? await Task.sleep(nanoseconds: sleepNs)
            if publishProgress {
                controller.reveal = controller.revealNow ?? 1
            }
        }
        // Cut short (the title left for a new world): the next reveal owns the map from here.
        if keep() { controller.reveal = 1 }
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
        pause(saving: remoteAddress == nil, fetchFullState: false); dismissHerald()
        if remoteAddress == nil {
            save()
        } else {
            Task { [weak self] in _ = await self?.native.parkForBackground() }
        }
        controller.activeHistoricalEra = ""
        GameFeel.shared.setHistoricalEra("")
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
        if replayActive {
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
        let opened = try await native.open(Data(text.utf8), world: epoch)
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
        guard controller.onHits != nil, controller.reveal >= 1, controller.play.showArmies else { return }
        var before = [String: Int](); for x in a.armies { before[x.id] = x.troops }
        var byProvince = [Int: (x: Float, y: Float, n: Int, loss: Int)]()
        for x in b.armies where x.province >= 0 && x.x.isFinite && x.y.isFinite {
            guard let t = before[x.id], t > x.troops, x.status == "fighting" || x.status == "retreating" else { continue }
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
    func apply(_ rawNext: GameState, fromSlimStream: Bool = false) {
        if replayActive { return }
        let previous = state
        // 严格单调日序守卫：推演中绝不允许任何迟到的 ahead / state() / syncRemoteStream / handoff 旧帧把世界和军队拉回！
        // 仅在暂停态（读档/继续/回溯）或首帧（previous == nil）允许日期回退。
        if playing, let previous, rawNext.day < previous.day { return }
        // v11 精简流增量合并：服务端在未变化时将静态低频数组置 nil、重复事件置 []、疆域发 ownersDelta，客户端自动平滑还原。
        var next = rawNext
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
            if next.fleets == nil { next.fleets = previous.fleets }
            if next.ports == nil { next.ports = previous.ports }
            if next.forts == nil { next.forts = previous.forts }
            if next.holy == nil { next.holy = previous.holy }
            if next.wonders == nil { next.wonders = previous.wonders }
            if next.ruins == nil { next.ruins = previous.ruins }
            if next.yards == nil { next.yards = previous.yards }
            if next.events.isEmpty && !previous.events.isEmpty { next.events = previous.events }
            if next.armyDeltaMode == true {
                var order = previous.armies.map(\.id)
                var merged = Dictionary(uniqueKeysWithValues: previous.armies.map { ($0.id, $0) })
                for var a in next.armies {
                    if let prev = merged[a.id] {
                        if let ph = a.pathHash, ph != 0, a.pathPoints == nil, prev.pathHash == ph {
                            a.pathPoints = prev.pathPoints
                            if a.pathSpeed == nil { a.pathSpeed = prev.pathSpeed }
                        }
                    } else {
                        order.append(a.id)
                    }
                    merged[a.id] = a
                }
                if let rem = next.removedArmyIds, !rem.isEmpty {
                    let remSet = Set(rem)
                    for rid in rem { merged.removeValue(forKey: rid) }
                    order.removeAll { remSet.contains($0) }
                }
                next.armies = order.compactMap { merged[$0] }
                next.armyDeltaMode = false
                next.removedArmyIds = nil
            } else if !previous.armies.isEmpty {
                let prevById = Dictionary(previous.armies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                for i in next.armies.indices {
                    if let ph = next.armies[i].pathHash, ph != 0, next.armies[i].pathPoints == nil,
                       let prev = prevById[next.armies[i].id], prev.pathHash == ph {
                        next.armies[i].pathPoints = prev.pathPoints
                        if next.armies[i].pathSpeed == nil { next.armies[i].pathSpeed = prev.pathSpeed }
                    }
                }
            }
            if next.fleetDeltaMode == true, let prevFleets = previous.fleets {
                var order = prevFleets.map(\.id)
                var merged = Dictionary(uniqueKeysWithValues: prevFleets.map { ($0.id, $0) })
                for var f in next.fleets ?? [] {
                    if let prev = merged[f.id] {
                        if let ph = f.pathHash, ph != 0, f.pathPoints == nil, prev.pathHash == ph {
                            f.pathPoints = prev.pathPoints
                            if f.pathSpeed == nil { f.pathSpeed = prev.pathSpeed }
                        }
                    } else {
                        order.append(f.id)
                    }
                    merged[f.id] = f
                }
                if let rem = next.removedFleetIds, !rem.isEmpty {
                    let remSet = Set(rem)
                    for rid in rem { merged.removeValue(forKey: rid) }
                    order.removeAll { remSet.contains($0) }
                }
                next.fleets = order.compactMap { merged[$0] }
                next.fleetDeltaMode = false
                next.removedFleetIds = nil
            } else if var fl = next.fleets, let prevFleets = previous.fleets, !prevFleets.isEmpty {
                let prevById = Dictionary(prevFleets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                var patched = false
                for i in fl.indices {
                    if let ph = fl[i].pathHash, ph != 0, fl[i].pathPoints == nil,
                       let prev = prevById[fl[i].id], prev.pathHash == ph {
                        fl[i].pathPoints = prev.pathPoints
                        if fl[i].pathSpeed == nil { fl[i].pathSpeed = prev.pathSpeed }
                        patched = true
                    }
                }
                if patched { next.fleets = fl }
            }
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
                if isResolvedNews && !pauseForResolvedNews && !ShotTour.on {
                    recentlyResolvedEventIds[modal.id] = Date()
                    expressEventToast = modal
                    expressEventTask?.cancel()
                    expressEventTask = Task { @MainActor [weak self] in
                        guard let self else { return }
                        let res = await self.native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: 0)
                        if !res.ok {
                            try? await Task.sleep(nanoseconds: 240_000_000)
                            _ = await self.native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: 0)
                        }
                        if let data = res.state, let resolved = await Self.decode(GameState.self, from: data), !self.playing {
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
            if pendingHistoricalModal?.resolved == true {
                pendingHistoricalModal = nil
                eventModalMinimized = false
                controller.modalOpen = false
            }
        }
        state = next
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
            }
            GameFeel.shared.setHistoricalEra(eraId)
        } else if !controller.activeHistoricalEra.isEmpty {
            controller.activeHistoricalEra = ""
            GameFeel.shared.setHistoricalEra("")
        }
        var newEvents: [GameState.Event] = []
        if let previous {
            if previous.events != next.events {
                let seen = Set(previous.events.map(\.text))
                newEvents = next.events.filter { !seen.contains($0.text) }
            }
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
        let ports = (next.ports ?? []).map { SIMD2<Float>($0.x, $0.y) }
        if ports != controller.seaPorts { controller.seaPorts = ports }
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
        // 同步活跃四季天气与灾丰州郡至 GPU 着色缓冲与 60fps 大气粒子层。
        if let meta = map?.meta {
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
        refreshLanes()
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

    /// 观战巡弋导演镜头：开启后在推演期间自动、平滑地巡礼天下最激烈的大战、危急围城或海战前线；玩家触碰地图后自动礼让 12 秒。
    private func maybeDirectorCruise(_ next: GameState) {
        guard playing, controller.play.directorCruise, !pageOpen, !replayActive, let map else { return }
        let now = CACurrentMediaTime()
        guard now - controller.lastUserTouchTime > 12.0, now - lastDirectorCruiseTime > 7.5 else { return }
        var targets = [(x: Double, y: Double)]()
        // 1. 激战中的陆战接触点
        for pair in (next.contacts ?? []).prefix(3) where pair.count == 2 && next.armies.indices.contains(pair[0]) && next.armies.indices.contains(pair[1]) {
            let a = next.armies[pair[0]], b = next.armies[pair[1]]
            if a.troops > 0 && b.troops > 0 {
                targets.append((Double(a.x + b.x) * 0.5, Double(a.y + b.y) * 0.5))
            }
        }
        // 2. 进度过半的危城围困
        for s in next.sieges.sorted(by: { $0.progress > $1.progress }).prefix(2) where map.meta.provinces.indices.contains(s.province) {
            let p = map.meta.provinces[s.province]
            targets.append((Double(p.x), Double(p.y)))
        }
        // 3. 海战前线
        for sb in (next.seaBattles ?? []).prefix(1) where sb.count >= 2 {
            targets.append((sb[0], sb[1]))
        }
        // 4. 兜底：当前最大交战强国都城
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
            } else if e.text.contains("包围网") || e.text.contains("共同防御") || e.text.contains("通商协定") || e.text.contains("斡旋") {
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
    func playMuster(nation n: Int, province p: Int, count: Int) {
        guard let map, let at = map.meta.cities.first(where: { $0.province == p }) else { return }
        let c = n >= 0 && n < map.meta.nations.count ? (RGB(css: map.meta.nations[n].color) ?? RGB(0.6, 0.6, 0.6)) : RGB(0.6, 0.6, 0.6)
        let cul = n >= 0 && n < map.meta.nations.count ? map.meta.nations[n].culture : ""
        var e = controller.effects
        e.bursts.append(.init(id: "muster-\(p)-\(UUID().uuidString)", x: Double(at.x), y: Double(at.y), kind: .founded, r: Double(c.r), g: Double(c.g), b: Double(c.b), culture: cul))
        controller.effects = e
        controller.onHits?([(x: at.x, y: at.y, text: "+\(count) 军", naval: false)])
    }
    /// Battles (fighting armies, grouped by province), sieges and fresh captures on the map.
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
        for pair in state.contacts ?? [] where pair.count == 2 && state.armies.indices.contains(pair[0]) && state.armies.indices.contains(pair[1]) {
            let a = state.armies[pair[0]], b = state.armies[pair[1]]
            guard a.troops > 0, b.troops > 0, a.status != "destroyed", b.status != "destroyed" else { continue }
            let x = (Double(a.x) + Double(b.x)) / 2, y = (Double(a.y) + Double(b.y)) / 2
            guard let tileX = Int(exactly: (x / 6).rounded(.towardZero)),
                  let tileY = Int(exactly: (y / 6).rounded(.towardZero)) else { continue }
            let key = "\(tileX):\(tileY)"
            let old = spots[key] ?? (0, 0, 0)
            spots[key] = (old.x + x, old.y + y, old.n + 1)
            // 统一按较小国号居左排序，防止接触对顺序波动导致战斗兵力条左右翻转跳变。
            if sides[key] == nil {
                if a.nation <= b.nation {
                    sides[key] = (a.nation, b.nation); ends[key] = (Double(a.x), Double(a.y), Double(b.x), Double(b.y))
                } else {
                    sides[key] = (b.nation, a.nation); ends[key] = (Double(b.x), Double(b.y), Double(a.x), Double(a.y))
                }
            }
            fighters[key, default: [:]][pair[0]] = a.nation; fighters[key, default: [:]][pair[1]] = b.nation
        }
        for p in state.seaBattles ?? [] where p.count >= 2 {
            guard let tileX = Int(exactly: (p[0] / 6).rounded(.towardZero)),
                  let tileY = Int(exactly: (p[1] / 6).rounded(.towardZero)) else { continue }
            let key = "s\(tileX):\(tileY)", old = spots[key] ?? (0, 0, 0)
            spots[key] = (old.x + p[0], old.y + p[1], old.n + 1)
            if p.count >= 10, let na = Int(exactly: p[2]), let nb = Int(exactly: p[3]),
               let first = Int(exactly: p[4]), let second = Int(exactly: p[5]),
               p[6...9].allSatisfy(\.isFinite) {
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
                        battle.gapBadge = String(format: "装备×%.1f", ratio)
                    } else if isModernFirepower && aDiff >= 30 {
                        battle.gapBadge = "制空压制"
                    } else if battle.leftTroops > 0 && battle.rightTroops > 0 && battle.leftPower.isFinite && battle.rightPower.isFinite && battle.leftPower > 0 && battle.rightPower > 0 {
                        let qL = battle.leftPower / Double(battle.leftTroops)
                        let qR = battle.rightPower / Double(battle.rightTroops)
                        let qRatio = max(qL, qR) / max(0.01, min(qL, qR))
                        if qRatio.isFinite && qRatio >= 1.45 {
                            battle.gapBadge = String(format: "代差×%.1f", min(3.5, qRatio))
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
            // 阵亡：每支被消灭的军队（覆灭离场，或打光后回本土重整）在它的图标此刻画出的位置倒下——不是引擎上一步的坐标
            // （图标正走在半路、或在城下排成小圆环时差得很远）。引擎按天结算，一步里相继覆灭的几支按兵力由弱到强错开，
            // 图标停在原处到自己的那一刻、与动画同时消失；同处扎堆的几支合为一处，墨团随之变大，不满屏乱炸。
            let alive = Set(state.armies.map(\.id))
            let prior = Dictionary(previous.armies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let hasDeadOrReorg = previous.armies.contains(where: { !alive.contains($0.id) }) || state.armies.contains(where: { a in a.reorganizing == true && prior[a.id]?.reorganizing != true })
            var placed = [String: SIMD2<Float>]()
            if hasDeadOrReorg {
                for p in controller.renderer?()?.placedSprites() ?? [] where !p.sprite.key.isEmpty { placed[p.sprite.key] = SIMD2(p.x, p.y) }
            }
            var fallen = [(army: GameState.Army, id: String, at: SIMD2<Float>)]()
            for a in previous.armies where !alive.contains(a.id) { fallen.append((a, "d\(a.id)", placed[a.id] ?? SIMD2(a.x, a.y))) }
            for a in state.armies {
                guard let old = prior[a.id], a.reorganizing == true, old.reorganizing != true else { continue }
                fallen.append((old, "d\(a.id)-\(state.day)", placed[a.id] ?? SIMD2(old.x, old.y)))
            }
            fallen.sort { $0.army.troops != $1.army.troops ? $0.army.troops < $1.army.troops : $0.id < $1.id }
            var groups = [(key: SIMD2<Int32>, members: [Int])]()
            for (i, f) in fallen.enumerated() {
                guard let x = Int32(exactly: (f.at.x / 24).rounded(.down)),
                      let y = Int32(exactly: (f.at.y / 24).rounded(.down)) else { continue }
                let key = SIMD2(x, y)
                if let k = groups.firstIndex(where: { $0.key == key }) { groups[k].members.append(i) } else { groups.append((key, [i])) }
            }
            let span = min(0.8, max(0, controller.tween * 0.8))
            var delays = [String: Double]()
            for (g, group) in groups.enumerated() {
                let delay = groups.count > 1 ? span * Double(g) / Double(groups.count - 1) : 0
                let lead = fallen[group.members[0]]
                let at = group.members.reduce(SIMD2<Float>(0, 0)) { $0 + fallen[$1].at } / Float(group.members.count)
                let c = rgb(lead.army.nation)
                var burst = MapEffects.Burst(id: lead.id, x: Double(at.x), y: Double(at.y), kind: .destroyed, r: c.0, g: c.1, b: c.2, unit: lead.army.unit, culture: cultureOf(lead.army.nation))
                burst.delay = delay; burst.count = group.members.count
                e.bursts.append(burst)
                for m in group.members { delays[fallen[m].army.id] = delay }
            }
            controller.deathDelays = delays
            // 战舰覆没：舰队沉没时在海面绽开碎船与水柱波纹
            let aliveFleets = Set((state.fleets ?? []).filter { $0.status != "lost" }.map(\.id))
            for f in (previous.fleets ?? []) where f.status != "lost" && !aliveFleets.contains(f.id) {
                let c = rgb(f.nation)
                var burst = MapEffects.Burst(id: "df-\(f.id)-\(state.day)", x: Double(f.x), y: Double(f.y), kind: .destroyed, r: c.0, g: c.1, b: c.2, unit: "Fleet", culture: cultureOf(f.nation))
                burst.count = max(1, f.ships / 2)
                e.bursts.append(burst)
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
            e.bursts = Array(e.bursts.suffix(30))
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
        for a in state.arrows ?? [] where a.count == 10 {
            guard let from = Int(exactly: a[0]), let to = Int(exactly: a[1]), let nation = Int(exactly: a[2]),
                  a[4...9].allSatisfy(\.isFinite) else { continue }
            let c = rgb(nation), shallow = NativeEngine.adjustColor(c, -0.05, -0.05), deep = NativeEngine.adjustColor(c, 0.1, 0.05)
            e.arrows.append(.init(key: "\(from)>\(to)", sx: a[4], sy: a[5], cx: a[6], cy: a[7], ex: a[8], ey: a[9], shallow: shallow, deep: deep))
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
        // 海港争夺与海上封锁圈：港控度低于 100% 或已被敌国舰队封锁占领时，在海港锚点绘制海港争夺进度圈与旋转朱墨封锁锁链环
        for port in state.ports ?? [] where port.blockaded == true || port.value < 99.5 || (port.occupier >= 0 && port.owner >= 0 && port.occupier != port.owner) {
            let attacker = port.occupier >= 0 && port.occupier != port.owner ? port.occupier : (state.fleets?.first(where: { ($0.blockading == true || $0.decision == "attacking") && hypot($0.x - port.x, $0.y - port.y) < 72 })?.nation ?? port.occupier)
            let c = rgb(attacker)
            let prog = port.occupier != port.owner ? 1.0 : max(0.08, 1.0 - port.value / 100.0)
            e.sieges.append(.init(key: "port-\(port.province)", x: Double(port.x), y: Double(port.y), progress: prog, r: c.0, g: c.1, b: c.2))
            if port.blockaded == true || (port.occupier >= 0 && port.owner >= 0 && port.occupier != port.owner) {
                e.blockades.append(.init(key: "blk-\(port.province)", x: Double(port.x), y: Double(port.y), r: c.0, g: c.1, b: c.2))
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
            if let sid = controller.selectedArmyId, let found = state.armies.first(where: { $0.id == sid }) { return found }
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
        Task { [weak self] in await self?.saveNow() }
    }
    /// Saves and waits for the file (export needs it on disk).
    @discardableResult func saveNow() async -> Bool {
        guard state != nil, let data = await native.save() else { return false }
        let url = Self.saveURL, card = Self.currentCardURL, info = currentCard()
        return await Task.detached(priority: .utility) { () -> Bool in
            guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
            if let info, let raw = try? JSONEncoder().encode(info) { try? raw.write(to: card, options: .atomic) }
            return true
        }.value
    }
    /// 导出存档: a dated copy of the current save for the share sheet (Files, AirDrop…), a backup
    /// against the 7-day expiry of a self-signed install.
    func exportCopy() async -> URL? {
        if state != nil { await saveNow() }
        guard hasSave else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmm"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("列国纪存档-\(f.string(from: Date())).lgj")
        try? FileManager.default.removeItem(at: url)
        do { try FileManager.default.copyItem(at: Self.saveURL, to: url); return url } catch { return nil }
    }
    /// 导入存档: a chosen .lgj replaces the current save (the old one is kept as 导入前备份.lgj), then loads.
    func importSave(from url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), (data.first == UInt8(ascii: "{") || Self.isNativeSwiftSave(data)) else { failure = "这不是列国纪存档。"; return }
        let backup = Self.saveURL.deletingLastPathComponent().appendingPathComponent("导入前备份.lgj")
        if hasSave { try? FileManager.default.removeItem(at: backup); try? FileManager.default.copyItem(at: Self.saveURL, to: backup) }
        do { try data.write(to: Self.saveURL, options: .atomic) } catch { failure = "存档无法写入：\(error.localizedDescription)"; return }
        try? FileManager.default.removeItem(at: Self.currentCardURL)
        await continueGame()
    }

    // MARK: armies on the map

    /// The sea lanes between harbours (built off the main thread when the harbours change), with the
    /// running length along each, for the merchant ships.
    private var lanes: [(from: Int, to: Int, points: [SIMD2<Float>], cumulative: [Float])] = []
    private var laneKey = ""
    private func refreshLanes() {
        guard let map, let ports = state?.ports, ports.count >= 2 else { return }
        let key = "\(worldID)-\(ports.count)"
        guard key != laneKey else { return }
        laneKey = key
        let points = ports.map { (x: $0.x, y: $0.y) }
        Task { [weak self] in
            let built = await Task.detached(priority: .utility) { () -> [(from: Int, to: Int, points: [SIMD2<Float>], cumulative: [Float])] in
                MapLayers.seaLanePaths(map, ports: points).map { lane in
                    var run: Float = 0, cumulative = [Float]()
                    for (j, p) in lane.points.enumerated() { if j > 0 { let v = p - lane.points[j - 1]; run += (v.x * v.x + v.y * v.y).squareRoot() }; cumulative.append(run) }
                    return (lane.from, lane.to, lane.points, cumulative)
                }
            }.value
            guard let self, self.laneKey == key else { return }
            self.lanes = built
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

    private static func unpackPathPoints(_ flat: [Float]?) -> [SIMD2<Float>] {
        guard let flat, flat.count >= 2 else { return [] }
        var out = [SIMD2<Float>]()
        out.reserveCapacity(flat.count / 2)
        var i = 0
        while i + 1 < flat.count {
            let x = flat[i], y = flat[i + 1]
            if x.isFinite && y.isFinite { out.append(SIMD2(x, y)) }
            i += 2
        }
        return out
    }

    func refreshArmies() {
        guard let state else { controller.armies = []; return }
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
            if remapped != controller.groupArmies {
                controller.groupArmyIds = aliveIds
                controller.groupArmies = remapped
            }
        }
        let groupSet = Set(controller.groupArmies)
        let selected = controller.marchingArmy ?? controller.selectedArmy
        var sprites: [MapRenderer.ArmySprite] = state.armies.enumerated().compactMap { i, a in
            guard a.troops > 0, a.status != "destroyed", a.x.isFinite && a.y.isFinite else { return nil }
            let isSel = i == selected || (controller.selectedArmyId != nil && a.id == controller.selectedArmyId) || groupSet.contains(i)
            let cult = state.nations.indices.contains(a.nation) ? (state.nations[a.nation].culture ?? "") : ""
            return MapRenderer.ArmySprite(army: i, x: a.x, y: a.y, unit: a.unit, nation: a.nation, selected: isSel, key: a.id,
                                          tier: a.troops < 2000 ? 1 : a.troops < 6000 ? 2 : 3,
                                          banner: a.banner == "ruler" ? 2 : a.banner == "general" ? 1 : 0,
                                          reorganizing: a.reorganizing ?? false,
                                          fighting: a.status == "fighting",
                                          retreating: a.status == "retreating",
                                          culture: cult,
                                          embarked: a.embarked ?? false,
                                          pathHash: a.pathHash ?? 0,
                                          pathSpeed: a.pathSpeed ?? 0,
                                          pathPoints: Self.unpackPathPoints(a.pathPoints))
        }
        // Harbour anchors in the occupier's colour (not tappable; the province panel lists them), then fleets.
        let choosing = controller.marchingFleet ?? controller.selectedFleet
        for (i, p) in (state.ports ?? []).enumerated() {
            sprites.append(MapRenderer.ArmySprite(army: -100_000 - i, x: p.x, y: p.y, unit: "Port", nation: p.occupier, selected: false, key: "port-\(p.province)"))
        }
        for (i, f) in (state.fleets ?? []).enumerated() {
            // One to three ships on the map for one, two to three, and four or more hulls.
            let cult = state.nations.indices.contains(f.nation) ? (state.nations[f.nation].culture ?? "") : ""
            sprites.append(MapRenderer.ArmySprite(army: -(i + 1), x: f.x, y: f.y, unit: "Fleet", nation: f.nation, selected: i == choosing, key: f.id,
                                                  tier: f.ships >= 4 ? 3 : f.ships >= 2 ? 2 : 1,
                                                  banner: (f.ships >= 4 || f.decision == "busy") ? 1 : 0,
                                                  fighting: f.decision == "busy",
                                                  culture: cult,
                                                  pathHash: f.pathHash ?? 0,
                                                  pathSpeed: f.pathSpeed ?? 0,
                                                  pathPoints: Self.unpackPathPoints(f.pathPoints)))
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
        // Icons never sit on one another: armies (and fleets) closer than an icon are eased apart, the
        // later one moving, a few passes. Display only; an army in battle keeps its spot facing the foe.
        Self.offset(&sprites)
        // 兵力条与兵力字（预建国色查表，避免每步重复解析 200+ 次 CSS 十六进制字符串）。
        var counts = [String: String]()
        var ratios = [String: Float]()
        var barColors = [String: RGB]()
        let fallbackRGB = RGB(0.32, 0.56, 0.36)
        let nationPalette: [RGB] = map?.meta.nations.map { RGB(css: $0.color) ?? fallbackRGB } ?? []
        func nationRGB(_ n: Int) -> RGB {
            (n >= 0 && n < nationPalette.count) ? nationPalette[n] : fallbackRGB
        }
        // 兵力前加一字军情：战（交战）、退（撤退）、集（集结待发）、守（驻防）、援（回援本土）、征（出征）、行（行军）；驻扎不标。
        for a in state.armies where a.troops > 0 && a.status != "destroyed" {
            let n = a.troops >= 10000 ? String(format: "%.1f万", Double(a.troops) / 10000) : "\(a.troops)"
            counts[a.id] = Self.stateMark(a).map { $0 + " " + n } ?? n
            let denom = max(a.troops, a.full ?? a.troops, 1)
            ratios[a.id] = Float(a.troops) / Float(denom)
            barColors[a.id] = nationRGB(a.nation)
        }
        for f in state.fleets ?? [] where f.ships > 0 && f.status != "lost" {
            let mark: String? = f.decision == "busy" ? "海战" : f.decision == "attacking" ? "夺港" : f.decision == "resupply" ? "补粮" : f.travel == "moving" ? "巡航" : nil
            counts[f.id] = (mark.map { $0 + " " } ?? "") + "\(f.ships)艘"
            ratios[f.id] = Float(min(1, max(0.05, f.hull)))
            barColors[f.id] = nationRGB(f.nation)
        }
        controller.troopTexts = counts
        controller.troopRatios = ratios
        controller.troopBarColors = barColors
        controller.armies = sprites
        let activeRouteId: String? = {
            if let selected, state.armies.indices.contains(selected), state.armies[selected].travel == "moving" {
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
            // v16.4.0：选中行军单位时立即用本地路径契约 0ms 绘制路线，不等远程 RPC 往返！
            if targetChanged || controller.route.isEmpty {
                if let selected, state.armies.indices.contains(selected), state.armies[selected].id == id {
                    let pts = Self.unpackPathPoints(state.armies[selected].pathPoints)
                    if !pts.isEmpty {
                        controller.route = [SIMD2(state.armies[selected].x, state.armies[selected].y)] + pts
                    }
                } else if let choosing, let fleets = state.fleets, fleets.indices.contains(choosing), fleets[choosing].id == id {
                    let pts = Self.unpackPathPoints(fleets[choosing].pathPoints)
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
    static func offset(_ sprites: inout [MapRenderer.ArmySprite]) {
        // Always applied (an offset switched on only when crowded made icons hop as columns passed).
        for i in sprites.indices where sprites[i].army > -100_000 {
            var h: UInt32 = 2166136261
            for u in sprites[i].key.utf8 { h = (h ^ UInt32(u)) &* 16777619 }
            let angle = Float(h % 360) * .pi / 180, r = Float(1.6 + Double(h >> 9 % 100) / 100 * 1.6)
            let ox = cos(angle) * r, oy = sin(angle) * r
            sprites[i].x += ox; sprites[i].y += oy
            if !sprites[i].pathPoints.isEmpty {
                let shift = SIMD2<Float>(ox, oy)
                for j in sprites[i].pathPoints.indices {
                    sprites[i].pathPoints[j] += shift
                }
            }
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
        if let id, !id.isEmpty, let i = list.firstIndex(where: { $0.id == id }) { return (i, list[i]) }
        if let index, list.indices.contains(index) { return (index, list[index]) }
        return nil
    }
    func resolveFleet(id: String?, fallback index: Int?) -> (index: Int, fleet: GameState.Fleet)? {
        guard let list = state?.fleets else { return nil }
        if let id, !id.isEmpty, let i = list.firstIndex(where: { $0.id == id }) { return (i, list[i]) }
        if let index, list.indices.contains(index) { return (index, list[index]) }
        return nil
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
        let err = await finish(native.order(armyId: a.id, province: province ?? -1))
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
    func undoRecentMilitaryOrder() async {
        guard let order = recentUndoOrder else { return }
        recentUndoTask?.cancel()
        recentUndoTask = nil
        recentUndoOrder = nil
        controller.route = []
        let out = await native.rtsHalt(order.armyIds, nation: order.nation)
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
        }
        notice = "已撤回军令：\(order.summary)"
        forcePublishForAction()
    }
    func fleetBreakBlockade(id: String) async -> (ok: Bool, reason: String) {
        let out = await native.fleetBreakBlockade(id: id)
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
            if pageOpen { forcePublishForAction() }
        }
        refreshArmies()
        return (out.ok, out.reason)
    }

    func selectSameProvinceArmiesForRTS(province: Int, nation: Int) -> Int {
        guard let state else { return 0 }
        let matched = state.armies.enumerated().compactMap { idx, a -> Int? in
            guard a.troops > 0, a.status != "destroyed", a.nation == nation, a.province == province else { return nil }
            return idx
        }
        guard !matched.isEmpty else { return 0 }
        controller.selectedArmy = nil
        controller.selectedArmyId = nil
        controller.selectedFleet = nil
        controller.selectedFleetId = nil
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
    private func finish(_ result: (ok: Bool, reason: String, state: Data?)) async -> String? {
        nationInfoCache.removeAll(keepingCapacity: true)
        if let data = result.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
            if pageOpen { forcePublishForAction() }
        }
        return result.ok ? nil : result.reason
    }

    // MARK: map views and statistics

    /// The colour view on the map (国家、联盟、文化、家族、宗教、地形).
    @Published var mapView: MapViewMode = .state {
        didSet {
            if oldValue != mapView { legendSpotlightColor = nil; cachedViewRawFills = [] }
            Task { [weak self] in await self?.refreshView() }
        }
    }
    @Published private(set) var viewLegend: [MapViewData.Entry] = []
    /// A colour view refresh is running / another was asked for meanwhile (refreshes coalesce, so
    /// fast play does not pile up view computations).
    private var viewBusy = false, viewDirty = false
    /// v38.0.7：真实海上领土图层异步重建防抖任务与指纹，避免高速推演时每帧重建海域网格。
    private var maritimeOverlayTask: Task<Void, Never>?
    private var lastMaritimeKey: String = ""
    private var lastMaritimeRefreshAt: TimeInterval = 0
    /// v38.1.6 / v38.1.9：后台双缓冲渲染预处理管线（实体海陆商路与补给断链流光图层）。
    private let renderPrep = RenderPrepPipeline()
    private var strategicFlowTask: Task<Void, Never>?
    private var lastStrategicFlowKey: String = ""
    private var lastStrategicFlowRefreshAt: TimeInterval = 0

    func refreshMaritimeOverlay(owners: [Int]? = nil, wars: [GameState.War]? = nil, force: Bool = false) {
        guard let world = controller.world ?? map else { return }
        let emphasized = (mapView == .maritime)
        if mapView == .terrain {
            if !controller.maritimeOverlayKey.isEmpty {
                controller.maritimeFillVertices = []
                controller.maritimeBorderVertices = []
                controller.maritimeOverlayKey = ""
                lastMaritimeKey = ""
            }
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        let activeOwners = owners ?? state?.owners ?? world.meta.provinces.map(\.nation)
        let activeWars = wars ?? state?.wars ?? []
        var h: UInt64 = 14695981039346656037
        @inline(__always) func mix(_ v: UInt64) { h = (h ^ v) &* 1099511628211 }
        mix(UInt64(world.cellCount))
        mix(UInt64(emphasized ? 1 : 0))
        for o in activeOwners { mix(UInt64(bitPattern: Int64(o))) }
        var warSet = Set<UInt64>()
        warSet.reserveCapacity(activeWars.count)
        for w in activeWars {
            let k = MaritimeTerritory.warPairKey(w.attacker, w.defender)
            warSet.insert(k)
            mix(k)
        }
        let key = "\(worldEpoch)-\(emphasized ? "m" : "p")-\(h)"
        if key == lastMaritimeKey && !force { return }
        if !force && !emphasized && (now - lastMaritimeRefreshAt) < 0.85 { return }
        lastMaritimeKey = key
        lastMaritimeRefreshAt = now

        let colors: [RGB] = world.meta.nations.map { RGB(css: $0.color) ?? RGB(0.45, 0.58, 0.68) }
        let epoch = worldEpoch
        maritimeOverlayTask?.cancel()
        maritimeOverlayTask = Task.detached(priority: .utility) { [weak self] in
            let built = MaritimeTerritory.buildMesh(
                map: world,
                owners: activeOwners,
                nationColors: colors,
                warPairs: warSet,
                emphasized: emphasized
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.worldEpoch == epoch else { return }
                self.controller.maritimeFillVertices = built.fillVertices
                self.controller.maritimeBorderVertices = built.borderVertices
                self.controller.maritimeOverlayKey = key
            }
        }
    }

    /// v38.1.6 / v38.1.9：异步拉取实体海陆商路与合围断供连线，在后台 `RenderPrepPipeline` 编织 8-float SDF 网格，0ms 阻塞主线程。
    func refreshStrategicFlows(force: Bool = false) {
        guard let world = controller.world ?? map else { return }
        if mapView == .terrain || !mapOverlay.showStrategicFlows {
            if !controller.strategicFlowKey.isEmpty {
                controller.strategicFlowVertices = []
                controller.strategicFlowKey = ""
                lastStrategicFlowKey = ""
            }
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        let emphasized = (mapView == .maritime || mapView == .economy || mapView == .goods)
        if !force && (now - lastStrategicFlowRefreshAt) < (emphasized ? 1.0 : 2.2) { return }
        lastStrategicFlowRefreshAt = now
        let epoch = worldEpoch
        let mapW = world.width
        strategicFlowTask?.cancel()
        strategicFlowTask = Task { [weak self] in
            guard let self, let data = await self.native.strategicFlows() else { return }
            guard !Task.isCancelled else { return }
            guard let exported = try? await Task.detached(priority: .utility, operation: {
                try JSONDecoder().decode(AuthoritativeWorldKernel.StrategicFlowExport.self, from: data)
            }).value else { return }
            guard !Task.isCancelled, self.worldEpoch == epoch else { return }
            let key = "\(epoch)-\(exported.day)-\(exported.routes.count)-\(exported.supplyCuts.count)-\(self.mapView.rawValue)"
            if key == self.lastStrategicFlowKey && !force { return }
            self.lastStrategicFlowKey = key
            if self.mapOverlay.activeTradeRouteCount != exported.routes.count {
                self.mapOverlay.activeTradeRouteCount = exported.routes.count
            }
            let input = RenderPrepPipeline.StrategicFlowInput(
                key: key,
                mapWidth: mapW,
                routes: exported.routes.map {
                    .init(ax: $0.ax, ay: $0.ay, bx: $0.bx, by: $0.by, isSea: $0.isSea, disrupted: $0.disrupted)
                },
                supplyCuts: exported.supplyCuts.map { (ax: $0.ax, ay: $0.ay, bx: $0.bx, by: $0.by) }
            )
            self.renderPrep.scheduleFlowPrep(input) { [weak self] packet in
                guard let self, self.worldEpoch == epoch else { return }
                self.controller.strategicFlowVertices = packet.vertices
                self.controller.strategicFlowKey = packet.key
            }
        }
    }

    /// 专题视图图例聚光切换：点同一项恢复全图，点不同项单独高亮该颜色对应疆域、其余退为淡纸灰。
    func toggleLegendSpotlight(_ color: String) {
        if legendSpotlightColor?.uppercased() == color.uppercased() {
            legendSpotlightColor = nil
        } else {
            legendSpotlightColor = color
        }
        applySpotlightFills()
    }

    private func applySpotlightFills() {
        guard !cachedViewRawFills.isEmpty else { return }
        let target = legendSpotlightColor?.uppercased()
        let fills: [RGB] = cachedViewRawFills.map { hex in
            let base = RGB(css: hex) ?? RGB(1, 1, 1)
            guard let target else { return base }
            if hex.uppercased() == target { return base }
            // 非聚光阵营退为柔和宣纸灰，让聚光阵营的飞地与疆界一目了然
            let lum = base.r * 0.3 + base.g * 0.59 + base.b * 0.11
            return RGB(lum * 0.25 + 0.66, lum * 0.25 + 0.63, lum * 0.25 + 0.57)
        }
        if controller.viewFills != fills { controller.viewFills = fills }
    }

    func refreshView() async {
        controller.mode = mapView == .terrain ? .terrain : .political
        let mode = mapView
        if mapOverlay.activeModeRaw != mode.rawValue { mapOverlay.activeModeRaw = mode.rawValue }
        refreshMaritimeOverlay(force: true)
        refreshStrategicFlows(force: true)
        guard mode != .state && mode != .terrain else {
            controller.viewKey = ""
            cachedViewRawFills = []
            if controller.viewFills != nil { controller.viewFills = nil }
            if controller.viewLabels != nil { controller.viewLabels = nil }
            if !viewLegend.isEmpty { viewLegend = [] }
            return
        }
        if viewBusy { viewDirty = true; return }
        viewBusy = true
        defer { viewBusy = false; if viewDirty { viewDirty = false; Task { [weak self] in await self?.refreshView() } } }
        guard let data = await native.view(mode.rawValue),
              let v = try? await Task.detached(operation: { try JSONDecoder().decode(MapViewData.self, from: data) }).value else { return }
        // The player switched views while this one was computed: drop it (the switch refreshes again).
        guard mapView == mode else { return }
        cachedViewRawFills = v.fills
        if controller.viewLabels != v.labels { controller.viewLabels = v.labels }
        controller.viewKey = mode.rawValue
        applySpotlightFills()
        if viewLegend != v.legend { viewLegend = v.legend }
    }
    /// 天下规则：百分比。
    func worldRules() async -> [String: Int] {
        guard let data = await native.worldRules(), let v = await Self.decode([String: Double].self, from: data) else { return [:] }
        return v.compactMapValues { Int(exactly: $0.rounded()) }
    }
    func setWorldRule(_ key: String, _ value: Double?) async -> String? {
        guard phase == .playing, state != nil, !replayActive else { return "当前没有可修改的世界。" }
        let epoch = worldEpoch
        let result = await native.setWorldRule(key, value: value, revision: nativeRevision)
        guard epoch == worldEpoch else { return "世界已经切换。" }
        return result.ok ? nil : result.reason
    }
    private func applyNewWorldWarRules(_ epoch: Int) async throws {
        let values = NewWorldWarRules.values
        for key in Regimes.ruleKeys {
            guard let value = values[key] else { continue }
            try checkWorld(epoch)
            let result = await native.setWorldRule(key, value: Double(value), revision: nativeRevision)
            try checkWorld(epoch)
            guard result.ok else { throw EngineError.message(result.reason) }
        }
    }
    func editFleet(_ id: String, ships: Int?, name: String?) async -> String? { await finish(native.editFleet(id, ships: ships, name: name)) }
    func worldSettings() async -> WorldSettings? {
        guard let data = await native.worldSettings() else { return nil }
        return await Self.decode(WorldSettings.self, from: data)
    }
    func setWorld(_ key: String, _ value: Int) async -> String? { await finish(native.setWorld(key, value)) }
    func triggerCivilWar(_ n: Int) async -> String? { await finish(native.triggerCivilWar(n)) }
    func regime(_ n: Int) async -> (history: [String], trait: String) { await native.regime(n) }
    func editPerson(_ id: Int, skills: [Double], traits: [String]) async -> String? { await finish(native.editPerson(id, skills: skills, traits: traits)) }
    func editNation(_ n: Int, gold: Double?, destiny: Double?, polity: String?, culture: String? = nil, religion: String? = nil) async -> String? { await finish(native.editNation(n, gold: gold, destiny: destiny, polity: polity, culture: culture, religion: religion)) }
    func officeCandidates(_ n: Int, office: String) async -> [NationInfo.Person] {
        guard let d = await native.officeCandidates(n, office: office) else { return [] }
        return (await Self.decode([NationInfo.Person].self, from: d)) ?? []
    }
    func setBonus(_ n: Int, key: String, value: Double?) async -> String? { await finish(native.setBonus(n, key: key, value: value)) }
    func scaleTotal(_ n: Int, key: String, value: Double) async -> String? { await finish(native.scaleTotal(n, key: key, value: value)) }
    func editParty(_ n: Int, party: Int, name: String?, seats: Int?) async -> String? { await finish(native.editParty(n, party: party, name: name, seats: seats)) }
    func editIdentity(_ n: Int, name: String?, color: String?) async -> String? { await finish(native.editIdentity(n, name: name, color: color)) }
    func setCapital(_ n: Int, province: Int) async -> String? { await finish(native.setCapital(n, province: province)) }
    func editProvince(_ index: Int, population: Double?, fortress: Bool?) async -> String? { await finish(native.editProvince(index, population: population, fortress: fortress)) }
    func setTemper(_ n: Int, _ value: Double?) async -> String? { await finish(native.setTemper(n, value)) }
    func renamePerson(_ id: Int, first: String?, last: String?, age: Int?) async -> String? { await finish(native.renamePerson(id, first: first, last: last, age: age)) }
    func setStyle(_ n: Int, style: String) async -> String? { await finish(native.setStyle(n, style: style)) }
    func treaty(_ a: Int, _ b: Int, years: Int, kind: String) async -> String? { await finish(native.treaty(a, b, years: years, kind: kind)) }
    func gift(_ from: Int, to: Int, gold: Double) async -> String? { await finish(native.gift(from, to: to, gold: gold)) }
    struct PostInfo: Decodable, Identifiable { let id: String; let title: String; let effect: String; let skill: Int; let holder: NationInfo.Person?; let value: Double? }
    func posts(_ n: Int) async -> [PostInfo] {
        guard let d = await native.posts(n) else { return [] }
        return (await Self.decode([PostInfo].self, from: d)) ?? []
    }
    func postCandidates(_ n: Int, post: String) async -> [NationInfo.Person] {
        guard let d = await native.postCandidates(n, post: post) else { return [] }
        return (await Self.decode([NationInfo.Person].self, from: d)) ?? []
    }
    func appointPost(_ n: Int, post: String, person: Int) async -> String? { await finish(native.appointPost(n, post: post, person: person)) }
    func editCourt(_ n: Int, key: String, value: Double) async -> String? { await finish(native.editCourt(n, key: key, value: value)) }
    func appointOffice(_ n: Int, office: String, person: Int) async -> String? { await finish(native.appointOffice(n, office: office, person: person)) }
    func setCourtManual(_ n: Int, manual: Bool) async -> String? { await finish(native.setCourtManual(n, manual: manual)) }
    func edit(_ name: String, _ args: [String: Any]) async -> String? { await finish(native.edit(name, args)) }
    struct DistrictRow: Decodable, Identifiable { let id: Int; let name: String; let provinces: Int }
    struct FamilyRow: Decodable, Identifiable { let id: String; let name: String; let provinces: Int; let influence: Double }
    struct AllianceRow: Decodable, Identifiable { let id: Int; let name: String; let color: String; let unbreakable: Bool; let members: [Int] }
    struct ExtraUnit: Decodable, Hashable { let base: String; let name: String; let power: Double; let speed: Double; let weight: Double }
    struct MapImage: Decodable, Identifiable, Equatable { let id: Int; let name: String; let data: String; let x: Double; let y: Double; let width: Double; let angle: Double; let alpha: Double; let front: Bool; let visible: Bool }
    struct MapExtras: Decodable { var rivers: [[Double]]? = nil; var images: [MapImage]? = nil; var abandon: Bool? = nil; var noAssist: Bool? = nil }
    struct PlaceNames: Decodable { let cities: [String]; let provinces: [String] }
    @Published var customImages: [MapImage] = []
    private func list<T: Decodable>(_ type: T.Type, _ name: String, _ args: [String: Any] = [:]) async -> T? {
        guard let d = await native.query(name, args) else { return nil }
        return await Self.decode(type, from: d)
    }
    func districtList() async -> [DistrictRow] { await list([DistrictRow].self, "districtList") ?? [] }
    func familyList() async -> [FamilyRow] { await list([FamilyRow].self, "familyList") ?? [] }
    func allianceList() async -> [AllianceRow] { await list([AllianceRow].self, "allianceList") ?? [] }
    func mapExtras() async -> MapExtras { await list(MapExtras.self, "mapExtras") ?? MapExtras() }
    func extraUnits(_ n: Int) async -> [ExtraUnit] { await list([ExtraUnit].self, "extraUnits", ["n": n]) ?? [] }
    func addRiver(_ points: [Double]) async -> String? { let e = await finish(native.edit("addMapRiver", ["points": points])); await refreshCustom(); return e }
    func setMapImage(id: Int, name: String, data: String?, x: Double, y: Double, width: Double, angle: Double, alpha: Double, front: Bool, visible: Bool) async -> String? {
        let safeI: (Double) -> Int = { v in v.isFinite ? Int(max(-1_000_000, min(1_000_000, v.rounded()))) : 0 }
        let body: [String: Any] = ["id": id, "name": name, "data": data.map { $0 as Any } ?? NSNull(), "x": safeI(x), "y": safeI(y), "width": max(1, safeI(width)), "angle": safeI(angle * 1000), "alpha": safeI(alpha * 1000), "front": front ? 1 : 0, "visible": visible ? 1 : 0]
        let e = await finish(native.edit("setMapImage", body)); await refreshCustom(); return e
    }
    /// 档案包 to a file for sharing.
    func exportPackage(_ n: Int, name: String) async -> URL? {
        guard let d = await native.query("exportPackage", ["n": n]) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".json")
        return (try? d.write(to: url)) == nil ? nil : url
    }
    func importPackage(_ n: Int, from url: URL) async -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "读取文件失败" }
        let e = await finish(native.edit("importPackage", ["n": n, "text": text])); await refreshCustom(); return e
    }
    /// Renamed places reach the map.
    private func refreshPlaceNames() async {
        guard let names = await list(PlaceNames.self, "placeNames"), var world = controller.world ?? map else { return }
        guard names.cities.count == world.meta.cities.count, names.provinces.count == world.meta.provinces.count else { return }
        var changed = false
        for i in world.meta.cities.indices where world.meta.cities[i].name != names.cities[i] { world.meta.cities[i].name = names.cities[i]; changed = true }
        for i in world.meta.provinces.indices where world.meta.provinces[i].name != names.provinces[i] { world.meta.provinces[i].name = names.provinces[i]; changed = true }
        if changed { map?.meta.cities = world.meta.cities; map?.meta.provinces = world.meta.provinces; controller.world = world }
    }
    struct UnitRow: Decodable, Identifiable { let key: String; let base: String; let name: String; let note: String; let power: Double; let speed: Double; let weight: Double; var id: String { key } }
    struct MapLabel: Decodable, Identifiable, Equatable { let id: Int; let text: String; let x: Double; let y: Double; let size: Double; let color: String; let angle: Double }
    struct CultureEdit: Decodable { var base: String? = nil; var name: String? = nil; var text: String? = nil; var male: [String]? = nil; var female: [String]? = nil }
    struct FaithEdit: Decodable { var name: String? = nil; var text: String? = nil }
    struct Catalog: Decodable { var cultures: [String: CultureEdit] = [:]; var faiths: [String: FaithEdit] = [:] }
    @Published var customLabels: [MapLabel] = []
    @Published var catalog = Catalog()
    private let baseCulture = Names.culture, baseReligion = Names.religion, baseCultureIds = Names.cultureIds
    /// The world's labels and reworded cultures and faiths.
    func refreshCustom() async {
        if let d = await native.mapLabels(), let list = await Self.decode([MapLabel].self, from: d) { customLabels = list; controller.customLabels = list }
        let extras = await mapExtras()
        customImages = extras.images ?? []; controller.customImages = customImages; controller.customRivers = (extras.rivers ?? []).map { $0.map { Float($0) } }
        await refreshPlaceNames()
        if let d = await native.catalogEdits(), let c = await Self.decode(Catalog.self, from: d) {
            catalog = c
            Names.culture = baseCulture; Names.religion = baseReligion; Names.cultureIds = baseCultureIds + c.cultures.filter { $0.value.base != nil }.keys.sorted()
            for (k, e) in c.cultures { if let n = e.name { Names.culture[k] = n } }
            for (k, e) in c.faiths { if let n = e.name { Names.religion[k] = n } }
        }
    }
    func setStateTrait(_ n: Int, trait: String?, on: Bool) async -> String? { await finish(native.setStateTrait(n, trait: trait, on: on)) }
    func setOfficeTitle(_ n: Int, office: String, title: String?) async -> String? { await finish(native.setOfficeTitle(n, office: office, title: title)) }
    func unitProfile(_ n: Int) async -> [UnitRow] {
        guard let d = await native.unitProfile(n) else { return [] }
        return await Self.decode([UnitRow].self, from: d) ?? []
    }
    func setUnitProfile(_ n: Int, unit: String, name: String?, power: Double?, speed: Double?, weight: Double?) async -> String? { await finish(native.setUnitProfile(n, unit: unit, name: name, power: power.map { Int($0) }, speed: speed.map { Int($0) }, weight: weight.map { Int($0) })) }
    func leaveAlliance(_ n: Int) async -> String? { await finish(native.leaveAlliance(n)) }
    func setCultureEdit(_ k: String, name: String?, text: String?, male: [String], female: [String]) async -> String? { let e = await finish(native.setCultureEdit(k, name: name, text: text, male: male, female: female)); await refreshCustom(); return e }
    func setFaithEdit(_ k: String, name: String?, text: String?) async -> String? { let e = await finish(native.setFaithEdit(k, name: name, text: text)); await refreshCustom(); return e }
    func setMapLabel(id: Int, text: String, x: Double, y: Double, size: Double, color: String, angle: Double) async -> String? {
        let e = await finish(native.setMapLabel(id: id, text: text, x: Int(x), y: Int(y), size: Int(size), color: color, angle: Int(angle * 1000)))
        await refreshCustom(); return e
    }
    func removeMapLabel(_ id: Int) async -> String? { let e = await finish(native.removeMapLabel(id: id)); await refreshCustom(); return e }
    /// 导出大事记: the whole chronicle as a text file.
    func exportChronicle() async -> URL? {
        let all = await chronicle("all"), land = await chronicle("territory")
        let rows = (all + land).sorted { $0.day < $1.day }
        guard !rows.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("列国纪大事记.txt")
        let text = rows.map { "第\($0.day)日　\($0.text)" + ($0.reason.isEmpty ? "" : "（\($0.reason)）") }.joined(separator: "\n")
        return (try? text.write(to: url, atomically: true, encoding: .utf8)) == nil ? nil : url
    }
    func grantRegion(_ province: Int, size: Int, to nation: Int) async -> String? { await finish(native.grantRegion(province, size: size, to: nation)) }
    func greatRebellion(_ province: Int, size: Int, kind: String?) async -> String? { await finish(native.greatRebellion(province, size: size, kind: kind)) }
    func restoreNation(_ province: Int, nation: Int, size: Int) async -> String? { await finish(native.restoreNation(province, nation: nation, size: size)) }
    func provinceDisaster(_ province: Int, kind: String?) async -> String? { await finish(native.provinceDisaster(province, kind: kind)) }
    func clearArmies(_ province: Int) async -> String? { await finish(native.clearArmies(province)) }
    func setProvinceFaith(_ province: Int, religion: String) async -> String? { await finish(native.setProvinceFaith(province, religion: religion)) }
    func setProvinceGrain(_ province: Int, grain: Double) async -> String? {
        guard grain.isFinite else { return "存粮数值无效。" }
        let clamped = Int(max(0, min(50_000_000, grain.rounded())))
        return await finish(native.setProvinceGrain(province, grain: clamped))
    }
    func setReform(_ n: Int, reform: String, on: Bool) async -> String? { await finish(native.setReform(n, reform: reform, on: on)) }
    func addArmy(_ n: Int, province: Int, count: Int = 1) async -> String? { await finish(native.addArmy(n, province: province, count: count)) }
    func editArmy(_ id: String, troops: Int?, unit: String?, morale: Double?) async -> String? { await finish(native.editArmy(id, troops: troops, unit: unit, morale: morale)) }
    /// One army order: whether it took, and the engine's message either way.
    func armyAction(_ action: String, armyId: String, text: String = "", flag: Bool = false) async -> (ok: Bool, message: String) {
        let out = await native.armyAction(action, armyId: armyId, text: text, flag: flag)
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        return (out.ok, out.reason)
    }
    /// 即时战略模式: the box-selected armies of one state to a province; nil reason on success (v16.10.0 带 0ms 乐观多军路线回显).
    func rts(armies: [Int], to province: Int, defend: Bool) async -> (ok: Bool, reason: String) {
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let prevRoute = controller.route
        if let first = rows.first, let prov = map?.meta.provinces, prov.indices.contains(province) {
            let dst = prov[province]
            if first.x.isFinite && first.y.isFinite && dst.x.isFinite && dst.y.isFinite {
                controller.route = [SIMD2(first.x, first.y), SIMD2(dst.x, dst.y)]
            }
        }
        let out = await native.rts(rows.map(\.id), nation: nation, province: province, defend: defend)
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        if !out.ok {
            controller.route = prevRoute
        } else {
            let pName = (map?.meta.provinces.indices.contains(province) == true) ? map!.meta.provinces[province].name : "目标州"
            recordUndoableMilitaryOrder(summary: "\(rows.count)军 → \(pName)", armyIds: rows.map(\.id), nation: nation)
        }
        return (out.ok, out.reason)
    }
    /// v34.0.0 阶段 E2：多段途经行军（`append == true` 时在当前路线尾追加下一段途经州并串联地图预览折线）。
    func rtsWaypoint(armies: [Int], to province: Int, defend: Bool, append: Bool) async -> (ok: Bool, reason: String) {
        if !append {
            return await rts(armies: armies, to: province, defend: defend)
        }
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let prevRoute = controller.route
        if let first = rows.first, let prov = map?.meta.provinces, prov.indices.contains(province) {
            let dst = prov[province]
            if first.x.isFinite && first.y.isFinite && dst.x.isFinite && dst.y.isFinite {
                if prevRoute.isEmpty {
                    controller.route = [SIMD2(first.x, first.y), SIMD2(dst.x, dst.y)]
                } else {
                    var chain = prevRoute
                    let nextPt = SIMD2(dst.x, dst.y)
                    if chain.last != nextPt { chain.append(nextPt) }
                    controller.route = chain
                }
            }
        }
        let out = await native.rtsWaypoint(rows.map(\.id), nation: nation, province: province, defend: defend, append: true)
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        if !out.ok {
            controller.route = prevRoute
        } else {
            let pName = (map?.meta.provinces.indices.contains(province) == true) ? map!.meta.provinces[province].name : "目标州"
            recordUndoableMilitaryOrder(summary: "\(rows.count)军途经 \(pName)", armyIds: rows.map(\.id), nation: nation)
        }
        return (out.ok, out.reason)
    }
    /// v34.0.0 阶段 E2：一键钢铁雄心级前线展开（将选中军团均匀分派至敌境接壤前线或己方边防要隘）。
    func rtsFrontline(armies: [Int], defend: Bool) async -> (ok: Bool, reason: String) {
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let out = await native.rtsFrontline(rows.map(\.id), nation: nation, defend: defend)
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        if out.ok {
            recordUndoableMilitaryOrder(summary: "\(rows.count)军\(defend ? "防线" : "前线")展开", armyIds: rows.map(\.id), nation: nation)
        }
        return (out.ok, out.reason)
    }
    /// v34.0.0 阶段 E2：读取快捷编组槽（1/2/3）当前仍存活的军团列表（跨世界自动隔离清空）。
    func rtsControlGroupLiveIndices(_ slot: Int) -> [Int] {
        guard rtsControlGroupsEpoch == worldEpoch,
              let state,
              let ids = rtsControlGroups[slot], !ids.isEmpty else { return [] }
        let wanted = Set(ids)
        var out = [Int]()
        for (i, a) in state.armies.enumerated() where wanted.contains(a.id) && a.troops > 0 && a.status != "destroyed" {
            out.append(i)
        }
        return out
    }
    var hasAnyControlGroup: Bool {
        guard rtsControlGroupsEpoch == worldEpoch else { return false }
        return !rtsControlGroupLiveIndices(1).isEmpty
            || !rtsControlGroupLiveIndices(2).isEmpty
            || !rtsControlGroupLiveIndices(3).isEmpty
    }
    @discardableResult
    func bindControlGroup(_ slot: Int) -> Int {
        guard (1...3).contains(slot), let state else { return 0 }
        let ids: [String]
        if !controller.groupArmies.isEmpty {
            ids = controller.groupArmies.compactMap { idx in
                guard state.armies.indices.contains(idx) else { return nil }
                let a = state.armies[idx]
                return (a.troops > 0 && a.status != "destroyed") ? a.id : nil
            }
        } else if let idx = controller.selectedArmy, state.armies.indices.contains(idx) {
            let a = state.armies[idx]
            ids = (a.troops > 0 && a.status != "destroyed") ? [a.id] : []
        } else {
            ids = []
        }
        if rtsControlGroupsEpoch != worldEpoch {
            rtsControlGroups = [:]
            rtsControlGroupsEpoch = worldEpoch
        }
        if ids.isEmpty {
            rtsControlGroups.removeValue(forKey: slot)
            return 0
        }
        rtsControlGroups[slot] = ids
        return ids.count
    }
    func clearControlGroup(_ slot: Int) {
        if rtsControlGroupsEpoch != worldEpoch {
            rtsControlGroups = [:]
            rtsControlGroupsEpoch = worldEpoch
            return
        }
        rtsControlGroups.removeValue(forKey: slot)
    }
    func recallControlGroup(_ slot: Int) -> Int {
        let idxs = rtsControlGroupLiveIndices(slot)
        guard !idxs.isEmpty, let state else {
            clearControlGroup(slot)
            return 0
        }
        var ids = [String]()
        var sx = 0.0, sy = 0.0
        for idx in idxs {
            let a = state.armies[idx]
            ids.append(a.id)
            sx += Double(a.x); sy += Double(a.y)
        }
        controller.boxSelecting = false
        controller.groupArmyIds = ids
        controller.groupArmies = idxs
        refreshArmies()
        let cx = sx / Double(idxs.count), cy = sy / Double(idxs.count)
        if cx.isFinite && cy.isFinite {
            controller.fly(x: cx, y: cy)
        }
        return idxs.count
    }
    /// v16.10.0 即时战略批量驻停：一次性令框选/战区全部军团原地止步。
    func rtsHalt(armies: [Int]) async -> (ok: Bool, reason: String) {
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let out = await native.rtsHalt(rows.map(\.id), nation: nation)
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        return (out.ok, out.reason)
    }
    /// v16.10.0 即时战略一键全选本国现役主力军团（无需反复拉框，一键总指挥整个战区！）。
    func selectAllNationArmiesForRTS() -> Int {
        guard let state else { return 0 }
        let targetNation: Int? = controller.groupArmies.compactMap { army($0)?.nation }.first
            ?? controller.selectedArmy.flatMap { army($0)?.nation }
        guard let nation = targetNation else { return 0 }
        var idxs = [Int]()
        var ids = [String]()
        for (i, a) in state.armies.enumerated() where a.nation == nation && a.troops > 0 && a.status != "destroyed" {
            idxs.append(i)
            ids.append(a.id)
        }
        controller.groupArmyIds = ids
        controller.groupArmies = idxs
        refreshArmies()
        return idxs.count
    }
    /// 全军交 AI: these armies (every player-commanded army and fleet when empty) back to the war council.
    func releaseToAI(armies: [Int]) async -> (ok: Bool, reason: String) {
        let out = await native.releaseToAI(armies.compactMap { army($0)?.id })
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        return (out.ok, out.reason)
    }
    func nationHistory(_ n: Int) async -> [GameState.Event] {
        guard let data = await native.nationHistory(n) else { return [] }
        return (await Self.decode([GameState.Event].self, from: data)) ?? []
    }
    func grant(province: Int, to nation: Int) async -> String? { await finish(native.territory([province], to: nation)) }
    func retreat(army index: Int, to province: Int) async -> String? {
        guard let a = army(index) else { return "这支军队不存在或已失去战斗力。" }
        return await finish(native.retreat(armyId: a.id, province: province))
    }
    func statistics(_ category: String) async -> [StatisticsRow] {
        guard let data = await native.statistics(category) else { return [] }
        return (await Self.decode([StatisticsRow].self, from: data)) ?? []
    }

    func financeInfo(_ index: Int) async -> FinanceOverview? {
        await query(FinanceOverview.self) { await native.financeInfo(index) }
    }
    func changeDebt(_ n: Int, borrow: Bool) async -> String? { await finish(native.changeDebt(n, borrow: borrow)) }
    func changeCorruption(_ n: Int, lower: Bool) async -> String? { await finish(native.changeCorruption(n, lower: lower)) }
    func inciteRebellion(_ n: Int) async -> String? { await finish(native.inciteRebellion(n)) }
    func setHolyProvince(_ province: Int) async -> String? { await finish(native.setHolyProvince(province)) }
    func foundNation(_ province: Int, war: Bool) async -> String? { await finish(native.foundNation(province, war: war)) }
    func familyAction(_ id: Int, action: String) async -> String? { await finish(native.familyAction(id, action: action)) }
    func setTax(_ n: Int, _ value: String) async -> String? { await finish(native.setTax(n, value)) }
    func setIndustrialMode(_ n: Int, _ value: String) async -> String? { await finish(native.setIndustrialMode(n, value)) }
    func regionInfo(_ province: Int) async -> RegionInfo? {
        await query(RegionInfo.self) { await native.regionInfo(province) }
    }
    func renameRegion(_ province: Int, _ name: String) async -> String? { await finish(native.renameRegion(province, name)) }
    func setRegionCenter(_ province: Int) async -> String? { await finish(native.setRegionCenter(province)) }
    /// 大事记 by category, newest first.
    /// 名将谱: the commanders who earned a rank, the most merit first.
    func generals() async -> [GeneralEntry] {
        await query([GeneralEntry].self) { await native.generals() } ?? []
    }
    func chronicle(_ category: String) async -> [ChronicleEntry] {
        await query([ChronicleEntry].self) { await native.chronicle(category) } ?? []
    }
    func setCalendar(era: String, year: Int?) async -> String? { await finish(native.setCalendar(era: era, year: year)) }
    func setCityCulture(_ province: Int, _ culture: String) async -> String? { await finish(native.setCityCulture(province, culture)) }
    func tradeInfo(_ index: Int) async -> TradeOverview? {
        await query(TradeOverview.self) { await native.tradeInfo(index) }
    }
    func familyTree(_ family: String) async -> FamilyTree? {
        await query(FamilyTree.self) { await native.familyTree(family) }
    }
    func setLivelihood(_ n: Int, _ value: String) async -> String? { await finish(native.setLivelihood(n, value)) }
    func setSpecialty(_ province: Int, _ good: Int?) async -> String? { await finish(native.setSpecialty(province, good)) }
    func armyRecord(_ id: String) async -> ArmyService? {
        await query(ArmyService.self) { await native.armyRecord(id) }
    }
    func diplomacyInfo(_ index: Int) async -> DiplomacyOverview? {
        await query(DiplomacyOverview.self) { await native.diplomacyInfo(index) }
    }
    /// 国家详情与十二维国家精神内存预取缓存（按世界版本 + 国家编号缓存，点击州郡时即刻预热所属国家，切入国家详情零闪烁、零二次重排卡顿）。
    private var nationInfoCache: [String: (day: Int, info: NationInfo)] = [:]
    private var nationalSpiritsCache: [String: (day: Int, snap: NationalSpirits.NationSpiritsSnapshot)] = [:]
    private var prefetchingNations: Set<String> = []

    func cachedNationInfo(_ index: Int, maxAgeDays: Int = 30) -> NationInfo? {
        let key = "\(controller.worldRevision)-\(index)"
        guard let hit = nationInfoCache[key] else { return nil }
        let curDay = state?.day ?? hit.day
        return abs(curDay - hit.day) <= maxAgeDays ? hit.info : nil
    }

    func cachedNationalSpirits(_ index: Int, maxAgeDays: Int = 30) -> NationalSpirits.NationSpiritsSnapshot? {
        let key = "\(controller.worldRevision)-\(index)"
        guard let hit = nationalSpiritsCache[key] else { return nil }
        let curDay = state?.day ?? hit.day
        return abs(curDay - hit.day) <= maxAgeDays ? hit.snap : nil
    }

    func prefetchNationInfo(_ index: Int) {
        guard index >= 0 else { return }
        if cachedNationInfo(index) != nil && cachedNationalSpirits(index) != nil { return }
        let key = "\(controller.worldRevision)-\(index)"
        guard !prefetchingNations.contains(key) else { return }
        prefetchingNations.insert(key)
        Task { [weak self] in
            guard let self else { return }
            async let iTask = self.nationInfo(index)
            async let sTask = self.nationalSpirits(index)
            _ = await (iTask, sTask)
            self.prefetchingNations.remove(key)
        }
    }

    func nationInfo(_ index: Int) async -> NationInfo? {
        let rev = controller.worldRevision
        let fetched = await query(NationInfo.self) { await native.nationInfo(index) }
        if let fetched, controller.worldRevision == rev {
            if nationInfoCache.count > 24 { nationInfoCache.removeAll(keepingCapacity: true) }
            nationInfoCache["\(rev)-\(index)"] = (day: state?.day ?? 0, info: fetched)
        }
        return fetched
    }
    struct NationProvinceRow: Decodable, Identifiable {
        var id: Int { index }
        let index: Int; let name: String; let population: Int; let capacity: Int
        let defense: Int; let fortress: Bool; let capital: Bool; let port: Bool
        let specialty: String; let culture: String; let religion: String
        var governor: String? = nil; var governorFit: Double? = nil
        var familyId: String? = nil; var familyName: String? = nil
        let armies: Int
    }
    func nationProvinces(_ index: Int) async -> [NationProvinceRow] {
        await query([NationProvinceRow].self) { await native.nationProvinces(index) } ?? []
    }
    func throneCandidates(_ index: Int) async -> [NationInfo.Person] {
        await query([NationInfo.Person].self) { await native.throneCandidates(index) } ?? []
    }
    func enthronePerson(_ index: Int, person: Int) async -> String? {
        await finish(native.enthronePerson(index, person: person))
    }
    /// Alliance with another state, or leaving the current one (b < 0).
    func alliance(_ a: Int, with b: Int) async -> String? { await finish(native.alliance(a, with: b)) }
    func releaseVassal(_ n: Int) async -> String? { await finish(native.releaseVassal(n)) }
    func makeVassal(_ vassal: Int, of overlord: Int) async -> String? { await finish(native.makeVassal(vassal, of: overlord)) }
    func annex(_ target: Int, by annexer: Int) async -> String? { await finish(native.annex(target, by: annexer)) }
    func setAutoDiplomacy(_ n: Int, _ enabled: Bool) async -> String? { await finish(native.setAutoDiplomacy(n, enabled)) }
    func regimeTransition(_ n: Int, action: String) async -> String? { await edit("regimeTransition", ["n": n, "action": action]) }
    func partyAction(_ n: Int, party: Int, action: String) async -> String? { await edit("partyAction", ["n": n, "party": party, "action": action]) }
    func nationDecree(_ n: Int, kind: String) async -> String? { await edit("nationDecree", ["n": n, "kind": kind]) }
    func sendUltimatum(_ from: Int, to: Int, demand: String) async -> String? { await edit("sendUltimatum", ["from": from, "to": to, "demand": demand]) }
    func formCoalition(_ caller: Int, against target: Int) async -> String? { await edit("formCoalition", ["caller": caller, "target": target]) }
    func covertAction(_ from: Int, target: Int, kind: String) async -> String? { await edit("covertAction", ["from": from, "target": target, "kind": kind]) }
    func mediatePeace(_ mediator: Int, between a: Int, and b: Int) async -> String? { await edit("mediatePeace", ["mediator": mediator, "a": a, "b": b]) }
    func grantFief(_ n: Int, family: String, province: Int? = nil) async -> String? {
        var args: [String: Any] = ["n": n, "family": family]
        if let province { args["province"] = province }
        return await edit("grantFief", args)
    }
    func revokeFief(_ n: Int, family: String) async -> String? { await edit("revokeFief", ["n": n, "family": family]) }

    func provinceInfo(_ index: Int) async -> ProvinceInfo? {
        await query(ProvinceInfo.self) { await native.province(index) }
    }

    // MARK: v6.0.0 HOI4 战略核武 · 工业动员 · 叛乱模式 · 时代军制
    func nuclearInfo(nation: Int) async -> Data? {
        await native.nuclearInfo(nation)
    }
    func buildReactor(nation: Int) async -> String? {
        await finish(native.buildReactor(nation))
    }
    func nuclearStrike(attacker: Int, province: Int) async -> String? {
        let beforeFlashID = controller.nukeFlash?.id
        let err = await finish(native.nuclearStrike(attacker: attacker, province: province))
        if err == nil && controller.nukeFlash?.id == beforeFlashID {
            lastHandledNukeDay = state?.lastNukeDay ?? lastHandledNukeDay
            lastHandledNukeProvince = province
            controller.nukeFlash = (id: UUID(), province: province)
        }
        return err
    }
    func mobilizeIndustry(nation: Int, level: String) async -> String? {
        await finish(native.mobilizeIndustry(nation, level: level))
    }
    func setRebelMode(_ mode: String) async -> String? {
        await finish(native.setRebelMode(mode))
    }
    func eraMilitaryInfo(nation: Int) async -> Data? {
        await native.eraMilitaryInfo(nation)
    }
}

extension GameModel {
    /// 建世界进度（people、armies、map）→ 开创画面的阶段说明。
    func noteFoundingStage(_ stage: String) {
        guard let index = ["people": 0, "armies": 1, "map": 2][stage] else { return }
        controller.foundingStage = index
    }
    /// 建好的世界：本机 Swift 建成，或（Swift 失败时）网页引擎建成后交接。
    enum Founded { case native(NativeHost.Made), web(String) }
    /// 先用 Swift 建世界；失败（且世界未切换）才退回网页引擎。记录耗时与所走的路。
    func found(_ options: NativeCreation.Options, webOptions: String, epoch: Int) async throws -> Founded {
        let started = Date()
        do {
            let made = try await native.create(options, world: epoch, progress: { stage in Task { @MainActor [weak self] in self?.noteFoundingStage(stage) } })
            noteFounding("swift", Date().timeIntervalSince(started), cityCount: made.cityCount, error: nil)
            return .native(made)
        } catch {
            guard epoch == worldEpoch else { throw error }
            if options.historicalScenario != nil { throw error }
            let reason = error.localizedDescription
            let webHost = ensureLegacyEngine()
            await Task.yield()
            let text = try await webHost.call("generate(options)", ["options": webOptions], timeout: Self.foundingLimit)
            noteFounding("web", Date().timeIntervalSince(started), cityCount: nil, error: reason)
            return .web(text)
        }
    }
    /// 建世界耗时（CI 巡游写到 Documents/founding-time.json，含同一世界用网页引擎建的对照耗时）。
    func noteFounding(_ path: String, _ seconds: Double, cityCount: Int?, error: String?) {
        lastFounding = (path, seconds)
        guard ShotTour.on else { return }
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let url = docDir.appendingPathComponent("founding-time.json")
        var o = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
        o[path] = ["seconds": (seconds * 1000).rounded() / 1000, "cityCount": cityCount.map { $0 as Any } ?? NSNull(), "error": error.map { $0 as Any } ?? NSNull()]
        if let data = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .prettyPrinted]) { try? data.write(to: url) }
    }
    /// NewWorld / 自绘地图 / 历史剧本选项 → NativeCreation.Options（与给网页引擎的 JSON 同义）。
    static func nativeOptions(seed: String, template: String, nations: Int, provinces: Int, relations: String, naming: String, cultures: Set<String>, climate: ClimateSettings, historicalScenario: HistoricalScenario? = nil) -> NativeCreation.Options {
        var o = NativeCreation.Options(seed: seed, template: template, count: nations, cityCount: provinces, relations: relations == "war" ? "war" : "peace",
                                       naming: naming == "culture-generated" ? "culture-generated" : "historical-names", cultures: Names.cultureIds.filter { cultures.contains($0) })
        o.precipitation = Double(climate.rain); o.temperatureOffset = Double(climate.temperature)
        o.north = Double(climate.north) / 100; o.south = Double(min(climate.south, climate.north - 10)) / 100
        o.organicBorders = true
        o.realisticGeography = true
        o.historicalScenario = historicalScenario
        o.historicalRoute = historicalScenario?.historicalRoute ?? "historical"
        o.eventControl = historicalScenario?.eventControl ?? (historicalScenario != nil ? "decide" : nil)
        o.provinceGranularity = historicalScenario?.provinceGranularity.flatMap(AuthoredProvinceTopology.ProvinceGranularity.init(rawValue:)) ?? .fine
        return o
    }

    /// v16.0.0 局内实时切换钢铁雄心级历史事件掌控模式（亲手抉择 ↔ 史实自动 ↔ 自由演义）
    func setEventControl(_ mode: String) async {
        let clean = (mode == "historical" || mode == "random") ? mode : "decide"
        activeEventControl = clean
        let res = await native.setEventControl(clean)
        if !res.reason.isEmpty { notice = res.reason }
    }

    /// v16.0.0 局内实时切换历史推演路线（史实锁盟 ↔ 架空自由）
    func setHistoricalRoute(_ route: String) async {
        let clean = (route == "sandbox") ? "sandbox" : "historical"
        activeHistoricalRoute = clean
        let res = await native.setHistoricalRoute(clean)
        if !res.reason.isEmpty { notice = res.reason }
    }

    /// v17.4.0 局内实时切换「史实自由度」三档（严格史实 / 动态推演 / 彻底沙盒）
    func setHistoricalFreedom(_ mode: String) async {
        let clean: String
        switch mode {
        case "strict", "sandbox": clean = mode
        default: clean = "dynamic"
        }
        activeHistoricalFreedom = clean
        activeHistoricalRoute = (clean == "sandbox") ? "sandbox" : "historical"
        let res = await native.setHistoricalFreedom(clean)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
        }
        if !res.reason.isEmpty { notice = res.reason }
        forcePublishForAction()
    }

    /// v17.6.0 切换州郡治边民族政策（怀柔自治 / 文化融合 / 移民实边）。
    func setEthnicPolicy(province: Int, policy: String) async -> String? {
        let res = await native.setEthnicPolicy(province: province, policy: policy)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
        }
        forcePublishForAction()
        return res.ok ? nil : (res.reason.isEmpty ? "调整治边政策失败。" : res.reason)
    }

    /// v17.6.0 切换国家六大战略学说（大陆霸权 / 海权封锁 / 纵深游击 / 闪击机动 / 商业殖民 / 外交均势）。
    func setGrandStrategy(nation: Int, strategy: String) async -> (ok: Bool, reason: String) {
        let res = await native.setGrandStrategy(nation: nation, strategy: strategy)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
        }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    /// v17.6.0 宗主附庸深度交互（征召仆从军 / 调整贡率 / 和平兼并）。
    func levyVassalArmy(overlord: Int, vassal: Int) async -> (ok: Bool, reason: String) {
        let res = await native.levyVassalArmy(overlord: overlord, vassal: vassal)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    func setVassalTribute(overlord: Int, vassal: Int, rate: Double) async -> (ok: Bool, reason: String) {
        let res = await native.setVassalTribute(overlord: overlord, vassal: vassal, rate: rate)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    func annexVassal(overlord: Int, vassal: Int) async -> (ok: Bool, reason: String) {
        let res = await native.annexVassal(overlord: overlord, vassal: vassal)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    /// v18.1.0/v26.0.0 读取并缓存指定国家的活跃国家精神与十二维综合属性修正快照（首帧零二次高度跳变）。
    func nationalSpirits(_ nation: Int) async -> NationalSpirits.NationSpiritsSnapshot? {
        let rev = controller.worldRevision
        let fetched = await query(NationalSpirits.NationSpiritsSnapshot.self) { await native.nationalSpirits(nation) }
        if let fetched, controller.worldRevision == rev {
            if nationalSpiritsCache.count > 24 { nationalSpiritsCache.removeAll(keepingCapacity: true) }
            nationalSpiritsCache["\(rev)-\(nation)"] = (day: state?.day ?? 0, snap: fetched)
        }
        return fetched
    }

    /// v17.4.0 读取当前剧本全部重大历史事件的形势条件进度快照（供史记·风云推演台展示）。
    func historicalEventStatuses() async -> (freedom: String, items: [HistoricalEvents.EventStatusSnapshot]) {
        struct TrackerPayload: Decodable {
            let freedom: String
            let items: [HistoricalEvents.EventStatusSnapshot]
        }
        guard let raw = await native.historicalEventStatuses(),
              let decoded = try? JSONDecoder().decode(TrackerPayload.self, from: raw) else {
            return (activeHistoricalFreedom, [])
        }
        if activeHistoricalFreedom != decoded.freedom {
            activeHistoricalFreedom = decoded.freedom
        }
        return (decoded.freedom, decoded.items)
    }

    /// v15.0.0 零失误历史事件决议：记录去重守卫、核验 RPC 返回、弱网自动退避重试 1 次，并始终解冻地图无缝恢复推演！
    func resolveHistoricalEvent(choiceIndex: Int) async {
        guard let modal = pendingHistoricalModal else { return }
        deferredEventPresentTask?.cancel()
        deferredEventPresentTask = nil
        lastEventResolvedAt = CACurrentMediaTime()
        let shouldResume = wasPlayingBeforeModal
        wasPlayingBeforeModal = false
        eventModalMinimized = false
        pendingHistoricalModal = nil
        controller.modalOpen = false
        recentlyResolvedEventIds[modal.id] = Date()
        if recentlyResolvedEventIds.count > 32 {
            let cutoff = Date().addingTimeInterval(-30)
            recentlyResolvedEventIds = recentlyResolvedEventIds.filter { $0.value > cutoff }
        }
        var res = await native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: choiceIndex)
        if !res.ok {
            // v17.1.0 零超时重送：若玩家长时间思考导致空闲链路休眠，静默退避并重试，绝不向玩家报“事件超时”！
            try? await Task.sleep(nanoseconds: 260_000_000)
            res = await native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: choiceIndex)
        }
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
        }
        if !res.reason.isEmpty && !res.reason.contains("过期") && !res.reason.contains("超时") {
            notice = res.reason
        }
        controller.wakeForPlay(clearModal: true)
        forcePublishForAction()
        if shouldResume && !playing && phase == .playing && pendingHistoricalModal == nil {
            play()
        }
    }

    /// 暂隐历史事件弹窗并立即解冻地图镜头，可选飞往事发战区供玩家亲自勘察形势后再返回抉择。
    func minimizeHistoricalEventModal(focusProvince: Int? = nil) {
        guard pendingHistoricalModal != nil else { return }
        eventModalMinimized = true
        controller.modalOpen = false
        if let p = focusProvince, p >= 0 {
            controller.fly(to: p)
        }
    }

    /// 从顶部续阅条重新展开已暂隐的历史事件弹窗。
    func restoreHistoricalEventModal() {
        guard pendingHistoricalModal != nil else { return }
        eventModalMinimized = false
        controller.modalOpen = true
    }

    func dismissExpressEventToast() {
        expressEventTask?.cancel()
        expressEventTask = nil
        expressEventToast = nil
    }

    /// v8.0.0 为指定国家切换军事学说（闪电战 / 大纵深 / 持久游击 / 航母特混 / 狼群等）。
    func setMilitaryDoctrine(nation: Int, doctrineId: String) async -> String? {
        let res = await native.setDoctrine(nation: nation, doctrineId: doctrineId)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
        }
        forcePublishForAction()
        return res.ok ? nil : res.reason
    }
}
