/// The camera already consumes new touch samples, animations and inertia first.
/// A stationary finger alone has no frame to produce. Manual motion can finish while paused.
enum MapFrameDemand: Equatable {
    case idle, heldMotion, motion, effect, reveal

    static func next(motion: Bool, effects: @autoclosure () -> Bool, playing: Bool,
                     holding: Bool, revealing: Bool) -> Self {
        if motion { return holding ? .heldMotion : .motion }
        if playing && effects() { return holding ? .heldMotion : .effect }
        return revealing ? .reveal : .idle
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
