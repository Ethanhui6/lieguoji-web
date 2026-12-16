import Foundation

/// Visible reads can join a speculative request and promote it without
/// re-issuing the engine query. Child tasks inherit this setting.
public enum PanelReadIntent {
    @TaskLocal public static var isPrefetch = false
}

/// Only the host owning the engine may claim and complete jobs. A caller
/// waiting for that actor can register or cancel here while a day is running.
/// No engine access, wake-up or continuation resume happens under the lock.
public final class PanelReadScheduler<Request: Sendable>: @unchecked Sendable {
    public struct Job: Sendable {
        public let key: String
        public let request: Request
        fileprivate let sequence: UInt64
    }

    private struct Waiter {
        let prefetch: Bool
        let continuation: CheckedContinuation<Data?, Never>
    }

    private final class Entry {
        let job: Job
        var running = false
        var waiters = [UUID: Waiter]()
        var visible: Bool { waiters.values.contains { !$0.prefetch } }
        init(_ job: Job) { self.job = job }
    }

    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var sequence: UInt64 = 0
    private var entries = [String: Entry]()

    public init() {}

    /// A step advances the snapshot, not the world. An unclaimed read will
    /// use the newest completed snapshot when the engine becomes available.
    public var session: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    /// A day boundary may yield to an unclaimed foreground read. Recheck the
    /// live waiters so a cancelled promotion does not interrupt playback.
    public var hasWaitingVisible: Bool {
        lock.lock()
        defer { lock.unlock() }
        return entries.values.contains { !$0.running && $0.visible }
    }

    public func read(key: String, request: Request, session: UInt64,
                     prefetch: Bool = PanelReadIntent.isPrefetch,
                     wake: @Sendable () -> Void) async -> Data? {
        let token = UUID()
        let value = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                lock.lock()
                guard !Task.isCancelled, session == generation else {
                    lock.unlock()
                    continuation.resume(returning: nil)
                    return
                }
                let entry: Entry
                let needsWake: Bool
                if let existing = entries[key] {
                    entry = existing
                    // Re-wake with foreground priority if the only wake
                    // waiting for the host was sent by a speculative reader.
                    needsWake = !prefetch && !existing.visible && !existing.running
                } else {
                    sequence &+= 1
                    entry = Entry(Job(key: key, request: request, sequence: sequence))
                    entries[key] = entry
                    needsWake = true
                }
                entry.waiters[token] = Waiter(prefetch: prefetch, continuation: continuation)
                lock.unlock()
                if needsWake { wake() }
            }
        } onCancel: {
            self.cancel(key: key, token: token)
        }
        return Task.isCancelled ? nil : value
    }

    private func cancel(key: String, token: UUID) {
        lock.lock()
        let entry = entries[key]
        let waiter = entry?.waiters.removeValue(forKey: token)
        if let entry, entry.waiters.isEmpty && !entry.running { entries.removeValue(forKey: key) }
        lock.unlock()
        waiter?.continuation.resume(returning: nil)
    }

    /// FIFO within each priority. A promoted job keeps its original position.
    public func takeNext(visibleOnly: Bool = false) -> Job? {
        lock.lock()
        defer { lock.unlock() }
        var first: Entry?
        var foreground = false
        for e in entries.values where !e.running {
            let visible = e.visible
            if visibleOnly && !visible { continue }
            if let first, (foreground && !visible) ||
                (foreground == visible && first.job.sequence < e.job.sequence) { continue }
            first = e
            foreground = visible
        }
        first?.running = true
        return first?.job
    }

    public func complete(_ job: Job, value: Data?) {
        lock.lock()
        guard let entry = entries[job.key], entry.job.sequence == job.sequence, entry.running else {
            lock.unlock()
            return
        }
        entries.removeValue(forKey: job.key)
        lock.unlock()
        for waiter in entry.waiters.values { waiter.continuation.resume(returning: value) }
    }

    /// Invalidate all waiters on replacement, a write, or an authority switch.
    /// A late response cannot complete another job with the same key.
    public func invalidate() {
        lock.lock()
        generation &+= 1
        let old = entries
        entries = [:]
        lock.unlock()
        for entry in old.values {
            for waiter in entry.waiters.values { waiter.continuation.resume(returning: nil) }
        }
    }

    var waiterCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.values.reduce(0) { $0 + $1.waiters.count }
    }
}
