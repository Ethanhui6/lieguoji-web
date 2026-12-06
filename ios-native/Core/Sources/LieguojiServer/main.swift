import Foundation
#if canImport(Dispatch)
import Dispatch
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LieguojiCore
#if os(Windows)
import WinSDK
#elseif canImport(Glibc)
import Glibc
#else
import Darwin
#endif

// 列国纪在线计算服务器 v12（lieguoji-server/v12 · 16 Mbps 满速推流 + 多端口 443/8765/8443 + 32× 爽看海 + 真实历史 GIS 图集预热 + Linux TCP_QUICKACK）：
// 1. v12 非阻塞全双工多路复用直连 TCP（支持主端口 8765 与 `LGJ_EXTRA_PORTS=443,8443` 多端口并行监听，支持 `enableMux` 升级）：
//    TCP 读线程 100% 永不阻塞，<1ms 瞬回 `MUX_PING`、0ms 消化 `MUX_ACK` 动态滑动窗口确认（高速 `intervalMs <= 55` 时 `maxInFlight = 3`）；
//    出向带宽整形解锁至 16 Mbps（2,000,000 B/s）+ 128 KB 读写缓冲 + `TCP_NODELAY` + Linux `TCP_QUICKACK`，彻底释放腾讯云服算力与带宽。
// 2. 启动自动预热 `HistoricalBasemaps` 离线真实地理图集（`LGJ_ATLAS_DIR` / `/app/HistoricalAtlas`）与全套目录（`catalogs.json`），
//    配合 `worldId` 秒级热续连（`resumeWorld`），内存命中 0ms / 磁盘秒载 50ms，0 MB 上传瞬连。
// 3. 云端中转单向推流管道（Cloudflare Pages / Durable Object `/push` -> 手机 WebSocket `MSG_PUSH`）与局域网 UDP 自动发现信标（端口 8766）。
// 4. 专属 24h 云服务器就绪：支持环境变量 `LGJ_PORT` / `LGJ_EXTRA_PORTS` / `LGJ_ATLAS_DIR` / `LGJ_PAIRING_CODE` / `LGJ_DATA_DIR` / `LGJ_CATALOG_DIR` / `LGJ_DISABLE_RELAY`，
//    以及服务端每 60 秒自动双写热备（`autosave.lgj` + 最多 10 份 `world-<id>.lgj`）与 SIGTERM/SIGINT 优雅落盘退出。

setvbuf(stdout, nil, _IONBF, 0)
let serverVersionTag = EngineProtocolVersion.serverVersionTag
let serverEngineBuild = EngineProtocolVersion.serverEngineBuild
/// v38.0.4 多会话隔离房间池（支持多客户端/多设备通过 `sessionId` 隔离独立 `EngineService` 互不抢锁，同时 100% 兼容默认单房间）。
let sessionRegistry = MultiSessionRegistry(maxRooms: 16)
let pacerLock = NSLock()
var adaptivePacer = AdaptiveStreamPacer(initialBytesPerSec: 310_000, minBytesPerSec: 96_000, maxBytesPerSec: 2_000_000)
let env = ProcessInfo.processInfo.environment
let enableProfile = (env["LGJ_PROFILE"] == "1" || env["LGJ_PROFILE"]?.lowercased() == "true")
if enableProfile { Profile.enabled = true }
let enableUDPPush = (env["LGJ_ENABLE_UDP"] == "1" || env["LGJ_ENABLE_UDP"]?.lowercased() == "true")
let udpPushPort: UInt16 = enableUDPPush ? (UInt16(env["LGJ_UDP_PORT"] ?? "") ?? 8767) : 0
/// 出向带宽整形上限（默认 2480 kbps = 310 KB/s，专为 3 Mbps 腾讯云轻量云服留出 17% 防拥塞余量，杜绝 policer 丢包抖动；高带宽服可通过 `LGJ_MAX_KBPS` 调高）。
let configuredMaxBytesPerSec: Double = {
    if let kbps = Double(env["LGJ_MAX_KBPS"] ?? ""), kbps.isFinite, kbps >= 400 {
        return kbps * 125.0
    }
    return 310_000.0
}()
let cliArgs = Array(CommandLine.arguments.dropFirst())
let catalogDirArg: String? = {
    for (idx, arg) in cliArgs.enumerated() {
        if arg == "--catalog-dir", idx + 1 < cliArgs.count {
            return cliArgs[idx + 1]
        }
        if arg.hasPrefix("--catalog-dir=") {
            return String(arg.dropFirst("--catalog-dir=".count))
        }
    }
    return env["LGJ_CATALOG_DIR"]
}()
let cliPortArg: String? = {
    var i = 0
    while i < cliArgs.count {
        let a = cliArgs[i]
        if a == "--catalog-dir" { i += 2; continue }
        if a.hasPrefix("--") { i += 1; continue }
        return a
    }
    return nil
}()
let port = UInt16(cliPortArg ?? env["LGJ_PORT"] ?? "") ?? 8765
let disableRelay = (env["LGJ_DISABLE_RELAY"] == "1" || env["LGJ_DISABLE_RELAY"]?.lowercased() == "true")
let disableStartup = (env["LGJ_NO_STARTUP"] == "1" || env["LGJ_DATA_DIR"] != nil)
let service = EngineService()
service.cloudTurbo = true
let engineLock = NSLock()
let rpcPriorityLock = NSLock()
var rpcWaitingCount = 0

@inline(__always)
func acquireEngineForRPC() {
    rpcPriorityLock.lock()
    rpcWaitingCount += 1
    rpcPriorityLock.unlock()
    engineLock.lock()
    rpcPriorityLock.lock()
    rpcWaitingCount -= 1
    rpcPriorityLock.unlock()
}

@inline(__always)
func hasWaitingRPC() -> Bool {
    rpcPriorityLock.lock()
    let waiting = rpcWaitingCount > 0
    rpcPriorityLock.unlock()
    return waiting
}

/// v20 无锁双缓冲快照仓库（SnapshotVault）：
/// 1. 推演写线程完成每步后原子翻转双缓冲槽位发布最新 `LGB3` 帧并递增 `simRevision`；
/// 2. 只读详情页/状态查询先经独立轻锁命中同 `simRevision` 缓存（< 0.02ms，完全不争抢 `engineLock`），
///    任意写指令提交后立即失效缓存，既保强一致又令连点面板/查国情 0ms 瞬出不卡推演！
final class SnapshotVault: @unchecked Sendable {
    struct PublishedFrame {
        let revision: UInt64
        let day: Int
        let rawData: Data
        let compressed: Data
    }

    private let lock = NSLock()
    private var slots: [PublishedFrame?] = [nil, nil]
    private var activeSlot: Int = 0
    private var simRevision: UInt64 = 1
    private var queryCache: [String: EngineService.Reply] = [:]
    private let maxCachedQueries = 256

    static let cacheableCalls: Set<String> = [
        "state", "province", "nationInfo", "diplomacyInfo", "tradeInfo",
        "financeInfo", "regionInfo", "chronicle", "generals", "familyTree",
        "worldSettings", "worldRules", "nationHistory", "nationReigns",
        "nationBreakdown", "provinceBreakdown", "warCompare", "grandInfo",
        "statistics", "regime", "posts", "allianceList", "districtList",
        "familyList", "placeNames", "mapLabels", "throneCandidates",
        "nationProvinces", "nuclearInfo", "eraMilitaryInfo", "doctrineInfo"
    ]

    func currentRevision() -> UInt64 {
        lock.lock()
        let rev = simRevision
        lock.unlock()
        return rev
    }

    func publishTick(rawData: Data, compressed: Data, day: Int) {
        lock.lock()
        simRevision &+= 1
        let nextSlot = 1 - activeSlot
        slots[nextSlot] = PublishedFrame(revision: simRevision, day: day, rawData: rawData, compressed: compressed)
        activeSlot = nextSlot
        queryCache.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    func latestFrame() -> PublishedFrame? {
        lock.lock()
        let frame = slots[activeSlot]
        lock.unlock()
        return frame
    }

    func invalidate() {
        lock.lock()
        simRevision &+= 1
        slots[0] = nil
        slots[1] = nil
        queryCache.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    static func cacheKey(call: String, args: [String: Any]) -> String? {
        guard cacheableCalls.contains(call) else { return nil }
        if args.isEmpty { return call }
        var parts = [String]()
        parts.reserveCapacity(args.count)
        for k in args.keys.sorted() {
            let v = args[k]
            if let s = v as? String { parts.append("\(k)=\(s)") }
            else if let n = v as? NSNumber { parts.append("\(k)=\(n)") }
            else if let b = v as? Bool { parts.append("\(k)=\(b ? 1 : 0)") }
            else if v is NSNull { parts.append("\(k)=null") }
            else { return nil }
        }
        return "\(call)|\(parts.joined(separator: "&"))"
    }

    func lookup(key: String) -> (revision: UInt64, reply: EngineService.Reply?) {
        lock.lock()
        let rev = simRevision
        let hit = queryCache[key]
        lock.unlock()
        return (rev, hit)
    }

    func store(key: String, reply: EngineService.Reply, expectedRevision: UInt64) {
        guard reply.ok else { return }
        lock.lock()
        if simRevision == expectedRevision {
            if queryCache.count >= maxCachedQueries { queryCache.removeAll(keepingCapacity: true) }
            queryCache[key] = reply
        }
        lock.unlock()
    }
}

let snapshotVault = SnapshotVault()

let serverDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let saveDirURL: URL = {
    if let d = env["LGJ_DATA_DIR"], !d.isEmpty { return URL(fileURLWithPath: d, isDirectory: true) }
    return serverDir.appendingPathComponent("saves", isDirectory: true)
}()
let autoSaveURL = saveDirURL.appendingPathComponent("autosave.lgj")
let catalogsCacheURL = saveDirURL.appendingPathComponent("catalogs.json")
let diskSaveQueue = DispatchQueue(label: "lieguoji.server.save", qos: .utility)

func sanitizeWorldId(_ raw: String) -> String {
    let allowed = raw.unicodeScalars.filter {
        ($0.value >= 48 && $0.value <= 57) ||
        ($0.value >= 65 && $0.value <= 90) ||
        ($0.value >= 97 && $0.value <= 122) ||
        $0.value == 45 || $0.value == 95
    }
    return String(String(String.UnicodeScalarView(allowed)).prefix(64))
}

func worldSaveURL(for worldId: String) -> URL? {
    let clean = sanitizeWorldId(worldId)
    guard !clean.isEmpty else { return nil }
    return saveDirURL.appendingPathComponent("world-\(clean).lgj")
}

func pruneWorldSaves(maxKeep: Int = 10) {
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(
        at: saveDirURL,
        includingPropertiesForKeys: [.contentModificationDateKey],
        options: [.skipsHiddenFiles]
    ) else { return }
    let worldFiles = items.filter {
        let name = $0.lastPathComponent
        return name.hasPrefix("world-") && name.hasSuffix(".lgj")
    }
    guard worldFiles.count > maxKeep else { return }
    let sorted = worldFiles.sorted { a, b in
        let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return da > db
    }
    for old in sorted.dropFirst(maxKeep) {
        try? fm.removeItem(at: old)
    }
}

func writeWorldSnapshot(_ snapshot: Data, worldId: String) {
    guard !snapshot.isEmpty else { return }
    try? FileManager.default.createDirectory(at: saveDirURL, withIntermediateDirectories: true)
    try? snapshot.write(to: autoSaveURL, options: .atomic)
    if let wURL = worldSaveURL(for: worldId) {
        try? snapshot.write(to: wURL, options: .atomic)
        pruneWorldSaves(maxKeep: 10)
    }
}

func writeCatalogsCache(_ data: Data) {
    guard !data.isEmpty else { return }
    try? FileManager.default.createDirectory(at: saveDirURL, withIntermediateDirectories: true)
    try? data.write(to: catalogsCacheURL, options: .atomic)
}

/// v13.0.0 静态几何内容寻址缓存（RAM LRU 4 份 + SSD `/data/saves/statics-cache/<hash>.lgst` 24 份）：
/// 玩家重连或重启同地图剧本时，`hasStatics` 0 锁秒命中，客户端仅上传 ~1.8 MB 运行态，彻底免除 65 MB 重传！
final class StaticsCache: @unchecked Sendable {
    private let lock = NSLock()
    private let dirURL: URL
    private var ram: [String: Data] = [:]
    private var ramOrder: [String] = []
    /// v14.0.0：已解码 (TravelGraph, JS, labelGrid) RAM LRU，热开局直接跳过全部静态解析（1,998 ms → < 250 ms）！
    private var decodedRam: [String: NativeEngine.DecodedStatics] = [:]
    private var decodedOrder: [String] = []
    private let maxRam = 4
    private let maxDisk = 24

    init(baseDir: URL) {
        self.dirURL = baseDir.appendingPathComponent("statics-cache", isDirectory: true)
    }

    private func cleanHash(_ raw: String) -> String {
        let filtered = raw.lowercased().unicodeScalars.filter {
            ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102)
        }
        return String(String(String.UnicodeScalarView(filtered)).prefix(64))
    }

    private func fileURL(for clean: String) -> URL {
        dirURL.appendingPathComponent("\(clean).lgst")
    }

    func has(hash raw: String) -> Bool {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return false }
        lock.lock()
        if decodedRam[key] != nil || ram[key] != nil { lock.unlock(); return true }
        lock.unlock()
        return FileManager.default.fileExists(atPath: fileURL(for: key).path)
    }

    func getDecoded(hash raw: String) -> NativeEngine.DecodedStatics? {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let hit = decodedRam[key] else { return nil }
        if let idx = decodedOrder.firstIndex(of: key) { decodedOrder.remove(at: idx) }
        decodedOrder.append(key)
        return hit
    }

    func putDecoded(hash raw: String, decoded: NativeEngine.DecodedStatics) {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return }
        lock.lock()
        decodedRam[key] = decoded
        if let idx = decodedOrder.firstIndex(of: key) { decodedOrder.remove(at: idx) }
        decodedOrder.append(key)
        while decodedOrder.count > maxRam {
            let evict = decodedOrder.removeFirst()
            decodedRam.removeValue(forKey: evict)
        }
        lock.unlock()
    }

    func get(hash raw: String) -> Data? {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return nil }
        lock.lock()
        if let hit = ram[key] {
            if let idx = ramOrder.firstIndex(of: key) { ramOrder.remove(at: idx) }
            ramOrder.append(key)
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let disk = try? Data(contentsOf: fileURL(for: key)), !disk.isEmpty else { return nil }
        lock.lock()
        ram[key] = disk
        if let idx = ramOrder.firstIndex(of: key) { ramOrder.remove(at: idx) }
        ramOrder.append(key)
        while ramOrder.count > maxRam {
            let evict = ramOrder.removeFirst()
            ram.removeValue(forKey: evict)
        }
        lock.unlock()
        return disk
    }

    func put(hash raw: String, data: Data) {
        let key = cleanHash(raw)
        guard key.count >= 16, !data.isEmpty else { return }
        lock.lock()
        ram[key] = data
        if let idx = ramOrder.firstIndex(of: key) { ramOrder.remove(at: idx) }
        ramOrder.append(key)
        while ramOrder.count > maxRam {
            let evict = ramOrder.removeFirst()
            ram.removeValue(forKey: evict)
        }
        lock.unlock()
        let url = fileURL(for: key)
        let dir = dirURL
        let cap = maxDisk
        diskSaveQueue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            let lgst = items.filter { $0.pathExtension == "lgst" }
            guard lgst.count > cap else { return }
            let sorted = lgst.sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            for old in sorted.dropFirst(cap) { try? fm.removeItem(at: old) }
        }
    }
}

let staticsCache = StaticsCache(baseDir: saveDirURL)
service.staticsResolver = { hash in staticsCache.get(hash: hash) }
service.onStaticsDecoded = { hash, blob in staticsCache.put(hash: hash, data: blob) }
service.decodedStaticsResolver = { hash in staticsCache.getDecoded(hash: hash) }
service.onStaticsParsed = { hash, decoded in staticsCache.putDecoded(hash: hash, decoded: decoded) }

#if os(Windows)
typealias Socket = SOCKET
let invalidSocket = INVALID_SOCKET
func closeSocket(_ s: Socket) { closesocket(s) }
var wsa = WSADATA()
guard WSAStartup(0x0202, &wsa) == 0 else { print("网络初始化失败"); exit(1) }
#else
typealias Socket = Int32
let invalidSocket: Int32 = -1
func closeSocket(_ s: Socket) { close(s) }
signal(SIGPIPE, SIG_IGN)
#endif

func sendAll(_ s: Socket, _ data: Data) -> Bool {
    var sent = 0
    return data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) -> Bool in
        guard let base = buf.baseAddress else { return true }
        while sent < data.count {
            let chunk = min(data.count - sent, 1 << 20)
            #if os(Windows)
            let n = Int(send(s, base.advanced(by: sent).assumingMemoryBound(to: CChar.self), Int32(chunk), 0))
            #elseif canImport(Glibc)
            let n = Glibc.send(s, base.advanced(by: sent), chunk, Int32(MSG_NOSIGNAL))
            #else
            let n = Darwin.send(s, base.advanced(by: sent), chunk, 0)
            #endif
            if n <= 0 { return false }
            sent += n
        }
        return true
    }
}

func receiveExactly(_ s: Socket, _ count: Int) -> Data? {
    guard count >= 0 else { return nil }
    if count == 0 { return Data() }
    var out = Data(count: count), got = 0
    let ok = out.withUnsafeMutableBytes { (buf: UnsafeMutableRawBufferPointer) -> Bool in
        guard let base = buf.baseAddress else { return false }
        while got < count {
            let chunk = min(count - got, 1 << 20)
            #if os(Windows)
            let n = Int(recv(s, base.advanced(by: got).assumingMemoryBound(to: CChar.self), Int32(chunk), 0))
            #elseif canImport(Glibc)
            let n = Glibc.recv(s, base.advanced(by: got), chunk, 0)
            if n > 0 {
                // Linux TCP_QUICKACK 为单次触发：每次 recv() 后立即重新启用，彻底消除 40ms 延迟确认毛刺！
                var qa: Int32 = 1
                _ = setsockopt(s, Int32(IPPROTO_TCP), TCP_QUICKACK, &qa, socklen_t(MemoryLayout<Int32>.size))
            }
            #else
            let n = Darwin.recv(s, base.advanced(by: got), chunk, 0)
            #endif
            if n <= 0 { return false }
            got += n
        }
        return true
    }
    return ok ? out : nil
}

func readU32(_ s: Socket) -> Int? { receiveExactly(s, 4).map { EngineWire.readU32($0, at: 0) } }

/// v16 非阻塞优先级异步发送通道（防拥塞淘汰旧推流帧 + 永不误踢弱网客户端）：
/// - 独立后台写线程按 `highQueue`（MUX_PONG 心跳优先插队）→ `normalQueue`（RPC 回包 / 有序 LGB2 推流帧）顺序写 socket；
/// - 弱网出现发送积压时，智能淘汰队列中的陈旧推流帧（严格保留全部 RPC 回包与最新 4 帧推流），彻底消除旧版 >64 帧直接 `markClosed()` 暴力踢断玩家！
final class DirectClient: @unchecked Sendable {
    let socket: Socket
    let gen: UInt64
    let writeLock = NSLock()
    private let sendCond = NSCondition()
    private var highQueue: [Data] = []
    private var normalQueue: [(type: UInt8, frame: Data)] = []
    private var writerStarted = false
    private var writerFinished = false
    var mux = false
    var compress = false
    var closed = false
    private var fdClosed = false
    var onPushDropped: (() -> Void)?

    init(socket: Socket, gen: UInt64) {
        self.socket = socket
        self.gen = gen
    }

    var isClosed: Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        return closed
    }

    var isMux: Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        return mux
    }

    func enableMuxMode() {
        writeLock.lock()
        mux = true
        compress = true
        writeLock.unlock()
    }

    func startMuxWriter() {
        sendCond.lock()
        if writerStarted || closed {
            sendCond.unlock()
            return
        }
        writerStarted = true
        sendCond.unlock()

        Thread.detachNewThread { [weak self] in
            guard let self else { return }
            while true {
                self.sendCond.lock()
                while self.highQueue.isEmpty && self.normalQueue.isEmpty && !self.closed {
                    self.sendCond.wait()
                }
                if self.closed {
                    self.highQueue.removeAll()
                    self.normalQueue.removeAll()
                    self.writerFinished = true
                    self.sendCond.broadcast()
                    self.sendCond.unlock()
                    return
                }
                let nextFrame: Data
                if !self.highQueue.isEmpty {
                    nextFrame = self.highQueue.removeFirst()
                } else {
                    nextFrame = self.normalQueue.removeFirst().frame
                }
                self.sendCond.unlock()

                if !sendAll(self.socket, nextFrame) {
                    self.markClosed()
                }
            }
        }
    }

    @discardableResult
    func sendMux(type: UInt8, id: UInt32, body: Data, highPriority: Bool = false) -> Bool {
        let frame = EngineWire.muxFrame(type: type, id: id, body: body)
        sendCond.lock()
        if closed {
            sendCond.unlock()
            return false
        }
        if writerStarted {
            let isPush = (type == EngineWire.muxPush || type == EngineWire.muxBinaryPush)
            var dropped = 0
            if isPush && normalQueue.count >= 12 {
                // v16.0.0/v16.8.0：弱网拥塞保护——淘汰队列陈旧推流帧并通知 SimStreamer 下一帧自动补发全量关键帧，彻底防止有状态差量错乱！
                normalQueue.removeAll { item in
                    let removable = (item.type == EngineWire.muxPush || item.type == EngineWire.muxBinaryPush) && dropped < 8
                    if removable { dropped += 1 }
                    return removable
                }
            }
            if normalQueue.count > 256 && !highPriority {
                sendCond.unlock()
                markClosed()
                return false
            }
            if highPriority || type == EngineWire.muxPong {
                if highQueue.count >= 32 { highQueue.removeFirst(highQueue.count - 16) }
                highQueue.append(frame)
            } else {
                normalQueue.append((type: type, frame: frame))
            }
            sendCond.signal()
            sendCond.unlock()
            if dropped > 0 { onPushDropped?() }
            return true
        }
        sendCond.unlock()

        writeLock.lock()
        defer { writeLock.unlock() }
        if closed { return false }
        return sendAll(socket, frame)
    }

    @discardableResult
    func sendLegacy(_ data: Data) -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        if closed { return false }
        return sendAll(socket, data)
    }

    /// 幂等标记断开并立即唤醒写线程 + shutdown(SHUT_RDWR/SD_BOTH) 唤醒阻塞在 recv() 的读线程。
    func markClosed() {
        writeLock.lock()
        let already = closed
        closed = true
        writeLock.unlock()

        sendCond.lock()
        highQueue.removeAll()
        normalQueue.removeAll()
        sendCond.broadcast()
        sendCond.unlock()

        if !already {
            _ = shutdown(socket, 2)
        }
    }

    /// 仅由 handleLANClient 退出时的 defer 调用：确保写线程与读线程均已退出后再幂等关闭底层 socket fd。
    func closeDescriptor() {
        markClosed()
        sendCond.lock()
        if writerStarted {
            let deadline = Date().addingTimeInterval(2.0)
            while !writerFinished && Date() < deadline {
                sendCond.wait(until: deadline)
            }
        }
        sendCond.unlock()

        writeLock.lock()
        let shouldClose = !fdClosed
        fdClosed = true
        writeLock.unlock()
        if shouldClose {
            closeSocket(socket)
        }
    }
}

let clientLock = NSLock()
var activeDirect: DirectClient?
var clientGeneration: UInt64 = 0

/// v13 UDP 零队头阻塞实时推流网关（端口 LGJ_UDP_PORT，默认 8767）：
/// - 客户端升级 MUX 后获发 64 位会话令牌并定时发送 16 字节 UDP 穿墙保活包 `"LGJU" + token(u64) + epoch(u32)`；
/// - 服务端将 <= 1320 字节的 `LGB1`+LZ4 单包帧直接经 UDP 发出（`"LGUF" + tag(u32) + body`），彻底消除 4G/5G TCP 队头阻塞；
/// - 超大关键帧或 UDP 不可达时无缝回落 TCP `MUX_PUSH`。
final class UDPPushGateway: @unchecked Sendable {
    private let lock = NSLock()
    private var sock: Socket = invalidSocket
    private var expectedToken: UInt64 = 0
    private var peerAddr: sockaddr_in?
    private var lastPeerSeen = Date.distantPast
    private(set) var boundPort: UInt16 = 0

    func issueToken() -> UInt64 {
        let tok = UInt64.random(in: 1...UInt64.max)
        lock.lock()
        expectedToken = tok
        peerAddr = nil
        lastPeerSeen = .distantPast
        lock.unlock()
        return tok
    }

    func clearPeer() {
        lock.lock()
        peerAddr = nil
        lastPeerSeen = .distantPast
        lock.unlock()
    }

    func start(port listenPort: UInt16) {
        guard listenPort > 0 else { return }
        #if os(Windows)
        let s = socket(AF_INET, Int32(SOCK_DGRAM), Int32(IPPROTO_UDP.rawValue))
        #elseif canImport(Glibc)
        let s = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #else
        let s = socket(AF_INET, SOCK_DGRAM, 0)
        #endif
        guard s != invalidSocket else { return }
        var one: Int32 = 1
        #if os(Windows)
        withUnsafePointer(to: &one) { $0.withMemoryRebound(to: CChar.self, capacity: 4) { _ = setsockopt(s, Int32(SOL_SOCKET), Int32(SO_REUSEADDR), $0, 4) } }
        #else
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var addr = sockaddr_in()
        #if os(Windows)
        addr.sin_family = ADDRESS_FAMILY(AF_INET)
        addr.sin_addr.S_un.S_addr = 0
        let addrLen = Int32(MemoryLayout<sockaddr_in>.size)
        #else
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = 0
        let addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        #endif
        addr.sin_port = listenPort.bigEndian
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, addrLen) } }
        guard ok == 0 else { closeSocket(s); return }
        lock.lock()
        sock = s
        boundPort = listenPort
        lock.unlock()

        Thread.detachNewThread { [weak self] in
            var buf = [UInt8](repeating: 0, count: 128)
            while let self {
                var from = sockaddr_in()
                #if os(Windows)
                var fromLen = Int32(MemoryLayout<sockaddr_in>.size)
                let got: Int = buf.withUnsafeMutableBytes { raw in
                    guard let p = raw.baseAddress?.assumingMemoryBound(to: CChar.self) else { return -1 }
                    return withUnsafeMutablePointer(to: &from) { fp in
                        fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { Int(recvfrom(s, p, Int32(raw.count), 0, $0, &fromLen)) }
                    }
                }
                #else
                var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let got: Int = buf.withUnsafeMutableBytes { raw in
                    guard let p = raw.baseAddress else { return -1 }
                    return withUnsafeMutablePointer(to: &from) { fp in
                        fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { Int(recvfrom(s, p, raw.count, 0, $0, &fromLen)) }
                    }
                }
                #endif
                if got < 12 {
                    if got < 0 { Thread.sleep(forTimeInterval: 0.05) }
                    continue
                }
                // "LGJU" + u64(token BE)
                if buf[0] == 0x4C && buf[1] == 0x47 && buf[2] == 0x4A && buf[3] == 0x55 {
                    var tok: UInt64 = 0
                    for k in 0..<8 { tok = (tok << 8) | UInt64(buf[4 + k]) }
                    self.lock.lock()
                    if tok != 0 && tok == self.expectedToken {
                        self.peerAddr = from
                        self.lastPeerSeen = Date()
                    }
                    self.lock.unlock()
                }
            }
        }
    }

    /// 尝试单包 UDP 发出紧凑帧（仅 <= 1320 字节且 12s 内收到过客户端 UDP 保活时走 UDP，返回 true 则免走 TCP）。
    func trySend(tag: UInt32, compressedBody: Data) -> Bool {
        guard compressedBody.count <= 1320 else { return false }
        lock.lock()
        let s = sock
        guard s != invalidSocket, var peer = peerAddr, Date().timeIntervalSince(lastPeerSeen) < 12.0 else {
            lock.unlock()
            return false
        }
        lock.unlock()

        var pkt = Data(capacity: 8 + compressedBody.count)
        pkt.append(contentsOf: [0x4C, 0x47, 0x55, 0x46]) // "LGUF"
        pkt.append(EngineWire.u32(Int(tag)))
        pkt.append(compressedBody)

        let sent: Int = pkt.withUnsafeBytes { raw in
            guard let p = raw.baseAddress else { return -1 }
            return withUnsafePointer(to: &peer) { fp in
                fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    #if os(Windows)
                    return Int(sendto(s, p.assumingMemoryBound(to: CChar.self), Int32(raw.count), 0, sa, Int32(MemoryLayout<sockaddr_in>.size)))
                    #else
                    return Int(sendto(s, p, raw.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size)))
                    #endif
                }
            }
        }
        return sent == pkt.count
    }
}

let udpGateway = UDPPushGateway()

let relayBaseLock = NSLock()
var activeRelayBase: String?

// MARK: - 云端单向推流发送器（专职 HTTP/2 Keep-Alive POST /push，不阻塞主推演线程）

final class RelayPusher {
    private let lock = NSLock()
    private let sem = DispatchSemaphore(value: 0)
    private var pending: (seq: UInt32, body: Data)?
    private var noPhoneStreak = 0
    private let code: String
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        return URLSession(configuration: cfg)
    }()

    init(code: String) { self.code = code }

    func enqueue(seq: UInt32, body: Data) {
        lock.lock()
        let wasEmpty = (pending == nil)
        pending = (seq, body)
        lock.unlock()
        if wasEmpty { sem.signal() }
    }

    func clear() {
        lock.lock()
        pending = nil
        noPhoneStreak = 0
        lock.unlock()
    }

    func start(onPhoneGone: @escaping () -> Void) {
        Thread.detachNewThread { [weak self] in
            while let self {
                self.sem.wait()
                self.lock.lock()
                let item = self.pending
                self.pending = nil
                self.lock.unlock()
                guard let item else { continue }
                relayBaseLock.lock()
                let base = activeRelayBase
                relayBaseLock.unlock()
                guard let base else { continue }
                guard let url = URL(string: "\(base)/room/\(self.code)/push?seq=\(item.seq)") else { continue }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.httpBody = item.body
                req.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
                req.timeoutInterval = 8

                let done = DispatchSemaphore(value: 0)
                var status = 0
                self.session.dataTask(with: req) { _, resp, _ in
                    status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    done.signal()
                }.resume()
                done.wait()

                if status == 202 {
                    self.lock.lock(); self.noPhoneStreak = 0; self.lock.unlock()
                } else if status == 204 {
                    self.lock.lock()
                    self.noPhoneStreak += 1
                    let gone = self.noPhoneStreak >= 3
                    self.lock.unlock()
                    if gone { onPhoneGone() }
                }
            }
        }
    }
}

func pairingCode() -> String {
    if let e = env["LGJ_PAIRING_CODE"]?.trimmingCharacters(in: .whitespacesAndNewlines), e.count >= 6 {
        return e.replacingOccurrences(of: "-", with: "").uppercased()
    }
    let file = serverDir.appendingPathComponent("pairing.txt")
    if let saved = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
       saved.count >= 6 { return saved.replacingOccurrences(of: "-", with: "").uppercased() }
    return RemoteRoom.personal
}

let code = pairingCode()
let relayPusher = RelayPusher(code: code)

/// 服务端极速微步推流引擎（v12）：
/// - `NSCondition` 0ms 瞬时唤醒（点击开始 < 20ms 出首帧，绝不空睡）；
/// - 动态滑动窗口背压流控（`intervalMs <= 55` 时 `maxInFlight = 3`，消除 8×/16×/32× 高速看海 ACK 往返停顿；常规 `maxInFlight = 2`）；
/// - 16 Mbps（`maxBytesPerSec = 2_000_000`）满速出向整形 + `intervalMs` 下限 28ms（~35fps）+ 单帧最高 32 日爽看海 + 控制指令优先抢占锁。
final class SimStreamer {
    private let cond = NSCondition()
    private var playing = false
    private var pushEnabled = false
    private var windowEnabled = false
    private var binaryEnabled = false
    private var fleetDeltaEnabled = false
    private var daysPerStep = 1
    private var intervalSec: Double = 0.068
    private var streamEpoch: UInt32 = 1
    private var streamSeq: UInt32 = 0
    private var ackedSeq: UInt32 = 0
    private var firstFramePending = false
    private var keyframeRequested = false
    private var lastPushSentAt = Date.distantPast
    private var bufferedFrame: Data?
    private var lastClientActivity = Date()
    private var lastDiskSave = Date.distantPast
    private var pushedCount = 0
    private var pushedUDPCount = 0
    private var pushedBytes = 0
    private var statStarted = Date()
    private var avgStepMs: Double = 0
    private var avgDayMs: Double = 10.0
    private var dirtySinceSave = false
    private var cachedProvinces = 0
    private var cachedDay = 0
    private var cachedWorldId = ""
    private var hasCatalogsLoaded = false
    private var worldLoaded = false
    private let maxBytesPerSec: Double = configuredMaxBytesPerSec

    func telemetry() -> (playing: Bool, stepMs: Int, provinces: Int, day: Int, open: Bool, worldId: String, hasCatalogs: Bool) {
        cond.lock()
        defer { cond.unlock() }
        let safeMs = avgStepMs.isFinite ? Int(max(0, min(600_000, avgStepMs.rounded()))) : 0
        return (playing, safeMs, cachedProvinces, cachedDay, worldLoaded, cachedWorldId, hasCatalogsLoaded)
    }

    func requestKeyframe() {
        cond.lock()
        keyframeRequested = true
        cond.broadcast()
        cond.unlock()
    }

    func setCatalogsLoaded(_ loaded: Bool) {
        cond.lock()
        hasCatalogsLoaded = loaded
        cond.unlock()
    }

    func setWorldMeta(open: Bool, provinces: Int, day: Int, worldId: String = "") {
        cond.lock()
        worldLoaded = open
        cachedProvinces = provinces
        cachedDay = day
        cachedWorldId = open ? worldId : ""
        if !open {
            playing = false
            bufferedFrame = nil
        }
        cond.broadcast()
        cond.unlock()
    }

    func configure(playing: Bool, days: Int, intervalMs: Int, epoch: Int?, push: Bool, window: Bool, binary: Bool = false, fleetDelta: Bool = false) {
        cond.lock()
        let wasPlaying = self.playing
        self.playing = playing
        self.pushEnabled = push
        self.windowEnabled = window
        self.binaryEnabled = binary
        self.fleetDeltaEnabled = fleetDelta
        self.daysPerStep = max(1, min(64, days))
        self.intervalSec = Double(max(24, min(900, intervalMs))) / 1000.0
        if let e = epoch, e >= 0 {
            let nextEpoch = UInt32(e & 0xFF)
            if nextEpoch != self.streamEpoch {
                self.streamEpoch = nextEpoch
                self.streamSeq = 0
                self.ackedSeq = 0
                if playing { self.firstFramePending = true }
            }
        } else if !wasPlaying || !playing {
            self.streamEpoch = (self.streamEpoch + 1) & 0xFF
            self.streamSeq = 0
            self.ackedSeq = 0
        }
        if playing && !wasPlaying {
            self.firstFramePending = true
            self.ackedSeq = self.streamSeq
        }
        self.lastClientActivity = Date()
        self.bufferedFrame = nil
        cond.broadcast()
        cond.unlock()
        if !playing { relayPusher.clear() }
    }

    func ack(tag: UInt32) {
        let ep = (tag >> 24) & 0xFF
        let seq = tag & 0x00FF_FFFF
        cond.lock()
        self.lastClientActivity = Date()
        if ep == self.streamEpoch && seq > self.ackedSeq {
            self.ackedSeq = seq
            cond.broadcast()
        }
        cond.unlock()
    }

    func invalidatePending() {
        cond.lock()
        self.bufferedFrame = nil
        self.lastClientActivity = Date()
        cond.unlock()
        relayPusher.clear()
    }

    func touch() {
        cond.lock()
        self.lastClientActivity = Date()
        cond.unlock()
    }

    func park(syncDisk: Bool = false) {
        cond.lock()
        self.playing = false
        self.bufferedFrame = nil
        cond.broadcast()
        cond.unlock()
        relayPusher.clear()
        saveCheckpoint(force: true, sync: syncDisk)
    }

    func stopForIdle() {
        cond.lock()
        self.playing = false
        self.bufferedFrame = nil
        cond.broadcast()
        cond.unlock()
        relayPusher.clear()
    }

    func pull(fallbackDays: Int, slim: Bool) -> EngineService.Reply {
        cond.lock()
        self.lastClientActivity = Date()
        if let ready = self.bufferedFrame {
            self.bufferedFrame = nil
            cond.broadcast()
            cond.unlock()
            return EngineService.Reply(ok: true, reason: "", data: ready)
        }
        cond.unlock()

        acquireEngineForRPC()
        defer { engineLock.unlock() }
        return service.handle("step", ["days": max(1, min(32, fallbackDays)), "slim": slim], payload: nil)
    }

    func saveCheckpoint(force: Bool = false, sync: Bool = false) {
        let now = Date()
        cond.lock()
        let due = force || now.timeIntervalSince(lastDiskSave) >= 60
        if due { lastDiskSave = now }
        cond.unlock()
        guard due else { return }

        engineLock.lock()
        let snapshot = service.engine?.save()
        let wid = service.currentWorldId
        engineLock.unlock()
        guard let snapshot, !snapshot.isEmpty else { return }
        if sync {
            diskSaveQueue.sync {
                writeWorldSnapshot(snapshot, worldId: wid)
            }
        } else {
            diskSaveQueue.async {
                writeWorldSnapshot(snapshot, worldId: wid)
            }
        }
    }

    func start() {
        Thread.detachNewThread { [weak self] in
            while let self {
                let tickStart = Date()
                self.cond.lock()
                let active = self.playing
                let doPush = self.pushEnabled
                let useWindow = self.windowEnabled
                let useBinary = self.binaryEnabled
                let useFleetDelta = self.fleetDeltaEnabled
                let needsLegacyBuf = !doPush && (self.bufferedFrame == nil)
                let reqDays = self.daysPerStep
                let isFirst = self.firstFramePending
                let needKeyframe = isFirst || self.keyframeRequested
                let period = self.intervalSec
                let epoch = self.streamEpoch
                let inFlight = self.streamSeq >= self.ackedSeq ? (self.streamSeq - self.ackedSeq) : 0
                let effectiveMaxInFlight: UInt32 = (period <= 0.055) ? 6 : 4
                let ackStalled = tickStart.timeIntervalSince(self.lastPushSentAt) > 0.85
                let windowFull = doPush && useWindow && inFlight >= effectiveMaxInFlight && !ackStalled
                let idleSecs = tickStart.timeIntervalSince(self.lastClientActivity)
                let dayMsEst = self.avgDayMs
                if active && idleSecs > 300 {
                    self.playing = false
                    self.bufferedFrame = nil
                }
                if !active || idleSecs > 300 || (!doPush && !needsLegacyBuf) || windowFull {
                    let shouldIdleSave = self.dirtySinceSave && !active && idleSecs >= 12
                    if shouldIdleSave { self.dirtySinceSave = false }
                    let waitSecs: Double = windowFull ? 0.025 : 0.12
                    if !shouldIdleSave {
                        self.cond.wait(until: Date().addingTimeInterval(waitSecs))
                    }
                    self.cond.unlock()
                    if shouldIdleSave { self.saveCheckpoint(force: true) }
                    continue
                }
                self.firstFramePending = false
                self.keyframeRequested = false
                self.cond.unlock()

                // 控制指令优先：若有玩家点击/暂停/军令/查面板在排队，立刻礼让 2ms，保证交互延迟恒定 < 50ms！
                if hasWaitingRPC() {
                    Thread.sleep(forTimeInterval: 0.002)
                }

                // 自适应微步切片：首帧强制 1 日瞬出；16×/32× 极速看海释放算力预算至 90–130ms，常规维持 ≤ 55ms 零锁表！
                let sliceDays: Int
                if isFirst {
                    sliceDays = 1
                } else {
                    let sliceBudgetMs: Double = reqDays >= 12 ? 130.0 : (reqDays >= 6 ? 90.0 : 55.0)
                    let maxForBudget = max(1, Int((sliceBudgetMs / max(3.0, dayMsEst)).rounded(.down)))
                    sliceDays = max(1, min(reqDays, maxForBudget))
                }

                let stepT0 = Date()
                engineLock.lock()
                if needKeyframe { service.resetSlimStaticCache() }
                let blockedByEventBefore = service.engine.map { HistoricalEvents.hasBlockingPendingEvent($0.run) } ?? false
                let reply: EngineService.Reply
                if blockedByEventBefore && !needKeyframe {
                    // v17.1.0：存在等待玩家御批的历史事件时彻底静默挂起推流，绝不继续推进天数也不刷重复帧！
                    engineLock.unlock()
                    self.cond.lock()
                    self.playing = false
                    self.cond.wait(until: Date().addingTimeInterval(0.18))
                    self.cond.unlock()
                    continue
                } else {
                    reply = (doPush && useBinary)
                        ? service.handle("stepBinary", ["days": sliceDays, "fleetDelta": useFleetDelta], payload: nil)
                        : service.handle("step", ["days": sliceDays, "slim": doPush, "binary": useBinary], payload: nil)
                }
                let blockedByEventAfter = service.engine.map { HistoricalEvents.hasBlockingPendingEvent($0.run) } ?? false
                let pCount = service.engine?.run.world.provinces.length ?? 0
                let curDay = service.currentDay
                let curWid = service.currentWorldId
                let isOpen = service.engine != nil
                engineLock.unlock()

                let stepMs = Date().timeIntervalSince(stepT0) * 1000.0
                let perDay = stepMs / Double(max(1, sliceDays))
                self.cond.lock()
                self.avgStepMs = self.avgStepMs == 0 ? stepMs : (self.avgStepMs * 0.65 + stepMs * 0.35)
                self.avgDayMs = self.avgDayMs * 0.70 + min(600.0, max(1.0, perDay)) * 0.30
                self.dirtySinceSave = true
                self.cachedProvinces = pCount
                self.cachedDay = curDay
                self.cachedWorldId = curWid
                self.worldLoaded = isOpen
                self.cond.unlock()

                var wireSec: Double = 0
                if reply.ok, let rawData = reply.data, !rawData.isEmpty {
                    if doPush {
                        let compressed = WireCodec.compress(rawData)
                        snapshotVault.publishTick(rawData: rawData, compressed: compressed, day: curDay)
                        // v12/v20 出向整形（maxBytesPerSec），释放吞吐同时防弱网队列积压！
                        wireSec = Double(compressed.count) / self.maxBytesPerSec
                        self.cond.lock()
                        // v18.1.0 根治「事件出现瞬间服务端假死」：此前提前把 self.playing 置 false 导致 stillValid=false，
                        // 亲手丢弃包含 pendingHistoricalEvent 的触发帧！现强制把事件触发帧可靠直推客户端后再挂起后续 tick。
                        let stillValid = (self.playing || blockedByEventAfter) && self.streamEpoch == epoch
                        var tag: UInt32 = 0
                        if stillValid {
                            self.streamSeq = (self.streamSeq + 1) & 0x00FF_FFFF
                            if self.streamSeq == 0 { self.streamSeq = 1; self.ackedSeq = 0 }
                            tag = (epoch << 24) | self.streamSeq
                            self.lastPushSentAt = Date()
                            self.pushedCount += 1
                            self.pushedBytes += compressed.count
                            if tickStart.timeIntervalSince(self.statStarted) >= 30 {
                                let avgKB = Double(self.pushedBytes) / Double(max(1, self.pushedCount)) / 1024.0
                                let kbps = Double(self.pushedBytes) * 8.0 / 30.0 / 1000.0
                                let udpPct = self.pushedCount > 0 ? Int((Double(self.pushedUDPCount) * 100.0 / Double(self.pushedCount)).rounded()) : 0
                                print(String(format: "（v23 %@ 推流）近30秒 %d 帧（UDP %d%%）· %.2f KB/帧（%.0f kbps）· 步进 %.0f ms（%.1f ms/日）", useBinary ? (useFleetDelta ? "LGB3+Δ舰" : "LGB3") : "LZ4", self.pushedCount, udpPct, avgKB, kbps, self.avgStepMs, self.avgDayMs))
                                self.pushedCount = 0; self.pushedUDPCount = 0; self.pushedBytes = 0; self.statStarted = tickStart
                            }
                        }
                        if blockedByEventAfter {
                            self.playing = false
                        }
                        self.cond.unlock()

                        if stillValid {
                            // 含待批历史事件的触发帧强制走可靠 TCP MUX 直送，杜绝任何 UDP 丢包或超时等待！
                            let sentUDP = !blockedByEventAfter && enableUDPPush && useBinary && udpGateway.trySend(tag: tag, compressedBody: compressed)
                            if sentUDP {
                                self.cond.lock()
                                self.pushedUDPCount += 1
                                self.cond.unlock()
                            } else {
                                clientLock.lock()
                                let direct = activeDirect
                                clientLock.unlock()
                                if let direct, direct.isMux {
                                    let frameType = useBinary ? EngineWire.muxBinaryPush : EngineWire.muxPush
                                    if !direct.sendMux(type: frameType, id: tag, body: compressed) {
                                        self.stopForIdle()
                                    }
                                } else if !disableRelay {
                                    relayPusher.enqueue(seq: tag, body: compressed)
                                }
                            }
                        }
                    } else {
                        self.cond.lock()
                        if (self.playing || blockedByEventAfter) && self.streamEpoch == epoch { self.bufferedFrame = rawData }
                        if blockedByEventAfter { self.playing = false }
                        self.cond.unlock()
                    }
                } else if blockedByEventAfter {
                    self.cond.lock()
                    self.playing = false
                    self.cond.unlock()
                }

                // 精确按目标周期与 16 Mbps 满速整形等待（可被新指令或暂停瞬间打断，0ms 浪费）
                let elapsed = Date().timeIntervalSince(tickStart)
                let remain = doPush ? (max(period, wireSec * 1.05) - elapsed) : 0.010
                if remain > 0.002 {
                    self.cond.lock()
                    if self.playing && self.streamEpoch == epoch {
                        self.cond.wait(until: Date().addingTimeInterval(remain))
                    }
                    self.cond.unlock()
                }
            }
        }
    }
}

let streamer = SimStreamer()

/// 启动目录预热：优先从 `--catalog-dir`、`/app/catalogs.json` 或磁盘 `catalogs.json` 缓存预加载全套目录，
/// 令重连客户端立即跳过 2 MB 目录上传直接秒连开推！
func preloadBootCatalogs() {
    var candidatePayloads: [(label: String, data: Data)] = []

    if let dir = catalogDirArg, !dir.isEmpty {
        let base = URL(fileURLWithPath: dir, isDirectory: true)
        let bundled = base.appendingPathComponent("catalogs.json")
        if let raw = try? Data(contentsOf: bundled), !raw.isEmpty {
            candidatePayloads.append((bundled.path, raw))
        }
        let tURL = base.appendingPathComponent("traits.json")
        let nURL = base.appendingPathComponent("noble-cultures.json")
        let cURL = base.appendingPathComponent("cultures.json")
        let tAlt = base.appendingPathComponent("Catalog/traits.json")
        let nAlt = base.appendingPathComponent("Catalog/noble-cultures.json")
        let cAlt = base.appendingPathComponent("World/cultures.json")
        if let t = (try? Data(contentsOf: tURL)) ?? (try? Data(contentsOf: tAlt)),
           let n = (try? Data(contentsOf: nURL)) ?? (try? Data(contentsOf: nAlt)),
           let c = (try? Data(contentsOf: cURL)) ?? (try? Data(contentsOf: cAlt)),
           let packed = try? JSONSerialization.data(withJSONObject: [
               "traits": t.base64EncodedString(),
               "nobleCultures": n.base64EncodedString(),
               "cultures": c.base64EncodedString()
           ]) {
            candidatePayloads.append((dir, packed))
        }
    }

    let appCatalogs = URL(fileURLWithPath: "/app/catalogs.json")
    if let raw = try? Data(contentsOf: appCatalogs), !raw.isEmpty {
        candidatePayloads.append(("/app/catalogs.json", raw))
    }

    if let cached = try? Data(contentsOf: catalogsCacheURL), !cached.isEmpty {
        candidatePayloads.append((catalogsCacheURL.path, cached))
    }

    for item in candidatePayloads {
        engineLock.lock()
        let catReply = service.handle("catalogs", [:], payload: item.data)
        engineLock.unlock()
        if catReply.ok {
            streamer.setCatalogsLoaded(true)
            print("（\(serverVersionTag) 启动预热）已从 \(item.label) 预载目录，客户端重连免传 2MB 目录")
            return
        }
    }
}

/// 启动预载 1:10m Natural Earth 离线真实历史地理图集（`LGJ_ATLAS_DIR` / `/app/HistoricalAtlas` / 程序同级目录）。
func preloadBootAtlas() {
    var candidates: [URL] = []
    if let envDir = env["LGJ_ATLAS_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines), !envDir.isEmpty {
        candidates.append(URL(fileURLWithPath: envDir, isDirectory: true))
    }
    candidates.append(URL(fileURLWithPath: "/app/HistoricalAtlas", isDirectory: true))
    candidates.append(serverDir.appendingPathComponent("HistoricalAtlas", isDirectory: true))
    candidates.append(saveDirURL.appendingPathComponent("HistoricalAtlas", isDirectory: true))
    let fm = FileManager.default
    for dir in candidates {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue {
            HistoricalBasemaps.loadAtlasDirectory(dir)
            if HistoricalBasemaps.hasBakedAtlas() || !HistoricalBasemaps.globalCities().isEmpty {
                print("（\(serverVersionTag) 地理图集预热）已从 \(dir.path) 载入真实历史地理底图与 \(HistoricalBasemaps.globalCities().count) 座城市志")
                return
            }
        }
    }
}
preloadBootCatalogs()
preloadBootAtlas()

// v15.0.0：内置真实存档压测模式（`--bench <save.lgj> [days]`），输出逐阶段 Profile 热点与精确 ms/日，零侵入正式监听！
if let benchIdx = cliArgs.firstIndex(of: "--bench"), benchIdx + 1 < cliArgs.count {
    let savePath = cliArgs[benchIdx + 1]
    let benchDays = (benchIdx + 2 < cliArgs.count ? Int(cliArgs[benchIdx + 2]) : nil) ?? 30
    Profile.enabled = (env["LGJ_PROFILE"] == "1")
    Profile.reset()
    let tOpen0 = Date()
    guard let raw = try? Data(contentsOf: URL(fileURLWithPath: savePath)) else {
        print("BENCH_ERR: cannot read \(savePath)")
        exit(1)
    }
    let openReply = service.handle("open", [:], payload: raw)
    let openMs = Date().timeIntervalSince(tOpen0) * 1000.0
    guard openReply.ok, let eng = service.engine else {
        print("BENCH_ERR: open failed: \(openReply.reason)")
        exit(1)
    }
    eng.enableAppRules()
    let provs = eng.run.world.provinces.length
    let armies0 = eng.run.world.armies.asArray.filter { $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }.count
    // Warm up 2 days
    _ = service.handle("stepBinary", ["days": 2, "fleetDelta": true], payload: nil)
    Profile.reset()
    let t0 = Date()
    var totalWireBytes = 0
    for _ in 0..<benchDays {
        let rep = service.handle("stepBinary", ["days": 1, "fleetDelta": true], payload: nil)
        if let d = rep.data { totalWireBytes += WireCodec.compress(d).count }
    }
    let simMs = Date().timeIntervalSince(t0) * 1000.0
    let armies1 = eng.run.world.armies.asArray.filter { $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }.count
    print(String(format: "BENCH_OK: version=%@ file=%@ sizeMB=%.2f openMs=%.1f provinces=%d armies=%d->%d days=%d totalMs=%.1f msPerDay=%.2f avgLZ4KB=%.2f",
                 serverVersionTag, URL(fileURLWithPath: savePath).lastPathComponent, Double(raw.count) / 1_048_576.0, openMs, provs, armies0, armies1, benchDays, simMs, simMs / Double(max(1, benchDays)), Double(totalWireBytes) / Double(max(1, benchDays)) / 1024.0))
    print("PROFILE_TOP:")
    print(Profile.report.split(separator: "\n").prefix(20).joined(separator: "\n"))
    exit(0)
}

streamer.start()
if !disableRelay {
    relayPusher.start { streamer.stopForIdle() }
}

func serve(_ call: String, _ args: [String: Any], _ payload: Data?) -> EngineService.Reply {
    if call == "health" {
        let t = streamer.telemetry()
        clientLock.lock()
        let hasClient = (activeDirect != nil && !(activeDirect?.isClosed ?? true))
        clientLock.unlock()
        var r = EngineService.Reply(ok: true, reason: EngineWire.greeting)
        r.text = "online|playing=\(t.playing ? 1 : 0)|stepMs=\(t.stepMs)|provinces=\(t.provinces)|clients=\(hasClient ? 1 : 0)"
        return r
    }
    if call == "ping" {
        // 零锁响应：绝不等待 engineLock，真实反映纯网络 RTT（25–40 ms）！
        let t = streamer.telemetry()
        let v = (args["v"] as? NSNumber)?.intValue ?? (args["v"] as? Int) ?? 0
        var r = EngineService.Reply(ok: true, reason: EngineWire.greeting)
        if v >= 6 {
            let cat = t.hasCatalogs ? 1 : 0
            r.text = t.open ? "day:\(t.day)|wid:\(t.worldId)|cat:\(cat)" : "idle|cat:\(cat)"
        } else {
            r.text = t.open ? "day:\(t.day)" : "idle"
        }
        return r
    }
    if call == "worldInfo" {
        let t = streamer.telemetry()
        var r = EngineService.Reply(ok: true, reason: EngineWire.greeting)
        r.text = "\(t.worldId)|\(t.day)|\(t.hasCatalogs ? 1 : 0)"
        return r
    }
    if call == "isOpen" {
        let t = streamer.telemetry()
        return EngineService.Reply(ok: t.open)
    }
    if call == "hasStatics" {
        // 0 锁瞬查：绝不等待 engineLock，客户端建连前 14ms 内确认是否命中云服静态几何缓存
        let h = (args["hash"] as? String) ?? ""
        let hit = staticsCache.has(hash: h)
        return EngineService.Reply(ok: hit, reason: hit ? "hit" : "miss")
    }
    streamer.touch()
    if call == "streamConfig" {
        let on = (args["playing"] as? NSNumber)?.boolValue ?? (args["playing"] as? Bool) ?? false
        let days = (args["days"] as? NSNumber)?.intValue ?? (args["days"] as? Int) ?? 1
        let intervalMs = (args["intervalMs"] as? NSNumber)?.intValue ?? (args["intervalMs"] as? Int) ?? 80
        let epoch = (args["epoch"] as? NSNumber)?.intValue ?? (args["epoch"] as? Int)
        let push = (args["push"] as? NSNumber)?.boolValue ?? (args["push"] as? Bool) ?? false
        let window = (args["window"] as? NSNumber)?.boolValue ?? (args["window"] as? Bool) ?? false
        let binary = (args["binary"] as? NSNumber)?.boolValue ?? (args["binary"] as? Bool) ?? false
        let fleetDelta = (args["fleetDelta"] as? NSNumber)?.boolValue ?? (args["fleetDelta"] as? Bool) ?? false
        streamer.configure(playing: on, days: days, intervalMs: intervalMs, epoch: epoch, push: push, window: window, binary: binary, fleetDelta: fleetDelta)
        return EngineService.Reply(ok: true, reason: "stream:\(on ? days : 0):\(binary ? "bin" : (push ? "push" : "pull"))")
    }
    if call == "pullLatest" {
        let days = (args["days"] as? NSNumber)?.intValue ?? (args["days"] as? Int) ?? 2
        let slim = (args["slim"] as? NSNumber)?.boolValue ?? (args["slim"] as? Bool) ?? false
        return streamer.pull(fallbackDays: days, slim: slim)
    }
    if call == "park" {
        streamer.park()
        acquireEngineForRPC(); defer { engineLock.unlock() }
        return service.handle("park", args, payload: nil)
    }
    if call == "enableMux" {
        var r = EngineService.Reply(ok: true, reason: "mux-v21")
        var meta = ["eng:\(serverEngineBuild)"]
        if enableUDPPush {
            let tok = udpGateway.issueToken()
            let uPort = udpGateway.boundPort
            if uPort > 0 { meta.insert(contentsOf: ["udp:\(uPort)", "tok:\(tok)"], at: 0) }
        }
        r.text = meta.joined(separator: "|")
        return r
    }
    // v38.0.4 多房间隔离路由：若客户端显式携带非默认 `sessionId`，路由至独立隔离 `EngineService` 与房间锁，互不顶掉全局世界！
    if let sid = (args["sessionId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
       !sid.isEmpty, sid != "default" {
        let room = sessionRegistry.room(for: sid)
        room.lock.lock()
        defer { room.lock.unlock() }
        if call == "syncCommands", let raw = payload {
            let batch = CommandSyncJournal.decodeBatch(raw)
            var applied = 0
            for item in batch {
                if let d = item.argsJSON.data(using: .utf8),
                   let a = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                    let rep = room.service.handle(item.call, a, payload: nil)
                    if rep.ok { applied += 1 }
                }
            }
            var reply = room.service.handle("state", ["binary": true], payload: nil)
            reply.text = "synced:\(applied)"
            return reply
        }
        let reply = room.service.handle(call, args, payload: payload)
        if call == "open" && reply.ok {
            room.worldId = room.service.currentWorldId
        }
        return reply
    }
    if call == "syncCommands", let raw = payload {
        streamer.invalidatePending()
        acquireEngineForRPC()
        defer { engineLock.unlock() }
        let batch = CommandSyncJournal.decodeBatch(raw)
        var applied = 0
        for item in batch {
            if let d = item.argsJSON.data(using: .utf8),
               let a = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                let rep = service.handle(item.call, a, payload: nil)
                if rep.ok { applied += 1 }
            }
        }
        snapshotVault.invalidate()
        var reply = service.handle("state", ["binary": true], payload: nil)
        reply.text = "synced:\(applied)"
        return reply
    }
    if call == "resumeWorld" {
        let reqWorldId = (args["worldId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let clientDay = (args["day"] as? NSNumber)?.intValue ?? (args["day"] as? Int) ?? 0
        guard !reqWorldId.isEmpty else { return EngineService.Reply(ok: false, reason: "miss") }
        streamer.invalidatePending()
        acquireEngineForRPC()
        defer { engineLock.unlock() }
        // v14.0.0：云端权威时间线保护！只要云服进度 ≥ 客户端天数 - 30（含云服超前任意天数！）或相差 ≤ 240 日即刻 0 MB 热续连，
        // 彻底根除旧版 abs > 120 拒绝续连后被手机旧档倒灌覆写导致时间倒退的恶性矛盾！
        if service.engine != nil, service.currentWorldId == reqWorldId, (service.currentDay >= clientDay - 30 || abs(service.currentDay - clientDay) <= 240) {
            let reply = service.handle("resume", ["binary": (args["binary"] as? NSNumber)?.boolValue ?? (args["binary"] as? Bool) ?? false], payload: nil)
            let pCount = service.engine?.run.world.provinces.length ?? 0
            let curDay = service.currentDay
            streamer.setWorldMeta(open: true, provinces: pCount, day: curDay, worldId: reqWorldId)
            snapshotVault.invalidate()
            print("（v20 秒级热续连）命中内存权威世界 \(sanitizeWorldId(reqWorldId).prefix(12))（云第 \(curDay) 日 / 端第 \(clientDay) 日），0 MB 上传恢复")
            return reply
        }
        // 2) 本地 SSD 磁盘秒载（复用 RAM 已解码静态几何，~150ms，0 MB 上传恢复）
        if let wURL = worldSaveURL(for: reqWorldId),
           FileManager.default.fileExists(atPath: wURL.path),
           let diskData = try? Data(contentsOf: wURL), !diskData.isEmpty {
            guard service.catalogsLoaded else {
                return EngineService.Reply(ok: false, reason: "need_catalogs")
            }
            if let candidate = try? NativeEngine(
                world: diskData,
                staticsResolver: { staticsCache.get(hash: $0) },
                decodedStaticsResolver: { staticsCache.getDecoded(hash: $0) },
                onStaticsParsed: { staticsCache.putDecoded(hash: $0, decoded: $1) }
            ) {
                let candDay = candidate.run.world.day.asInt
                let candWid: String = {
                    if let s = candidate.run.world.custom.id.optionalString, !s.isEmpty { return s }
                    if let s = candidate.run.id.optionalString, !s.isEmpty { return s }
                    if let s = candidate.run.world.id.optionalString, !s.isEmpty { return s }
                    if let s = candidate.run.world.custom.seed.optionalString, !s.isEmpty { return s }
                    return ""
                }()
                if (candWid.isEmpty || candWid == reqWorldId) && (candDay >= clientDay - 30 || abs(candDay - clientDay) <= 240) {
                    _ = service.adopt(candidate)
                    candidate.enableAppRules()
                    let reply = service.handle("resume", ["binary": (args["binary"] as? NSNumber)?.boolValue ?? (args["binary"] as? Bool) ?? false], payload: nil)
                    let pCount = candidate.run.world.provinces.length
                    let curDay = service.currentDay
                    streamer.setWorldMeta(open: true, provinces: pCount, day: curDay, worldId: reqWorldId)
                    snapshotVault.invalidate()
                    print("（v20 秒级热续连）从本地磁盘秒载权威世界 \(sanitizeWorldId(reqWorldId).prefix(12))（盘第 \(curDay) 日 / 端第 \(clientDay) 日），0 MB 上传恢复")
                    return reply
                }
            }
        }
        return EngineService.Reply(ok: false, reason: "miss")
    }
    let readOnly: Set<String> = [
        "state", "province", "nationInfo", "diplomacyInfo", "tradeInfo",
        "armyRecord", "financeInfo", "regionInfo", "chronicle", "generals", "familyTree",
        "view", "worldSettings", "worldRules", "nationHistory", "nationReigns", "nationBreakdown",
        "provinceBreakdown", "warCompare", "grandInfo", "replayTimeline", "statistics", "route",
        "regime", "posts", "postCandidates", "officeCandidates", "allianceList", "districtList",
        "familyList", "placeNames", "mapExtras", "extraUnits", "unitProfile", "catalogEdits",
        "mapLabels", "throneCandidates", "nationProvinces", "profileReport", "worldInfo",
        "nuclearInfo", "eraMilitaryInfo", "doctrineInfo", "hasStatics", "historicalEventStatuses", "nationalSpirits"
    ]
    let isReadOnly = readOnly.contains(call)
    let vaultKey = isReadOnly ? SnapshotVault.cacheKey(call: call, args: args) : nil
    var lookupRev: UInt64 = 0
    if let vk = vaultKey {
        let hit = snapshotVault.lookup(key: vk)
        lookupRev = hit.revision
        if let cachedReply = hit.reply {
            return cachedReply
        }
    }
    if !isReadOnly {
        streamer.invalidatePending()
    }

    acquireEngineForRPC()
    defer { engineLock.unlock() }
    let reply = service.handle(call, args, payload: payload)
    if !isReadOnly {
        snapshotVault.invalidate()
    } else if let vk = vaultKey, reply.ok {
        snapshotVault.store(key: vk, reply: reply, expectedRevision: lookupRev)
    }
    if call == "catalogs" && reply.ok {
        streamer.setCatalogsLoaded(true)
        if let rawPayload = payload {
            let unpacked = WireCodec.decompressIfNeeded(rawPayload)
            if !unpacked.isEmpty {
                diskSaveQueue.async { writeCatalogsCache(unpacked) }
            }
        }
    } else if call == "open" && reply.ok {
        let pCount = service.engine?.run.world.provinces.length ?? 0
        let curDay = service.currentDay
        let wid = service.currentWorldId
        streamer.setWorldMeta(open: true, provinces: pCount, day: curDay, worldId: wid)
        // v14.0.0：直接异步落盘已压缩的 LGC2 入包（0ms 阻塞 open 关键路径！重启后通过 statics-cache 自动还原全图），彻底消除旧版同步 saveForCompute() 的 900ms 延迟！
        if let rawPayload = payload, !rawPayload.isEmpty {
            let unpackedHeader = WireCodec.isCompressed(rawPayload) ? nil : rawPayload
            if let direct = unpackedHeader, NativeEngine.isCompactComputeFormat(direct) {
                diskSaveQueue.async { writeWorldSnapshot(direct, worldId: wid) }
            } else {
                let rawCopy = rawPayload
                diskSaveQueue.async {
                    let unpacked = WireCodec.decompressIfNeeded(rawCopy)
                    if !unpacked.isEmpty { writeWorldSnapshot(unpacked, worldId: wid) }
                }
            }
        }
    } else if call == "close" {
        streamer.setWorldMeta(open: false, provinces: 0, day: 0, worldId: "")
    }
    return reply
}

// MARK: - 云端中转工作线程（双路热连接接指令 + 单向推流通道发状态）

let relayBases = [
    "https://claude-native-map.lieguoji-web.pages.dev/api/relay",
    "https://lieguoji-web.pages.dev/api/relay"
]

let relaySession: URLSession = {
    let cfg = URLSessionConfiguration.default
    cfg.httpMaximumConnectionsPerHost = 6
    cfg.timeoutIntervalForRequest = 60
    cfg.timeoutIntervalForResource = 180
    return URLSession(configuration: cfg)
}()

typealias HTTPResult = (status: Int, body: Data, response: HTTPURLResponse?)
func http(_ request: URLRequest) -> HTTPResult? {
    let done = DispatchSemaphore(value: 0)
    var out: (Int, Data, HTTPURLResponse?)?
    relaySession.dataTask(with: request) { data, response, _ in
        if let h = response as? HTTPURLResponse { out = (h.statusCode, data ?? Data(), h) }
        done.signal()
    }.resume()
    done.wait()
    return out
}

let announceLock = NSLock()
var relayOnlineAnnounced = false
var relayClientSupportsLZ4 = false

func relayWorker(workerId: Int, code: String) {
    var base: String?
    var announcedOffline = false
    var carried: HTTPResult?
    while true {
        if base == nil {
            for b in relayBases {
                guard let probeURL = URL(string: b + "/room/\(code)/ping") else { continue }
                var probe = URLRequest(url: probeURL)
                probe.timeoutInterval = 12
                if let r = http(probe), r.status == 200, (try? JSONSerialization.jsonObject(with: r.body)) is [String: Any] {
                    base = b
                    relayBaseLock.lock(); activeRelayBase = b; relayBaseLock.unlock()
                    break
                }
            }
            if base == nil {
                if workerId == 1 && !announcedOffline {
                    print("暂时连不上云端中转（稍后自动重试）；同一 Wi-Fi 下仍可毫秒级局域网直连。")
                    announcedOffline = true
                }
                Thread.sleep(forTimeInterval: 6)
                continue
            }
            announceLock.lock()
            if !relayOnlineAnnounced {
                print("已连上列国纪云端高速推流网关（v6 双向压缩 + 双通道待命）：外出 4G/5G 也可自动连入。")
                relayOnlineAnnounced = true
            }
            announceLock.unlock()
            announcedOffline = false
        }

        let r: HTTPResult
        if let ready = carried {
            r = ready; carried = nil
        } else {
            let lan = localAddresses().map { "\($0):\(port)" }.joined(separator: ",")
            var qs = "v=6"
            if !lan.isEmpty { qs += "&lan=" + lan }
            guard let activeBase = base, let pollURL = URL(string: activeBase + "/room/\(code)/next?" + qs) else {
                base = nil
                Thread.sleep(forTimeInterval: 2)
                continue
            }
            var poll = URLRequest(url: pollURL)
            poll.timeoutInterval = 40
            guard let polled = http(poll) else {
                base = nil
                Thread.sleep(forTimeInterval: 2)
                continue
            }
            r = polled
        }
        if r.status == 204 { continue }
        guard r.status == 200, r.body.count >= 8,
              let id = r.response?.value(forHTTPHeaderField: "x-request-id") else {
            Thread.sleep(forTimeInterval: 1)
            continue
        }
        let h = EngineWire.readU32(r.body, at: 0)
        guard h >= 0, h < 16 << 20, r.body.count >= 8 + h else { continue }
        let header = r.body.subdata(in: 4..<4 + h)
        let pl = EngineWire.readU32(r.body, at: 4 + h)
        guard pl >= 0, pl < 256 << 20, r.body.count - 8 - h >= pl else { continue }
        let payload = pl > 0 ? r.body.subdata(in: 8 + h..<8 + h + pl) : Data()
        let o = (try? JSONSerialization.jsonObject(with: header)) as? [String: Any] ?? [:]
        let call = o["call"] as? String ?? "", args = o["args"] as? [String: Any] ?? [:]
        if call == "ping" {
            let v = (args["v"] as? NSNumber)?.intValue ?? (args["v"] as? Int) ?? 0
            announceLock.lock(); relayClientSupportsLZ4 = (v >= 6); announceLock.unlock()
        }
        let reply = serve(call, args, payload.isEmpty ? nil : payload)
        if call == "open" { print(reply.ok ? "（云端推流）世界已载入，开始高速推演" : "（云端推流）世界载入失败：\(reply.reason)") }
        if call == "park" { print("（云端推流）手机已切入后台，世界热保留在服务器内存并已自动落盘") }

        announceLock.lock(); let useLZ4 = relayClientSupportsLZ4; announceLock.unlock()
        let lan = localAddresses().map { "\($0):\(port)" }.joined(separator: ",")
        guard let activeBase = base else { continue }
        var postURLString = activeBase + "/room/\(code)/reply/\(id)?next=1&v=6"
        if !lan.isEmpty { postURLString += "&lan=" + lan }
        guard let postURL = URL(string: postURLString) else { continue }
        var post = URLRequest(url: postURL)
        post.httpMethod = "POST"
        post.httpBody = EngineWire.reply(reply, compress: useLZ4)
        post.timeoutInterval = 90
        post.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
        if let answer = http(post), answer.status == 200 { carried = answer }
    }
}

/// 开机自动运行 (Windows): 在启动文件夹写入最小化自启脚本（无头/测试模式自动跳过）。
func installStartup() {
    if disableStartup { return }
    #if os(Windows)
    guard let appData = ProcessInfo.processInfo.environment["APPDATA"] else { return }
    let dir = URL(fileURLWithPath: appData).appendingPathComponent("Microsoft/Windows/Start Menu/Programs/Startup")
    let script = dir.appendingPathComponent("lieguoji-server.cmd")
    var exe = CommandLine.arguments[0].replacingOccurrences(of: "/", with: "\\")
    if !exe.contains(":") { exe = FileManager.default.currentDirectoryPath.replacingOccurrences(of: "/", with: "\\") + "\\" + exe }
    let text = "@echo off\r\nstart \"\" /min \"\(exe)\"\r\n"
    if (try? String(contentsOf: script, encoding: .utf8)) == text { print("已设为开机自动运行。"); return }
    do {
        try text.write(to: script, atomically: true, encoding: .utf8)
        print("已设为开机自动运行（以后电脑开机即在后台待命；不需要时删除启动文件夹里的 lieguoji-server.cmd）。")
    } catch { print("未能设置开机自动运行：\(error.localizedDescription)") }
    #endif
}

if !disableRelay {
    Thread.detachNewThread { relayWorker(workerId: 1, code: code) }
    Thread.detachNewThread { Thread.sleep(forTimeInterval: 0.35); relayWorker(workerId: 2, code: code) }
}

// MARK: - 局域网 UDP 自动发现信标（端口 port + 1，同一 Wi-Fi 下 10ms 零配置秒连）

func startUDPDiscovery(tcpPort: UInt16, roomCode: String) {
    let udpPort: UInt16 = tcpPort < 65535 ? tcpPort + 1 : 8766
    Thread.detachNewThread {
        #if os(Windows)
        let sock = socket(AF_INET, Int32(SOCK_DGRAM), Int32(IPPROTO_UDP.rawValue))
        #elseif canImport(Glibc)
        let sock = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #else
        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        #endif
        guard sock != invalidSocket else { return }
        var one: Int32 = 1
        #if os(Windows)
        withUnsafePointer(to: &one) {
            $0.withMemoryRebound(to: CChar.self, capacity: 4) { ptr in
                _ = setsockopt(sock, Int32(SOL_SOCKET), Int32(SO_REUSEADDR), ptr, 4)
            }
        }
        #else
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif

        var addr = sockaddr_in()
        #if os(Windows)
        addr.sin_family = ADDRESS_FAMILY(AF_INET)
        addr.sin_addr.S_un.S_addr = 0
        let addrLen = Int32(MemoryLayout<sockaddr_in>.size)
        #else
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = 0
        let addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        #endif
        addr.sin_port = udpPort.bigEndian
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(sock, $0, addrLen) }
        }
        guard ok == 0 else { closeSocket(sock); return }

        let replyBytes = Array("LGJ_HERE:\(roomCode):\(tcpPort):v6".utf8)
        var buf = [UInt8](repeating: 0, count: 256)
        while true {
            var from = sockaddr_in()
            #if os(Windows)
            var fromLen = Int32(MemoryLayout<sockaddr_in>.size)
            let got: Int = buf.withUnsafeMutableBytes { raw in
                guard let p = raw.baseAddress?.assumingMemoryBound(to: CChar.self) else { return -1 }
                return withUnsafeMutablePointer(to: &from) { fp in
                    fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        Int(recvfrom(sock, p, Int32(raw.count), 0, sa, &fromLen))
                    }
                }
            }
            #else
            var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let got: Int = buf.withUnsafeMutableBytes { raw in
                guard let p = raw.baseAddress else { return -1 }
                return withUnsafeMutablePointer(to: &from) { fp in
                    fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        Int(recvfrom(sock, p, raw.count, 0, sa, &fromLen))
                    }
                }
            }
            #endif
            if got <= 0 {
                if got < 0 { Thread.sleep(forTimeInterval: 0.05) }
                continue
            }
            let msg = String(decoding: buf.prefix(got), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if msg == "LGJ_DISCOVER" || msg == "LGJ_DISCOVER:\(roomCode)" || msg == "LGJ_DISCOVER:*" {
                replyBytes.withUnsafeBytes { raw in
                    guard let p = raw.baseAddress else { return }
                    withUnsafePointer(to: &from) { fp in
                        fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                            #if os(Windows)
                            _ = sendto(sock, p.assumingMemoryBound(to: CChar.self), Int32(raw.count), 0, sa, fromLen)
                            #else
                            _ = sendto(sock, p, raw.count, 0, sa, fromLen)
                            #endif
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 直连 TCP（支持局域网与公网专属云服务器，多路复用主动推流 + TCP_NODELAY + SO_KEEPALIVE）

func setSocketTimeouts(_ s: Socket, seconds: Int) {
    let sec = max(2, seconds)
    #if os(Windows)
    var timeoutMs: DWORD = DWORD(sec * 1000)
    withUnsafePointer(to: &timeoutMs) {
        $0.withMemoryRebound(to: CChar.self, capacity: 4) { ptr in
            _ = setsockopt(s, Int32(SOL_SOCKET), Int32(SO_RCVTIMEO), ptr, 4)
            _ = setsockopt(s, Int32(SOL_SOCKET), Int32(SO_SNDTIMEO), ptr, 4)
        }
    }
    #else
    var tv = timeval(tv_sec: sec, tv_usec: 0)
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    #endif
}

func tuneClientSocket(_ s: Socket, handshakeOnly: Bool = true) {
    var one: Int32 = 1
    var sockBuf: Int32 = 131_072
    #if os(Windows)
    withUnsafePointer(to: &one) {
        $0.withMemoryRebound(to: CChar.self, capacity: 4) { ptr in
            _ = setsockopt(s, Int32(IPPROTO_TCP.rawValue), Int32(TCP_NODELAY), ptr, 4)
            _ = setsockopt(s, Int32(SOL_SOCKET), Int32(SO_KEEPALIVE), ptr, 4)
        }
    }
    withUnsafePointer(to: &sockBuf) {
        $0.withMemoryRebound(to: CChar.self, capacity: 4) { ptr in
            _ = setsockopt(s, Int32(SOL_SOCKET), Int32(SO_SNDBUF), ptr, 4)
            _ = setsockopt(s, Int32(SOL_SOCKET), Int32(SO_RCVBUF), ptr, 4)
        }
    }
    #elseif canImport(Glibc)
    var keepIdle: Int32 = 15
    var keepIntvl: Int32 = 5
    var keepCnt: Int32 = 3
    setsockopt(s, Int32(IPPROTO_TCP), TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, Int32(IPPROTO_TCP), TCP_QUICKACK, &one, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, SOL_SOCKET, SO_KEEPALIVE, &one, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, Int32(IPPROTO_TCP), TCP_KEEPIDLE, &keepIdle, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, Int32(IPPROTO_TCP), TCP_KEEPINTVL, &keepIntvl, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, Int32(IPPROTO_TCP), TCP_KEEPCNT, &keepCnt, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, SOL_SOCKET, SO_SNDBUF, &sockBuf, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, SOL_SOCKET, SO_RCVBUF, &sockBuf, socklen_t(MemoryLayout<Int32>.size))
    #else
    setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, SOL_SOCKET, SO_KEEPALIVE, &one, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, SOL_SOCKET, SO_SNDBUF, &sockBuf, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(s, SOL_SOCKET, SO_RCVBUF, &sockBuf, socklen_t(MemoryLayout<Int32>.size))
    #endif
    setSocketTimeouts(s, seconds: handshakeOnly ? 8 : 180)
}

func localAddresses() -> [String] {
    var name = [CChar](repeating: 0, count: 256)
    #if os(Windows)
    guard gethostname(&name, Int32(name.count)) == 0 else { return [] }
    #else
    guard gethostname(&name, name.count) == 0 else { return [] }
    #endif
    var hints = addrinfo(); hints.ai_family = AF_INET
    #if os(Windows)
    hints.ai_socktype = Int32(SOCK_STREAM)
    #elseif canImport(Glibc)
    hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
    #else
    hints.ai_socktype = SOCK_STREAM
    #endif
    var result: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(name, nil, &hints, &result) == 0 else { return [] }
    defer { freeaddrinfo(result) }
    var list = [String](), p = result
    while let info = p {
        if let addr = info.pointee.ai_addr {
            var host = [CChar](repeating: 0, count: 64)
            #if os(Windows)
            let len = Int32(info.pointee.ai_addrlen)
            #else
            let len = socklen_t(info.pointee.ai_addrlen)
            #endif
            if getnameinfo(addr, len, &host, 64, nil, 0, Int32(NI_NUMERICHOST)) == 0 {
                let s = String(cString: host)
                if !list.contains(s) && !s.hasPrefix("127.") && !s.hasPrefix("169.254.") { list.append(s) }
            }
        }
        p = info.pointee.ai_next
    }
    return list
}

func createTCPListener(on listenPort: UInt16) -> Socket? {
    #if os(Windows)
    let sock = socket(AF_INET, Int32(SOCK_STREAM), Int32(IPPROTO_TCP.rawValue))
    #elseif canImport(Glibc)
    let sock = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
    #else
    let sock = socket(AF_INET, SOCK_STREAM, 0)
    #endif
    guard sock != invalidSocket else { return nil }
    var yes: Int32 = 1
    #if os(Windows)
    withUnsafePointer(to: &yes) {
        $0.withMemoryRebound(to: CChar.self, capacity: 4) { ptr in
            _ = setsockopt(sock, Int32(SOL_SOCKET), Int32(SO_REUSEADDR), ptr, 4)
        }
    }
    #else
    setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
    #endif
    var addr = sockaddr_in()
    #if os(Windows)
    addr.sin_family = ADDRESS_FAMILY(AF_INET)
    let addrLen = Int32(MemoryLayout<sockaddr_in>.size)
    addr.sin_addr.S_un.S_addr = 0
    #else
    addr.sin_family = sa_family_t(AF_INET)
    let addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
    addr.sin_addr.s_addr = 0
    #endif
    addr.sin_port = listenPort.bigEndian
    let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(sock, $0, addrLen) } }
    guard ok == 0 && listen(sock, 32) == 0 else {
        closeSocket(sock)
        return nil
    }
    return sock
}

guard let listener = createTCPListener(on: port) else {
    print("直连端口 \(port) 不可用（可在命令后加其他端口号，例如 LieguojiServer 8766）；云端中转不受影响。")
    while true { Thread.sleep(forTimeInterval: 3600) }
}

var extraListeners: [(port: UInt16, sock: Socket)] = []
if let rawExtra = env["LGJ_EXTRA_PORTS"]?.trimmingCharacters(in: .whitespacesAndNewlines), !rawExtra.isEmpty {
    let parsedPorts = rawExtra.split(separator: ",").compactMap { UInt16($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    for ep in parsedPorts where ep != port && ep > 0 && !extraListeners.contains(where: { $0.port == ep }) {
        if let es = createTCPListener(on: ep) {
            extraListeners.append((ep, es))
        } else {
            print("（\(serverVersionTag) 多端口）附加端口 TCP \(ep) 绑定失败（可能被占用或无权限），继续使用主端口 \(port)")
        }
    }
}

startUDPDiscovery(tcpPort: port, roomCode: code)
udpGateway.start(port: udpPushPort)

#if !os(Windows) && canImport(Dispatch)
let shutdownLock = NSLock()
var serverShuttingDown = false
let signalQueue = DispatchQueue(label: "lieguoji.server.signals")
var signalSources: [DispatchSourceSignal] = []

func installShutdownSignals() {
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)
    let handleShutdown: (String) -> Void = { name in
        shutdownLock.lock()
        let already = serverShuttingDown
        serverShuttingDown = true
        shutdownLock.unlock()
        if already { return }
        print("收到 \(name)，正在安全暂停推演并同步落盘热备…")
        streamer.park(syncDisk: true)
        clientLock.lock()
        let cur = activeDirect
        activeDirect = nil
        clientLock.unlock()
        cur?.markClosed()
        closeSocket(listener)
        for item in extraListeners { closeSocket(item.sock) }
        print("世界已安全落盘，服务器退出。")
        fflush(stdout)
        exit(0)
    }
    for (sig, name) in [(SIGTERM, "SIGTERM"), (SIGINT, "SIGINT")] {
        let src = DispatchSource.makeSignalSource(signal: sig, queue: signalQueue)
        src.setEventHandler { handleShutdown(name) }
        src.resume()
        signalSources.append(src)
    }
}
installShutdownSignals()
#endif

let allListeningPorts = ([port] + extraListeners.map(\.port)).map(String.init).joined(separator: " / ")
print("列国纪在线计算服务器 v20（\(serverVersionTag) · LGC2 全二进制极速载入 + statics-cache 免传静态图 + LGB3 零 JSON 全二进制与无锁 SnapshotVault + 3Mbps 防拥塞整形 \(Int(configuredMaxBytesPerSec / 125))kbps + 逐包 TCP_QUICKACK）已启动")
print("配对码：\(code)\(disableRelay ? "（纯直连专属云服模式）" : "")")
print("手机打开游戏即自动接入；支持多端口 443/8765/8443 + UDP \(udpGateway.boundPort) 零队头阻塞专线，切后台再返回秒级无感重连。")
installStartup()
print("直连监听端口：TCP \(allListeningPorts) · UDP 推流 \(udpGateway.boundPort) · 局域网发现 UDP \(port < 65535 ? port + 1 : 8766)")
let addresses = localAddresses()
if addresses.isEmpty {
    print("本机地址：可用 ipconfig / hostname -I 查看 IP，端口 \(port)")
} else {
    print("局域网直连地址：" + addresses.map { "\($0):\(port)" }.joined(separator: "  或  "))
}
print("首次运行若弹出防火墙提示，请允许专用网络访问。按 Ctrl+C 退出。")

func parseRequestBody(_ body: Data) -> (call: String, args: [String: Any], payload: Data?)? {
    guard body.count >= 8 else { return nil }
    let h = EngineWire.readU32(body, at: 0)
    guard h >= 0, h < 16 << 20, body.count >= 8 + h else { return nil }
    let header = body.subdata(in: 4..<4 + h)
    let pl = EngineWire.readU32(body, at: 4 + h)
    guard pl >= 0, pl < 256 << 20, body.count - 8 - h >= pl else { return nil }
    let payload = pl > 0 ? body.subdata(in: 8 + h..<8 + h + pl) : Data()
    let o = (try? JSONSerialization.jsonObject(with: header)) as? [String: Any] ?? [:]
    let call = o["call"] as? String ?? ""
    let args = o["args"] as? [String: Any] ?? [:]
    return (call, args, payload.isEmpty ? nil : payload)
}

func promoteToActiveDirect(_ conn: DirectClient) {
    clientLock.lock()
    if activeDirect === conn {
        clientLock.unlock()
        return
    }
    let prev = activeDirect
    activeDirect = conn
    clientLock.unlock()
    if let prev, prev !== conn {
        prev.markClosed()
    }
}

final class MuxRPCStats: @unchecked Sendable {
    var calls = 0
    var started = Date()
}

let connCountLock = NSLock()
var activeConnThreads = 0
let maxConcurrentConnThreads = 32

func handleLANClient(_ conn: DirectClient) {
    defer {
        conn.closeDescriptor()
        connCountLock.lock()
        activeConnThreads = max(0, activeConnThreads - 1)
        connCountLock.unlock()
    }
    let client = conn.socket
    tuneClientSocket(client, handshakeOnly: true)
    var promoted = false

    // 阶段一：经典 EngineWire 握手（8s 握手超时防 443 扫描占线程；只有合法 enableMux 或真实业务请求成功时才接管活跃连接）
    while !conn.mux,
          let headerLength = readU32(client), headerLength > 0, headerLength < 16 << 20,
          let header = receiveExactly(client, headerLength),
          let payloadLength = readU32(client), payloadLength >= 0, payloadLength < 1 << 30,
          let payload = receiveExactly(client, payloadLength) {
        guard let o = (try? JSONSerialization.jsonObject(with: header)) as? [String: Any],
              let call = o["call"] as? String, !call.isEmpty else { break }
        let args = o["args"] as? [String: Any] ?? [:]
        if call == "ping" {
            let v = (args["v"] as? NSNumber)?.intValue ?? (args["v"] as? Int) ?? 0
            if v >= 6 { conn.compress = true }
        }
        let reply = serve(call, args, payload.isEmpty ? nil : payload)
        let isProbeOnly = ((args["probe"] as? NSNumber)?.boolValue ?? (args["probe"] as? Bool) ?? false)
        if !isProbeOnly && call != "health" && call != "ping" && call != "worldInfo" && call != "hasStatics" && reply.ok && !promoted {
            promoted = true
            setSocketTimeouts(client, seconds: 180)
            promoteToActiveDirect(conn)
            print("（直连 TCP）手机已接入 [#\(conn.gen)]")
        }
        if call == "open" {
            print(reply.ok ? "（直连）世界已载入，准备推演" : "（直连）世界载入失败：\(reply.reason)")
        }
        if call == "park" { print("（直连）手机已切入后台，世界热保留在服务器内存") }
        let isMuxUpgrade = (call == "enableMux" && reply.ok)
        if !conn.sendLegacy(EngineWire.reply(reply, compress: conn.compress && !isMuxUpgrade)) { break }
        if isMuxUpgrade {
            conn.onPushDropped = { streamer.requestKeyframe() }
            conn.enableMuxMode()
            conn.startMuxWriter()
            print("（直连 TCP [#\(conn.gen)]）已升级至 v20 非阻塞高优异步写队列 + 无锁双缓冲 + 有序 LGB3 推流模式")
            break
        }
        if call == "health" { break }
    }

    // 阶段二：v20 真·非阻塞全双工多路复用：
    // 读线程 0ms 消化 MUX_ACK / 瞬投高优 MUX_PONG，写线程独立异步发包，绝不互相阻塞！
    if conn.isMux {
        let rpcQueue = DispatchQueue(label: "lieguoji.mux.rpc.\(conn.gen)", qos: .userInitiated)
        let rpcStats = MuxRPCStats()

        while let prefix = receiveExactly(client, 9) {
            let type = prefix[prefix.startIndex]
            let frameId = UInt32(truncatingIfNeeded: EngineWire.readU32(prefix, at: 1))
            let bodyLen = EngineWire.readU32(prefix, at: 5)
            guard bodyLen >= 0, bodyLen < 256 << 20, let body = receiveExactly(client, bodyLen) else { break }

            if type == EngineWire.muxAck {
                streamer.ack(tag: frameId)
                continue
            }
            if type == EngineWire.muxPing {
                streamer.touch()
                if !conn.sendMux(type: EngineWire.muxPong, id: frameId, body: body, highPriority: true) { break }
                continue
            }
            if type == EngineWire.muxRequest {
                let reqFrameId = frameId
                let reqBody = body
                rpcQueue.async {
                    if conn.isClosed { return }
                    guard let req = parseRequestBody(reqBody) else {
                        conn.markClosed()
                        return
                    }
                    let reply = serve(req.call, req.args, req.payload)
                    if req.call == "open" {
                        print(reply.ok ? "（v12 16Mbps 全双工推流）世界已载入，随时高速开推" : "（v12 16Mbps 全双工推流）世界载入失败：\(reply.reason)")
                    }
                    if req.call == "park" { print("（v12 16Mbps 全双工推流）手机已切入后台，世界热保留并已落盘") }
                    rpcStats.calls += 1
                    if Date().timeIntervalSince(rpcStats.started) > 30 {
                        print("（v12 16Mbps 全双工推流）近 30 秒处理 \(rpcStats.calls) 次指令/查询")
                        rpcStats.calls = 0; rpcStats.started = Date()
                    }
                    if !conn.sendMux(type: EngineWire.muxReply, id: reqFrameId, body: EngineWire.reply(reply, compress: true)) {
                        conn.markClosed()
                    }
                }
            }
        }
    }

    // 严格先释放 clientLock 再调用 streamer.stopForIdle()，根除 clientLock <-> SimStreamer.cond 锁序倒置风险。
    clientLock.lock()
    let wasActive = (activeDirect === conn)
    if wasActive {
        activeDirect = nil
    }
    clientLock.unlock()
    if wasActive {
        udpGateway.clearPeer()
        streamer.stopForIdle()
    }
    conn.markClosed()
    if wasActive {
        print("（直连 TCP）连接 [#\(conn.gen)] 已关闭（世界安全保留在内存中，手机返回前台秒级无感重连）")
    }
}

func acceptLoop(on sock: Socket) {
    while true {
        let client = accept(sock, nil, nil)
        if client == invalidSocket {
            #if !os(Windows) && canImport(Dispatch)
            shutdownLock.lock()
            let stopping = serverShuttingDown
            shutdownLock.unlock()
            if stopping { break }
            #endif
            Thread.sleep(forTimeInterval: 0.05)
            continue
        }
        connCountLock.lock()
        let allowed = activeConnThreads < maxConcurrentConnThreads
        if allowed { activeConnThreads += 1 }
        connCountLock.unlock()
        if !allowed {
            closeSocket(client)
            continue
        }
        clientLock.lock()
        clientGeneration &+= 1
        let gen = clientGeneration
        clientLock.unlock()
        let conn = DirectClient(socket: client, gen: gen)
        Thread.detachNewThread { handleLANClient(conn) }
    }
}

for item in extraListeners {
    let extraSock = item.sock
    Thread.detachNewThread { acceptLoop(on: extraSock) }
}
acceptLoop(on: listener)
