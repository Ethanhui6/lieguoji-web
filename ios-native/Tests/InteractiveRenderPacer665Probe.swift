// swiftc -parse-as-library Render/InteractiveRenderPacer.swift Tests/InteractiveRenderPacer665Probe.swift -o pacer665
import Foundation

/// Deterministic acquisition callbacks. No display, GPU or wall clock is involved.
@main enum InteractiveRenderPacer665Probe {
    typealias Pacer = InteractiveRenderPacer
    typealias Ticket = Pacer.Ticket

    static func begin(_ p: inout Pacer) -> Ticket {
        precondition(!p.isAcquiring)
        guard let ticket = p.request() else { preconditionFailure("Idle request lost") }
        precondition(p.isAcquiring)
        return ticket
    }

    static func merge(_ p: inout Pacer) {
        let extra = p.request()
        precondition(extra == nil && p.isAcquiring, "More than one acquisition in flight")
    }

    static func expect(_ p: inout Pacer, _ ticket: Ticket, _ action: Pacer.Action,
                       available: Bool = true, visible: Bool = true, stillBusy: Bool = false,
                       file: StaticString = #file, line: UInt = #line) {
        let actual = p.finish(ticket, available: available, visible: visible)
        precondition(actual == action && p.isAcquiring == stillBusy,
                     "Expected \(action), got \(actual), busy \(p.isAcquiring)", file: file, line: line)
    }

    static func checkOwnership() {
        var p = Pacer()
        let first = begin(&p)
        for _ in 0..<512 { merge(&p) }
        expect(&p, first, .draw)
        expect(&p, first, .discard)
        let second = begin(&p)
        precondition(second != first)
        expect(&p, first, .discard, available: false, visible: false, stillBusy: true)
        merge(&p)
        expect(&p, second, .draw)
        expect(&p, second, .discard, available: false)
    }

    static func checkSceneChanges() {
        var p = Pacer()
        for available in [true, false] {
            let frozen = begin(&p)
            merge(&p)
            p.invalidate()
            precondition(p.isAcquiring)
            // Requests from before the freeze cannot resurrect the frozen view.
            expect(&p, frozen, .discard, available: available)

            let old = begin(&p)
            p.invalidate()
            merge(&p)
            p.invalidate()
            expect(&p, old, .discard, available: available)

            let resized = begin(&p)
            p.invalidate()
            merge(&p)
            expect(&p, resized, .discard, available: available, visible: false)
            let hidden = begin(&p)
            merge(&p)
            expect(&p, hidden, .discard, available: available, visible: false)

            let stale = begin(&p)
            p.invalidate()
            merge(&p)
            merge(&p)
            expect(&p, stale, .retry, available: available)
            expect(&p, stale, .discard)
            let fresh = begin(&p)
            expect(&p, stale, .discard, stillBusy: true)
            expect(&p, fresh, .draw)
        }
    }

    static func checkMissingDrawable() {
        var p = Pacer()
        for coalesced in [false, true] {
            let first = begin(&p)
            if coalesced { merge(&p) }
            expect(&p, first, .retry, available: false)
            expect(&p, first, .discard, available: false)
            let last = begin(&p)
            if coalesced { merge(&p) }
            expect(&p, first, .discard, stillBusy: true)
            expect(&p, last, .discard, available: false)
            expect(&p, last, .discard)
            // After the bounded stop, a genuine new interaction has its own retry.
            let next = begin(&p)
            expect(&p, next, .retry, available: false)
            let recovered = begin(&p)
            expect(&p, recovered, .draw)
        }
        let interrupted = begin(&p)
        expect(&p, interrupted, .retry, available: false)
        p.invalidate()
        let resumed = begin(&p)
        expect(&p, resumed, .retry, available: false)
        let offscreen = begin(&p)
        expect(&p, offscreen, .discard, available: false, visible: false)
    }

    static func checkLongGesture() {
        var p = Pacer()
        var outstanding: Ticket?
        var previous: Ticket?
        var draws = 0, retries = 0, presented = 0
        // One callback per eight samples. A resize cancels the in-flight image
        // before the last sample of selected batches. A later input supplies the wake.
        for sample in 1...80_000 {
            let batch = sample / 8
            if sample % 8 == 0 && batch % 13 == 0 { p.invalidate() }
            if outstanding == nil { outstanding = begin(&p) } else { merge(&p) }
            guard sample % 8 == 0, let ticket = outstanding else { continue }
            if let previous { expect(&p, previous, .discard, available: false, stillBusy: true) }
            let action = p.finish(ticket, available: batch % 11 != 0, visible: true)
            precondition(!p.isAcquiring)
            previous = ticket
            outstanding = nil
            if batch % 13 == 0 || batch % 11 == 0 {
                precondition(action == .retry)
                retries += 1
            } else {
                precondition(action == .draw)
                draws += 1
                presented = sample  // The caller reads the latest camera at draw time.
            }
        }
        precondition(draws + retries == 10_000 && presented == 80_000)
        // No new display-link input arrives after the finger stops. Only the
        // result of finish may schedule work, and the first image is unavailable.
        let tail = begin(&p)
        merge(&p)
        var action = p.finish(tail, available: false, visible: true)
        var wakes = 0
        while action == .retry {
            wakes += 1
            precondition(wakes == 1 && !p.isAcquiring)
            let ticket = begin(&p)
            expect(&p, tail, .discard, stillBusy: true)
            action = p.finish(ticket, available: true, visible: true)
        }
        precondition(action == .draw && wakes == 1 && !p.isAcquiring)
        print("InteractiveRenderPacer665Probe passed", presented, "samples", draws, "draws", retries, "retries, tail recovered")
    }

    static func checkRedrawsBeforeUIKit() {
        var p = Pacer()
        precondition(!p.joinCurrentFrame() && !p.isAcquiring)
        var wakes = 0, displayed = 0
        for frame in 1...120 {
            let ticket = begin(&p)
            for _ in 1...5 {
                if !p.joinCurrentFrame() { wakes += 1 }
            }
            expect(&p, ticket, .draw)
            displayed = frame * 5
            precondition(!p.joinCurrentFrame())
        }
        precondition(wakes == 0 && displayed == 600)
        let resized = begin(&p)
        p.invalidate()
        precondition(!p.joinCurrentFrame())
        merge(&p)
        expect(&p, resized, .retry)
        let missing = begin(&p)
        precondition(p.joinCurrentFrame())
        expect(&p, missing, .retry, available: false)
        let retry = begin(&p)
        precondition(!p.joinCurrentFrame())
        expect(&p, retry, .discard, available: false)
        let last = begin(&p)
        expect(&p, last, .draw)
        print("PASS 600 overlapping redraws joined 120 drawable requests; resize, failed retry and final wake")
    }

    static func checkGestureWait() {
        var p = Pacer()
        let idle = begin(&p)
        precondition(p.request(interactiveAt: 1) == nil && !p.delayingGesture(at: 2))
        p.notePendingGesture(at: .nan)
        p.notePendingGesture(at: 2)
        for i in 1...120 { p.notePendingGesture(at: 2 + Double(i) / 1000) }
        precondition(!p.delayingGesture(at: 2.074) && p.delayingGesture(at: 2.076))
        p.clearGestureWait()
        precondition(!p.delayingGesture(at: 3))
        p.notePendingGesture(at: 3)
        precondition(!p.delayingGesture(at: 3.05) && p.delayingGesture(at: 3.1))
        expect(&p, idle, .draw)
        p.notePendingGesture(at: 4)
        precondition(!p.delayingGesture(at: 5))
        let first = p.request(interactiveAt: 10)!
        precondition(!p.delayingGesture(at: 10.074) && !p.delayingGesture(at: 9))
        precondition(p.request(interactiveAt: 10.07) == nil && p.joinCurrentFrame())
        precondition(p.delayingGesture(at: 10.076) && p.delayingGesture(at: 10.382))
        expect(&p, first, .retry, available: false)
        precondition(!p.delayingGesture(at: 11))
        let retry = p.request(interactiveAt: 12)!
        expect(&p, first, .discard, stillBusy: true)
        precondition(!p.delayingGesture(at: 12.05) && p.delayingGesture(at: 12.2))
        p.invalidate()
        p.notePendingGesture(at: 12.3)
        precondition(!p.delayingGesture(at: 13))
        expect(&p, retry, .discard)
        let bad = p.request(interactiveAt: .nan)!
        precondition(!p.delayingGesture(at: 14))
        expect(&p, bad, .draw)
        print("PASS live gesture delay, joined frames, retry, invalidation and idle")
    }

    static func main() {
        checkGestureWait()
        checkRedrawsBeforeUIKit()
        checkOwnership()
        checkSceneChanges()
        checkMissingDrawable()
        checkLongGesture()
    }
}
