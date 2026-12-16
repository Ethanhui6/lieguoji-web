import Foundation

/// v33.0.0 阶段 A3 读写分离只读查询缓存：
/// - 供 `NativeHost` 在 `nonisolated` 路径无 Actor 排队读取高频面板查询（州郡/国家/外交/贸易/财务/将领/编年史/统计等）；
/// - 每次世界推演步进、指令修改、读档/新建/关闭或远端权威切换均原子递增 `epoch` 并清空条目，杜绝脏读；
/// - 写入端携带快照 `expectedEpoch`，并发回填若遭遇中途推进或写指令将自动丢弃旧结果，保证严格线性一致。
public final class EngineReadCache: @unchecked Sendable {
    private let lock = NSLock()
    private let capacity: Int
    private var epoch: UInt64 = 1
    private var enabled: Bool = true
    private var entries: [String: Data] = [:]
    private var order: [String] = []

    public init(capacity: Int = 128) {
        self.capacity = max(8, capacity)
        self.entries.reserveCapacity(self.capacity)
        self.order.reserveCapacity(self.capacity)
    }

    public var currentEpoch: UInt64 {
        lock.lock()
        let v = epoch
        lock.unlock()
        return v
    }

    public var isEnabled: Bool {
        lock.lock()
        let v = enabled
        lock.unlock()
        return v
    }

    public var count: Int {
        lock.lock()
        let c = entries.count
        lock.unlock()
        return c
    }

    /// One lock acquisition distinguishes a local miss from a remote read.
    /// A miss alone does not grant access to the mutable engine.
    public enum Lookup: Sendable, Equatable {
        case hit(Data)
        case miss
        case disabled
    }

    public func probe(_ key: String) -> Lookup {
        lock.lock()
        defer { lock.unlock() }
        guard enabled else { return .disabled }
        if let data = entries[key] { return .hit(data) }
        return .miss
    }

    public func lookup(_ key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard enabled else { return nil }
        return entries[key]
    }

    @discardableResult
    public func store(_ key: String, data: Data, expectedEpoch: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard enabled, epoch == expectedEpoch else { return false }
        if entries[key] == nil {
            if order.count >= capacity {
                let evicted = order.removeFirst()
                entries.removeValue(forKey: evicted)
            }
            order.append(key)
        }
        entries[key] = data
        return true
    }

    public func invalidate(enabled newEnabled: Bool? = nil) {
        lock.lock()
        epoch &+= 1
        if epoch == 0 { epoch = 1 }
        if let newEnabled { enabled = newEnabled }
        if !entries.isEmpty {
            entries.removeAll(keepingCapacity: true)
            order.removeAll(keepingCapacity: true)
        }
        lock.unlock()
    }

    public func setEnabled(_ newEnabled: Bool) {
        lock.lock()
        if enabled != newEnabled {
            enabled = newEnabled
            epoch &+= 1
            if epoch == 0 { epoch = 1 }
            if !entries.isEmpty {
                entries.removeAll(keepingCapacity: true)
                order.removeAll(keepingCapacity: true)
            }
        }
        lock.unlock()
    }
}
