import Foundation

/// Optional wall-clock totals per engine phase (off unless `enabled`), for finding hot spots.
/// v16.7.0：加锁保护 `totals` 字典，多核并行阶段安全采样不崩溃。
public enum Profile {
    public static var enabled = false
    private static let lock = NSLock()
    public private(set) static var totals = [String: (seconds: Double, calls: Int)]()
    @discardableResult @inline(__always)
    public static func measure<T>(_ name: String, _ body: () -> T) -> T {
        if !enabled { return body() }
        let start = DispatchTime.now().uptimeNanoseconds
        let value = body()
        let t = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
        lock.lock()
        let old = totals[name] ?? (0, 0)
        totals[name] = (old.seconds + t, old.calls + 1)
        lock.unlock()
        return value
    }
    /// Adds a measured span by hand (for parts of a loop).
    public static func add(_ name: String, _ seconds: Double) {
        lock.lock()
        let old = totals[name] ?? (0, 0)
        totals[name] = (old.seconds + seconds, old.calls + 1)
        lock.unlock()
    }
    public static func reset() {
        lock.lock()
        totals = [:]
        lock.unlock()
    }
    /// A start mark for `since` (0 while off).
    @inline(__always) public static func mark() -> Double { enabled ? Date.timeIntervalSinceReferenceDate : 0 }
    @inline(__always) public static func since(_ name: String, _ start: Double) { if enabled { add(name, Date.timeIntervalSinceReferenceDate - start) } }
    public static var report: String {
        lock.lock()
        let snap = totals
        lock.unlock()
        return snap.sorted { $0.value.seconds > $1.value.seconds }.map { String(format: "%@ %.3fs ×%d", $0.key, $0.value.seconds, $0.value.calls) }.joined(separator: "\n")
    }
}
