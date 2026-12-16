#if FRAME_SUBMISSION_PROBE
import Foundation
import Dispatch

@main
struct FrameSubmissionProbe {
    static func main() {
        let gate = FrameSubmissionGate()
        precondition(gate.begin() && !gate.finish(gpuCost: 0.019, completedAt: 1))
        precondition(gate.takeGPUCost(at: 1.01) == 0.019 && gate.takeGPUCost(at: 1.02) == 0)
        precondition(gate.begin() && !gate.finish(gpuCost: 0.033, completedAt: 2))
        precondition(gate.takeGPUCost(at: 2.5) == 0)
        precondition(gate.begin() && !gate.finish(gpuCost: .nan, completedAt: 3))
        precondition(gate.takeGPUCost(at: 3.01) == 0)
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
            // A queued idle wake must not let an interaction run ahead.
            precondition(gate.begin() && gate.begin() && gate.begin() && !gate.begin())
            precondition(gate.finish() && !gate.begin(interactive: true))
            precondition(!gate.consumeWake() && gate.awaitingCapacity)
            precondition(gate.finish() && gate.consumeWake() && !gate.awaitingCapacity)
            precondition(gate.begin(interactive: true) && !gate.begin(interactive: true))
            // Releasing the gesture allows the regular three-slot path again.
            precondition(gate.begin() && !gate.awaitingCapacity)
            for _ in 0..<3 { precondition(!gate.finish()) }
            precondition(gate.begin() && gate.begin() && gate.begin())
            for _ in 0..<48 { precondition(!gate.begin(interactive: true)) }
            DispatchQueue.concurrentPerform(iterations: 3) { _ in gate.finish() }
            precondition(gate.consumeWake() && !gate.consumeWake())
            // A missing drawable must release its slot immediately.
            precondition(gate.begin())
            precondition(!gate.finish())
        }
        print("FrameSubmissionProbe passed: 1000 coalescing, concurrency and takeover cycles")
    }
}
#endif
