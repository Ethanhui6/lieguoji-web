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
final class BackgroundTaskToken: @unchecked Sendable {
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
final class LargeStackSimRunner: @unchecked Sendable {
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

final class LocalValueBox<T>: @unchecked Sendable {
    var result: Result<T, Error>?
}

final class LocalStepBox: @unchecked Sendable {
    let service: EngineService
    let days: Int
    var result: GameState?

    init(service: EngineService, days: Int) {
        self.service = service
        self.days = days
    }
}

/// 在一次性 4 MB 独立栈后台线程执行耗时建世，避免 iOS 真机 Swift Concurrency 协作线程池 512 KB 栈溢出与线程池饥饿。
func runDetachedLargeStack<T: Sendable>(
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
