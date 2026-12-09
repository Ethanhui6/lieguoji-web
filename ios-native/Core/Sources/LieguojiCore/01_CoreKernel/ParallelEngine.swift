import Foundation
#if canImport(Dispatch)
import Dispatch
#endif

/// v16.7.0：弱引用身份封装（彻底替代原始 `ObjectIdentifier`，杜绝 Linux/iOS 频繁建世销毁后 ARC 复用地段引发的跨世界脏缓存污染）。
public final class WeakBox<T: AnyObject>: @unchecked Sendable {
    public weak var ref: T?
    public init(_ ref: T) { self.ref = ref }
    @inline(__always)
    public func matches(_ other: T) -> Bool {
        ref === other
    }
}

/// v16.7.0：确定性多核并行映射引擎（Deterministic Parallel Map-Reduce）。
///
/// 设计原则：
/// 1. 仅对纯读快照 / 值类型闭包启用 `DispatchQueue.concurrentPerform`，严禁并发写共享 `JS` 对象图；
/// 2. 每个工作项独立写入各自预分配槽位 `buffer[i]`（零锁竞争、零归并顺序漂移）；
/// 3. 无论 1 核还是 16 核，最终结果数组严格保持与输入数组完全一致的确定性下标顺序，100% 保障战报与回放逐字节一致！
public enum ParallelEngine {
    /// 可配置并行开关（默认开启；诊断或单线程比对可关闭）。
    public static var enabled: Bool = true

    /// 活跃 CPU 核心数（至少 1）。
    public static let coreCount: Int = max(1, ProcessInfo.processInfo.activeProcessorCount)

    /// 确定性并行 `map`：当输入数量达到 `minItems` 且核心数 ≥ 2 时分片多核并行，否则零开销直跑。
    public static func deterministicMap<Input, Output>(
        _ items: [Input],
        minItems: Int = 3,
        transform: (Int, Input) -> Output
    ) -> [Output] {
        let count = items.count
        if count == 0 { return [] }
        #if canImport(Dispatch)
        if !enabled || count < minItems || coreCount < 2 {
            var out = [Output]()
            out.reserveCapacity(count)
            for i in 0..<count {
                out.append(transform(i, items[i]))
            }
            return out
        }
        // 使用固定容量不安全缓冲实现严格按槽位无锁写入，完成后按 0..<count 顺序收回。
        let storage = UnsafeMutablePointer<Output>.allocate(capacity: count)
        defer { storage.deallocate() }
        // 利用 withoutActuallyEscaping 避免强迫调用方闭包标 @Sendable/@escaping，同时在 concurrentPerform 同步返回前结束生命周期。
        withoutActuallyEscaping(transform) { work in
            // 按物理核数做粗粒度动态分块（最多 coreCount * 2 块），大幅压低小任务调度开销。
            let chunks = min(count, max(2, coreCount * 2))
            let chunkSize = (count + chunks - 1) / chunks
            DispatchQueue.concurrentPerform(iterations: chunks) { c in
                let lo = c * chunkSize
                let hi = min(count, lo + chunkSize)
                if lo >= hi { return }
                var idx = lo
                while idx < hi {
                    storage.advanced(by: idx).initialize(to: work(idx, items[idx]))
                    idx += 1
                }
            }
        }
        var result = [Output]()
        result.reserveCapacity(count)
        for i in 0..<count {
            result.append(storage.advanced(by: i).move())
        }
        return result
        #else
        var out = [Output]()
        out.reserveCapacity(count)
        for i in 0..<count {
            out.append(transform(i, items[i]))
        }
        return out
        #endif
    }

    /// 异构任务逐项确定性并行 `map`（如按国分州，大国与小国计算量差异 10–50× 时按逐项动态抢占分发，消除粗粒度分块长尾等待）。
    public static func deterministicMapPerItem<Input, Output>(
        _ items: [Input],
        minItems: Int = 2,
        transform: (Int, Input) -> Output
    ) -> [Output] {
        let count = items.count
        if count == 0 { return [] }
        #if canImport(Dispatch)
        if !enabled || count < minItems || coreCount < 2 {
            var out = [Output]()
            out.reserveCapacity(count)
            for i in 0..<count {
                out.append(transform(i, items[i]))
            }
            return out
        }
        let storage = UnsafeMutablePointer<Output>.allocate(capacity: count)
        defer { storage.deallocate() }
        withoutActuallyEscaping(transform) { work in
            DispatchQueue.concurrentPerform(iterations: count) { i in
                storage.advanced(by: i).initialize(to: work(i, items[i]))
            }
        }
        var result = [Output]()
        result.reserveCapacity(count)
        for i in 0..<count {
            result.append(storage.advanced(by: i).move())
        }
        return result
        #else
        var out = [Output]()
        out.reserveCapacity(count)
        for i in 0..<count {
            out.append(transform(i, items[i]))
        }
        return out
        #endif
    }
}
