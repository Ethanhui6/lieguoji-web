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
