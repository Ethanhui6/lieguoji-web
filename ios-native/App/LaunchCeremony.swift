/// One value per entrance. A queued skip bypasses only the presentation, never
/// generation, save validation or the first displayed frame of the new world.
struct LaunchCeremony {
    /// Select at the entry point. A cached scenario is still a new world,
    /// and a legacy save without a stored camera is still a continuation.
    enum Entrance {
        case newWorld
        case savedWorld

        var duration: Double {
            switch self {
            case .newWorld: return 6.8
            case .savedWorld: return 3.2
            }
        }
    }

    static let reducedFade = 0.16

    // Radius in capital-to-border units. Advance over most of the existing
    // ceremony instead of colouring the whole realm in the last few frames.
    static func pigmentFront(_ stage: Float) -> Float {
        (min(1, max(0, stage)) - 0.215) / 0.625
    }

    enum Presentation: Equatable {
        case unfold
        case dissolve
        case skipped
    }

    private(set) var skipRequested = false
    private(set) var started = false

    mutating func requestSkip() -> Bool {
        guard !skipRequested else { return false }
        skipRequested = true
        return true
    }

    mutating func begin(reduceMotion: Bool) -> Presentation? {
        guard !started else { return nil }
        started = true
        guard !skipRequested else { return .skipped }
        return reduceMotion ? .dissolve : .unfold
    }
}

/// Submission alone is not evidence of a visible frame. Retry only occasionally,
/// and charge timeouts to foreground time so backgrounding cannot fail a load.
struct OpeningFrameWait {
    enum Action { case wait, redraw, ready, timedOut }
    private var activeTime = 0.0
    private var nextRedraw = 0.6

    mutating func poll(delta: Double, active: Bool, submitted: Bool, visible: Bool) -> Action {
        guard active else { return .wait }
        if visible { return .ready }
        activeTime += min(0.1, max(0, delta))
        if activeTime >= 8 { return .timedOut }
        if submitted, activeTime >= nextRedraw {
            nextRedraw = activeTime + 0.6
            return .redraw
        }
        return .wait
    }
}
