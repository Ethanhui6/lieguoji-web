import Foundation

/// One producer (the view) and independent Metal completion callbacks.
/// Saturation coalesces requests into one wake on the next released slot.
/// A newer frame may arrive before that wake is delivered on the main queue.
final class FrameSubmissionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var available = 3
    // While the camera is moving there may be one frame on the GPU
    // and one in preparation. Keep the third slot for stationary scenes.
    private var slotsNeeded = 0
    private var queued = false
    private var gpuSample: (cost: Double, completed: Double)?

    /// Consume an actual GPU dwell measurement at most once. No new
    /// dispatch to the main queue and no sample retained after a long idle.
    func takeGPUCost(at now: Double) -> Double {
        lock.lock()
        defer { lock.unlock() }
        defer { gpuSample = nil }
        guard let sample = gpuSample, now >= sample.completed,
              now - sample.completed < 0.15 else { return 0 }
        return sample.cost
    }

    var awaitingCapacity: Bool {
        lock.lock()
        defer { lock.unlock() }
        return slotsNeeded > 0
    }

    func begin(interactive: Bool = false) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        // A new request supersedes even a queued wake for the old limit.
        queued = false
        let required = interactive ? 2 : 1
        guard available >= required else {
            slotsNeeded = required
            return false
        }
        available -= 1
        slotsNeeded = 0
        return true
    }

    /// Only the completion that first frees space schedules a wake.
    @discardableResult
    func finish(gpuCost: Double = 0, completedAt: Double = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        precondition(available < 3)
        available += 1
        if completedAt.isFinite, gpuCost.isFinite, gpuCost > 0, gpuCost < 1 {
            gpuSample = (gpuCost, completedAt)
        }
        guard slotsNeeded > 0, available >= slotsNeeded, !queued else { return false }
        slotsNeeded = 0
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
