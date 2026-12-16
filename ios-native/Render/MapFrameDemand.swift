/// The camera already consumes new touch samples, animations and inertia first.
/// A stationary finger alone has no frame to produce. Manual motion can finish while paused.
enum MapFrameDemand: Equatable {
    case idle, heldMotion, motion, effect, reveal

    // Gesture samples have already been consumed. Do not request a duplicate
    // drawable for a stationary touch. Reveal and the final idle frame still run.
    func canWaitForDrawable(revealing: Bool) -> Bool {
        !revealing && (self == .motion || self == .effect || self == .heldMotion)
    }

    // A playing map with its own animation tick already has a draw scheduled.
    // The coordinator retains the final paint even if motion stops on that tick.
    static func coalesceUpdate(hasTick: Bool, playing: Bool, covered: Bool,
                               cameraActive: Bool, metalLabels: Bool) -> Bool {
        hasTick && playing && !covered && !cameraActive && metalLabels
    }

    static func next(motion: Bool, effects: @autoclosure () -> Bool, playing: Bool,
                     holding: Bool, revealing: Bool) -> Self {
        if motion { return holding ? .heldMotion : .motion }
        if playing && effects() { return holding ? .heldMotion : .effect }
        return revealing ? .reveal : .idle
    }
}

/// A partially covered map must still receive the last change if the simulation
/// stops within one refresh window. One pending callback always draws live state.
struct SheetMapRefresh {
    enum Action: Equatable { case draw, scheduled, schedule(UInt64, Double) }
    private var lastDraw = -Double.infinity
    private var serial: UInt64 = 0
    private var pending: UInt64?

    mutating func cancel() {
        pending = nil
        lastDraw = -.infinity
    }

    mutating func request(now: Double, force: Bool, hot: Bool) -> Action {
        let delay = lastDraw + (hot ? 1.0 / 12 : 1.0 / 15) - now
        if !force, delay.isFinite, delay > 0.0005 {
            if pending != nil { return .scheduled }
            serial &+= 1
            pending = serial
            return .schedule(serial, delay)
        }
        pending = nil
        lastDraw = now
        return .draw
    }

    mutating func consume(_ ticket: UInt64) -> Bool {
        guard pending == ticket else { return false }
        pending = nil
        return true
    }
}

/// Only count consecutive submissions during an active display sequence. Preserve stalls of
/// any length while the link runs, and discard the gap before a new gesture or a resumed scene.
struct MapSubmissionClock {
    private var previous: Double?

    mutating func reset() { previous = nil }

    mutating func interval(at time: Double, continuous: Bool) -> Double? {
        guard continuous, time.isFinite else { reset(); return nil }
        defer { previous = time }
        guard let previous, time > previous else { return nil }
        return time - previous
    }
}
