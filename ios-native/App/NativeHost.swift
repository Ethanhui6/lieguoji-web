import Foundation
import Network
import Darwin
#if canImport(UIKit)
import UIKit
#endif
import LieguojiCore

/// The engine of the running world on its own serial executor (the engine keeps static tables, so
/// every call goes through this one actor). Days, commands and saves run in Swift — on the phone, or,
/// with 远程计算, on a computer / dedicated cloud server running LieguojiServer (the phone then only draws).
actor NativeHost {
    private let service = EngineService()
    private let simRunner = LargeStackSimRunner()
    /// v38.5.7：不可变三缓冲渲染快照环（自动折叠 32×/64× 高速推演冗余帧，供 120Hz 渲染层零阻塞读数）。
    nonisolated let snapshotRing = RenderSnapshotRing<CompactWorldSnapshot>()
    private var snapshotOwnersCache: [Int] = []
    private var remote: EngineLink?

    private weak var verifiedStaticEngine: NativeEngine?
    private var verifiedStaticFile: StorageInventory.File?
    private var verifiedStaticHash: String?

    private func clearVerifiedStaticCache() {
        verifiedStaticEngine = nil
        verifiedStaticFile = nil
        verifiedStaticHash = nil
    }

    // 预览锁与界面在同一次主线程事件中切换。不能用异步解锁覆盖下一次回放的锁。
    final class ReplayGate: @unchecked Sendable {
        private let lock = NSLock()
        private var active = false
        var locked: Bool {
            get { lock.lock(); defer { lock.unlock() }; return active }
            set { lock.lock(); active = newValue; lock.unlock() }
        }
    }
    nonisolated let replayGate = ReplayGate()

    private func ensureLocalStaticsHooksInstalled() {
        if service.staticsResolver == nil {
            service.staticsResolver = { hash in try? WorldSaveCodec.external(hash) }
        }
        if service.onStaticsDecoded == nil {
            service.onStaticsDecoded = { hash, rawBlob in
                guard !hash.isEmpty, !rawBlob.isEmpty else { return }
                try? WorldSaveCodec.ensureStatic(rawBlob, hash: hash)
            }
        }
    }
    private(set) var remoteAddress: String?
    private(set) var remoteTransport: String = ""
    private(set) var activeRouteId: String = ""
    private(set) var activeDirectAddress: String = ""
    private var fastestRouteHint: String?
    private var discoveredLANAddress: String?
    private(set) var lastRTTMs: Int?
    private(set) var serverSupportsStream = false
    private(set) var serverSupportsPush = false
    private(set) var serverSupportsLZ4 = false
    private(set) var parked = false
    private(set) var lastResumedState: Data?
    private var currentWorldId: String = ""
    private var currentKnownDay: Int = 0
    private var baselineOwners: [Int] = []
    private var reattaching = false
    private var worldSyncedToRemote = true
    private var onLinkLost: (@Sendable () -> Void)?
    private var onRemoteWorldSynced: (@Sendable () -> Void)?
    private var onRemoteSyncFallback: (@Sendable () -> Void)?
    private var streamEpoch: UInt8 = 1
    private static var catalogs = false

    func consumeResumedState() -> Data? {
        let data = lastResumedState
        lastResumedState = nil
        return data
    }

    func setOnLinkLost(_ handler: (@Sendable () -> Void)?) {
        onLinkLost = handler
    }

    func setOnRemoteWorldSynced(_ handler: (@Sendable () -> Void)?) {
        onRemoteWorldSynced = handler
    }

    func setOnRemoteSyncFallback(_ handler: (@Sendable () -> Void)?) {
        onRemoteSyncFallback = handler
    }

    /// v17.1.0：仅当远程链路在线且当前新世界已完成 `open` 同步时才允许走云端推流，彻底根除开局按开始键卡在后台上传竞态！
    var isRemoteStreamReady: Bool {
        remote != nil && worldSyncedToRemote && !lost && !parked
    }

    func updateKnownDay(_ day: Int) {
        if day > currentKnownDay { currentKnownDay = day }
    }

    private func handleUnexpectedLinkDrop(_ dropped: EngineLink) {
        guard let current = remote, (current as AnyObject) === (dropped as AnyObject) else { return }
        current.cancel()
        remote = nil
        remoteAddress = nil
        activeRouteId = ""
        activeDirectAddress = ""
        serverSupportsStream = false
        serverSupportsPush = false
        serverSupportsLZ4 = false
        streamBuffer.onFrameConsumed = nil
        streamEpoch &+= 1
        streamBuffer.reset(epoch: streamEpoch)
        if !parked {
            lost = true
            invalidateReadCache()
            onLinkLost?()
        } else {
            invalidateReadCache()
        }
    }

    func setRouteProbeHints(fastestDirect: String?, lanAddress: String?) {
        if let fastestDirect, !fastestDirect.isEmpty {
            fastestRouteHint = fastestDirect
        }
        if let lanAddress, !lanAddress.isEmpty {
            discoveredLANAddress = lanAddress
        }
    }

    func cachedLANAddress() -> String? { discoveredLANAddress }

    nonisolated static func routeId(forAddress address: String, transport: String) -> String {
        if let matched = EndpointDirectory.routeIdentifier(for: address) { return matched }
        let lower = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "lan" || transport.contains("局域网") { return "lan-udp" }
        if lower.hasSuffix(":443") { return "tencent-443" }
        if lower.hasSuffix(":8443") { return "tencent-8443" }
        if lower.hasSuffix(":8765") { return "tencent-8765" }
        return ""
    }

    /// 轻量级非驱逐直连 TCP 探针（硬截止 + 取消立即销毁 socket，绝不在黑洞端口挂死 `withTaskGroup`），返回真实往返 RTT（毫秒）。
    nonisolated static func probeDirectTCP(_ address: String, timeout: Double = 3.2) async -> Int? {
        let clean = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        var host = clean
        var port: UInt16 = 8765
        if let idx = host.lastIndex(of: ":"), let p = UInt16(host[host.index(after: idx)...]) {
            port = p
            host = String(host[..<idx])
        }
        guard !host.isEmpty else { return nil }
        let link = RemoteLink(host: host, port: port)
        let clampedTimeout = max(0.3, timeout)
        let t0 = Date().timeIntervalSinceReferenceDate
        let rtt: Int? = await withTaskCancellationHandler {
            await withTaskGroup(of: Int?.self) { group in
                group.addTask {
                    do {
                        try await link.start(timeout: clampedTimeout)
                        let hello = try await link.call("ping", ["v": 6], payload: nil)
                        guard hello.ok, EngineWire.compatibleGreetings.contains(hello.reason) else { return nil }
                        return max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
                    } catch {
                        return nil
                    }
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64(clampedTimeout * 1_000_000_000))
                    link.cancel()
                    return nil
                }
                let first = await group.next() ?? nil
                link.cancel()
                group.cancelAll()
                return first
            }
        } onCancel: {
            link.cancel()
        }
        link.cancel()
        return rtt
    }

    /// 并行竞速多个直连端口（如 443 / 8765 / 8443）：首个健康节点胜出并立即取消其余探测（v16.0.0 放宽至 3.0s 抗蜂窝弱网握手抖动）。
    nonisolated static func raceDirectAddresses(_ addresses: [String], timeout: Double = 3.0) async -> (address: String, rttMs: Int)? {
        var unique: [String] = []
        var seen = Set<String>()
        for raw in addresses {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.contains(".") || trimmed.contains(":"), !seen.contains(trimmed) else { continue }
            seen.insert(trimmed)
            unique.append(trimmed)
        }
        guard !unique.isEmpty else { return nil }
        return await withTaskGroup(of: (String, Int)?.self) { group in
            for addr in unique {
                group.addTask {
                    if let rtt = await Self.probeDirectTCP(addr, timeout: timeout) {
                        return (addr, rtt)
                    }
                    return nil
                }
            }
            for await candidate in group {
                if let winner = candidate {
                    group.cancelAll()
                    return (winner.0, winner.1)
                }
            }
            return nil
        }
    }

    /// 轻量探测 Cloudflare 中继线路可用性与往返延迟（1.4s 硬超时）。
    nonisolated static func probeRelayRoute(roomCode: String, timeout: Double = 1.4) async -> Int? {
        let clampedTimeout = max(0.3, timeout)
        let t0 = Date().timeIntervalSinceReferenceDate
        return await withTaskGroup(of: Int?.self) { group in
            group.addTask {
                guard let status = await RelayLink.probeStatus(code: roomCode), status.online else { return nil }
                return max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(clampedTimeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private nonisolated static func parsePingText(_ text: String?) -> (day: Int?, worldId: String?, hasCatalogs: Bool) {
        guard let text, !text.isEmpty else { return (nil, nil, false) }
        var day: Int?
        var wid: String?
        var hasCat = false
        for part in text.split(separator: "|") {
            if part.hasPrefix("day:") {
                day = Int(part.dropFirst(4))
            } else if part.hasPrefix("wid:") {
                let v = String(part.dropFirst(4))
                if !v.isEmpty { wid = v }
            } else if part == "cat:1" {
                hasCat = true
            }
        }
        return (day, wid, hasCat)
    }

    private final class DisplayedDayBox: @unchecked Sendable {
        private let lock = NSLock()
        private var day: Int = 0
        var value: Int {
            lock.lock(); defer { lock.unlock() }; return day
        }
        func update(_ d: Int) {
            lock.lock()
            if d > day { day = d }
            lock.unlock()
        }
        func reset(_ d: Int = 0) {
            lock.lock()
            day = d
            lock.unlock()
        }
    }
    private let displayedDayBox = DisplayedDayBox()
    nonisolated func noteDisplayedDay(_ day: Int) { displayedDayBox.update(day) }

    private func knownWorldMeta() -> (worldId: String, day: Int) {
        let svcWid = service.currentWorldId
        let wid = !svcWid.isEmpty ? svcWid : currentWorldId
        let svcDay = service.engine != nil ? service.currentDay : 0
        let day = max(svcDay, currentKnownDay, streamBuffer.lastDay, displayedDayBox.value)
        return (wid, day)
    }

    /// 独立非隔离推流缓冲队列：服务器推送帧直接在此解码排队，绝不与主线程或面板查询争锁。
    nonisolated let streamBuffer = StreamFrameBuffer()

    /// 玩家自定或默认配对房间码（用于远程计算与云端存档统一寻址）。
    nonisolated static var activeRoomCode: String {
        let custom = (UserDefaults.standard.string(forKey: "remote.roomCode") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "")
            .uppercased()
        if custom.count >= 6, custom.count <= 16, custom.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            return custom
        }
        return RemoteRoom.personal
    }

    /// 玩家保存的专属云服务器或固定局域网直连地址；默认内置腾讯云专属计算节点，开箱即享 20–40 ms 真网游推流。
    nonisolated static var savedDirectAddress: String {
        if UserDefaults.standard.bool(forKey: "remote.directAddressCleared") {
            return ""
        }
        let saved = (UserDefaults.standard.string(forKey: "remote.directAddress") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !saved.isEmpty { return saved }
        return OnlinePlatform.defaultComputeHost
    }

    nonisolated static func invalidateCatalogCache() {
        Task { await resetCatalogFlag() }
    }
    private static func resetCatalogFlag() {
        catalogs = false
    }

    static func catalogData() throws -> (traits: Data, noble: Data, cultures: Data) {
        func data(_ name: String, _ ext: String, _ dir: String) throws -> Data {
            guard let url = HotPackManager.resourceURL(name: name, ext: ext, subdirectory: dir) else {
                throw EngineError.message("安装包缺少\(name)数据")
            }
            return try Data(contentsOf: url)
        }
        return (try data("traits", "json", "Catalog"), try data("noble-cultures", "json", "Catalog"), try data("cultures", "json", "World"))
    }
    static func loadCatalogs() throws {
        if catalogs { return }
        let c = try catalogData()
        try NativeEngine.loadCatalogs(traits: c.traits, nobleCultures: c.noble, cultures: c.cultures)
        catalogs = true
    }

    // MARK: - channel

    /// The world the computer last returned (a save), so a broken link or PC restart can recover seamlessly.
    private var lastWorld: Data?

    /// 实时纯网络延迟存储（EWMA 平滑，由零锁 `MUX_PING` 独立更新，抵抗弱网单包尖峰抖动）。
    private final class RTTBox: @unchecked Sendable {
        private let lock = NSLock()
        private var ms: Int?
        var value: Int? {
            get { lock.lock(); defer { lock.unlock() }; return ms }
            set {
                lock.lock()
                if let nv = newValue {
                    ms = ms.map { Int((Double($0) * 0.70 + Double(nv) * 0.30).rounded()) } ?? nv
                } else {
                    ms = nil
                }
                lock.unlock()
            }
        }
        func reset(_ v: Int?) { lock.lock(); ms = v; lock.unlock() }
    }
    private let rttBox = RTTBox()
    nonisolated var liveRTTMs: Int? { rttBox.value }
    private var cloudHandingOff = false
    /// v33.0.0 / v41.9.2 读写分离无锁面板查询缓存 + 同键单飞合并（仅本机权威在线时启用，任一状态改写/步进/换局立即原子递增 epoch 失效）。
    private let readCache = EngineReadCache(capacity: 256)
    private struct LocalPanelRead: Sendable {
        let op: String
        let arg: CachedReadArg
    }
    private let panelReads = PanelReadScheduler<LocalPanelRead>()
    private var inFlightReads: [String: (epoch: UInt64, task: Task<Data?, Never>)] = [:]

    private var isLocalAuthoritative: Bool {
        !parked && !lost && (remote == nil || !worldSyncedToRemote)
    }

    private func invalidateReadCache(afterLocalStep: Bool = false) {
        readCache.invalidate(enabled: isLocalAuthoritative)
        if !afterLocalStep { panelReads.invalidate() }
        inFlightReads.removeAll(keepingCapacity: true)
    }

    private func syncReadCacheAuthority() {
        if readCache.isEnabled != isLocalAuthoritative { panelReads.invalidate() }
        readCache.setEnabled(isLocalAuthoritative)
    }

    private static let readOnlyOps: Set<String> = [
        "health", "worldInfo", "ping", "isOpen", "state", "save", "profileReport",
        "province", "nationInfo", "nationProvinces", "throneCandidates", "diplomacyInfo",
        "tradeInfo", "strategicFlows", "armyRecord", "financeInfo", "regionInfo", "generals", "chronicle",
        "familyTree", "view", "worldSettings", "worldRules", "nationHistory", "nationReigns",
        "nationBreakdown", "grandInfo", "provinceBreakdown", "warCompare", "replayTimeline",
        "statistics", "route", "regime", "posts", "postCandidates", "officeCandidates",
        "allianceList", "districtList", "familyList", "placeNames", "mapExtras", "extraUnits",
        "exportPackage", "unitProfile", "catalogEdits", "mapLabels", "nuclearInfo",
        "eraMilitaryInfo", "nationalSpirits", "historicalEventStatuses", "doctrineInfo",
    ]

    private enum CachedReadArg: Sendable {
        case none
        case int(String, Int)
        case string(String, String)
        case twoInt(String, Int, String, Int)
        case intString(String, Int, String, String)

        var dict: [String: Any] {
            switch self {
            case .none: return [:]
            case .int(let k, let v): return [k: v]
            case .string(let k, let v): return [k: v]
            case .twoInt(let k1, let v1, let k2, let v2): return [k1: v1, k2: v2]
            case .intString(let k1, let v1, let k2, let v2): return [k1: v1, k2: v2]
            }
        }
    }

    nonisolated private func cachedRead(_ op: String, key: String, arg: CachedReadArg = .none) async -> Data? {
        guard !Task.isCancelled else { return nil }
        let session = panelReads.session
        switch readCache.probe(key) {
        case .hit(let hit): return hit
        case .disabled:
            return await executeCachedRead(op: op, key: key, arg: arg)
        case .miss:
            // Registration and cancellation must work even while this actor is
            // occupied advancing a day. Only the actor can actually take a job.
            let priority: TaskPriority = PanelReadIntent.isPrefetch ? .utility : .userInitiated
            return await panelReads.read(key: key, request: LocalPanelRead(op: op, arg: arg), session: session) {
                Task(priority: priority) { await self.servePanelReads(limit: 1) }
            }
        }
    }

    private func servePanelReads(limit: Int, visibleOnly: Bool = false) {
        for _ in 0..<limit {
            guard let job = panelReads.takeNext(visibleOnly: visibleOnly) else { return }
            guard isLocalAuthoritative, readCache.isEnabled else {
                panelReads.complete(job, value: nil)
                continue
            }
            if let hit = readCache.lookup(job.key) {
                panelReads.complete(job, value: hit)
                continue
            }
            let epoch = readCache.currentEpoch
            let reply = localHandle(job.request.op, job.request.arg.dict)
            let value = reply.ok ? reply.data : nil
            if let value { readCache.store(job.key, data: value, expectedEpoch: epoch) }
            panelReads.complete(job, value: value)
        }
    }

    private func executeCachedRead(op: String, key: String, arg: CachedReadArg) async -> Data? {
        guard !Task.isCancelled else { return nil }
        if let hit = readCache.lookup(key) { return hit }
        let expectedEpoch = readCache.currentEpoch
        if let existing = inFlightReads[key], existing.epoch == expectedEpoch {
            return await existing.task.value
        }
        let canStore = isLocalAuthoritative
        let task = Task<Data?, Never> {
            let reply = await self.call(op, arg.dict)
            if canStore && self.isLocalAuthoritative && reply.ok, let d = reply.data {
                self.readCache.store(key, data: d, expectedEpoch: expectedEpoch)
            }
            return reply.data
        }
        inFlightReads[key] = (expectedEpoch, task)
        let data = await task.value
        if inFlightReads[key]?.epoch == expectedEpoch {
            inFlightReads.removeValue(forKey: key)
        }
        return data
    }

    /// One request, on the computer when connected, else in process.
    private func call(_ name: String, _ args: [String: Any] = [:], payload: Data? = nil) async -> EngineService.Reply {
        let isReadOnly = Self.readOnlyOps.contains(name)
        if let remote, worldSyncedToRemote {
            let t0 = Date().timeIntervalSinceReferenceDate
            do {
                let r = try await remote.call(name, args, payload: payload)
                let ms = max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
                if name == "ping" || name == "streamConfig" {
                    rttBox.value = ms
                    lastRTTMs = rttBox.value
                }
                if !isReadOnly { invalidateReadCache() }
                return r
            } catch {
                remote.cancel(); self.remote = nil; remoteAddress = nil
                activeRouteId = ""; activeDirectAddress = ""
                serverSupportsStream = false; serverSupportsPush = false; serverSupportsLZ4 = false
                streamBuffer.onFrameConsumed = nil
                streamEpoch &+= 1; streamBuffer.reset(epoch: streamEpoch)
                if name != "open" && name != "catalogs" && !parked {
                    if let _ = await reattachQuick() {
                        if let fresh = self.remote, let retry = try? await fresh.call(name, args, payload: payload) {
                            if !isReadOnly { invalidateReadCache() }
                            return retry
                        }
                    }
                }
                // v14.0.0 零时间回退铁律：云服断链后绝不静默打开旧版 lastWorld 在本机倒退推演！
                // 保持屏幕当前云端日期冻结待命并触发自动多端口重连（仅在玩家显式点击「切回本机」时才切换本地）。
                if !parked {
                    lost = true
                    invalidateReadCache()
                    onLinkLost?()
                } else {
                    invalidateReadCache()
                }
                return EngineService.Reply(ok: false, reason: "云服重连中，已保留当前进度")
            }
        }
        if parked { return EngineService.Reply(ok: false, reason: "已暂存后台，返回前台即自动续连") }
        if lost {
            return EngineService.Reply(ok: false, reason: "云服重连中，已保留当前进度")
        }
        let reply = localHandle(name, args, payload: payload)
        if !isReadOnly { invalidateReadCache() }
        return reply
    }

    /// 主动丢弃僵死远程链路以进入零回退云服重连，不回退或污染本地 `service.engine`。
    func dropRemoteForReconnect() {
        remote?.cancel()
        remote = nil
        remoteAddress = nil
        remoteTransport = ""
        activeRouteId = ""
        activeDirectAddress = ""
        serverSupportsStream = false
        serverSupportsPush = false
        serverSupportsLZ4 = false
        rttBox.reset(nil)
        lastRTTMs = nil
        streamBuffer.onFrameConsumed = nil
        streamEpoch &+= 1
        streamBuffer.reset(epoch: streamEpoch)
        lost = true
        invalidateReadCache()
    }

    /// 原子切换至已握手的新远程链接：立即关闭旧链接、推进推流 epoch 并重置差量基线，杜绝跨线路僵尸套接字泄漏与基线污染。
    private func installConnectedLink(
        _ link: EngineLink,
        label: String,
        transport: String,
        text: String,
        address: String,
        rtt: Int,
        supportsStream: Bool,
        supportsPush: Bool,
        supportsLZ4: Bool
    ) {
        if let prev = remote, (prev as AnyObject) !== (link as AnyObject) {
            prev.cancel()
        }
        streamEpoch &+= 1
        streamBuffer.reset(epoch: streamEpoch)
        streamBuffer.resetBaseline()
        baselineOwners.removeAll(keepingCapacity: true)
        remote = link
        remoteAddress = label
        remoteTransport = transport
        activeRouteId = Self.routeId(forAddress: text, transport: transport)
        activeDirectAddress = text
        rttBox.reset(rtt)
        lastRTTMs = rtt
        serverSupportsStream = supportsStream
        serverSupportsPush = supportsPush
        serverSupportsLZ4 = supportsLZ4
        lost = false
        parked = false
        worldSyncedToRemote = true
        lastAddress = address
        invalidateReadCache()
    }

    /// Connects to a dedicated cloud server, LAN computer, or Cloudflare push relay and moves the world there.
    func connect(_ address: String, timeout: Double = 5.5, reattach: Bool = false) async throws -> String {
        let text = address.trimmingCharacters(in: .whitespaces)
        let code = text.replacingOccurrences(of: "-", with: "").uppercased()
        let link: EngineLink, label: String, transport: String
        var isDirectTCP = false
        var directLinkRef: RemoteLink?
        var wsLinkRef: RelayWSLink?

        if code.count >= 6, code.count <= 16, code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }), !text.contains(".") && !text.contains(":") {
            guard let status = await RelayLink.probeStatus(code: code) else {
                throw EngineError.message("连不上云端中转服务器，请检查网络。")
            }
            guard status.online else { throw EngineError.message("电脑不在线：请在电脑上运行「列国纪远程计算」，并核对配对码。") }
            if let ws = try? await RelayWSLink.connect(code: code, base: status.activeBase) {
                link = ws
                wsLinkRef = ws
                transport = "云端推流"
                label = code == Self.activeRoomCode ? "云端高速推流" : "配对码 \(code.prefix(4))-\(code.dropFirst(4))"
            } else {
                let relay = RelayLink(code: code)
                try await relay.start()
                link = relay
                transport = "云端中转"
                label = code == Self.activeRoomCode ? "云端中转" : "配对码 \(code.prefix(4))-\(code.dropFirst(4))"
            }
        } else {
            var host = text, port: UInt16 = 8765
            if let i = host.lastIndex(of: ":"), let p = UInt16(host[host.index(after: i)...]) { port = p; host = String(host[..<i]) }
            guard !host.isEmpty else { throw EngineError.message("请填写专属服务器地址（IP:8765）或配对码") }
            let direct = RemoteLink(host: host, port: port)
            try await direct.start(timeout: timeout)
            link = direct
            directLinkRef = direct
            isDirectTCP = true
            let isPrivate = host.hasPrefix("192.168.") || host.hasPrefix("10.") || host.hasPrefix("172.") || host.hasPrefix("127.") || host.hasSuffix(".local")
            transport = isPrivate ? "局域网直连" : "专属云服"
            let portTag = port == 443 ? "443专线" : (port == 8443 ? "8443专线" : "专属服")
            label = isPrivate ? "\(host):\(port)（局域网）" : "\(host):\(port)（\(portTag)）"
        }

        let t0 = Date().timeIntervalSinceReferenceDate
        let hello = try await link.call("ping", ["v": 6], payload: nil)
        let rtt = max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
        guard hello.ok else { link.cancel(); throw EngineError.message("对方不是列国纪远程计算服务器") }
        guard EngineWire.compatibleGreetings.contains(hello.reason) else {
            link.cancel()
            throw EngineError.message("服务器版本较旧，请更新后再连接；这局先用手机计算。")
        }

        let pingMeta = Self.parsePingText(hello.text)
        var serverHasCatalogs = pingMeta.hasCatalogs
        let isV6 = (hello.reason == EngineWire.greeting)
        let isV5OrNewer = isV6 || hello.reason == "列国纪远程计算·5"
        var pushCapable = false

        // v10 协议：直连 TCP 升级为全双工多路复用 + 滑动窗口背压（MUX_ACK）+ 2.5s 心跳；云端 WS 挂载单向 MSG_PUSH + LZ4。
        let buf = self.streamBuffer
        let box = self.rttBox
        if isV6 {
            if let directLinkRef {
                directLinkRef.onPushFrame = { tag, data in buf.ingest(tag: tag, compressedPayload: data) }
                directLinkRef.onRTTMeasured = { ms in box.value = ms }
                directLinkRef.onUnexpectedClose = { [weak self, weak directLinkRef] in
                    guard let self, let dropped = directLinkRef else { return }
                    Task { await self.handleUnexpectedLinkDrop(dropped) }
                }
                let muxUpgrade = try? await directLinkRef.upgradeToMux()
                if let muxUpgrade, muxUpgrade.ok {
                    // v17.1.1：拦截版本落后于 Build 215 的旧版云服务器，避免新安装客户端静默连入旧云服导致规则回退！
                    if muxUpgrade.engineBuild < 215 {
                        link.cancel()
                        throw EngineError.message("云服务器尚未升级至 v17.1.1（构建 215），本局已自动切换本机新版引擎直演。")
                    }
                    pushCapable = true
                    buf.onFrameConsumed = { [weak directLinkRef] tag in directLinkRef?.sendMuxAck(tag: tag) }
                }
            } else if let wsLinkRef {
                wsLinkRef.compressUploads = true
                wsLinkRef.onPushFrame = { tag, data in buf.ingest(tag: tag, compressedPayload: data) }
                wsLinkRef.onUnexpectedClose = { [weak self, weak wsLinkRef] in
                    guard let self, let dropped = wsLinkRef else { return }
                    Task { await self.handleUnexpectedLinkDrop(dropped) }
                }
                buf.onFrameConsumed = nil
                pushCapable = true
            }
        }
        let finalTransport = (pushCapable && isDirectTCP) ? "\(transport)推流" : transport

        // v10 worldId 感知秒级热续连：优先尝试 resumeWorld（内存 0ms / SSD 50ms，0 MB 上传！），适用于后台切回、断网重连与重进游戏！
        let localMeta = knownWorldMeta()
        if !localMeta.worldId.isEmpty {
            var resumed = try? await link.call("resumeWorld", ["worldId": localMeta.worldId, "day": localMeta.day], payload: nil)
            if let r = resumed, !r.ok, r.reason == "need_catalogs" {
                if let c = try? Self.catalogData(),
                   let catPayload = try? JSONSerialization.data(withJSONObject: [
                       "traits": c.traits.base64EncodedString(),
                       "nobleCultures": c.noble.base64EncodedString(),
                       "cultures": c.cultures.base64EncodedString()
                   ]) {
                    let catReply = try? await link.call("catalogs", [:], payload: catPayload)
                    if catReply?.ok == true {
                        serverHasCatalogs = true
                        resumed = try? await link.call("resumeWorld", ["worldId": localMeta.worldId, "day": localMeta.day], payload: nil)
                    }
                }
            }
            if let r = resumed, r.ok {
                lastResumedState = (r.data?.isEmpty == false) ? r.data : nil
                currentWorldId = localMeta.worldId
                if let sDay = pingMeta.day, sDay > currentKnownDay { currentKnownDay = sDay }
                installConnectedLink(link, label: label, transport: finalTransport, text: text, address: address, rtt: rtt, supportsStream: isV5OrNewer, supportsPush: pushCapable, supportsLZ4: isV6)
                return label
            }
        }

        if reattach {
            let canReuseOpen = (pingMeta.worldId == nil || localMeta.worldId.isEmpty || pingMeta.worldId == localMeta.worldId)
            let isOpen: Bool
            if canReuseOpen {
                let openReply = try? await link.call("isOpen", [:], payload: nil)
                isOpen = openReply?.ok ?? false
            } else {
                isOpen = false
            }
            if isOpen {
                installConnectedLink(link, label: label, transport: finalTransport, text: text, address: address, rtt: rtt, supportsStream: isV5OrNewer, supportsPush: pushCapable, supportsLZ4: isV6)
                return label
            }
            if let backup = (service.engine != nil ? nil : lastWorld) {
                if !serverHasCatalogs {
                    let c = try Self.catalogData()
                    let catalogs = try JSONSerialization.data(withJSONObject: [
                        "traits": c.traits.base64EncodedString(),
                        "nobleCultures": c.noble.base64EncodedString(),
                        "cultures": c.cultures.base64EncodedString()
                    ])
                    guard (try await link.call("catalogs", [:], payload: catalogs)).ok else {
                        link.cancel()
                        throw EngineError.message("服务器重启后加载目录失败")
                    }
                }
                guard (try await link.call("open", ["withoutMap": true, "withoutState": true], payload: backup)).ok else {
                    link.cancel()
                    throw EngineError.message("服务器重启后恢复世界失败")
                }
                _ = try? await link.call("enableAppRules", [:], payload: nil)
                installConnectedLink(link, label: label, transport: finalTransport, text: text, address: address, rtt: rtt, supportsStream: isV5OrNewer, supportsPush: pushCapable, supportsLZ4: isV6)
                return label
            }
            if let localEngine = service.engine {
                if !serverHasCatalogs {
                    let c = try Self.catalogData()
                    let catalogs = try JSONSerialization.data(withJSONObject: [
                        "traits": c.traits.base64EncodedString(),
                        "nobleCultures": c.noble.base64EncodedString(),
                        "cultures": c.cultures.base64EncodedString()
                    ])
                    guard (try await link.call("catalogs", [:], payload: catalogs)).ok else {
                        link.cancel()
                        throw EngineError.message("服务器重启后加载目录失败")
                    }
                }
                try await uploadCompactWorldToRemote(engine: localEngine, link: link)
                installConnectedLink(link, label: label, transport: finalTransport, text: text, address: address, rtt: rtt, supportsStream: isV5OrNewer, supportsPush: pushCapable, supportsLZ4: isV6)
                return label
            }
            link.cancel(); throw EngineError.message("服务器上的世界已关闭")
        }

        // v13.0.0 全二进制 LGC2 + statics-cache 极速上传：
        // 先 0 锁探测 hasStatics(hash)（14ms）：命中时仅传 ~1.8 MB run-only；未命中时传 ~9 MB Float32 v2 LGC2（较旧版 66 MB 缩减 7×–35×）！
        let startRev = advances.revision
        let startDay = service.engine?.run.world.day.asInt ?? 0
        let hasEngine = (service.engine != nil)
        let staticsHash = service.engine?.computeStaticsHash
        let catalogsPayload: Data?
        if serverHasCatalogs {
            catalogsPayload = nil
        } else {
            let c = try Self.catalogData()
            catalogsPayload = try JSONSerialization.data(withJSONObject: [
                "traits": c.traits.base64EncodedString(),
                "nobleCultures": c.noble.base64EncodedString(),
                "cultures": c.cultures.base64EncodedString()
            ])
        }

        let staticsHit: Bool
        if let hash = staticsHash, !hash.isEmpty {
            staticsHit = (try? await link.call("hasStatics", ["hash": hash], payload: nil))?.ok == true
        } else {
            staticsHit = false
        }
        let initialSave: Data? = {
            guard let e = service.engine else { return nil }
            return staticsHit ? e.saveRunOnlyForCompute(staticsHash: staticsHash) : e.saveForCompute()
        }()

        let needsFullRetry: Bool = try await Task.detached(priority: .userInitiated) {
            do {
                if let catalogs = catalogsPayload {
                    let loaded = try await link.call("catalogs", [:], payload: catalogs)
                    guard loaded.ok else { throw EngineError.message(loaded.reason) }
                }
                if let save = initialSave {
                    let opened = try await link.call("open", ["withoutMap": true, "withoutState": true], payload: save)
                    if !opened.ok && staticsHit && opened.reason.contains("statics_miss") {
                        return true
                    }
                    guard opened.ok else { throw EngineError.message("服务器载入世界失败：\(opened.reason)") }
                    _ = try? await link.call("enableAppRules", [:], payload: nil)
                }
                return false
            } catch {
                link.cancel()
                throw error
            }
        }.value

        if needsFullRetry, let full = service.engine?.saveForCompute() {
            do {
                let opened = try await link.call("open", ["withoutMap": true, "withoutState": true], payload: full)
                guard opened.ok else { link.cancel(); throw EngineError.message("服务器载入世界失败：\(opened.reason)") }
                _ = try? await link.call("enableAppRules", [:], payload: nil)
            } catch {
                link.cancel()
                throw error
            }
        }

        // 若上传途中玩家已切到其他世界，礼貌释放这条旧连接。
        guard advances.revision == startRev else {
            link.cancel()
            throw EngineError.message("世界已切换，已取消旧连接")
        }

        // 若后台上传期间本机仍有推进，按 ≤25 日小切片平滑追齐（v17.1.0 放宽上限至 600 日，杜绝高倍速起手被单调日序守卫丢帧卡死）
        if hasEngine {
            let nowDay = service.engine?.run.world.day.asInt ?? startDay
            var remainDays = max(0, min(600, nowDay - startDay))
            while remainDays > 0 {
                let chunk = min(25, remainDays)
                try await Task.detached(priority: .userInitiated) {
                    do {
                        let r1 = try await link.call("step", ["days": chunk, "slim": true], payload: nil)
                        guard r1.ok else { throw EngineError.message("服务器同步进度失败：\(r1.reason)") }
                    } catch {
                        link.cancel()
                        throw error
                    }
                }.value
                guard advances.revision == startRev else {
                    link.cancel()
                    throw EngineError.message("世界已切换，已取消旧连接")
                }
                remainDays -= chunk
            }
        }

        // v38.0.5：移除连上云服后主线同步执行的全量 `service.engine?.save()`（消除 400–900ms 连接尾部卡顿）。
        if !localMeta.worldId.isEmpty { currentWorldId = localMeta.worldId }
        currentKnownDay = max(currentKnownDay, service.engine?.run.world.day.asInt ?? startDay)
        installConnectedLink(link, label: label, transport: finalTransport, text: text, address: address, rtt: rtt, supportsStream: isV5OrNewer, supportsPush: pushCapable, supportsLZ4: isV6)
        return label
    }

    /// v13.0.0 统一紧凑上传助手：先 0 锁探测云服 `hasStatics(hash)`，命中传 ~1.8 MB run-only，未命中传 ~9 MB LGC2（若被淘汰则自动回落完整 LGC2）。
    private func uploadCompactWorldToRemote(engine: NativeEngine, link: EngineLink) async throws {
        let hash = engine.computeStaticsHash
        let hit = (try? await link.call("hasStatics", ["hash": hash], payload: nil))?.ok == true
        let primary = hit ? engine.saveRunOnlyForCompute(staticsHash: hash) : engine.saveForCompute()
        var opened = try await link.call("open", ["withoutMap": true, "withoutState": true], payload: primary)
        if !opened.ok && hit && opened.reason.contains("statics_miss") {
            opened = try await link.call("open", ["withoutMap": true, "withoutState": true], payload: engine.saveForCompute())
        }
        guard opened.ok else {
            link.cancel()
            throw EngineError.message("服务器载入世界失败：\(opened.reason)")
        }
        _ = try? await link.call("enableAppRules", [:], payload: nil)
    }

    /// Back to the phone: the computer's world comes home first (LZ4-compressed / LGC2 for speed, preserving local `statics.map`).
    func disconnect() async {
        parked = false; lost = false
        lastResumedState = nil
        activeRouteId = ""; activeDirectAddress = ""
        serverSupportsStream = false; serverSupportsPush = false; serverSupportsLZ4 = false
        rttBox.reset(nil); lastRTTMs = nil
        streamBuffer.onFrameConsumed = nil
        streamEpoch &+= 1; streamBuffer.reset(epoch: streamEpoch)
        guard let link = remote else { remoteAddress = nil; remoteTransport = ""; invalidateReadCache(); return }
        _ = try? await link.call("streamConfig", ["playing": false, "days": 1, "push": false], payload: nil)
        if let save = try? await link.call("save", [:], payload: nil), let data = save.data {
            if let local = service.engine, local.mapJSON != nil, (try? local.replaceRun(fromRemoteSave: data)) != nil {
                local.enableAppRules()
                currentWorldId = service.currentWorldId
                currentKnownDay = service.currentDay
                lastWorld = local.save()
            } else {
                _ = localHandle("open", [:], payload: data); service.engine?.enableAppRules()
                currentWorldId = service.currentWorldId
                currentKnownDay = service.currentDay
                lastWorld = data
            }
        }
        link.cancel(); remote = nil; remoteAddress = nil; remoteTransport = ""; lastAddress = nil
        clearVerifiedStaticCache()
        invalidateReadCache()
    }

    /// 退入后台：仅发送 ~30 字节 `streamConfig` + `park` 通知服务器在云端落盘热备（30ms 内完成，绝不在 iOS 5 秒冻结窗口里下载 15MB 存档导致断联）。
    func parkForBackground() async -> Bool {
        streamEpoch &+= 1; streamBuffer.reset(epoch: streamEpoch)
        guard let link = remote else { return false }
        parked = true
        invalidateReadCache()
        #if canImport(UIKit)
        let bgToken = BackgroundTaskToken()
        await bgToken.begin(name: "lieguoji.park")
        defer { bgToken.end() }
        #endif
        _ = try? await link.call("streamConfig", ["playing": false, "days": 1, "push": false], payload: nil)
        _ = try? await link.call("park", [:], payload: nil)
        return true
    }

    /// 回到前台：1.2s 硬超时极速探活（绝不卡死在 12s 默认 RPC 超时上）；一旦识别 iOS 僵尸套接字立即 0ms 销毁并直连 `reattachBest()`（`resumeWorld` ~40ms 无上传秒续）。
    func resumeFromForeground() async -> (connected: Bool, label: String?, transport: String, rttMs: Int?, state: Data?) {
        // 先清空后台滞留的推流缓冲与暂停标记，避免切回瞬间旧帧积压跳格
        streamEpoch &+= 1
        streamBuffer.reset(epoch: streamEpoch)
        lastResumedState = nil

        if let link = remote {
            let probeRTT: Int?
            if let direct = link as? RemoteLink {
                probeRTT = await direct.fastProbeRTT(timeoutSeconds: 1.2)
            } else if let ws = link as? RelayWSLink {
                probeRTT = await ws.fastProbeRTT(timeoutSeconds: 1.2)
            } else {
                probeRTT = await Self.fastGenericPing(link, timeoutSeconds: 1.2)
            }

            if let rtt = probeRTT {
                rttBox.reset(rtt)
                lastRTTMs = rtt
                parked = false
                lost = false
                invalidateReadCache()
                let resumed = (try? await link.call(serverSupportsStream ? "resume" : "state", [:], payload: nil))?.data
                return (true, remoteAddress, remoteTransport, rtt, resumed)
            }

            // iOS 后台回收/僵死的半开套接字：0ms 立即切断并销毁，绝不等待 12s 超时！
            link.cancel()
            remote = nil
            remoteAddress = nil
            serverSupportsStream = false
            serverSupportsPush = false
            serverSupportsLZ4 = false
            streamBuffer.onFrameConsumed = nil
            streamEpoch &+= 1
            streamBuffer.reset(epoch: streamEpoch)
            invalidateReadCache()
        }

        let hasConfiguredTarget = !Self.savedDirectAddress.isEmpty || lastAddress != nil || parked || lost
        guard hasConfiguredTarget else { return (false, nil, "", nil, nil) }

        if let label = await reattachBest() {
            streamEpoch &+= 1
            streamBuffer.reset(epoch: streamEpoch)
            let cached = consumeResumedState()
            let resumed: Data?
            if let cached {
                resumed = cached
            } else {
                resumed = (try? await remote?.call(serverSupportsStream ? "resume" : "state", [:], payload: nil))?.data
            }
            return (true, label, remoteTransport, liveRTTMs ?? lastRTTMs, resumed)
        }
        return (false, nil, "", nil, nil)
    }

    private nonisolated static func fastGenericPing(_ link: EngineLink, timeoutSeconds: Double) async -> Int? {
        let t0 = Date().timeIntervalSinceReferenceDate
        return await withTaskGroup(of: Int?.self) { group in
            group.addTask {
                if let pong = try? await link.call("ping", ["v": 6], payload: nil), pong.ok {
                    return max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(0.2, timeoutSeconds) * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private(set) var lost = false
    private var lastAddress: String?

    private func reattachQuick() async -> String? {
        if let address = lastAddress, let label = try? await connect(address, timeout: 2.5, reattach: true) {
            return label
        }
        if let label = await reattachBest() {
            return label
        }
        let room = Self.activeRoomCode
        if Self.hasCustomRelayRoomCode && lastAddress != room, let label = try? await connect(room, timeout: 3.2, reattach: true) { return label }
        return nil
    }

    /// 构造并去重直连云服候选地址（优先 443 / 8765 / 8443 三端口并行竞速 + 玩家自定专属地址）。
    private func directRaceCandidates() -> [String] {
        var list: [String] = []
        let pinned = Self.savedDirectAddress
        if let hint = fastestRouteHint, !hint.isEmpty { list.append(hint) }
        if !pinned.isEmpty { list.append(pinned) }
        list.append(contentsOf: ComputeRouteInfo.directCloudAddresses)
        if let last = lastAddress, last.contains(".") || last.contains(":") { list.append(last) }
        var seen = Set<String>()
        return list.filter { addr in
            let clean = addr.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.contains(".") || clean.contains(":"), !seen.contains(clean) else { return false }
            seen.insert(clean)
            return true
        }
    }

    /// v10.0.0 单轮 1.8 秒极速并行竞速（443 / 8765 / 8443 + 局域网 UDP 同期起跑）：彻底废除旧版 35 秒串行超时死等！
    private nonisolated static func raceDirectAndLAN(directCandidates: [String], roomCode: String, timeout: Double = 1.6) async -> (address: String, isLAN: Bool)? {
        await withTaskGroup(of: (String, Bool)?.self) { group in
            for addr in directCandidates {
                group.addTask {
                    if await Self.probeDirectTCP(addr, timeout: timeout) != nil {
                        return (addr, false)
                    }
                    return nil
                }
            }
            group.addTask {
                if let lanFound = await LANDiscovery.discover(roomCode: roomCode, timeoutSeconds: min(0.8, timeout)) {
                    return (lanFound, true)
                }
                return nil
            }
            for await hit in group {
                if let winner = hit {
                    group.cancelAll()
                    return winner
                }
            }
            return nil
        }
    }

    private nonisolated static var hasCustomRelayRoomCode: Bool {
        let custom = (UserDefaults.standard.string(forKey: "remote.roomCode") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.count >= 6
    }

    /// v14.0.0 多端口有序容灾重连：先只读 ping 竞速排序（2.4s 兼容 4G/5G 抖动），再按延迟由低到高依次单一连接（绝不同时对多端口发 enableMux 互相踢线！）。
    private func reattachBest() async -> String? {
        if let existing = remoteAddress, remote != nil { return existing }
        guard !reattaching else { return nil }
        reattaching = true
        defer { reattaching = false }

        let room = Self.activeRoomCode
        let directCandidates = directRaceCandidates()
        var ordered: [String] = []
        if let winner = await Self.raceDirectAndLAN(directCandidates: directCandidates, roomCode: room, timeout: 2.4) {
            if winner.isLAN { discoveredLANAddress = winner.address } else { fastestRouteHint = winner.address }
            ordered.append(winner.address)
        }
        for addr in directCandidates where !ordered.contains(addr) {
            ordered.append(addr)
        }
        for addr in ordered {
            if let label = try? await connect(addr, timeout: 4.5, reattach: true) {
                return label
            }
        }
        if Self.hasCustomRelayRoomCode, let status = await RelayLink.probeStatus(code: room), status.online {
            if let label = try? await connect(room, timeout: 4.5, reattach: true) { return label }
        }
        return nil
    }

    func reattach() async -> String? {
        if let existing = remoteAddress, remote != nil { return existing }
        if lost || parked || service.engine != nil || lastWorld != nil {
            return await reattachBest()
        }
        return nil
    }

    func fallbackLocal() {
        lost = false; parked = false
        activeRouteId = ""; activeDirectAddress = ""
        serverSupportsStream = false; serverSupportsPush = false; serverSupportsLZ4 = false
        rttBox.reset(nil); lastRTTMs = nil
        streamBuffer.onFrameConsumed = nil
        streamEpoch &+= 1; streamBuffer.reset(epoch: streamEpoch)
        remote?.cancel(); remote = nil; remoteAddress = nil; remoteTransport = ""
        if let lastWorld { _ = localHandle("open", [:], payload: lastWorld); service.engine?.enableAppRules() }
        clearVerifiedStaticCache()
        invalidateReadCache()
    }
    var isRemote: Bool { remote != nil }
    var isRemoteActiveOrParked: Bool { remote != nil || parked || lost }

    /// 实时测速：全双工直连走零锁 9 字节 `MUX_PING`，真实反映纯网络 RTT。
    func measureRTT() async -> Int? {
        guard let link = remote else { return nil }
        if let direct = link as? RemoteLink, direct.isMuxActive {
            if let ms = await direct.muxPingRTT() {
                lastRTTMs = ms
                return ms
            }
        }
        let t0 = Date().timeIntervalSinceReferenceDate
        guard let pong = try? await link.call("ping", ["v": 6], payload: nil), pong.ok else { return nil }
        let ms = max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
        lastRTTMs = ms
        return ms
    }

    /// 配置服务器端推流（v12.0.0：消除与 GameModel 的双重 RTT 降频叠加，并启用 4–6 帧动态滑动窗口）。
    func configureRemoteStream(playing: Bool, days: Int, intervalMs: Int = 68, resetEpoch: Bool = true) async {
        if resetEpoch || !playing {
            streamEpoch &+= 1
            streamBuffer.reset(epoch: streamEpoch)
        }
        guard let link = remote, serverSupportsStream, worldSyncedToRemote else { return }
        let useWindow = (link is RemoteLink) && serverSupportsPush
        _ = await call("streamConfig", [
            "playing": playing,
            "days": max(1, min(64, days)),
            "intervalMs": max(32, min(900, intervalMs)),
            "epoch": Int(streamEpoch),
            "push": serverSupportsPush && playing,
            "window": useWindow,
            "binary": serverSupportsPush && serverSupportsLZ4,
            "fleetDelta": serverSupportsPush && serverSupportsLZ4
        ])
    }

    /// v14.0.0 多端口有序容灾接入：先只读 ping 选出最快端口（2.4s 抗 4G/5G 抖动），失败则依次回退 8765 → 8443 → 443，杜绝单点误死与并发互踢。
    func connectAuto() async -> (label: String, transport: String, rttMs: Int?)? {
        guard !cloudHandingOff else { return nil }
        cloudHandingOff = true
        defer { cloudHandingOff = false }
        if lost || parked {
            if let label = await reattachBest() { return (label, remoteTransport, liveRTTMs ?? lastRTTMs) }
            return nil
        }
        guard remote == nil, service.engine != nil else { return nil }
        // 题签只记下次连接的偏好。电脑自定地址、既有连接及断线重连仍按原规则处理。
        let pinned = Self.savedDirectAddress
        if (pinned.isEmpty || ComputeRouteInfo.directCloudAddresses.contains(pinned)),
           let id = UserDefaults.standard.string(forKey: ComputeRouteInfo.preferredRouteKey),
           let choice = ComputeRouteInfo.builtInRoutes.first(where: { $0.id == id && $0.id != "lan-udp" }),
           await Self.probeDirectTCP(choice.address, timeout: 1.2) != nil,
           let label = try? await connect(choice.address, timeout: 4.5) {
            return (label, remoteTransport, liveRTTMs ?? lastRTTMs)
        }
        let room = Self.activeRoomCode
        let directCandidates = directRaceCandidates()
        var ordered: [String] = []
        if let winner = await Self.raceDirectAndLAN(directCandidates: directCandidates, roomCode: room, timeout: 2.4) {
            if winner.isLAN { discoveredLANAddress = winner.address } else { fastestRouteHint = winner.address }
            ordered.append(winner.address)
        }
        for addr in directCandidates where !ordered.contains(addr) {
            ordered.append(addr)
        }
        for addr in ordered {
            if let label = try? await connect(addr, timeout: 4.5) {
                return (label, remoteTransport, liveRTTMs ?? lastRTTMs)
            }
        }
        if Self.hasCustomRelayRoomCode, let status = await RelayLink.probeStatus(code: room), status.online {
            if let label = try? await connect(room, timeout: 4.5) { return (label, remoteTransport, liveRTTMs ?? lastRTTMs) }
        }
        return nil
    }

    // MARK: - requests

    private var advances = AdvanceSession()

    func open(_ data: Data, world: Int, requirePlayableMap: Bool = true) async throws -> (map: WorldMap?, state: Data, revision: UInt64) {
        try Task.checkCancellation()
        var pending = advances
        guard let revision = pending.replaceWorld(world: world) else { throw EngineError.message("世界已经切换，忽略旧的载入请求") }
        try Self.loadCatalogs()
        ensureLocalStaticsHooksInstalled()
        try Task.checkCancellation()
        let localReply = localHandle("open", ["requirePlayableMap": requirePlayableMap, "withoutMap": true], payload: data)
        guard localReply.ok else { throw NativeArchiveOpenError(reason: localReply.reason) }
        // No suspension between admission and publication. Keep the previous
        // revision, reconnection source and frame history if decoding failed.
        advances = pending
        clearVerifiedStaticCache()
        service.engine?.enableAppRules()
        lastResumedState = nil
        lost = false
        parked = false
        baselineOwners.removeAll(keepingCapacity: true)
        snapshotOwnersCache.removeAll(keepingCapacity: true)
        snapshotRing.reset()
        streamBuffer.resetDay()
        lastWorld = data
        streamEpoch &+= 1; streamBuffer.reset(epoch: streamEpoch)
        currentWorldId = service.currentWorldId
        currentKnownDay = service.currentDay
        displayedDayBox.reset(currentKnownDay)
        // v16.3.0 / v17.1.0 打开存档/命中官方剧本缓存时不阻塞主路径上传云服，且在后台上传完成前保持本机 0ms 可随时起手推演！
        if remote != nil {
            worldSyncedToRemote = false
            if Task.isCancelled {
                invalidateReadCache()
                throw CancellationError()
            }
            let syncWorldId = currentWorldId
            let syncRevision = revision
            Task { [weak self] in
                await self?.syncCreatedWorldToRemoteInBackground(expectedWorldId: syncWorldId, expectedRevision: syncRevision)
            }
        } else {
            worldSyncedToRemote = true
        }
        invalidateReadCache()
        return (localReply.directMap, localReply.data ?? Data(), revision)
    }

    private static let inputsCond = NSCondition()
    private static var inFlightInputTiers: Set<MapResolutionTier> = []
    private static var sharedGrid: (base: WorldMap, grid: TerrainGraph, document: TerrainDocument)?
    /// v38.9.2：单槽缓存（仅常驻当前活跃 1 个档位，切档前立即驱逐旧档网格与底图，杜绝 20K+60K+120K 并存爆内存）。
    private static var creationInputsCache: [MapResolutionTier: CreationMap.Inputs] = [:]
    private var activeBuildCancelFlag: CancellationFlag?
    private var activeBuildDrainTask: Task<Void, Never>?

    /// 当前选中的地图拓扑分辨率档位（支持 20K 标准 / 60K 高精 / 120K 史诗；
    /// v38.5.6：彻底移除旧版全剧本强制 `hasCompatibleAtlas` 一票否决，只要对应高精网格包已安装即严格尊重玩家选择，
    /// 随机架空图直接跑 60K/120K，历史剧本缺新版预烘焙掩膜时自动在当前高精网格上实时投影合成，绝不再静默回退 20K 标准！）。
    nonisolated static var selectedResolutionTier: MapResolutionTier {
        get {
            if let raw = UserDefaults.standard.string(forKey: "map.resolutionTier"),
               let tier = MapResolutionTier(rawValue: raw),
               MeshCatalog.isAvailable(tier, hotPackRoot: HotPackManager.rootURL) {
                return tier
            }
            if MeshCatalog.isAvailable(.high60K, hotPackRoot: HotPackManager.rootURL) {
                return .high60K
            }
            return .standard20K
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "map.resolutionTier")
        }
    }

    /// v34.0.0 阶段 D2：玩家自选的州郡细分粒度档位（标准 / 精细 / 钢铁雄心级）。
    nonisolated static var selectedProvinceGranularity: AuthoredProvinceTopology.ProvinceGranularity {
        get {
            if let raw = UserDefaults.standard.string(forKey: "map.provinceGranularity"),
               let gran = AuthoredProvinceTopology.ProvinceGranularity(rawValue: raw) {
                return gran
            }
            return .fine
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "map.provinceGranularity")
        }
    }

    nonisolated static func invalidateCreationInputsCache() {
        inputsCond.lock()
        creationInputsCache.removeAll()
        inputsCond.unlock()
    }

    nonisolated static func seedSharedInputs(base: WorldMap, grid: TerrainGraph, document: TerrainDocument) {
        inputsCond.lock()
        if sharedGrid == nil { sharedGrid = (base, grid, document) }
        inputsCond.unlock()
    }
    /// v38.9.2：单飞（single-flight）+ 单槽（single-slot）网格加载：
    /// 启动预热与玩家点击同档位共享同一次加载，切换档位时先驱逐非活跃档位网格与历史底图。
    nonisolated static func loadCreationInputs(tier: MapResolutionTier? = nil) throws -> CreationMap.Inputs {
        let wanted = tier ?? selectedResolutionTier
        inputsCond.lock()
        while inFlightInputTiers.contains(wanted) {
            inputsCond.wait()
        }
        if let existing = creationInputsCache[wanted] {
            inputsCond.unlock()
            return existing
        }
        let cached = (wanted == .standard20K) ? sharedGrid : nil
        creationInputsCache.removeAll()
        if wanted != .standard20K { sharedGrid = nil }
        inFlightInputTiers.insert(wanted)
        inputsCond.unlock()
        defer {
            inputsCond.lock()
            inFlightInputTiers.remove(wanted)
            inputsCond.broadcast()
            inputsCond.unlock()
        }

        HistoricalBasemaps.evictNonActiveTiers(keeping: wanted)
        if wanted != .standard20K {
            let hdMeshDir = HotPackManager.rootURL.appendingPathComponent("HDMeshes", isDirectory: true)
            if FileManager.default.fileExists(atPath: hdMeshDir.path) {
                HistoricalBasemaps.loadAtlasDirectory(hdMeshDir, forTier: wanted)
            }
        }
        try loadCatalogs()
        guard let world = Bundle.main.url(forResource: "World", withExtension: nil),
              let resources = Bundle.main.url(forResource: "biome-resources", withExtension: "json", subdirectory: "Catalog") else { throw EngineError.message("安装包缺少建世界数据") }
        try OpeningGovernment.loadResources(Data(contentsOf: resources))
        let x: CreationMap.Inputs
        if let cached {
            let edges = try CreationMap.GridEdges(data: Data(contentsOf: world.appendingPathComponent("edges20k.bin")))
            x = CreationMap.Inputs(base: cached.base, grid: cached.grid, edges: edges, document: cached.document)
            HistoricalBasemaps.registerReference20KPoints(cached.document.points, width: cached.document.width, height: cached.document.height)
        } else {
            let loaded = try MeshCatalog.loadInputs(tier: wanted, hotPackRoot: HotPackManager.rootURL, bundleWorldURL: world)
            x = loaded.inputs
        }
        inputsCond.lock()
        creationInputsCache.removeAll()
        creationInputsCache[wanted] = x
        if wanted == .standard20K { sharedGrid = nil }
        inputsCond.unlock()
        return x
    }

    private struct BuiltWorldBox: @unchecked Sendable {
        let world: NativeCreation.World
        let runId: String
    }

    private func beginWorldCreation(world: Int, cancelFlag: CancellationFlag?) throws -> (revision: UInt64, previousDrain: Task<Void, Never>?) {
        guard let revision = advances.replaceWorld(world: world) else {
            throw EngineError.message("世界已经切换，忽略旧的建世界请求")
        }
        activeBuildCancelFlag?.cancel()
        activeBuildCancelFlag = cancelFlag
        let prev = activeBuildDrainTask
        return (revision, prev)
    }

    private func registerBuildDrainTask(_ task: Task<Void, Never>?, revision: UInt64) {
        if advances.revision == revision {
            activeBuildDrainTask = task
        }
    }

    /// v38.9.4：上一轮建图排空完成后、启动 120K 重型冷建图前释放旧引擎与全局静态桥接，避免新旧双份世界峰值叠加。
    private func releaseActiveEngineForHeavyBuild(revision: UInt64) {
        guard advances.revision == revision else { return }
        clearVerifiedStaticCache()
        service.releaseEngine()
        lastResumedState = nil
        baselineOwners.removeAll(keepingCapacity: false)
        snapshotOwnersCache.removeAll(keepingCapacity: false)
        snapshotRing.reset()
        Session.releaseWorldGlobals()
        invalidateReadCache()
    }

    private func adoptCreated(_ builtBox: BuiltWorldBox, revision: UInt64, cancelFlag: CancellationFlag?) throws -> Made {
        try cancelFlag?.throwIfCancelled()
        guard advances.revision == revision else { throw EngineError.message("世界已经切换，忽略旧的建世界结果") }
        let built = builtBox.world
        let runId = builtBox.runId
        lastResumedState = nil
        lost = false
        parked = false
        baselineOwners.removeAll(keepingCapacity: true)
        snapshotOwnersCache.removeAll(keepingCapacity: true)
        snapshotRing.reset()
        ensureLocalStaticsHooksInstalled()
        streamBuffer.resetDay()
        streamEpoch &+= 1; streamBuffer.reset(epoch: streamEpoch)
        // v8.0.0 / v38.9.2：优先复用开局战事期已构造的 `prebuiltEngine`，避免二次全量安装行军图与外交表。
        let adoptBox = LocalValueBox<EngineService.Reply>()
        let svc = service
        simRunner.runSync {
            adoptBox.result = Result {
                let eng: NativeEngine
                if let reused = built.prebuiltEngine {
                    try reused.reinstallGlobals()
                    eng = reused
                } else {
                    eng = try NativeEngine(created: built)
                }
                return svc.adopt(eng)
            }
        }
        guard let adoptOutcome = adoptBox.result else {
            throw EngineError.message("本机引擎初始化未返回有效结果")
        }
        let r = try adoptOutcome.get()
        guard advances.revision == revision else { throw EngineError.message("世界已经切换，忽略旧的建世界结果") }
        guard r.ok else { throw EngineError.message(r.reason) }
        clearVerifiedStaticCache()
        currentWorldId = runId
        currentKnownDay = 0
        displayedDayBox.reset(0)
        // v16.3.0 / v17.1.0 彻底解除云服冷上传阻塞开局：本机 0ms 立即开玩，后台上传完成后再无缝追齐日期并原子切入云端推流！
        if remote != nil {
            worldSyncedToRemote = false
            let syncWorldId = runId
            let syncRevision = revision
            Task { [weak self] in
                await self?.syncCreatedWorldToRemoteInBackground(expectedWorldId: syncWorldId, expectedRevision: syncRevision)
            }
        } else {
            worldSyncedToRemote = true
        }
        invalidateReadCache()
        return (r.map, r.directMap, r.data ?? Data(), revision, built.cityCount)
    }

    /// v38.9.2：离 Actor 纯后台建世，绝不独占 `NativeHost` 串行执行器。
    private nonisolated static func buildWorldOffActor(
        _ options: NativeCreation.Options,
        tier: MapResolutionTier,
        cancelFlag: CancellationFlag?,
        progress: @escaping @Sendable (String) -> Void,
        stageProgress: (@Sendable (CreationProgress) -> Void)?
    ) async throws -> BuiltWorldBox {
        return try await withTaskCancellationHandler {
            try await runDetachedLargeStack(name: "com.lieguoji.world-gen") {
                try cancelFlag?.throwIfCancelled()
                stageProgress?(.loadInputs)
                let x = try Self.loadCreationInputs(tier: tier)
                try cancelFlag?.throwIfCancelled()
                let runId = "fms-" + UUID().uuidString.lowercased()
                let climate = CreationClimateConfig(
                    north: options.north,
                    south: options.south,
                    precipitationInput: options.precipitation,
                    temperatureOffset: options.temperatureOffset
                )
                let built = try NativeCreation.generate(
                    options,
                    inputs: x,
                    worldId: UUID().uuidString.lowercased(),
                    runId: runId,
                    progress: progress,
                    climate: climate,
                    cancelFlag: cancelFlag,
                    topologyProvider: EmptyScenarioTopologyProvider(),
                    deferStaticsEncoding: true,
                    stageProgress: stageProgress
                )
                try cancelFlag?.throwIfCancelled()
                return BuiltWorldBox(world: built, runId: runId)
            }
        } onCancel: {
            cancelFlag?.cancel()
        }
    }

    typealias Made = (map: Data?, directMap: WorldMap?, state: Data, revision: UInt64, cityCount: Int)
    nonisolated func create(
        _ options: NativeCreation.Options,
        world: Int,
        tier: MapResolutionTier? = nil,
        cancelFlag: CancellationFlag? = nil,
        progress: @escaping @Sendable (String) -> Void,
        stageProgress: (@Sendable (CreationProgress) -> Void)? = nil
    ) async throws -> Made {
        let flag = cancelFlag ?? CancellationFlag()
        let activeTier = tier ?? Self.selectedResolutionTier
        let (revision, prevDrain) = try await beginWorldCreation(world: world, cancelFlag: flag)
        // 等待上一轮已取消的建图任务快速退出，杜绝双份 120K 内存峰值叠加与全局表竞态。
        if let prevDrain { await prevDrain.value }
        try flag.throwIfCancelled()
        if activeTier == .ultra120K {
            await releaseActiveEngineForHeavyBuild(revision: revision)
        }
        let buildTask = Task<BuiltWorldBox, Error> {
            try await Self.buildWorldOffActor(options, tier: activeTier, cancelFlag: flag, progress: progress, stageProgress: stageProgress)
        }
        let drain = Task<Void, Never> { _ = try? await buildTask.value }
        await registerBuildDrainTask(drain, revision: revision)
        let builtBox: BuiltWorldBox
        do {
            builtBox = try await withTaskCancellationHandler {
                try await buildTask.value
            } onCancel: {
                flag.cancel()
                buildTask.cancel()
            }
        } catch {
            await registerBuildDrainTask(nil, revision: revision)
            throw error
        }
        await registerBuildDrainTask(nil, revision: revision)
        return try await adoptCreated(builtBox, revision: revision, cancelFlag: flag)
    }

    private func syncCreatedWorldToRemoteInBackground(expectedWorldId: String, expectedRevision: UInt64) async {
        guard currentWorldId == expectedWorldId, advances.revision == expectedRevision,
              let link = remote, let localEngine = service.engine else { return }
        let startDay = localEngine.run.world.day.asInt
        do {
            try await uploadCompactWorldToRemote(engine: localEngine, link: link)
            guard currentWorldId == expectedWorldId, advances.revision == expectedRevision else { return }
            let nowDay = service.engine?.run.world.day.asInt ?? startDay
            var remainDays = max(0, min(600, nowDay - startDay))
            while remainDays > 0 {
                let chunk = min(25, remainDays)
                let stepReply = try await link.call("step", ["days": chunk, "slim": true], payload: nil)
                guard stepReply.ok else { throw EngineError.message("服务器同步进度失败：\(stepReply.reason)") }
                guard currentWorldId == expectedWorldId, advances.revision == expectedRevision else { return }
                remainDays -= chunk
            }
            streamEpoch &+= 1
            streamBuffer.reset(epoch: streamEpoch)
            streamBuffer.resetBaseline()
            baselineOwners.removeAll(keepingCapacity: true)
            worldSyncedToRemote = true
            invalidateReadCache()
            onRemoteWorldSynced?()
        } catch {
            guard currentWorldId == expectedWorldId, advances.revision == expectedRevision else { return }
            link.cancel(); remote = nil; remoteAddress = nil; remoteTransport = ""
            activeRouteId = ""; activeDirectAddress = ""
            serverSupportsStream = false; serverSupportsPush = false; serverSupportsLZ4 = false
            worldSyncedToRemote = true
            invalidateReadCache()
            onRemoteSyncFallback?()
        }
    }

    func reclimate(precipitation: Double, temperatureOffset: Double, north: Double, south: Double) async throws -> Data {
        guard remote == nil, let e = service.engine else { throw EngineError.message("世界尚未载入。") }
        let json = try e.reclimate(try Self.loadCreationInputs(), precipitation: precipitation, temperatureOffset: temperatureOffset, north: north, south: south)
        clearVerifiedStaticCache()
        invalidateReadCache()
        struct Map: Decodable { let bin: String }
        guard let bin = Data(base64Encoded: try JSONDecoder().decode(Map.self, from: json).bin) else { throw EngineError.message("地图数据损坏") }
        return bin
    }
    func close(world: Int) async {
        guard advances.replaceWorld(world: world) != nil else { return }
        lastResumedState = nil
        currentWorldId = ""
        currentKnownDay = 0
        displayedDayBox.reset(0)
        lost = false
        parked = false
        streamBuffer.resetDay()
        streamEpoch &+= 1; streamBuffer.reset(epoch: streamEpoch)
        if remote != nil, serverSupportsStream {
            _ = try? await remote?.call("streamConfig", ["playing": false, "days": 3, "push": false], payload: nil)
        }
        if remote != nil {
            _ = try? await remote?.call("close", [:], payload: nil)
        }
        _ = localHandle("close", [:], payload: nil)
        clearVerifiedStaticCache()
        invalidateReadCache()
    }

    /// v11.0.0/v18.0.0：随每步结果一并返回网络元信息，令 `GameModel.apply(step:)` 0 次 `await native.*`，并携带 `syncingToRemote` 避免误清 `remoteAddress`！
    struct StepPacket: Sendable {
        let result: Result<GameState, Error>
        let lost: Bool
        let isRemote: Bool
        let serverSupportsLZ4: Bool
        let rttMs: Int?
        let syncingToRemote: Bool

        init(
            result: Result<GameState, Error>,
            lost: Bool,
            isRemote: Bool,
            serverSupportsLZ4: Bool,
            rttMs: Int?,
            syncingToRemote: Bool = false
        ) {
            self.result = result
            self.lost = lost
            self.isRemote = isRemote
            self.serverSupportsLZ4 = serverSupportsLZ4
            self.rttMs = rttMs
            self.syncingToRemote = syncingToRemote
        }
    }
    typealias Step = StepPacket

    /// v18.0.0：玩家主动点击「开始」而当前未连接云服时，清理残留的 `lost/parked` 断联标志，确保 0ms 立即启动本机推演、永不假死弹回暂停！
    func clearStaleRemoteFlagsForLocalPlay() {
        if remote == nil {
            lost = false
            parked = false
            syncReadCacheAuthority()
        }
    }

    /// v38.0.5 确定性指令流日志（记录云端期间玩家发出的所有确定性写操作，供弱网回落本机无缝重放不丢进度）。
    private let commandJournal = CommandSyncJournal(maxEntries: 1024)

    /// v18.0.0 / v38.0.5：云端推流超时卡死时快速脱钩回落本机引擎，并通过 `LocalFallbackReconciler`
    /// 将本机引擎自动追齐至云端最后已显示天数、重放期间指令，彻底消灭“掉线后世界倒退回几年前”的断层！
    func detachRemoteForLocalFallback() {
        if let link = remote {
            link.cancel()
        }
        let targetDay = currentKnownDay
        remote = nil
        remoteAddress = nil
        remoteTransport = ""
        serverSupportsStream = false
        serverSupportsPush = false
        serverSupportsLZ4 = false
        worldSyncedToRemote = false
        lost = false
        parked = false
        streamBuffer.onFrameConsumed = nil
        streamEpoch &+= 1
        streamBuffer.reset(epoch: streamEpoch)
        if service.engine != nil, targetDay > service.currentDay {
            _ = LocalFallbackReconciler.catchUp(
                service: service,
                targetDay: targetDay,
                journal: commandJournal,
                maxCatchUpDays: 365
            )
            currentKnownDay = max(currentKnownDay, service.currentDay)
        }
        invalidateReadCache()
    }

    var currentRevision: UInt64 { advances.revision }

    private func localHandle(_ name: String, _ args: [String: Any], payload: Data? = nil) -> EngineService.Reply {
        let box = LocalValueBox<EngineService.Reply>()
        let svc = service
        simRunner.runSync {
            box.result = .success(svc.handle(name, args, payload: payload))
        }
        if case .success(let reply) = box.result {
            return reply
        }
        return EngineService.Reply(ok: false, reason: "本机推演服务暂不可用")
    }

    private func runLocalStepState(days: Int) -> GameState? {
        let box = LocalStepBox(service: service, days: days)
        let reads = panelReads
        simRunner.runSync {
            if box.days > 1 {
                // A foreground read may have arrived after the worker started.
                // Only sample the queue here. The actor reads the completed
                // world after this frame and its cache invalidation.
                box.result = box.service.stepState(days: box.days, yieldAfterDay: { reads.hasWaitingVisible })
            } else {
                box.result = box.service.stepState(days: box.days)
            }
        }
        return box.result
    }

    func step(days: Int, revision: UInt64, producer: UInt64) async -> Step? {
        guard !replayGate.locked, advances.admit(revision: revision, producer: producer) else { return nil }
        // Service visible reads between complete frames. Never split a day
        // or allow speculative reads to interrupt a batch.
        if isLocalAuthoritative { servePanelReads(limit: 2, visibleOnly: true) }
        // v18.0.0 核心修复：未连服务器（remote == nil）时无条件走本机 0ms 推演并清除过期 lost/parked 标志；
        // 新世界后台同步云服期间（!worldSyncedToRemote）也无缝走本机推进并标明 syncingToRemote=true，不再误杀 remoteAddress！
        if remote == nil {
            lost = false
            parked = false
            guard let s = runLocalStepState(days: days) else {
                invalidateReadCache()
                return StepPacket(result: .failure(EngineError.message("推演没有返回有效世界状态")), lost: false, isRemote: false, serverSupportsLZ4: false, rttMs: nil, syncingToRemote: false)
            }
            invalidateReadCache(afterLocalStep: true)
            currentKnownDay = max(currentKnownDay, s.day)
            snapshotRing.publish(CompactWorldSnapshot.from(state: s, previousOwners: &snapshotOwnersCache))
            return StepPacket(result: .success(s), lost: false, isRemote: false, serverSupportsLZ4: false, rttMs: nil, syncingToRemote: false)
        }
        if !worldSyncedToRemote {
            guard let s = runLocalStepState(days: days) else {
                invalidateReadCache()
                return StepPacket(result: .failure(EngineError.message("推演没有返回有效世界状态")), lost: false, isRemote: false, serverSupportsLZ4: false, rttMs: nil, syncingToRemote: true)
            }
            invalidateReadCache(afterLocalStep: true)
            currentKnownDay = max(currentKnownDay, s.day)
            snapshotRing.publish(CompactWorldSnapshot.from(state: s, previousOwners: &snapshotOwnersCache))
            return StepPacket(result: .success(s), lost: false, isRemote: false, serverSupportsLZ4: false, rttMs: liveRTTMs ?? lastRTTMs, syncingToRemote: true)
        }
        let op = serverSupportsStream ? "pullLatest" : "step"
        let data = await call(op, ["days": days, "slim": serverSupportsLZ4, "binary": serverSupportsLZ4]).data ?? Data()
        guard !data.isEmpty else {
            return StepPacket(result: .failure(EngineError.message("推演没有返回有效世界状态")), lost: lost, isRemote: remote != nil, serverSupportsLZ4: serverSupportsLZ4, rttMs: liveRTTMs ?? lastRTTMs)
        }
        let res: Result<GameState, Error> = Result {
            var decoded: GameState
            if let binState = BinaryStateWire.decode(data) {
                decoded = binState
            } else {
                decoded = try JSONDecoder().decode(GameState.self, from: data)
            }
            if !decoded.owners.isEmpty {
                baselineOwners = decoded.owners
                streamBuffer.seedBaselineOwners(decoded.owners)
            } else if let delta = decoded.ownersDelta, !baselineOwners.isEmpty {
                var rebuilt = baselineOwners
                var i = 0
                while i + 1 < delta.count {
                    let idx = delta[i]
                    let owner = delta[i + 1]
                    if idx >= 0 && idx < rebuilt.count { rebuilt[idx] = owner }
                    i += 2
                }
                decoded.owners = rebuilt
                baselineOwners = rebuilt
                streamBuffer.seedBaselineOwners(rebuilt)
            } else {
                streamBuffer.reconstructOwnersIfNeeded(&decoded)
                if !decoded.owners.isEmpty { baselineOwners = decoded.owners }
            }
            return decoded
        }
        if case .success(let decoded) = res {
            currentKnownDay = max(currentKnownDay, decoded.day)
            snapshotRing.publish(CompactWorldSnapshot.from(state: decoded, previousOwners: &snapshotOwnersCache))
        }
        return StepPacket(result: res, lost: lost, isRemote: remote != nil, serverSupportsLZ4: serverSupportsLZ4, rttMs: liveRTTMs ?? lastRTTMs)
    }
    func currentLocalState() -> GameState? {
        guard remote == nil else { return nil }
        return service.currentGameState(slim: false)
    }
    func selectedMarchNote(for army: GameState.Army, day: Int, revision: UInt64) -> String? {
        guard !Task.isCancelled, remote == nil, advances.revision == revision else { return nil }
        return service.engine?.selectedMarchNote(for: army, day: day)
    }
    func state() async -> Data? {
        if remote != nil && serverSupportsLZ4 {
            return await call("state", ["binary": true]).data
        }
        if remote == nil {
            return await call("state", ["directState": true]).data
        }
        return await call("state").data
    }
    func localDayForTour() -> Int? {
        guard ShotTour.on, remote == nil, let engine = service.engine else { return nil }
        return engine.run.world.day.asInt
    }
    private func command(_ name: String, _ args: [String: Any]) async -> (ok: Bool, reason: String, state: Data?) {
        guard !replayGate.locked else { return (false, "已进入历史预览，请先退出回放。", nil) }
        var reqArgs = args
        if remote != nil && serverSupportsLZ4 && reqArgs["slim"] == nil && reqArgs["withoutState"] == nil {
            reqArgs["slim"] = true
            reqArgs["binary"] = true
        } else if remote == nil && reqArgs["withoutState"] == nil {
            reqArgs["directState"] = true
        }
        let r = await call(name, reqArgs)
        if r.ok && remote != nil {
            commandJournal.append(day: currentKnownDay, call: name, args: args)
        }
        return (r.ok, r.reason, r.data)
    }
    private static func opt<T>(_ v: T?) -> Any { v.map { $0 as Any } ?? NSNull() }
    func armyAction(_ action: String, armyId: String, text: String = "", flag: Bool = false) async -> (ok: Bool, reason: String, state: Data?) {
        await command(action, ["armyId": armyId, "text": text, "manual": flag])
    }
    func order(armyId: String, province: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("order", ["armyId": armyId, "province": province]) }
    func politics(declare: Bool, _ a: Int, _ b: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("politics", ["declare": declare, "a": a, "b": b]) }
    func fleetBreakBlockade(id: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("fleetBreakBlockade", ["armyId": id])
    }
    func fleetOrder(id: String, province: Int?) async -> (ok: Bool, reason: String, state: Data?) { await command("fleetOrder", ["id": id, "province": Self.opt(province)]) }
    nonisolated func province(_ index: Int) async -> Data? { await cachedRead("province", key: "province:\(index)", arg: .int("index", index)) }
    nonisolated func nationInfo(_ index: Int) async -> Data? { await cachedRead("nationInfo", key: "nationInfo:\(index)", arg: .int("index", index)) }
    nonisolated func nationProvinces(_ index: Int) async -> Data? { await cachedRead("nationProvinces", key: "nationProvinces:\(index)", arg: .int("n", index)) }
    nonisolated func throneCandidates(_ index: Int) async -> Data? { await cachedRead("throneCandidates", key: "throneCandidates:\(index)", arg: .int("n", index)) }
    func enthronePerson(_ index: Int, person: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("enthronePerson", ["n": index, "person": person]) }
    nonisolated func diplomacyInfo(_ index: Int) async -> Data? { await cachedRead("diplomacyInfo", key: "diplomacyInfo:\(index)", arg: .int("index", index)) }
    func setTuning(_ data: Data) async { _ = await call("tuning", [:], payload: data) }
    nonisolated func tradeInfo(_ index: Int) async -> Data? { await cachedRead("tradeInfo", key: "tradeInfo:\(index)", arg: .int("index", index)) }
    nonisolated func strategicFlows() async -> Data? { await cachedRead("strategicFlows", key: "strategicFlows") }
    nonisolated func armyRecord(_ id: String) async -> Data? { await cachedRead("armyRecord", key: "armyRecord:\(id)", arg: .string("armyId", id)) }
    nonisolated func financeInfo(_ index: Int) async -> Data? { await cachedRead("financeInfo", key: "financeInfo:\(index)", arg: .int("index", index)) }
    nonisolated func regionInfo(_ province: Int) async -> Data? { await cachedRead("regionInfo", key: "regionInfo:\(province)", arg: .int("province", province)) }
    func renameRegion(_ province: Int, _ name: String) async -> (ok: Bool, reason: String, state: Data?) { await command("renameRegion", ["province": province, "name": name]) }
    func setRegionCenter(_ province: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("setRegionCenter", ["province": province]) }
    nonisolated func generals() async -> Data? { await cachedRead("generals", key: "generals") }
    nonisolated func chronicle(_ category: String) async -> Data? { await cachedRead("chronicle", key: "chronicle:\(category)", arg: .string("category", category)) }
    func setCalendar(era: String, year: Int?) async -> (ok: Bool, reason: String, state: Data?) { await command("setCalendar", ["era": era, "year": Self.opt(year)]) }
    func setCityCulture(_ province: Int, _ culture: String) async -> (ok: Bool, reason: String, state: Data?) { await command("setCityCulture", ["province": province, "culture": culture]) }
    func changeDebt(_ n: Int, borrow: Bool) async -> (ok: Bool, reason: String, state: Data?) { await command("debt", ["n": n, "borrow": borrow]) }
    func changeCorruption(_ n: Int, lower: Bool) async -> (ok: Bool, reason: String, state: Data?) { await command("corruption", ["n": n, "lower": lower]) }
    func inciteRebellion(_ n: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("incite", ["n": n]) }
    func setHolyProvince(_ province: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("setHoly", ["province": province]) }
    func foundNation(_ province: Int, war: Bool) async -> (ok: Bool, reason: String, state: Data?) { await command("foundNation", ["province": province, "war": war ? 1 : 0]) }
    func familyAction(_ id: Int, action: String) async -> (ok: Bool, reason: String, state: Data?) { await command("familyAction", ["id": id, "action": action]) }
    func setTax(_ n: Int, _ value: String) async -> (ok: Bool, reason: String, state: Data?) { await command("setTax", ["n": n, "value": value]) }
    func setIndustrialMode(_ n: Int, _ value: String) async -> (ok: Bool, reason: String, state: Data?) { await command("setIndustrialMode", ["n": n, "value": value]) }
    nonisolated func familyTree(_ family: String) async -> Data? { await cachedRead("familyTree", key: "familyTree:\(family)", arg: .string("family", family)) }
    func setLivelihood(_ n: Int, _ value: String) async -> (ok: Bool, reason: String, state: Data?) { await command("setLivelihood", ["n": n, "value": value]) }
    func setSpecialty(_ province: Int, _ good: Int?) async -> (ok: Bool, reason: String, state: Data?) { await command("setSpecialty", ["province": province, "good": Self.opt(good)]) }
    nonisolated func view(_ mode: String) async -> Data? { await cachedRead("view", key: "view:\(mode)", arg: .string("mode", mode)) }
    nonisolated func worldSettings() async -> Data? { await cachedRead("worldSettings", key: "worldSettings") }
    nonisolated func worldRules() async -> Data? { await cachedRead("worldRules", key: "worldRules") }
    func setWorldRule(_ key: String, value: Double?, revision: UInt64) async -> (ok: Bool, reason: String) {
        guard advances.revision == revision else { return (false, "世界已经切换。") }
        let result = await call("setWorldRule", ["key": key, "value": Self.opt(value), "withoutState": true])
        return (result.ok, result.reason)
    }
    func editFleet(_ id: String, ships: Int?, name: String?) async -> (ok: Bool, reason: String, state: Data?) { await command("editFleet", ["id": id, "ships": Self.opt(ships), "name": Self.opt(name)]) }
    func setWorld(_ key: String, _ value: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("setWorld", ["key": key, "value": value]) }
    func triggerCivilWar(_ n: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("triggerCivilWar", ["n": n]) }
    func rts(_ armyIds: [String], nation: Int, province: Int, defend: Bool) async -> (ok: Bool, reason: String, state: Data?) {
        await command("rts", ["armyIds": armyIds, "nation": nation, "province": province, "defend": defend])
    }
    func rtsWaypoint(_ armyIds: [String], nation: Int, province: Int, defend: Bool, append: Bool) async -> (ok: Bool, reason: String, state: Data?) {
        await command("rtsWaypoint", ["armyIds": armyIds, "nation": nation, "province": province, "defend": defend, "append": append])
    }
    func rtsFrontline(_ armyIds: [String], nation: Int, defend: Bool) async -> (ok: Bool, reason: String, state: Data?) {
        await command("rtsFrontline", ["armyIds": armyIds, "nation": nation, "defend": defend])
    }
    func rtsHalt(_ armyIds: [String], nation: Int) async -> (ok: Bool, reason: String, state: Data?) {
        await command("rtsHalt", ["armyIds": armyIds, "nation": nation])
    }
    func releaseToAI(_ armyIds: [String]) async -> (ok: Bool, reason: String, state: Data?) { await command("releaseToAI", ["armyIds": armyIds]) }
    nonisolated func nationHistory(_ n: Int) async -> Data? { await cachedRead("nationHistory", key: "nationHistory:\(n)", arg: .int("n", n)) }
    nonisolated func nationReigns(_ n: Int) async -> Data? { await cachedRead("nationReigns", key: "nationReigns:\(n)", arg: .int("n", n)) }
    nonisolated func nationBreakdown(_ n: Int) async -> Data? { await cachedRead("nationBreakdown", key: "nationBreakdown:\(n)", arg: .int("n", n)) }
    nonisolated func grandInfo(_ n: Int) async -> Data? { await cachedRead("grandInfo", key: "grandInfo:\(n)", arg: .int("n", n)) }
    nonisolated func provinceBreakdown(_ province: Int) async -> Data? { await cachedRead("provinceBreakdown", key: "provinceBreakdown:\(province)", arg: .int("province", province)) }
    nonisolated func warCompare(attacker: Int, defender: Int) async -> Data? { await cachedRead("warCompare", key: "warCompare:\(attacker):\(defender)", arg: .twoInt("a", attacker, "b", defender)) }
    nonisolated func replayTimeline() async -> Data? { await cachedRead("replayTimeline", key: "replayTimeline") }
    func territory(_ provinces: [Int], to nation: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("territory", ["provinces": provinces, "nation": nation]) }
    func retreat(armyId: String, province: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("retreat", ["armyId": armyId, "province": province]) }
    nonisolated func statistics(_ category: String) async -> Data? { await cachedRead("statistics", key: "statistics:\(category)", arg: .string("category", category)) }
    func alliance(_ a: Int, with b: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("alliance", ["a": a, "b": b]) }
    func releaseVassal(_ n: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("releaseVassal", ["n": n]) }
    func makeVassal(_ vassal: Int, of overlord: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("makeVassal", ["vassal": vassal, "overlord": overlord]) }
    func annex(_ target: Int, by annexer: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("annex", ["target": target, "annexer": annexer]) }
    func setAutoDiplomacy(_ n: Int, _ enabled: Bool) async -> (ok: Bool, reason: String, state: Data?) { await command("setAutoDiplomacy", ["n": n, "enabled": enabled]) }
    func route(armyId: String) async -> [[Double]] { await call("route", ["armyId": armyId]).points ?? [] }
    func save(
        isAutosave: Bool = false,
        embedStatics: Bool = true,
        title: String = "",
        dateText: String = "",
        thumbnailMap: WorldMap? = nil
    ) async -> Data? {
        guard !Task.isCancelled else { return nil }
        let startRevision = advances.revision
        ensureLocalStaticsHooksInstalled()
        // v38.5.7：`SaveFormatV4`（`LGC4`）增量异步秒存（FNV-64 完整性校验 + 静态地形按 `staticsHash` 仅落盘一次，
        // 自动存盘仅写压缩动态运行态，离 Actor 在 `.utility` 线程压缩，彻底消灭史诗图自动存盘冻结）。
        if isLocalAuthoritative,
           let engine = service.engine {
            let hash = engine.computeStaticsHash
            let staticURL = WorldSaveCodec.staticURL(hash)
            let stamp = staticURL.flatMap { StorageInventory.inspect($0, path: hash) }
            let onDisk: Bool
            if engine === verifiedStaticEngine,
               verifiedStaticHash == hash,
               let stamp,
               stamp == verifiedStaticFile,
               WorldSaveCodec.hasVerifiedStatic(hash: hash, stamp: stamp) {
                onDisk = true
            } else {
                onDisk = false
            }
            if let v4Snap = engine.captureV4SaveSnapshot(
                title: title,
                dateText: dateText,
                isAutosave: isAutosave,
                embedStatics: embedStatics,
                staticsAlreadyOnDisk: onDisk
            ) {
                let v4Task = Task.detached(priority: .utility) { () -> (archive: Data, staticsHash: String)? in
                    guard !Task.isCancelled else { return nil }
                    do {
                        let result = try NativeEngine.finalizeV4Save(
                            v4Snap, thumbnail: thumbnailMap.flatMap(TitleMapMiniature.encode)
                        )
                        guard !Task.isCancelled else { return nil }
                        if let raw = result.externalStaticsBlob {
                            try WorldSaveCodec.ensureStatic(raw, hash: result.staticsHash)
                        } else if !embedStatics && !onDisk { return nil }
                        guard !Task.isCancelled else { return nil }
                        return (result.archive, result.staticsHash)
                    } catch {
                        return nil
                    }
                }
                let packed = await withTaskCancellationHandler {
                    await v4Task.value
                } onCancel: {
                    v4Task.cancel()
                }
                guard !Task.isCancelled, advances.revision == startRevision,
                      service.engine === engine, engine.computeStaticsHash == hash else { return nil }
                if let packed {
                    if embedStatics { return packed.archive }
                    if packed.staticsHash == hash,
                       let verifiedURL = WorldSaveCodec.staticURL(packed.staticsHash),
                       let confirmedStamp = StorageInventory.inspect(verifiedURL, path: packed.staticsHash),
                       (!onDisk || confirmedStamp == stamp),
                       WorldSaveCodec.hasVerifiedStatic(hash: packed.staticsHash, stamp: confirmedStamp) {
                        verifiedStaticEngine = engine
                        verifiedStaticFile = confirmedStamp
                        verifiedStaticHash = packed.staticsHash
                        return packed.archive
                    }
                }
                // 外置地形不可靠时，不提交无法打开的增量档。若仍为同一世界再回落完整 LGC2。
                clearVerifiedStaticCache()
            }
            if let snap = engine.captureCompactSaveSnapshot() {
                let compactTask = Task.detached(priority: .utility) {
                    Task.isCancelled ? nil : NativeEngine.finalizeCompactSave(snap)
                }
                let out = await withTaskCancellationHandler {
                    await compactTask.value
                } onCancel: {
                    compactTask.cancel()
                }
                guard !Task.isCancelled, advances.revision == startRevision,
                      service.engine === engine, engine.computeStaticsHash == hash, let out else { return nil }
                if let fresh = out.freshStatics {
                    engine.installCachedFullStaticsCompressed(data: fresh.data, isCompressed: fresh.isCompressed, forHash: snap.hashBytes)
                }
                return out.archive
            }
        }
        guard !Task.isCancelled, advances.revision == startRevision else { return nil }
        let d = await call("save", ["compressed": true]).data
        guard !Task.isCancelled, advances.revision == startRevision else { return nil }
        if remote != nil, let d {
            if let local = service.engine, local.mapJSON != nil, (try? local.replaceRun(fromRemoteSave: d)) != nil {
                if let snap = local.captureCompactSaveSnapshot() {
                    let compactTask = Task.detached(priority: .utility) {
                        Task.isCancelled ? nil : NativeEngine.finalizeCompactSave(snap)
                    }
                    let out = await withTaskCancellationHandler {
                        await compactTask.value
                    } onCancel: {
                        compactTask.cancel()
                    }
                    guard !Task.isCancelled, advances.revision == startRevision, let out else { return nil }
                    if let fresh = out.freshStatics, let cur = service.engine, cur === local {
                        cur.installCachedFullStaticsCompressed(data: fresh.data, isCompressed: fresh.isCompressed, forHash: snap.hashBytes)
                    }
                    lastWorld = out.archive
                    return out.archive
                }
                let full = local.saveCompressed()
                lastWorld = full
                return full
            }
            lastWorld = d
        }
        return d
    }
    func enableAppRules() async { _ = await call("enableAppRules") }
    func regime(_ n: Int) async -> (history: [String], trait: String) { let r = await call("regime", ["n": n]); return (r.strings ?? [], r.text ?? "") }
    func editPerson(_ id: Int, skills: [Double], traits: [String]) async -> (ok: Bool, reason: String, state: Data?) { await command("editPerson", ["id": id, "skills": skills, "traits": traits]) }
    func editNation(_ n: Int, gold: Double?, destiny: Double?, polity: String?, culture: String? = nil, religion: String? = nil) async -> (ok: Bool, reason: String, state: Data?) {
        await command("editNation", ["n": n, "gold": Self.opt(gold), "destiny": Self.opt(destiny), "polity": Self.opt(polity), "culture": Self.opt(culture), "religion": Self.opt(religion)])
    }
    func setBonus(_ n: Int, key: String, value: Double?) async -> (ok: Bool, reason: String, state: Data?) { await command("setBonus", ["n": n, "key": key, "value": Self.opt(value)]) }
    func scaleTotal(_ n: Int, key: String, value: Double) async -> (ok: Bool, reason: String, state: Data?) { await command("scaleTotal", ["n": n, "key": key, "value": value]) }
    func editParty(_ n: Int, party: Int, name: String?, seats: Int?) async -> (ok: Bool, reason: String, state: Data?) { await command("editParty", ["n": n, "party": party, "name": Self.opt(name), "seats": Self.opt(seats)]) }
    func editIdentity(_ n: Int, name: String?, color: String?) async -> (ok: Bool, reason: String, state: Data?) { await command("editIdentity", ["n": n, "name": Self.opt(name), "color": Self.opt(color)]) }
    func setCapital(_ n: Int, province: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("setCapital", ["n": n, "province": province]) }
    func editProvince(_ index: Int, population: Double?, fortress: Bool?) async -> (ok: Bool, reason: String, state: Data?) { await command("editProvince", ["index": index, "population": Self.opt(population), "fortress": Self.opt(fortress)]) }
    func setTemper(_ n: Int, _ value: Double?) async -> (ok: Bool, reason: String, state: Data?) { await command("setTemper", ["n": n, "value": Self.opt(value)]) }
    func renamePerson(_ id: Int, first: String?, last: String?, age: Int?) async -> (ok: Bool, reason: String, state: Data?) { await command("renamePerson", ["id": id, "first": Self.opt(first), "last": Self.opt(last), "age": Self.opt(age)]) }
    func setStyle(_ n: Int, style: String) async -> (ok: Bool, reason: String, state: Data?) { await command("setStyle", ["n": n, "style": style]) }
    func treaty(_ a: Int, _ b: Int, years: Int, kind: String) async -> (ok: Bool, reason: String, state: Data?) { await command("treaty", ["a": a, "b": b, "years": years, "kind": kind]) }
    func gift(_ from: Int, to: Int, gold: Double) async -> (ok: Bool, reason: String, state: Data?) { await command("gift", ["from": from, "to": to, "gold": gold]) }
    nonisolated func posts(_ n: Int) async -> Data? { await cachedRead("posts", key: "posts:\(n)", arg: .int("n", n)) }
    nonisolated func postCandidates(_ n: Int, post: String) async -> Data? { await cachedRead("postCandidates", key: "postCandidates:\(n):\(post)", arg: .intString("n", n, "post", post)) }
    func appointPost(_ n: Int, post: String, person: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("appointPost", ["n": n, "post": post, "person": person]) }
    nonisolated func officeCandidates(_ n: Int, office: String) async -> Data? { await cachedRead("officeCandidates", key: "officeCandidates:\(n):\(office)", arg: .intString("n", n, "office", office)) }
    func editCourt(_ n: Int, key: String, value: Double) async -> (ok: Bool, reason: String, state: Data?) { await command("editCourt", ["n": n, "key": key, "value": value]) }
    func appointOffice(_ n: Int, office: String, person: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("appointOffice", ["n": n, "office": office, "person": person]) }
    func setCourtManual(_ n: Int, manual: Bool) async -> (ok: Bool, reason: String, state: Data?) { await command("setCourtManual", ["n": n, "manual": manual]) }
    func setStateTrait(_ n: Int, trait: String?, on: Bool) async -> (ok: Bool, reason: String, state: Data?) { await command("setStateTrait", ["n": n, "trait": trait.map { $0 as Any } ?? NSNull(), "on": on ? 1 : 0]) }
    func setOfficeTitle(_ n: Int, office: String, title: String?) async -> (ok: Bool, reason: String, state: Data?) { await command("setOfficeTitle", ["n": n, "office": office, "title": title.map { $0 as Any } ?? NSNull()]) }
    nonisolated func unitProfile(_ n: Int) async -> Data? { await cachedRead("unitProfile", key: "unitProfile:\(n)", arg: .int("n", n)) }
    func setUnitProfile(_ n: Int, unit: String, name: String?, power: Int?, speed: Int?, weight: Int?) async -> (ok: Bool, reason: String, state: Data?) { await command("setUnitProfile", ["n": n, "unit": unit, "name": name.map { $0 as Any } ?? NSNull(), "power": power.map { $0 as Any } ?? NSNull(), "speed": speed.map { $0 as Any } ?? NSNull(), "weight": weight.map { $0 as Any } ?? NSNull()]) }
    func leaveAlliance(_ n: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("leaveAlliance", ["n": n]) }
    nonisolated func catalogEdits() async -> Data? { await cachedRead("catalogEdits", key: "catalogEdits") }
    func setCultureEdit(_ culture: String, name: String?, text: String?, male: [String], female: [String]) async -> (ok: Bool, reason: String, state: Data?) { await command("setCultureEdit", ["culture": culture, "name": name.map { $0 as Any } ?? NSNull(), "text": text.map { $0 as Any } ?? NSNull(), "male": male, "female": female]) }
    func setFaithEdit(_ faith: String, name: String?, text: String?) async -> (ok: Bool, reason: String, state: Data?) { await command("setFaithEdit", ["faith": faith, "name": name.map { $0 as Any } ?? NSNull(), "text": text.map { $0 as Any } ?? NSNull()]) }
    nonisolated func mapLabels() async -> Data? { await cachedRead("mapLabels", key: "mapLabels") }
    func setMapLabel(id: Int, text: String, x: Int, y: Int, size: Int, color: String, angle: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("setMapLabel", ["id": id, "text": text, "x": x, "y": y, "size": size, "color": color, "angle": angle]) }
    func removeMapLabel(id: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("removeMapLabel", ["id": id]) }
    func edit(_ name: String, _ args: [String: Any]) async -> (ok: Bool, reason: String, state: Data?) { await command(name, args) }
    func query(_ name: String, _ args: [String: Any]) async -> Data? { await call(name, args).data }
    func grantRegion(_ province: Int, size: Int, to nation: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("grantRegion", ["province": province, "size": size, "n": nation]) }
    func greatRebellion(_ province: Int, size: Int, kind: String?) async -> (ok: Bool, reason: String, state: Data?) { await command("greatRebellion", ["province": province, "size": size, "kind": kind.map { $0 as Any } ?? NSNull()]) }
    func restoreNation(_ province: Int, nation: Int, size: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("restoreNation", ["province": province, "n": nation, "size": size]) }
    func provinceDisaster(_ province: Int, kind: String?) async -> (ok: Bool, reason: String, state: Data?) { await command("provinceDisaster", ["province": province, "kind": kind.map { $0 as Any } ?? NSNull()]) }
    func clearArmies(_ province: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("clearArmies", ["province": province]) }
    func setProvinceFaith(_ province: Int, religion: String) async -> (ok: Bool, reason: String, state: Data?) { await command("setProvinceFaith", ["province": province, "religion": religion]) }
    func setProvinceGrain(_ province: Int, grain: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("setProvinceGrain", ["province": province, "grain": grain]) }
    func setReform(_ n: Int, reform: String, on: Bool) async -> (ok: Bool, reason: String, state: Data?) { await command("setReform", ["n": n, "reform": reform, "on": on ? 1 : 0]) }
    func addArmy(_ n: Int, province: Int, count: Int = 1, at point: SIMD2<Double>? = nil) async -> (ok: Bool, reason: String, state: Data?) {
        guard let point else { return await command("addArmy", ["n": n, "province": province, "count": count]) }
        // A legacy server would silently ignore x/y on addArmy, placing the army elsewhere.
        let result = await command("addArmyAt", ["n": n, "province": province, "count": count, "x": point.x, "y": point.y])
        if !result.ok && result.reason.contains("addArmyAt") {
            return (false, "云端暂不支持定点布兵，请切回本地推演。", nil)
        }
        return result
    }
    func editArmy(_ armyId: String, troops: Int?, unit: String?, morale: Double?) async -> (ok: Bool, reason: String, state: Data?) {
        await command("editArmy", ["armyId": armyId, "troops": Self.opt(troops), "unit": Self.opt(unit), "morale": Self.opt(morale)])
    }
    nonisolated func nuclearInfo(_ nation: Int) async -> Data? { await cachedRead("nuclearInfo", key: "nuclearInfo:\(nation)", arg: .int("n", nation)) }
    func buildReactor(_ nation: Int) async -> (ok: Bool, reason: String, state: Data?) { await command("buildReactor", ["n": nation]) }
    func nuclearStrike(attacker: Int, province: Int) async -> (ok: Bool, reason: String, state: Data?) {
        await command("nuclearStrike", ["attacker": attacker, "n": attacker, "province": province])
    }
    func mobilizeIndustry(_ nation: Int, level: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("mobilizeIndustry", ["n": nation, "level": level])
    }
    func setRebelMode(_ mode: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setRebelMode", ["mode": mode])
    }
    nonisolated func eraMilitaryInfo(_ nation: Int) async -> Data? { await cachedRead("eraMilitaryInfo", key: "eraMilitaryInfo:\(nation)", arg: .int("n", nation)) }
    nonisolated func nationalSpirits(_ nation: Int) async -> Data? { await cachedRead("nationalSpirits", key: "nationalSpirits:\(nation)", arg: .int("n", nation)) }
    func resolveHistoricalEvent(eventId: String, choiceIndex: Int) async -> (ok: Bool, reason: String, state: Data?) {
        let first = await command("resolveHistoricalEvent", ["eventId": eventId, "choiceIndex": choiceIndex])
        if first.ok { return first }
        // v17.1.0 零超时历史事件守卫：若玩家阅览事件较久导致云端空闲套接字断开，静默续连重送；仍不可达且本机有引擎时直接本机落地，绝不报超时！
        if remote == nil && service.engine != nil {
            let local = localHandle("resolveHistoricalEvent", ["eventId": eventId, "choiceIndex": choiceIndex], payload: nil)
            invalidateReadCache()
            if local.ok { return (true, local.reason, local.data) }
        }
        return first
    }
    func setEventControl(_ mode: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setEventControl", ["mode": mode])
    }
    func setHistoricalRoute(_ route: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setHistoricalRoute", ["route": route])
    }
    func setHistoricalFreedom(_ mode: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setHistoricalFreedom", ["mode": mode])
    }
    func setEthnicPolicy(province: Int, policy: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setEthnicPolicy", ["p": province, "policy": policy])
    }
    func setGrandStrategy(nation: Int, strategy: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setGrandStrategy", ["n": nation, "strategy": strategy])
    }
    func levyVassalArmy(overlord: Int, vassal: Int) async -> (ok: Bool, reason: String, state: Data?) {
        await command("levyVassalArmy", ["overlord": overlord, "vassal": vassal])
    }
    func setVassalTribute(overlord: Int, vassal: Int, rate: Double) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setVassalTribute", ["overlord": overlord, "vassal": vassal, "rate": rate])
    }
    func annexVassal(overlord: Int, vassal: Int) async -> (ok: Bool, reason: String, state: Data?) {
        await command("annexVassal", ["overlord": overlord, "vassal": vassal])
    }
    nonisolated func historicalEventStatuses() async -> Data? {
        await cachedRead("historicalEventStatuses", key: "historicalEventStatuses")
    }
    /// 只读本局创建时固化的剧本编号对照。云端接管与否不改变这份开局身份。
    func openingNationID(scenarioID: String, specID: String, revision: UInt64) -> String? {
        guard advances.revision == revision, let run = service.engine?.run else { return nil }
        return ScenarioOpeningFocus.nationID(in: run, scenarioID: scenarioID, specID: specID)
    }
    func setDoctrine(nation: Int, doctrineId: String) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setDoctrine", ["n": nation, "doctrineId": doctrineId])
    }
    nonisolated func doctrineInfo(_ nation: Int) async -> Data? { await cachedRead("doctrineInfo", key: "doctrineInfo:\(nation)", arg: .int("n", nation)) }
    func setPlayerNation(_ nation: Int) async -> (ok: Bool, reason: String, state: Data?) {
        await command("setPlayerNation", ["n": nation])
    }

    // MARK: - v38.6.1 / v38.6.2 第四战役 FMS 热门 MOD 精华与沙盘工具桥接（全 Sendable 零跨 Actor 泄漏）

    func exportChronicleMarkdown(worldTitle: String, maxEvents: Int = 200) -> String? {
        guard let engine = service.engine else { return nil }
        return HistoricalChronicleAtlas.exportMarkdownChronicle(engine.run, worldTitle: worldTitle, maxEvents: maxEvents)
    }

    func exportChroniclePlainText(worldTitle: String, maxEvents: Int = 200) -> String? {
        guard let engine = service.engine else { return nil }
        return HistoricalChronicleAtlas.exportPlainTextChronicle(engine.run, worldTitle: worldTitle, maxEvents: maxEvents)
    }

    func evaluateDirectorSpotlight(
        mode: DirectorCameraEngine.Mode,
        followedNationId: String?,
        previous: DirectorCameraEngine.SpotlightTarget?
    ) -> DirectorCameraEngine.SpotlightTarget? {
        guard let engine = service.engine else { return nil }
        return DirectorCameraEngine.evaluateSpotlight(engine.run, mode: mode, followedNationId: followedNationId, previous: previous)
    }

    func upsertCustomUnitTemplate(scope: String, template: CustomUnitTemplates.SlotTemplate) -> Bool {
        guard !replayGate.locked, let engine = service.engine else { return false }
        let ok = CustomUnitTemplates.upsert(engine.run, scope: scope, template: template)
        if ok { invalidateReadCache() }
        return ok
    }

    func applyCustomUnitPreset(scope: String, presetId: String) -> Bool {
        guard !replayGate.locked, let engine = service.engine else { return false }
        let ok = CustomUnitTemplates.applyPreset(engine.run, scope: scope, presetId: presetId)
        if ok { invalidateReadCache() }
        return ok
    }

    func upsertDistrict(_ district: DistrictTopology.District) -> Bool {
        guard !replayGate.locked, let engine = service.engine else { return false }
        let ok = DistrictTopology.upsert(engine.run, district: district)
        if ok { invalidateReadCache() }
        return ok
    }

    func autoPartitionDistricts(nationId: String, maxDistricts: Int = 4) -> [DistrictTopology.District] {
        guard !replayGate.locked, let engine = service.engine else { return [] }
        let created = DistrictTopology.autoPartitionNation(engine.run, nationId: nationId, maxDistricts: maxDistricts)
        if !created.isEmpty { invalidateReadCache() }
        return created
    }

    func districtStats() -> [DistrictTopology.DistrictStats] {
        guard let engine = service.engine else { return [] }
        return DistrictTopology.all(engine.run).map { DistrictTopology.evaluateStats(engine.run, district: $0) }
    }

    func setNationIdeology(nationId: String, ideology: IdeologySystem.Ideology) -> Bool {
        guard !replayGate.locked, let engine = service.engine else { return false }
        IdeologySystem.set(engine.run, nationId: nationId, ideology: ideology)
        invalidateReadCache()
        return true
    }

    func registerAndGrantCustomSpirit(nationId: String, spec: NationalSpirits.Spec, durationDays: Int = 0) -> Bool {
        guard !replayGate.locked, let engine = service.engine else { return false }
        NationalSpirits.registerCustomSpec(engine.run, spec: spec)
        NationalSpirits.grant(engine.run, nationId: nationId, spiritId: spec.id, durationDays: durationDays)
        invalidateReadCache()
        return true
    }

    func applyCultureModPack(_ pack: CultureModPack, seed: String = "mod") -> (renamedNations: Int, renamedCities: Int, installedSpirits: Int)? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let out = CultureModPack.applyToWorld(engine.run, pack: pack, seed: seed)
        invalidateReadCache()
        return out
    }

    func godForceWar(attacker: String, defender: String) -> GodPowersEngine.ActionResult? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let res = GodPowersEngine.forceDeclareWar(engine.run, attacker: attacker, defender: defender)
        if res.ok { invalidateReadCache() }
        return res
    }

    func godForcePeace(nationA: String, nationB: String, keepOccupied: Bool = true) -> GodPowersEngine.ActionResult? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let res = GodPowersEngine.forcePeace(engine.run, nationA: nationA, nationB: nationB, keepOccupied: keepOccupied)
        if res.ok { invalidateReadCache() }
        return res
    }

    func godForceAlliance(nationA: String, nationB: String) -> GodPowersEngine.ActionResult? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let res = GodPowersEngine.forceAlliance(engine.run, nationA: nationA, nationB: nationB)
        if res.ok { invalidateReadCache() }
        return res
    }

    func godTransferProvinces(_ provinceIds: [String], to nationId: String) -> GodPowersEngine.ActionResult? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let res = GodPowersEngine.transferProvinces(engine.run, provinceIds: provinceIds, to: nationId)
        if res.ok { invalidateReadCache() }
        return res
    }

    func godAnnexNation(annexer: String, victim: String) -> GodPowersEngine.ActionResult? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let res = GodPowersEngine.annexNation(engine.run, annexer: annexer, victim: victim)
        if res.ok { invalidateReadCache() }
        return res
    }

    func godInstallPuppet(overlord: String, vassal: String, tributeRate: Double = 0.18) -> GodPowersEngine.ActionResult? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let res = GodPowersEngine.installPuppet(engine.run, overlord: overlord, vassal: vassal, tributeRate: tributeRate)
        if res.ok { invalidateReadCache() }
        return res
    }

    func godTriggerDisaster(_ kind: GodPowersEngine.DisasterKind, centerProvinceId: String?, radius: Int = 1, months: Int = 6) -> GodPowersEngine.ActionResult? {
        guard !replayGate.locked, let engine = service.engine else { return nil }
        let res = GodPowersEngine.triggerDisaster(engine.run, kind: kind, centerProvinceId: centerProvinceId, radius: radius, months: months)
        if res.ok { invalidateReadCache() }
        return res
    }
}
