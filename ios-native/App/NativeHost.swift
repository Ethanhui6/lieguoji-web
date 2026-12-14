import Foundation
import Network
import Darwin
#if canImport(UIKit)
import UIKit
#endif
import LieguojiCore

/// Only a rejected archive may trigger recovery from the local backup.
struct NativeArchiveOpenError: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

/// 九州云服直连专线与可选局域网直连元数据（v12.0.0：优先原生 8765 避开运营商 443 非 TLS 限速，顺次容灾回退 8443 / 443）。
struct ComputeRouteInfo: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let address: String
    let tag: String
    var rttMs: Int?
    var active: Bool

    static var builtInRoutes: [ComputeRouteInfo] {
        let hosts = EndpointDirectory.directComputeHosts
        let h8765 = hosts.indices.contains(0) ? hosts[0] : EndpointDirectory.defaultComputeHost
        let h8443 = hosts.indices.contains(1) ? hosts[1] : h8765
        let h443 = hosts.indices.contains(2) ? hosts[2] : h8765
        return [
            ComputeRouteInfo(id: "tencent-8765", name: "九州云服 · 8765 原生直连主线", address: h8765, tag: "推荐主线 · 极速直连", rttMs: nil, active: false),
            ComputeRouteInfo(id: "tencent-8443", name: "九州云服 · 8443 高速容灾专线", address: h8443, tag: "高速容灾 · 极速直连", rttMs: nil, active: false),
            ComputeRouteInfo(id: "tencent-443", name: "九州云服 · 443 备用穿透专线", address: h443, tag: "企业网/校园网穿透备用", rttMs: nil, active: false),
            ComputeRouteInfo(id: "lan-udp", name: "同 Wi-Fi 电脑端直连（可选）", address: "lan", tag: "仅在电脑运行服务端时可用", rttMs: nil, active: false),
        ]
    }

    static let preferredRouteKey = "remote.titlePreferredRoute"
    static var directCloudAddresses: [String] {
        EndpointDirectory.directComputeHosts
    }
}

/// 轻量级系统网络路径监听器（NWPathMonitor）：
/// 监听 Wi-Fi ↔ 5G 切换、断网恢复或接口变更；当链路重新 `.satisfied` 时即时触发回调（<300ms 秒连云服）。
final class NetworkPathWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "lieguoji.netpath", qos: .utility)
    private let lock = NSLock()
    private var started = false
    private var stopped = false
    private var hasInitial = false
    private var lastStatus: NWPath.Status = .unsatisfied
    private var lastInterfaceSignature: String = ""
    private var onRecovered: (@Sendable (String) -> Void)?

    init(onRecovered: @escaping @Sendable (String) -> Void) {
        self.onRecovered = onRecovered
    }

    func start() {
        lock.lock()
        guard !started && !stopped else { lock.unlock(); return }
        started = true
        lock.unlock()

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let sig = Self.interfaceSignature(for: path)
            let status = path.status
            self.lock.lock()
            let first = !self.hasInitial
            let prevStatus = self.lastStatus
            let prevSig = self.lastInterfaceSignature
            self.hasInitial = true
            self.lastStatus = status
            self.lastInterfaceSignature = sig
            let cb = self.stopped ? nil : self.onRecovered
            self.lock.unlock()

            if first { return }
            if status == .satisfied && (prevStatus != .satisfied || sig != prevSig) {
                cb?(sig)
            }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        lock.lock()
        if stopped { lock.unlock(); return }
        stopped = true
        onRecovered = nil
        let wasStarted = started
        lock.unlock()
        monitor.pathUpdateHandler = nil
        if wasStarted {
            monitor.cancel()
        }
    }

    deinit {
        stop()
    }

    private static func interfaceSignature(for path: NWPath) -> String {
        var kinds: [String] = []
        if path.usesInterfaceType(.wifi) { kinds.append("wifi") }
        if path.usesInterfaceType(.cellular) { kinds.append("cellular") }
        if path.usesInterfaceType(.wiredEthernet) { kinds.append("wired") }
        if path.usesInterfaceType(.other) { kinds.append("other") }
        return kinds.isEmpty ? "none" : kinds.joined(separator: "+")
    }
}

#if canImport(UIKit)
private final class BackgroundTaskToken: @unchecked Sendable {
    private let lock = NSLock()
    private var taskId: UIBackgroundTaskIdentifier = .invalid

    @MainActor
    func begin(name: String) {
        let id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.end()
        }
        lock.lock()
        taskId = id
        lock.unlock()
    }

    func end() {
        lock.lock()
        let id = taskId
        taskId = .invalid
        lock.unlock()
        guard id != .invalid else { return }
        Task { @MainActor in
            UIApplication.shared.endBackgroundTask(id)
        }
    }
}
#endif

/// 独立于主线程与 Actor 之外的客户端推流解码缓冲队列（v8 滑动窗口背压 + Jitter Buffer）：
/// - 收到服务器主动推送的 LZ4 压缩精简帧后，立即在后台并发队列完成解压 + JSON 解码，0ms 阻塞 UI 查询与点击；
/// - 每消费一帧立刻触发 `onFrameConsumed?(tag)` 回传 9 字节 `MUX_ACK`，严格控制全链路至多 2 帧在途，
///   彻底消灭 TCP Bufferbloat、1000ms 队列堆积延迟与一月瞬移七月！
final class StreamFrameBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let decodeQueue = DispatchQueue(label: "lieguoji.stream.decode", qos: .userInitiated)
    private var epoch: UInt8 = 0
    private var queue: [(tag: UInt32, state: GameState)] = []
    private var waiter: CheckedContinuation<GameState?, Never>?
    private var waiterToken: UInt64 = 0
    private var waiterWorkItem: DispatchWorkItem?
    private var lastCompressedBytes: Int = 0
    private var lastRawBytes: Int = 0
    private var framesReceived: Int = 0
    private var latestDecodedDay: Int = 0
    private var lastAcceptedSeq: UInt32 = 0
    private var baselineOwners: [Int] = []
    private var baselineArmies: [String: GameState.Army] = [:]
    private var baselineArmyOrder: [String] = []
    private var baselineNations: [GameState.Nation] = []
    private var baselineFleets: [GameState.Fleet]? = nil
    private var baselineFleetsMap: [String: GameState.Fleet] = [:]
    private var baselineFleetOrder: [String] = []
    /// v38.1.9：供 `"LGB4"` 帧间差分帧无损还原的最近完整帧基准。
    private var lastFullState: GameState? = nil
    private var seqGuard = MotionSmoothingV178.FrameSequenceGuard()
    private let maxBuffered = 6
    var onFrameConsumed: (@Sendable (UInt32) -> Void)?

    var lastDay: Int {
        lock.lock()
        defer { lock.unlock() }
        return latestDecodedDay
    }

    func resetDay() {
        lock.lock()
        latestDecodedDay = 0
        lastAcceptedSeq = 0
        seqGuard.reset()
        baselineOwners.removeAll(keepingCapacity: true)
        baselineArmies.removeAll(keepingCapacity: true)
        baselineArmyOrder.removeAll(keepingCapacity: true)
        baselineNations.removeAll(keepingCapacity: true)
        baselineFleets = nil
        baselineFleetsMap.removeAll(keepingCapacity: true)
        baselineFleetOrder.removeAll(keepingCapacity: true)
        lastFullState = nil
        lock.unlock()
    }

    func resetBaseline() {
        lock.lock()
        baselineOwners.removeAll(keepingCapacity: true)
        baselineArmies.removeAll(keepingCapacity: true)
        baselineArmyOrder.removeAll(keepingCapacity: true)
        baselineNations.removeAll(keepingCapacity: true)
        baselineFleets = nil
        baselineFleetsMap.removeAll(keepingCapacity: true)
        baselineFleetOrder.removeAll(keepingCapacity: true)
        lastFullState = nil
        lock.unlock()
    }

    func seedBaselineOwners(_ owners: [Int]) {
        guard !owners.isEmpty else { return }
        lock.lock()
        baselineOwners = owners
        lock.unlock()
    }

    func seedBaselineArmies(_ armies: [GameState.Army]) {
        lock.lock()
        baselineArmies.removeAll(keepingCapacity: true)
        baselineArmyOrder.removeAll(keepingCapacity: true)
        for a in armies {
            baselineArmies[a.id] = a
            baselineArmyOrder.append(a.id)
        }
        lock.unlock()
    }

    /// 将服务端 v11 下发的 `ownersDelta` 差量帧安全还原为完整 `owners` 数组，并在收到全量帧时刷新基线。
    func reconstructOwnersIfNeeded(_ state: inout GameState) {
        lock.lock()
        defer { lock.unlock() }
        if !state.owners.isEmpty {
            baselineOwners = state.owners
            return
        }
        if let delta = state.ownersDelta, !baselineOwners.isEmpty {
            var rebuilt = baselineOwners
            var i = 0
            while i + 1 < delta.count {
                let idx = delta[i]
                let owner = delta[i + 1]
                if idx >= 0 && idx < rebuilt.count {
                    rebuilt[idx] = owner
                }
                i += 2
            }
            state.owners = rebuilt
            baselineOwners = rebuilt
        }
    }

    func reset(epoch: UInt8) {
        lock.lock()
        self.epoch = epoch
        self.lastAcceptedSeq = 0
        queue.removeAll(keepingCapacity: true)
        let w = waiter
        waiter = nil
        waiterToken &+= 1
        let item = waiterWorkItem
        waiterWorkItem = nil
        lock.unlock()
        item?.cancel()
        w?.resume(returning: nil)
    }

    func ingest(tag: UInt32, compressedPayload: Data) {
        let frameEpoch = UInt8((tag >> 24) & 0xFF)
        let frameSeq = tag & 0x00FF_FFFF
        lock.lock()
        let accept = (frameEpoch == epoch)
        lock.unlock()
        guard accept else { return }

        let compSize = compressedPayload.count
        decodeQueue.async { [weak self] in
            guard let self else { return }
            let raw = WireCodec.decompressIfNeeded(compressedPayload)
            guard !raw.isEmpty else { return }
            let decodedOpt: GameState?
            if BinaryStateWire.isLGB4Delta(raw) {
                self.lock.lock()
                let base = self.lastFullState
                self.lock.unlock()
                decodedOpt = base.flatMap { BinaryStateWire.decodeLGB4Delta(base: $0, delta: raw) }
            } else {
                decodedOpt = BinaryStateWire.decode(raw)
            }
            guard var decoded = decodedOpt else { return }
            self.lock.lock()
            guard frameEpoch == self.epoch else {
                self.lock.unlock()
                return
            }
            // UDP 乱序/迟到包防护：丢弃同 epoch 下序号倒退的旧包（允许 24-bit 回绕）
            if self.lastAcceptedSeq > 0 && frameSeq > 0 && frameSeq <= self.lastAcceptedSeq && (self.lastAcceptedSeq - frameSeq) < 100_000 {
                self.lock.unlock()
                return
            }
            if frameSeq > 0 { self.lastAcceptedSeq = frameSeq }

            if !decoded.owners.isEmpty {
                self.baselineOwners = decoded.owners
            } else if let delta = decoded.ownersDelta, !self.baselineOwners.isEmpty {
                var rebuilt = self.baselineOwners
                var i = 0
                while i + 1 < delta.count {
                    let idx = delta[i]
                    let owner = delta[i + 1]
                    if idx >= 0 && idx < rebuilt.count {
                        rebuilt[idx] = owner
                    }
                    i += 2
                }
                decoded.owners = rebuilt
                self.baselineOwners = rebuilt
            }
            // v12.0.0 保序军队实体差量合并 + v16.4.0 路径参数化缓存继承（服务端同路径静音期/轻量锚点帧不重传路径点，本地无损续沿原路！）
            if decoded.armyDeltaMode == true {
                for var a in decoded.armies {
                    if let prev = self.baselineArmies[a.id] {
                        if let ph = a.pathHash, ph != 0, a.pathPoints == nil, prev.pathHash == ph {
                            a.pathPoints = prev.pathPoints
                            if a.pathSpeed == nil { a.pathSpeed = prev.pathSpeed }
                        }
                    } else {
                        self.baselineArmyOrder.append(a.id)
                    }
                    self.baselineArmies[a.id] = a
                }
                if let rem = decoded.removedArmyIds, !rem.isEmpty {
                    let remSet = Set(rem)
                    for rid in rem { self.baselineArmies.removeValue(forKey: rid) }
                    self.baselineArmyOrder.removeAll { remSet.contains($0) }
                }
                var orderedArmies = [GameState.Army]()
                orderedArmies.reserveCapacity(self.baselineArmyOrder.count)
                for aid in self.baselineArmyOrder {
                    if let a = self.baselineArmies[aid] { orderedArmies.append(a) }
                }
                decoded.armies = orderedArmies
                decoded.armyDeltaMode = false
                decoded.removedArmyIds = nil
            } else {
                let prevArmies = self.baselineArmies
                self.baselineArmies.removeAll(keepingCapacity: true)
                self.baselineArmyOrder.removeAll(keepingCapacity: true)
                var mergedFull = [GameState.Army]()
                mergedFull.reserveCapacity(decoded.armies.count)
                for var a in decoded.armies {
                    if let ph = a.pathHash, ph != 0, a.pathPoints == nil, let prev = prevArmies[a.id], prev.pathHash == ph {
                        a.pathPoints = prev.pathPoints
                        if a.pathSpeed == nil { a.pathSpeed = prev.pathSpeed }
                    }
                    self.baselineArmies[a.id] = a
                    self.baselineArmyOrder.append(a.id)
                    mergedFull.append(a)
                }
                decoded.armies = mergedFull
            }
            // v12.0.0/v16.8.0 合并精简国家身份字符串（按 minCount 补全，修复叛乱新国诞生时 nations.count 增长导致全图旧国 id 漏补的缺陷！）
            if !decoded.nations.isEmpty {
                let mergeCount = min(decoded.nations.count, self.baselineNations.count)
                if mergeCount > 0 {
                    for i in 0..<mergeCount {
                        if decoded.nations[i].id == nil {
                            let prev = self.baselineNations[i]
                            decoded.nations[i].id = prev.id
                            decoded.nations[i].name = prev.name
                            decoded.nations[i].color = prev.color
                            decoded.nations[i].line = prev.line
                            decoded.nations[i].capital = prev.capital
                            decoded.nations[i].culture = prev.culture
                            decoded.nations[i].polity = prev.polity
                            decoded.nations[i].religion = prev.religion
                        }
                    }
                }
                self.baselineNations = decoded.nations
            } else if !self.baselineNations.isEmpty {
                decoded.nations = self.baselineNations
            }
            if decoded.fleetDeltaMode == true {
                if let fl = decoded.fleets {
                    for var f in fl {
                        if let prev = self.baselineFleetsMap[f.id] {
                            if let ph = f.pathHash, ph != 0, f.pathPoints == nil, prev.pathHash == ph {
                                f.pathPoints = prev.pathPoints
                                if f.pathSpeed == nil { f.pathSpeed = prev.pathSpeed }
                            }
                        } else {
                            self.baselineFleetOrder.append(f.id)
                        }
                        self.baselineFleetsMap[f.id] = f
                    }
                }
                if let rem = decoded.removedFleetIds, !rem.isEmpty {
                    let remSet = Set(rem)
                    for rid in rem { self.baselineFleetsMap.removeValue(forKey: rid) }
                    self.baselineFleetOrder.removeAll { remSet.contains($0) }
                }
                var orderedFleets = [GameState.Fleet]()
                orderedFleets.reserveCapacity(self.baselineFleetOrder.count)
                for fid in self.baselineFleetOrder {
                    if let f = self.baselineFleetsMap[fid] { orderedFleets.append(f) }
                }
                decoded.fleets = orderedFleets
                decoded.fleetDeltaMode = false
                decoded.removedFleetIds = nil
                self.baselineFleets = orderedFleets
            } else if let fl = decoded.fleets {
                let prevFleets = self.baselineFleetsMap
                self.baselineFleetsMap.removeAll(keepingCapacity: true)
                self.baselineFleetOrder.removeAll(keepingCapacity: true)
                var mergedFl = [GameState.Fleet]()
                mergedFl.reserveCapacity(fl.count)
                for var f in fl {
                    if let ph = f.pathHash, ph != 0, f.pathPoints == nil, let prev = prevFleets[f.id], prev.pathHash == ph {
                        f.pathPoints = prev.pathPoints
                        if f.pathSpeed == nil { f.pathSpeed = prev.pathSpeed }
                    }
                    self.baselineFleetsMap[f.id] = f
                    self.baselineFleetOrder.append(f.id)
                    mergedFl.append(f)
                }
                decoded.fleets = mergedFl
                self.baselineFleets = mergedFl
            } else if let prevFl = self.baselineFleets {
                decoded.fleets = prevFl
            }
            self.lastCompressedBytes = compSize
            self.lastRawBytes = raw.count
            self.framesReceived += 1
            // v17.8.0（#218）严格单调序列号 + 权威模拟日守卫：乱序迟到旧包直接 ACK 吸收，杜绝军队被旧包拉回或日期倒跳！
            if !self.seqGuard.accept(seq: UInt64(tag), simDay: decoded.day) {
                let ackCb = self.onFrameConsumed
                self.lock.unlock()
                ackCb?(tag)
                return
            }
            if decoded.day > self.latestDecodedDay { self.latestDecodedDay = decoded.day }
            self.lastFullState = decoded
            let ackCb = self.onFrameConsumed
            if let w = self.waiter {
                self.waiter = nil
                self.waiterToken &+= 1
                let item = self.waiterWorkItem
                self.waiterWorkItem = nil
                self.lock.unlock()
                item?.cancel()
                ackCb?(tag)
                w.resume(returning: decoded)
                return
            }
            var shouldAckNow = false
            if self.queue.count >= self.maxBuffered {
                _ = self.queue.removeFirst()
                shouldAckNow = true
            } else {
                // v12.0.0 入队即确认 MUX_ACK（队列未满时不等主线程睡醒消费），彻底消除 4G 80–150ms RTT 下的滑动窗口饿死卡顿！
                shouldAckNow = true
            }
            self.queue.append((tag, decoded))
            self.lock.unlock()
            if shouldAckNow { ackCb?(tag) }
        }
    }

    func nextFrame(timeoutSeconds: Double = 2.4) async -> GameState? {
        lock.lock()
        if !queue.isEmpty {
            let first = queue.removeFirst()
            lock.unlock()
            return first.state
        }
        lock.unlock()

        return await withCheckedContinuation { (cont: CheckedContinuation<GameState?, Never>) in
            lock.lock()
            if !queue.isEmpty {
                let first = queue.removeFirst()
                lock.unlock()
                cont.resume(returning: first.state)
                return
            }
            let prev = waiter
            let prevItem = waiterWorkItem
            waiter = cont
            waiterToken &+= 1
            let myToken = waiterToken
            let activeEpoch = epoch
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.lock.lock()
                if self.epoch == activeEpoch, self.waiterToken == myToken, let w = self.waiter {
                    self.waiter = nil
                    self.waiterWorkItem = nil
                    self.lock.unlock()
                    w.resume(returning: nil)
                } else {
                    self.lock.unlock()
                }
            }
            waiterWorkItem = work
            lock.unlock()
            prevItem?.cancel()
            prev?.resume(returning: nil)

            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeoutSeconds, execute: work)
        }
    }

    func stats() -> (buffered: Int, frameKB: Double, rawKB: Double, total: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (queue.count, Double(lastCompressedBytes) / 1024.0, Double(lastRawBytes) / 1024.0, framesReceived)
    }
}

/// 局域网 UDP 零配置自动发现（端口 8766）：使用非阻塞 `poll()` 50ms 切片循环，支持立即取消且不被杂包提前中断。
enum LANDiscovery {
    static func discover(roomCode: String, timeoutSeconds: Double = 0.65) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            let sock = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
            guard sock >= 0 else { return nil }
            defer { Darwin.close(sock) }
            var one: Int32 = 1
            _ = setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &one, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(sock, F_GETFL, 0)
            if flags >= 0 { _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK) }

            var bcast = sockaddr_in()
            bcast.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            bcast.sin_family = sa_family_t(AF_INET)
            bcast.sin_port = UInt16(8766).bigEndian
            bcast.sin_addr.s_addr = in_addr_t(0xFFFF_FFFF)

            let probe = Array("LGJ_DISCOVER:\(roomCode)".utf8)
            _ = probe.withUnsafeBytes { raw in
                guard let p = raw.baseAddress else { return -1 }
                return withUnsafePointer(to: &bcast) { bp in
                    bp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        sendto(sock, p, raw.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }

            let deadline = Date().timeIntervalSinceReferenceDate + max(0.1, timeoutSeconds)
            let targetCode = roomCode.uppercased()
            var buf = [UInt8](repeating: 0, count: 256)
            while !Task.isCancelled {
                let remainMs = Int32(((deadline - Date().timeIntervalSinceReferenceDate) * 1000).rounded(.down))
                if remainMs <= 0 { break }
                var pfd = pollfd(fd: sock, events: Int16(POLLIN), revents: 0)
                let ready = Darwin.poll(&pfd, 1, min(50, remainMs))
                if ready <= 0 { continue }

                var from = sockaddr_in()
                var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let got = buf.withUnsafeMutableBytes { raw in
                    guard let p = raw.baseAddress else { return -1 }
                    return withUnsafeMutablePointer(to: &from) { fp in
                        fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                            recvfrom(sock, p, raw.count, 0, sa, &fromLen)
                        }
                    }
                }
                guard got > 0 else { continue }
                let text = String(decoding: buf.prefix(got), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let parts = text.split(separator: ":")
                guard parts.count >= 3, parts[0] == "LGJ_HERE", String(parts[1]).uppercased() == targetCode else { continue }
                var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                var addr = from.sin_addr
                guard inet_ntop(AF_INET, &addr, &ipBuf, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
                let ip = String(cString: ipBuf)
                let tcpPort = String(parts[2])
                return "\(ip):\(tcpPort)"
            }
            return nil
        }.value
    }
}

/// v39.4.0：为本机核心推演提供常驻 4 MB 独立栈工作线程（远高于 iOS Swift Concurrency 协作线程池默认 512 KB 栈上限），
/// 并在每次推演后立即排空 `autoreleasepool`，避免 Release `-O -wholemodule -flto=thin` 栈溢出与瞬时对象堆积。
private final class LargeStackSimRunner: @unchecked Sendable {
    private final class State: @unchecked Sendable {
        let condition = NSCondition()
        var busy = false
        var pendingWork: (() -> Void)?
        var completed = false
        var stopped = false

        func nextJob() -> (() -> Void)? {
            condition.lock()
            while pendingWork == nil && !stopped {
                condition.wait()
            }
            guard !stopped, let job = pendingWork else {
                condition.unlock()
                return nil
            }
            pendingWork = nil
            condition.unlock()
            return job
        }

        func finishJob() {
            condition.lock()
            completed = true
            condition.broadcast()
            condition.unlock()
        }

        func stop() {
            condition.lock()
            stopped = true
            condition.broadcast()
            condition.unlock()
        }
    }

    private let state = State()
    private let thread: Thread

    init(stackBytes: Int = 4 * 1024 * 1024) {
        let sharedState = state
        let worker = Thread {
            var next = sharedState.nextJob()
            while let job = next {
                next = nil
                autoreleasepool { job() }
                sharedState.finishJob()
                next = sharedState.nextJob()
            }
        }
        worker.name = "com.lieguoji.sim-worker"
        worker.qualityOfService = .userInitiated
        worker.stackSize = stackBytes
        self.thread = worker
        worker.start()
    }

    deinit {
        state.stop()
    }

    func runSync(_ work: @escaping () -> Void) {
        if Thread.current === thread {
            work()
            return
        }
        state.condition.lock()
        while state.busy && !state.stopped {
            state.condition.wait()
        }
        guard !state.stopped else {
            state.condition.unlock()
            work()
            return
        }
        state.busy = true
        state.completed = false
        state.pendingWork = work
        state.condition.broadcast()
        while !state.completed && !state.stopped {
            state.condition.wait()
        }
        state.busy = false
        state.condition.broadcast()
        state.condition.unlock()
    }
}

private final class LocalValueBox<T>: @unchecked Sendable {
    var result: Result<T, Error>?
}

private final class LocalStepBox: @unchecked Sendable {
    let service: EngineService
    let days: Int
    var result: GameState?

    init(service: EngineService, days: Int) {
        self.service = service
        self.days = days
    }
}

/// 在一次性 4 MB 独立栈后台线程执行耗时建世，避免 iOS 真机 Swift Concurrency 协作线程池 512 KB 栈溢出与线程池饥饿。
private func runDetachedLargeStack<T: Sendable>(
    name: String,
    stackBytes: Int = 4 * 1024 * 1024,
    qos: QualityOfService = .userInitiated,
    _ work: @escaping @Sendable () throws -> T
) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        let thread = Thread {
            let outcome: Result<T, Error> = autoreleasepool {
                Result { try work() }
            }
            continuation.resume(with: outcome)
        }
        thread.name = name
        thread.qualityOfService = qos
        thread.stackSize = stackBytes
        thread.start()
    }
}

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
    private var inFlightReads: [String: (epoch: UInt64, task: Task<Data?, Never>)] = [:]

    private var isLocalAuthoritative: Bool {
        !parked && !lost && (remote == nil || !worldSyncedToRemote)
    }

    private func invalidateReadCache() {
        readCache.invalidate(enabled: isLocalAuthoritative)
        inFlightReads.removeAll(keepingCapacity: true)
    }

    private func syncReadCacheAuthority() {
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
        if let hit = readCache.lookup(key) { return hit }
        return await executeCachedRead(op: op, key: key, arg: arg)
    }

    private func executeCachedRead(op: String, key: String, arg: CachedReadArg) async -> Data? {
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
        simRunner.runSync {
            box.result = box.service.stepState(days: box.days)
        }
        return box.result
    }

    func step(days: Int, revision: UInt64, producer: UInt64) async -> Step? {
        guard !replayGate.locked, advances.admit(revision: revision, producer: producer) else { return nil }
        // v18.0.0 核心修复：未连服务器（remote == nil）时无条件走本机 0ms 推演并清除过期 lost/parked 标志；
        // 新世界后台同步云服期间（!worldSyncedToRemote）也无缝走本机推进并标明 syncingToRemote=true，不再误杀 remoteAddress！
        if remote == nil {
            lost = false
            parked = false
            guard let s = runLocalStepState(days: days) else {
                invalidateReadCache()
                return StepPacket(result: .failure(EngineError.message("推演没有返回有效世界状态")), lost: false, isRemote: false, serverSupportsLZ4: false, rttMs: nil, syncingToRemote: false)
            }
            invalidateReadCache()
            currentKnownDay = max(currentKnownDay, s.day)
            snapshotRing.publish(CompactWorldSnapshot.from(state: s, previousOwners: &snapshotOwnersCache))
            return StepPacket(result: .success(s), lost: false, isRemote: false, serverSupportsLZ4: false, rttMs: nil, syncingToRemote: false)
        }
        if !worldSyncedToRemote {
            guard let s = runLocalStepState(days: days) else {
                invalidateReadCache()
                return StepPacket(result: .failure(EngineError.message("推演没有返回有效世界状态")), lost: false, isRemote: false, serverSupportsLZ4: false, rttMs: nil, syncingToRemote: true)
            }
            invalidateReadCache()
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
        ensureLocalStaticsHooksInstalled()
        // v38.5.7：`SaveFormatV4`（`LGC4`）增量异步秒存（FNV-64 完整性校验 + 静态地形按 `staticsHash` 仅落盘一次，
        // 自动存盘仅写压缩动态运行态，离 Actor 在 `.utility` 线程压缩，彻底消灭史诗图自动存盘冻结）。
        if isLocalAuthoritative,
           let engine = service.engine {
            let hash = engine.computeStaticsHash
            let staticURL = WorldSaveCodec.staticURL(hash)
            let stamp = staticURL.flatMap { StorageInventory.inspect($0, path: hash) }
            let onDisk = engine === verifiedStaticEngine && stamp != nil && stamp == verifiedStaticFile
            if let v4Snap = engine.captureV4SaveSnapshot(
                title: title,
                dateText: dateText,
                isAutosave: isAutosave,
                embedStatics: embedStatics,
                staticsAlreadyOnDisk: onDisk
            ) {
                let packed = await Task.detached(priority: .utility) { () -> Data? in
                    do {
                        let result = try NativeEngine.finalizeV4Save(
                            v4Snap, thumbnail: thumbnailMap.flatMap(TitleMapMiniature.encode)
                        )
                        if let raw = result.externalStaticsBlob {
                            try WorldSaveCodec.ensureStatic(raw, hash: result.staticsHash)
                        } else if !embedStatics && !onDisk { return nil }
                        return result.archive
                    } catch {
                        return nil
                    }
                }.value
                if let packed {
                    if !embedStatics, let staticURL, let current = service.engine, current === engine {
                        verifiedStaticEngine = engine
                        verifiedStaticFile = StorageInventory.inspect(staticURL, path: hash)
                    }
                    return packed
                }
                // 外置地形不可靠时，不提交无法打开的增量档。继续尝试包含完整地图的 LGC2。
            }
            if let snap = engine.captureCompactSaveSnapshot() {
                let packed = await Task.detached(priority: .utility) {
                    NativeEngine.finalizeCompactSave(snap)
                }.value
                if let fresh = packed.freshStatics, let cur = service.engine, cur === engine {
                    cur.installCachedFullStaticsCompressed(data: fresh.data, isCompressed: fresh.isCompressed, forHash: snap.hashBytes)
                }
                return packed.archive
            }
        }
        let d = await call("save", ["compressed": true]).data
        if remote != nil, let d {
            if let local = service.engine, local.mapJSON != nil, (try? local.replaceRun(fromRemoteSave: d)) != nil {
                if let snap = local.captureCompactSaveSnapshot() {
                    let packed = await Task.detached(priority: .utility) {
                        NativeEngine.finalizeCompactSave(snap)
                    }.value
                    if let fresh = packed.freshStatics, let cur = service.engine, cur === local {
                        cur.installCachedFullStaticsCompressed(data: fresh.data, isCompressed: fresh.isCompressed, forHash: snap.hashBytes)
                    }
                    lastWorld = packed.archive
                    return packed.archive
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
