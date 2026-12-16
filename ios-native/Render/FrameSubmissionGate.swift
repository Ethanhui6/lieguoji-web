import Foundation

/// One producer (the view) and independent Metal completion callbacks.
/// Saturation coalesces requests into one wake on the next released slot.
/// A newer frame may arrive before that wake is delivered on the main queue.
final class FrameSubmissionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var available = 3
    private var missed = false
    private var queued = false

    func begin() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard available > 0 else {
            missed = true
            return false
        }
        available -= 1
        missed = false
        queued = false
        return true
    }

    /// Only the completion that first frees space schedules a wake.
    @discardableResult
    func finish() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        precondition(available < 3)
        available += 1
        guard missed, !queued else { return false }
        missed = false
        queued = true
        return true
    }

    func consumeWake() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard queued else { return false }
        queued = false
        return true
    }
}
