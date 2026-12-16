#if PANEL_PUBLISH_PROBE
import Foundation

/// Compile with App/PanelPublishGate.swift. Time values are monotonic seconds.
@main enum PanelPublishProbe {
    typealias Decision = PanelPublishGate.Decision

    static func scheduled(_ decision: Decision, delay expected: Double) -> UInt64 {
        guard case let .schedule(ticket, delay) = decision,
              abs(delay - expected) < 1e-8, delay > 0 else {
            fatalError("Unexpected schedule \(decision), expected \(expected)")
        }
        return ticket
    }

    static func main() {
        var g = PanelPublishGate()
        func state(_ time: Double, _ gap: Double = 1.85, drag: Bool = false, alive: Bool = true) -> Decision {
            g.update(now: time, gap: gap, interacting: drag, hasState: alive)
        }
        // Late in a 1.85s cycle, a new sample only waits the remaining 50ms.
        precondition(state(20) == .publish)
        let ticket = scheduled(state(21.8), delay: 0.05)
        precondition(state(21.81) == .quiet)
        let retry = scheduled(g.fire(ticket: ticket, now: 21.84, interacting: false), delay: 0.01)
        precondition(g.fire(ticket: retry, now: 21.86, interacting: false) == .publish)
        precondition(g.fire(ticket: retry, now: 21.87, interacting: false) == .quiet)

        // A forced action supersedes the old timer. Its stale callback may
        // not clear a later timer for a new piece of data.
        g.reset()
        precondition(state(30) == .publish)
        let superseded = scheduled(state(30.5), delay: 1.35)
        precondition(g.force(now: 31) == .publish)
        let next = scheduled(state(31.5), delay: 1.35)
        precondition(g.fire(ticket: superseded, now: 31.86, interacting: false) == .quiet)
        precondition(state(32) == .quiet)
        precondition(g.fire(ticket: next, now: 32.86, interacting: false) == .publish)

        // A held map only needs one catch-up, even if a timer comes due.
        for n in 0..<1000 {
            g.reset()
            let t = 50.0 + Double(n) * 5
            precondition(state(t) == .publish)
            let old = scheduled(state(t + 0.5), delay: 1.35)
            if n.isMultiple(of: 2) {
                precondition(state(t + 0.75, drag: true) == .quiet)
            }
            precondition(g.fire(ticket: old, now: t + 2, interacting: true) == .quiet)
            precondition(state(t + 2.1, drag: true) == .quiet)
            precondition(g.settled(now: t + 2.2) == .publish)
            precondition(g.settled(now: t + 2.3) == .quiet)
            precondition(g.fire(ticket: old, now: t + 2.4, interacting: false) == .quiet)
        }
        g.reset()
        precondition(state(6000) == .publish)
        let pending = scheduled(state(6000.04), delay: 1.81)
        let fast = scheduled(state(6000.06, 0.08), delay: 0.02)
        precondition(g.fire(ticket: fast, now: 6000.09, interacting: false) == .publish)
        precondition(g.fire(ticket: pending, now: 6002, interacting: false) == .quiet)
        precondition(state(6010, drag: true) == .quiet)
        precondition(g.force(now: 6011) == .publish)
        precondition(g.settled(now: 6012) == .quiet)

        let beforeReset = scheduled(state(6012.1), delay: 0.75)
        precondition(state(6012.2, drag: true, alive: false) == .publish)
        precondition(state(6012.3) == .publish)
        precondition(g.fire(ticket: beforeReset, now: 6012.9, interacting: false) == .quiet)
        let previous = scheduled(state(6013), delay: 1.15)
        g.reset()
        precondition(state(6013.1) == .publish)
        let fresh = scheduled(state(6013.2), delay: 1.75)
        precondition(g.fire(ticket: previous, now: 6014.2, interacting: false) == .quiet)
        precondition(g.fire(ticket: fresh, now: 6015, interacting: false) == .publish)
        print("PASS panel publish deadlines, active gestures x1000, stale tickets, force, pause and world reset")
    }
}
#endif
