#if FRAME_SUBMISSION_PROBE
import Foundation
import Dispatch

@main
struct FrameSubmissionProbe {
    static func main() {
        let gate = FrameSubmissionGate()
        for _ in 0..<1000 {
            precondition(gate.begin() && gate.begin() && gate.begin())
            for _ in 0..<48 { precondition(!gate.begin()) }
            DispatchQueue.concurrentPerform(iterations: 3) { _ in gate.finish() }
            precondition(gate.consumeWake() && !gate.consumeWake())
            precondition(gate.begin() && gate.begin() && gate.begin() && !gate.begin())
            precondition(gate.finish())
            // A new gesture frame beats the queued wake.
            precondition(gate.begin())
            precondition(!gate.consumeWake())
            for _ in 0..<3 { precondition(!gate.finish()) }
            // A missing drawable must release its slot immediately.
            precondition(gate.begin())
            precondition(!gate.finish())
        }
        print("FrameSubmissionProbe passed: 1000 coalescing, concurrency and takeover cycles")
    }
}
#endif
