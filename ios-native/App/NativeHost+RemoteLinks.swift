import Foundation
import Network
import Darwin
#if canImport(UIKit)
import UIKit
#endif
import LieguojiCore

/// A channel to LieguojiServer: direct full-duplex TCP (LAN / Cloud VPS), persistent WebSocket Push relay, or HTTP/2 fallback.
protocol EngineLink: AnyObject, Sendable {
    func call(_ name: String, _ args: [String: Any], payload: Data?) async throws -> EngineService.Reply
    func cancel()
}

private func decodeWireReply(_ data: Data) throws -> EngineService.Reply {
    guard data.count >= 12 else { throw EngineError.message("服务器返回的数据不完整") }
    let base = data.startIndex
    let h = EngineWire.readU32(data, at: 0)
    guard h >= 0, h < 16 << 20, data.count - 12 >= h else { throw EngineError.message("服务器帧头损坏") }
    let header = data.subdata(in: (base + 4)..<(base + 4 + h))
    let d = EngineWire.readU32(data, at: 4 + h)
    guard d >= 0, d < 256 << 20, data.count - 12 - h >= d else { throw EngineError.message("服务器载荷不完整") }
    let body = data.subdata(in: (base + 8 + h)..<(base + 8 + h + d))
    let m = EngineWire.readU32(data, at: 8 + h + d)
    guard m >= 0, m < 256 << 20, data.count - 12 - h - d >= m else { throw EngineError.message("服务器地图数据不完整") }
    let map = data.subdata(in: (base + 12 + h + d)..<(base + 12 + h + d + m))
    return EngineService.Reply.decode(header: header, data: body, map: map)
}

/// 持久双向 WebSocket 中转通道：支持服务器单向 `MSG_PUSH` (type=3) 推流直达与 LZ4 压缩，12 秒主动心跳保活。
final class RelayWSLink: EngineLink, @unchecked Sendable {
    private let session: URLSession
    private let task: URLSessionWebSocketTask
    private let lock = NSLock()
    private var nextId: UInt32 = 1
    private var pending: [UInt32: CheckedContinuation<Data, Error>] = [:]
    private var closed = false
    private var userCancelled = false
    private var heartbeatTask: Task<Void, Never>?
    var compressUploads = false
    var onPushFrame: (@Sendable (UInt32, Data) -> Void)?
    var onUnexpectedClose: (@Sendable () -> Void)?

    private init(session: URLSession, task: URLSessionWebSocketTask) {
        self.session = session
        self.task = task
        receiveLoop()
        startHeartbeat()
    }

    deinit {
        cancel()
    }

    static func connect(code: String, base: String) async throws -> RelayWSLink {
        let wsBase = base.replacingOccurrences(of: "https://", with: "wss://").replacingOccurrences(of: "http://", with: "ws://")
        guard let url = URL(string: wsBase + "/room/\(code)/ws?role=phone") else {
            throw EngineError.message("无效的中转 WebSocket 地址")
        }
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        cfg.waitsForConnectivity = false
        let session = URLSession(configuration: cfg)
        let wsTask = session.webSocketTask(with: url)
        wsTask.maximumMessageSize = 64 * 1024 * 1024
        wsTask.resume()

        let link = RelayWSLink(session: session, task: wsTask)
        do {
            try await link.verifyHandshake(timeoutSeconds: 3.5)
            return link
        } catch {
            link.cancel()
            throw error
        }
    }

    private func verifyHandshake(timeoutSeconds: Double) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    self.task.sendPing { err in
                        if let err { c.resume(throwing: err) } else { c.resume() }
                    }
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                throw EngineError.message("WebSocket 握手超时")
            }
            _ = try await group.next()
            group.cancelAll()
        }
    }

    private func startHeartbeat() {
        heartbeatTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard let self else { return }
                let isClosed: Bool = { self.lock.lock(); defer { self.lock.unlock() }; return self.closed }()
                if isClosed { return }
                var ping = Data([4])
                var now = UInt64(Date().timeIntervalSince1970 * 1000).bigEndian
                withUnsafeBytes(of: &now) { ping.append(contentsOf: $0) }
                try? await self.task.send(.data(ping))
            }
        }
    }

    private func failAll(_ err: Error) {
        lock.lock()
        if closed { lock.unlock(); return }
        closed = true
        let map = pending
        pending.removeAll()
        let shouldNotify = !userCancelled
        let closeCb = shouldNotify ? onUnexpectedClose : nil
        onUnexpectedClose = nil
        lock.unlock()
        heartbeatTask?.cancel()
        for (_, cont) in map { cont.resume(throwing: err) }
        closeCb?()
    }

    private func receiveLoop() {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let err):
                self.failAll(err)
            case .success(let message):
                if case .data(let raw) = message, raw.count >= 5 {
                    let type = raw[raw.startIndex]
                    if type == 2 { // MSG_REPLY
                        let id = UInt32(truncatingIfNeeded: EngineWire.readU32(raw, at: 1))
                        let payload = raw.subdata(in: (raw.startIndex + 5)..<raw.endIndex)
                        self.lock.lock()
                        let cont = self.pending.removeValue(forKey: id)
                        self.lock.unlock()
                        cont?.resume(returning: payload)
                    } else if type == 3 { // MSG_PUSH (服务器单向主动推流帧)
                        let tag = UInt32(truncatingIfNeeded: EngineWire.readU32(raw, at: 1))
                        let payload = raw.subdata(in: (raw.startIndex + 5)..<raw.endIndex)
                        self.onPushFrame?(tag, payload)
                    }
                }
                self.receiveLoop()
            }
        }
    }

    func fastProbeRTT(timeoutSeconds: Double = 1.2) async -> Int? {
        let isClosed: Bool = { lock.lock(); defer { lock.unlock() }; return closed }()
        guard !isClosed else { return nil }
        let t0 = Date().timeIntervalSinceReferenceDate
        return await withTaskGroup(of: Int?.self) { group in
            group.addTask { [weak self] in
                guard let self else { return nil }
                if let pong = try? await self.call("ping", ["v": 6], payload: nil), pong.ok {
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

    func cancel() {
        lock.lock()
        userCancelled = true
        onUnexpectedClose = nil
        lock.unlock()
        failAll(EngineError.message("WebSocket 连接已关闭"))
        task.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }

    func call(_ name: String, _ args: [String: Any], payload: Data?) async throws -> EngineService.Reply {
        let reqId: UInt32 = {
            lock.lock(); defer { lock.unlock() }
            let v = nextId; nextId &+= 1; if nextId == 0 { nextId = 1 }
            return v
        }()
        var frame = Data([1]) // MSG_REQ
        frame.append(EngineWire.u32(Int(reqId)))
        frame.append(EngineWire.request(name, args, payload: payload, compressPayload: compressUploads))
        let isLarge = (name == "open" || name == "save" || name == "catalogs")
        let timeoutSec: Double = isLarge ? 45.0 : 15.0

        let replyData: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                let watchdog = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.lock.lock()
                    let c = self.pending.removeValue(forKey: reqId)
                    self.lock.unlock()
                    c?.resume(throwing: EngineError.message("云端中转响应超时"))
                }
                lock.lock()
                if closed {
                    lock.unlock()
                    cont.resume(throwing: EngineError.message("与云端通道的连接已断开"))
                    return
                }
                pending[reqId] = cont
                lock.unlock()
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeoutSec, execute: watchdog)

                task.send(.data(frame)) { [weak self] err in
                    if let err, let self {
                        watchdog.cancel()
                        self.lock.lock()
                        let c = self.pending.removeValue(forKey: reqId)
                        self.lock.unlock()
                        c?.resume(throwing: err)
                    }
                }
            }
        } onCancel: { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let c = self.pending.removeValue(forKey: reqId)
            self.lock.unlock()
            c?.resume(throwing: CancellationError())
        }
        return try decodeWireReply(replyData)
    }
}

/// HTTP/2 + gzip fallback relay channel.
final class RelayLink: EngineLink, @unchecked Sendable {
    static let bases = [
        "https://claude-native-map.lieguoji-web.pages.dev/api/relay",
        "https://lieguoji-web.pages.dev/api/relay"
    ]
    /// 共享只读探测专用 URLSession：彻底根除每 10 秒 `RelayLink(code:).status()` 新建且永不释放 URLSession 导致的内存与线程泄漏！
    private static let probeSession: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 20
        c.waitsForConnectivity = false
        c.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: c)
    }()

    static func probeStatus(code: String) async -> (online: Bool, lan: [String], savesCount: Int, activeBase: String)? {
        for b in Self.bases {
            guard let url = URL(string: b + "/room/\(code)/status") else { continue }
            var r = URLRequest(url: url); r.timeoutInterval = 8
            guard let (data, response) = try? await Self.probeSession.data(for: r), (response as? HTTPURLResponse)?.statusCode == 200,
                  let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            return (o["online"] as? Bool == true, o["lan"] as? [String] ?? [], o["savesCount"] as? Int ?? 0, b)
        }
        return nil
    }

    let code: String
    private let lock = NSLock()
    private(set) var activeBase = RelayLink.bases[0]
    private var _session: URLSession?
    private var cancelled = false

    init(code: String) { self.code = code }

    deinit {
        cancel()
    }

    private func activeSession() throws -> URLSession {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw EngineError.message("中转连接已关闭") }
        if let existing = _session { return existing }
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 65; c.timeoutIntervalForResource = 180; c.waitsForConnectivity = false
        c.httpMaximumConnectionsPerHost = 4
        let created = URLSession(configuration: c)
        _session = created
        return created
    }

    func start() async throws {
        var reached = false
        for b in Self.bases {
            guard let url = URL(string: b + "/room/\(code)/status") else { continue }
            var r = URLRequest(url: url); r.timeoutInterval = 10
            guard let (data, response) = try? await Self.probeSession.data(for: r), (response as? HTTPURLResponse)?.statusCode == 200,
                  let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            reached = true
            lock.lock(); activeBase = b; lock.unlock()
            if o["online"] as? Bool == true { return }
        }
        throw EngineError.message(reached ? "电脑不在线：请在电脑上运行「列国纪远程计算」，并核对配对码。" : "连不上中转服务器，请检查网络。")
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let s = _session
        _session = nil
        lock.unlock()
        s?.invalidateAndCancel()
    }

    func status() async -> (online: Bool, lan: [String], savesCount: Int)? {
        guard let res = await Self.probeStatus(code: code) else { return nil }
        lock.lock(); activeBase = res.activeBase; lock.unlock()
        return (res.online, res.lan, res.savesCount)
    }

    func call(_ name: String, _ args: [String: Any], payload: Data?) async throws -> EngineService.Reply {
        let base: String = { lock.lock(); defer { lock.unlock() }; return activeBase }()
        guard let url = URL(string: base + "/room/\(code)/call") else {
            throw EngineError.message("无效的中转服务器地址")
        }
        let session = try activeSession()
        var r = URLRequest(url: url)
        r.httpMethod = "POST"; r.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
        let (data, response) = try await session.upload(for: r, from: EngineWire.request(name, args, payload: payload))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw EngineError.message(String(data: data, encoding: .utf8).flatMap { $0.isEmpty ? nil : $0 } ?? "中转出错（\(status)）") }
        return try decodeWireReply(data)
    }
}

/// 全双工多路复用直连 TCP 通道（局域网 2–6ms / 国内专属云服务器 15–35ms）：
/// v16.0.0 抗弱网/抗抖动重构：
/// - 每次收到任意入站 TCP 字节/推流帧/RPC 回包即刷新 `lastInboundAt`，活跃推流期间免发冗余心跳，彻底根除弱网下自杀式重连循环；
/// - 全量追踪慢 RPC（open/save/catalogs/state/step/resumeWorld/reclimate/replayTimeline），杜绝大回包期间心跳误判；
/// - `viabilityUpdateHandler` 改用 4.5s 静默宽限 + 实时流量核验，抗住 4G/5G 基站切换零掉线！
final class RemoteLink: EngineLink, @unchecked Sendable {
    private let hostString: String
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "lieguoji.remote")
    private let lock = NSLock()
    private var mux = false
    private var closed = false
    private var userCancelled = false
    private var activeLargeRPCs = 0
    private var lastInboundAt: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var nextId: UInt32 = 1
    private var pending: [UInt32: (cont: CheckedContinuation<Data, Error>, watchdog: DispatchWorkItem)] = [:]
    private var heartbeatTask: Task<Void, Never>?
    private var udpConn: NWConnection?
    private var udpKeepaliveTask: Task<Void, Never>?
    var onPushFrame: (@Sendable (UInt32, Data) -> Void)?
    var onRTTMeasured: (@Sendable (Int) -> Void)?
    var onUnexpectedClose: (@Sendable () -> Void)?

    deinit {
        cancel()
    }

    var isMuxActive: Bool {
        lock.lock(); defer { lock.unlock() }
        return mux && !closed
    }

    var isClosed: Bool {
        lock.lock(); defer { lock.unlock() }
        return closed
    }

    private var hasActiveLargeRPC: Bool {
        lock.lock(); defer { lock.unlock() }
        return activeLargeRPCs > 0
    }

    private func markInboundActivity() {
        lock.lock()
        lastInboundAt = ProcessInfo.processInfo.systemUptime
        lock.unlock()
    }

    private var secondsSinceLastInbound: Double {
        lock.lock(); defer { lock.unlock() }
        return max(0, ProcessInfo.processInfo.systemUptime - lastInboundAt)
    }

    /// 非阻塞回传 9 字节 `MUX_ACK` 滑动窗口确认帧，告诉服务器已消费一帧，准许推下一帧。
    func sendMuxAck(tag: UInt32) {
        guard isMuxActive else { return }
        let frame = EngineWire.muxFrame(type: EngineWire.muxAck, id: tag, body: Data())
        connection.send(content: frame, completion: .contentProcessed { _ in })
    }

    init(host: String, port: UInt16) {
        self.hostString = host
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 15
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 4
        tcp.connectionTimeout = 6
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 8765, using: NWParameters(tls: nil, tcp: tcp))
    }

    func start(timeout: Double = 5) async throws {
        let gate = Gate()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                @Sendable func finish(_ r: Result<Void, Error>) { if gate.open() { c.resume(with: r) } }
                connection.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .ready:
                        finish(.success(()))
                        self?.connection.stateUpdateHandler = { [weak self] laterState in
                            if case .failed(let err) = laterState {
                                self?.failAll(err)
                            }
                        }
                        self?.connection.viabilityUpdateHandler = { [weak self] viable in
                            guard let self, !viable else { return }
                            self.queue.asyncAfter(deadline: .now() + 4.5) { [weak self] in
                                guard let self, self.isMuxActive else { return }
                                // v16.0.0：若 4.5 秒内仍在正常收包或网络已恢复，绝不误杀正常连接（完美抗过 4G/5G 切换抖动）
                                if self.secondsSinceLastInbound < 4.2 { return }
                                if self.connection.state == .ready && self.isViableNow() { return }
                                self.failAll(EngineError.message("网络链路中断，正在自动重连云服"))
                                self.connection.cancel()
                            }
                        }
                    case .failed(let e): finish(.failure(e))
                    case .cancelled: finish(.failure(EngineError.message("连接已取消")))
                    case .waiting:
                        break
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                    if gate.open() {
                        self?.connection.cancel()
                        c.resume(throwing: EngineError.message("连接超时：请确认服务器已运行且地址正确。"))
                    }
                }
            }
        } onCancel: { [weak self] in
            self?.connection.cancel()
        }
    }

    private func isViableNow() -> Bool {
        connection.currentPath?.status == .satisfied
    }

    /// 协商升级为 v21 非阻塞全双工多路复用 + 纯有序 TCP MUX LGB3 差量推流模式，并返回云端引擎构建号用于版本对齐门控。
    func upgradeToMux() async throws -> (ok: Bool, engineBuild: Int) {
        let r = try await legacyCall("enableMux", [:], payload: nil)
        guard r.ok else { return (false, 0) }
        var engBuild = 0
        if let txt = r.text {
            for part in txt.split(separator: "|") where part.hasPrefix("eng:") {
                if let v = Int(part.dropFirst(4)) { engBuild = v }
            }
        }
        guard engBuild >= 215 else { return (true, engBuild) }
        lock.lock(); mux = true; lock.unlock()
        startMuxReader()
        startMuxHeartbeat()
        return (true, engBuild)
    }

    private func startUDPPushChannel(port: UInt16, token: UInt64) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let udp = NWConnection(host: NWEndpoint.Host(hostString), port: nwPort, using: .udp)
        lock.lock()
        udpConn?.cancel()
        udpConn = udp
        lock.unlock()

        var reg = Data(capacity: 12)
        reg.append(contentsOf: [0x4C, 0x47, 0x4A, 0x55]) // "LGJU"
        var tokBE = token.bigEndian
        withUnsafeBytes(of: &tokBE) { reg.append(contentsOf: $0) }
        let regPacket = reg

        func receiveNextDatagram() {
            udp.receiveMessage { [weak self] data, _, _, err in
                guard let self, err == nil, self.isMuxActive else { return }
                if let d = data, d.count >= 8 {
                    let s = d.startIndex
                    if d[s] == 0x4C && d[s + 1] == 0x47 && d[s + 2] == 0x55 && d[s + 3] == 0x46 { // "LGUF"
                        let tag = UInt32(truncatingIfNeeded: EngineWire.readU32(d, at: 4))
                        let payload = d.subdata(in: (s + 8)..<d.endIndex)
                        self.onPushFrame?(tag, payload)
                    }
                }
                receiveNextDatagram()
            }
        }

        udp.stateUpdateHandler = { [weak udp] state in
            if case .ready = state {
                // 连发两枚 NAT 打洞注册包，确保国内运营商 NAT 即刻放行 UDP 8767 零队头阻塞下行帧
                udp?.send(content: regPacket, completion: .contentProcessed { _ in })
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.14) { [weak udp] in
                    udp?.send(content: regPacket, completion: .contentProcessed { _ in })
                }
                receiveNextDatagram()
            }
        }
        udp.start(queue: queue)

        udpKeepaliveTask?.cancel()
        udpKeepaliveTask = Task.detached(priority: .utility) { [weak self, weak udp] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_200_000_000)
                guard let self, self.isMuxActive, let udp else { return }
                udp.send(content: regPacket, completion: .contentProcessed { _ in })
            }
        }
    }

    func muxPingRTT(timeoutSeconds: Double = 3.5) async -> Int? {
        guard isMuxActive else { return nil }
        let t0 = Date().timeIntervalSinceReferenceDate
        let reqId = allocId()
        let frame = EngineWire.muxFrame(type: EngineWire.muxPing, id: reqId, body: Data())
        do {
            _ = try await sendMuxAndWait(id: reqId, frame: frame, timeoutSeconds: timeoutSeconds)
            return max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
        } catch {
            return nil
        }
    }

    /// 极速链路探活（严格 `timeoutSeconds` 硬截止，绝不等待 12s 默认 RPC 超时）：切回前台瞬间判别 iOS 僵尸套接字。
    func fastProbeRTT(timeoutSeconds: Double = 1.2) async -> Int? {
        if isMuxActive {
            return await muxPingRTT(timeoutSeconds: timeoutSeconds)
        }
        guard !isClosed else { return nil }
        let t0 = Date().timeIntervalSinceReferenceDate
        return await withTaskGroup(of: Int?.self) { group in
            group.addTask { [weak self] in
                guard let self else { return nil }
                if let pong = try? await self.call("ping", ["v": 6], payload: nil), pong.ok {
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

    private func allocId() -> UInt32 {
        lock.lock(); defer { lock.unlock() }
        let v = nextId; nextId &+= 1; if nextId == 0 { nextId = 1 }
        return v
    }

    private func failAll(_ err: Error) {
        lock.lock()
        if closed { lock.unlock(); return }
        closed = true
        let map = pending
        pending.removeAll()
        let shouldNotify = !userCancelled
        let closeCb = shouldNotify ? onUnexpectedClose : nil
        onUnexpectedClose = nil
        let udp = udpConn
        udpConn = nil
        lock.unlock()
        heartbeatTask?.cancel()
        udpKeepaliveTask?.cancel()
        udp?.cancel()
        for (_, entry) in map {
            entry.watchdog.cancel()
            entry.cont.resume(throwing: err)
        }
        closeCb?()
    }

    private func startMuxHeartbeat() {
        heartbeatTask = Task.detached(priority: .utility) { [weak self] in
            var missedPings = 0
            var idleCycles = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, self.isMuxActive else { return }
                // v16.0.0：大包/慢计算 RPC 在途，或近 5.5 秒内刚刚收到服务器实时推流/回包，链路已天然证活！
                if self.hasActiveLargeRPC {
                    missedPings = 0
                    continue
                }
                if self.secondsSinceLastInbound < 5.5 {
                    missedPings = 0
                    idleCycles += 1
                    // 持续推流期间每 15 秒仅做 1 次轻量 RTT 采样（超时也不计失答），绝不在忙时抢占带宽或误杀连接
                    if idleCycles >= 3 {
                        idleCycles = 0
                        if let ms = await self.muxPingRTT(timeoutSeconds: 4.5) {
                            self.onRTTMeasured?(ms)
                        }
                    }
                    continue
                }
                idleCycles = 0
                if let ms = await self.muxPingRTT(timeoutSeconds: 4.8) {
                    missedPings = 0
                    self.onRTTMeasured?(ms)
                } else if self.hasActiveLargeRPC || self.secondsSinceLastInbound < 5.0 {
                    missedPings = 0
                } else {
                    missedPings += 1
                    // 连续 5 次 4.8s 失答（且期间零入站字节，约 40s 彻底失联）才判定真实断链，彻底根治弱网假掉线！
                    if missedPings >= 5 {
                        self.failAll(EngineError.message("心跳超时，直连链路已断开"))
                        self.connection.cancel()
                        return
                    }
                }
            }
        }
    }

    private func startMuxReader() {
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                while self.isMuxActive {
                    let prefix = try await self.receive(9)
                    let type = prefix[prefix.startIndex]
                    let frameId = UInt32(truncatingIfNeeded: EngineWire.readU32(prefix, at: 1))
                    let bodyLen = EngineWire.readU32(prefix, at: 5)
                    guard bodyLen >= 0, bodyLen < 256 << 20 else {
                        throw EngineError.message("服务器帧长异常")
                    }
                    let body = try await self.receive(bodyLen)
                    self.markInboundActivity()
                    if type == EngineWire.muxPush || type == EngineWire.muxBinaryPush {
                        self.onPushFrame?(frameId, body)
                    } else if type == EngineWire.muxReply || type == EngineWire.muxPong {
                        self.lock.lock()
                        let entry = self.pending.removeValue(forKey: frameId)
                        self.lock.unlock()
                        entry?.watchdog.cancel()
                        entry?.cont.resume(returning: body)
                    }
                }
            } catch {
                self.failAll(error)
            }
        }
    }

    private final class Gate: @unchecked Sendable {
        private var done = false; private let lock = NSLock()
        func open() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }

    func cancel() {
        lock.lock()
        userCancelled = true
        onUnexpectedClose = nil
        lock.unlock()
        failAll(EngineError.message("直连连接已关闭"))
        connection.stateUpdateHandler = nil
        connection.cancel()
    }

    private func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { e in if let e { c.resume(throwing: e) } else { c.resume() } })
        }
    }

    private func receive(_ count: Int) async throws -> Data {
        if count == 0 { return Data() }
        var out = Data()
        out.reserveCapacity(count)
        while out.count < count {
            let want = count - out.count
            let chunk: Data = try await withCheckedThrowingContinuation { c in
                connection.receive(minimumIncompleteLength: 1, maximumLength: want) { [weak self] data, _, complete, e in
                    if let e { c.resume(throwing: e) }
                    else if let data, !data.isEmpty {
                        self?.markInboundActivity()
                        c.resume(returning: data)
                    }
                    else if complete { c.resume(throwing: EngineError.message("服务器断开了连接")) }
                    else { c.resume(returning: Data()) }
                }
            }
            out.append(chunk)
        }
        return out
    }

    private func sendMuxAndWait(id: UInt32, frame: Data, timeoutSeconds: Double = 12.0) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            let watchdog = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let entry = self.pending.removeValue(forKey: id)
                self.lock.unlock()
                entry?.cont.resume(throwing: EngineError.message("服务器响应超时，正在重连"))
            }

            lock.lock()
            if closed {
                lock.unlock()
                cont.resume(throwing: EngineError.message("直连通道已断开"))
                return
            }
            pending[id] = (cont, watchdog)
            lock.unlock()

            queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: watchdog)

            connection.send(content: frame, completion: .contentProcessed { [weak self] err in
                if let err, let self {
                    self.lock.lock()
                    let entry = self.pending.removeValue(forKey: id)
                    self.lock.unlock()
                    entry?.watchdog.cancel()
                    entry?.cont.resume(throwing: err)
                }
            })
        }
    }

    private func legacyCall(_ name: String, _ args: [String: Any], payload: Data?, timeoutSeconds: Double = 8.0) async throws -> EngineService.Reply {
        let deadlineTimer = DispatchWorkItem { [weak self] in
            self?.connection.cancel()
        }
        queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: deadlineTimer)
        defer { deadlineTimer.cancel() }
        return try await withTaskCancellationHandler {
            try await send(EngineWire.request(name, args, payload: payload))
            let h = EngineWire.readU32(try await receive(4), at: 0)
            guard h >= 0 && h < 16 << 20 else { throw EngineError.message("服务器帧头长度异常") }
            let header = try await receive(h)
            let d = EngineWire.readU32(try await receive(4), at: 0)
            guard d >= 0 && d < 256 << 20 else { throw EngineError.message("服务器载荷长度异常") }
            let data = try await receive(d)
            let m = EngineWire.readU32(try await receive(4), at: 0)
            guard m >= 0 && m < 256 << 20 else { throw EngineError.message("服务器地图长度异常") }
            let map = try await receive(m)
            return EngineService.Reply.decode(header: header, data: data, map: map)
        } onCancel: { [weak self] in
            self?.connection.cancel()
        }
    }

    func call(_ name: String, _ args: [String: Any], payload: Data?) async throws -> EngineService.Reply {
        let isLarge = (name == "open" || name == "save" || name == "catalogs" || name == "reclimate" || name == "replayTimeline")
        let isSlowStep = (name == "step" || name == "stepBatch" || name == "resumeWorld" || name == "state")
        if isLarge || isSlowStep {
            lock.lock(); activeLargeRPCs += 1; lock.unlock()
        }
        defer {
            if isLarge || isSlowStep {
                lock.lock(); activeLargeRPCs = max(0, activeLargeRPCs - 1); lock.unlock()
            }
        }
        if isMuxActive {
            let reqId = allocId()
            let inner = EngineWire.request(name, args, payload: payload, compressPayload: true)
            let frame = EngineWire.muxFrame(type: EngineWire.muxRequest, id: reqId, body: inner)
            let rpcTimeout: Double = isLarge ? 75.0 : (isSlowStep ? 45.0 : 18.0)
            let replyBody = try await sendMuxAndWait(id: reqId, frame: frame, timeoutSeconds: rpcTimeout)
            return try decodeWireReply(replyBody)
        }
        return try await legacyCall(name, args, payload: payload)
    }
}
