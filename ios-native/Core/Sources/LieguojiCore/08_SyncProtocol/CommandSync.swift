import Foundation

/// v38.0.4 / v38.4.0 客户端与计算服统一协议版本契约（共享于 `LieguojiCore`，彻底终结 App 与云服版本脱节）。
public enum EngineProtocolVersion {
    public static let protocolRevision: Int = 41
    public static let serverVersionTag: String = "lieguoji-server/v38.4"
    public static let serverEngineBuild: Int = 256
    public static let minimumCompatibleServerBuild: Int = 226
}

/// v38.0.5 确定性玩家操作指令日志条目（用于 `< 120 KB` 轻量切服同步与断线零丢进度和解）。
public struct SyncCommandEntry: Codable, Equatable, Sendable {
    public let seq: UInt64
    public let day: Int
    public let call: String
    public let argsJSON: String

    public init(seq: UInt64, day: Int, call: String, argsJSON: String) {
        self.seq = seq
        self.day = day
        self.call = call
        self.argsJSON = argsJSON
    }
}

/// 线程安全确定性指令日志本：按世界记录玩家发出的可重放指令，支持轻量序列化与增量截取。
public final class CommandSyncJournal: @unchecked Sendable {
    private let lock = NSLock()
    private var worldId: String = ""
    private var nextSeq: UInt64 = 1
    private var entries: [SyncCommandEntry] = []
    private let maxEntries: Int

    public init(maxEntries: Int = 1024) {
        self.maxEntries = max(64, maxEntries)
    }

    public func reset(worldId: String) {
        lock.lock()
        self.worldId = worldId
        self.nextSeq = 1
        self.entries.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    @discardableResult
    public func append(day: Int, call: String, args: [String: Any]) -> SyncCommandEntry {
        let jsonStr: String
        if JSONSerialization.isValidJSONObject(args),
           let data = try? JSONSerialization.data(withJSONObject: args, options: [.sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            jsonStr = str
        } else {
            jsonStr = "{}"
        }
        lock.lock()
        let entry = SyncCommandEntry(seq: nextSeq, day: day, call: call, argsJSON: jsonStr)
        nextSeq &+= 1
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        lock.unlock()
        return entry
    }

    public func entriesSince(seq: UInt64) -> [SyncCommandEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries.filter { $0.seq > seq }
    }

    public func entriesFrom(day: Int) -> [SyncCommandEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries.filter { $0.day >= day }
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    public func encodeBatch(sinceSeq: UInt64 = 0) -> Data? {
        let batch = entriesSince(seq: sinceSeq)
        return try? JSONEncoder().encode(batch)
    }

    public static func decodeBatch(_ data: Data) -> [SyncCommandEntry] {
        (try? JSONDecoder().decode([SyncCommandEntry].self, from: data)) ?? []
    }
}

/// v38.0.5 AIMD 自适应网络推流拥塞控制器：
/// 根据实时 RTT、帧压缩大小与弱网丢帧反馈动态调节目标发送间隔与单帧步进天数，
/// 在 3 Mbps 轻量服与 4G/5G 弱网下避免 Bufferbloat 堆积延迟与部队橡皮筋回拉。
public struct AdaptiveStreamPacer: Sendable, Equatable {
    public private(set) var targetBytesPerSec: Double
    public let minBytesPerSec: Double
    public let maxBytesPerSec: Double
    public private(set) var smoothedRTTMs: Double
    public private(set) var congestionCount: Int = 0

    public init(initialBytesPerSec: Double = 310_000, minBytesPerSec: Double = 96_000, maxBytesPerSec: Double = 2_000_000) {
        self.minBytesPerSec = max(32_000, minBytesPerSec)
        self.maxBytesPerSec = max(self.minBytesPerSec, maxBytesPerSec)
        self.targetBytesPerSec = min(self.maxBytesPerSec, max(self.minBytesPerSec, initialBytesPerSec))
        self.smoothedRTTMs = 45.0
    }

    /// 正常收到客户端 ACK 时温和加性递增带宽配额（AI）。
    public mutating func onAck(rttMs: Int, frameBytes: Int) {
        let cleanRtt = Double(max(1, min(5000, rttMs)))
        smoothedRTTMs = smoothedRTTMs * 0.8 + cleanRtt * 0.2
        if cleanRtt > 220 {
            // RTT 抬升，提前温和回退防止排队膨胀
            targetBytesPerSec = max(minBytesPerSec, targetBytesPerSec * 0.88)
        } else {
            let step = max(8_000.0, Double(max(512, frameBytes)) * 0.35)
            targetBytesPerSec = min(maxBytesPerSec, targetBytesPerSec + step)
        }
    }

    /// 检测到发送队列拥塞或丢弃陈旧推流帧时立即乘性减半（MD）。
    public mutating func onCongestion() {
        congestionCount += 1
        targetBytesPerSec = max(minBytesPerSec, targetBytesPerSec * 0.62)
    }

    /// 根据当前估算单帧大小与玩家需求速度，计算防排队的最优推流间隔（毫秒）。
    public func recommendedIntervalMs(baseIntervalMs: Int, frameBytes: Int) -> Int {
        let safeBytes = Double(max(512, frameBytes))
        let wireMs = (safeBytes / max(minBytesPerSec, targetBytesPerSec)) * 1000.0 * 1.25
        let rttGuard = smoothedRTTMs > 180 ? (smoothedRTTMs * 0.22) : 0.0
        return max(baseIntervalMs, Int((wireMs + rttGuard).rounded(.up)))
    }
}

/// v38.0.4 多会话隔离房间注册表（供 `LieguojiServer` 替换单一全局 `service` 单例）：
/// 每个 `sessionId`（或 `worldId`）拥有独立的 `EngineService`、独立锁与访问时间戳，
/// 彻底消除多设备/多玩家/后台重连时互踢互抢同一个全局世界实例的架构硬伤。
public final class MultiSessionRegistry: @unchecked Sendable {
    public final class Room: @unchecked Sendable {
        public let sessionId: String
        public let service: EngineService
        public let lock = NSLock()
        public var lastTouched: Date
        public var worldId: String = ""

        public init(sessionId: String, cloudTurbo: Bool = true) {
            self.sessionId = sessionId
            self.service = EngineService()
            self.service.cloudTurbo = cloudTurbo
            self.lastTouched = Date()
        }
    }

    private let registryLock = NSLock()
    private var rooms: [String: Room] = [:]
    private let maxRooms: Int

    public init(maxRooms: Int = 16) {
        self.maxRooms = max(2, maxRooms)
    }

    /// 获取或创建指定 `sessionId` 的隔离房间；超上限时自动淘汰最久未活跃的非默认房间。
    public func room(for sessionId: String) -> Room {
        let clean = sessionId.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = clean.isEmpty ? "default" : String(clean.prefix(64))
        registryLock.lock()
        defer { registryLock.unlock() }
        if let hit = rooms[key] {
            hit.lastTouched = Date()
            return hit
        }
        if rooms.count >= maxRooms {
            if let victim = rooms.values
                .filter({ $0.sessionId != "default" })
                .min(by: { $0.lastTouched < $1.lastTouched }) {
                rooms.removeValue(forKey: victim.sessionId)
            }
        }
        let created = Room(sessionId: key, cloudTurbo: true)
        rooms[key] = created
        return created
    }

    public func activeRoomCount() -> Int {
        registryLock.lock()
        defer { registryLock.unlock() }
        return rooms.count
    }

    public func removeRoom(_ sessionId: String) {
        registryLock.lock()
        rooms.removeValue(forKey: sessionId)
        registryLock.unlock()
    }
}

/// v38.0.5 断线回退本地零进度丢失和解器：
/// 当云端推流因弱网中断自动无缝回落本机引擎时，利用本机确定性引擎将本机进度追齐至云端最后确认日，
/// 并按原天数顺序重放期间玩家发出的确定性指令，彻底杜绝“掉线回退回几年前”的恶性体验。
public enum LocalFallbackReconciler {
    public struct Result: Sendable, Equatable {
        public let startDay: Int
        public let endDay: Int
        public let advancedDays: Int
        public let replayedCommands: Int
    }

    @discardableResult
    public static func catchUp(
        service: EngineService,
        targetDay: Int,
        journal: CommandSyncJournal?,
        maxCatchUpDays: Int = 720
    ) -> Result {
        guard let engine = service.engine else {
            return Result(startDay: 0, endDay: 0, advancedDays: 0, replayedCommands: 0)
        }
        let startDay = engine.run.world.day.asInt
        let clampedTarget = min(startDay + max(0, maxCatchUpDays), max(startDay, targetDay))
        guard clampedTarget > startDay else {
            return Result(startDay: startDay, endDay: startDay, advancedDays: 0, replayedCommands: 0)
        }
        let pending = (journal?.entriesFrom(day: startDay) ?? [])
            .filter { $0.day >= startDay && $0.day <= clampedTarget }
            .sorted { $0.day != $1.day ? $0.day < $1.day : $0.seq < $1.seq }

        var cursor = startDay
        var replayed = 0
        var cmdIdx = 0
        while cursor < clampedTarget {
            let nextCmdDay = cmdIdx < pending.count ? pending[cmdIdx].day : clampedTarget
            let stepTo = min(clampedTarget, max(cursor, nextCmdDay))
            if stepTo > cursor {
                let delta = stepTo - cursor
                engine.advance(days: delta)
                cursor = engine.run.world.day.asInt
                if cursor < stepTo { break } // 命中阻塞性历史事件时立即停步等待玩家
            }
            while cmdIdx < pending.count && pending[cmdIdx].day <= cursor {
                let entry = pending[cmdIdx]
                cmdIdx += 1
                if let data = entry.argsJSON.data(using: .utf8),
                   let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    _ = service.handle(entry.call, args, payload: nil)
                    replayed += 1
                }
            }
            if stepTo == cursor && cmdIdx >= pending.count { break }
        }
        let endDay = engine.run.world.day.asInt
        return Result(startDay: startDay, endDay: endDay, advancedDays: max(0, endDay - startDay), replayedCommands: replayed)
    }
}
