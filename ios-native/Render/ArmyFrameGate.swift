/// A sheet that covers the map can outlive many simulation days. Keep the
/// current army list on the controller, never a queue of hidden animations.
struct ArmyFrameGate {
    enum Action: Equatable { case unchanged, deferred, display(snap: Bool) }

    private var shownRevision = -1
    private(set) var deferred = false

    mutating func update(revision: Int, covered: Bool, snap: Bool) -> Action {
        guard revision != shownRevision else { return .unchanged }
        guard !covered else {
            deferred = true
            return .deferred
        }
        let jumpToCurrent = snap || deferred
        shownRevision = revision
        deferred = false
        return .display(snap: jumpToCurrent)
    }
}
