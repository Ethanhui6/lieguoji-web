// swiftc -parse-as-library Render/Energy.swift Tests/MapFramePacingProbe.swift -o pacing
// Deterministic CPU draw samples. These are policy checks, not device benchmarks.
import Foundation

@main enum MapFramePacingProbe {
    struct Stream {
        var pacing = MapFramePacing()
        var now = 0.0
        var requested = 120
        var maximum = 120
        var interactive = true

        mutating func rate() -> Int {
            pacing.target(requested: requested, maximum: maximum, interactive: interactive, at: now)
        }
        mutating func run(_ count: Int, milliseconds: Double, interval: Double? = nil) {
            for _ in 0..<count {
                let fps = rate()
                let cost = milliseconds / 1000
                now += interval ?? max(cost, 1 / Double(fps))
                pacing.record(at: now, drawSeconds: cost, interactive: interactive, cruising: !interactive)
            }
        }
        func defers(_ speed: Int = 32, remote: Bool = false, dragging: Bool = true) -> Bool {
            pacing.deferPrefetch(at: now, dragging: dragging, speed: speed, remote: remote)
        }
    }

    static func main() {
        for level in 0...3 {
            for preferred in [30, 40, 60, 80, 120] {
                let drag = Energy.adaptiveGlideFPS(preferred: preferred, highSpeed: true, interactive: true, thermalLevel: level)
                let fast = Energy.adaptiveGlideFPS(preferred: preferred, highSpeed: true, interactive: false, thermalLevel: level)
                let normal = Energy.adaptiveGlideFPS(preferred: preferred, highSpeed: false, interactive: false, thermalLevel: level)
                precondition(drag == min(preferred, [120, 120, 60, 48][level]))
                precondition(fast == min(preferred, [60, 60, 40, 30][level]))
                precondition(normal == min(preferred, [120, 80, 60, 30][level]))
            }
        }
        var sustained = MapFramePacing()
        for tick in 0..<50 {
            let time = Double(tick) * 0.02
            _ = sustained.target(requested: 120, maximum: 120, interactive: false, at: time)
            sustained.record(at: time, drawSeconds: 0.002, gpuSeconds: 0.014, interactive: false, cruising: true)
        }
        precondition(sustained.target(requested: 120, maximum: 120, interactive: false, at: 1) == 60)
        for tick in 0..<50 {
            let time = 1 + Double(tick) * 0.01
            precondition(sustained.target(requested: 120, maximum: 120, interactive: true, at: time) == 120)
            sustained.record(at: time, drawSeconds: 0.002, gpuSeconds: 0.025, interactive: true, cruising: false)
        }
        print("PASS GPU-bound steady cruise and immediate interactive budget")
        var drag = Stream()
        drag.requested = 60
        drag.run(2, milliseconds: 53)
        precondition(!drag.defers(2))
        drag.run(1, milliseconds: 2)
        drag.run(2, milliseconds: 53)
        precondition(!drag.defers(2))
        drag.run(1, milliseconds: 53)
        for speed in [1, 2, 4, 8, 16, 32, 64] {
            precondition(drag.defers(speed))
            precondition(!drag.defers(speed, remote: true))
            precondition(!drag.defers(speed, dragging: false))
        }
        precondition(!drag.defers(0) && drag.rate() == 60)
        drag.run(5, milliseconds: 2)
        precondition(drag.defers(2))
        drag.run(6, milliseconds: 2)
        precondition(!drag.defers(2))
        drag.requested = 30
        drag.run(50, milliseconds: 34)
        precondition(!drag.defers(2))
        for _ in 0..<3 {
            drag.now += 0.062
            drag.pacing.record(at: drag.now, drawSeconds: 0.002, gpuSeconds: 0.061,
                               interactive: true, cruising: false)
        }
        precondition(drag.defers(2))
        drag.interactive = false
        precondition(drag.rate() == 30 && !drag.defers(2))
        drag.interactive = true
        precondition(drag.rate() == 30 && !drag.defers(2))
        drag.run(3, milliseconds: 55)
        drag.now += 0.5
        precondition(!drag.defers(2))
        print("PASS 1x–64x foreground drag, short spike, GPU overrun, release, 30 Hz, remote and pause")
        var stream = Stream()
        stream.run(60, milliseconds: 2, interval: 1.0 / 15) // Intentional throttling.
        stream.run(1, milliseconds: 65)
        stream.run(12, milliseconds: 3)
        precondition(stream.rate() == 120 && !stream.defers())
        stream.run(7, milliseconds: 9)
        precondition(stream.rate() == 120)
        stream.run(1, milliseconds: 9)
        precondition(stream.rate() == 80 && stream.defers(16) && stream.defers(64))
        precondition(!stream.defers(8) && !stream.defers(remote: true) && !stream.defers(dragging: false))
        for _ in 0..<500 {
            stream.run(1, milliseconds: 9)
            precondition(stream.rate() == 80, "Must not oscillate between 80 and 120")
        }
        stream.run(50, milliseconds: 3)
        precondition(stream.rate() == 80)
        stream.run(40, milliseconds: 3)
        precondition(stream.rate() == 120 && !stream.defers())
        print("PASS player and thermal caps, throttled delivery, isolated spike, sustained stress, hysteresis")

        stream.run(100, milliseconds: 31)
        precondition(stream.rate() == 60 && stream.defers())
        stream.now += 0.5
        precondition(!stream.defers())
        precondition(stream.rate() == 120)
        stream.maximum = 60
        stream.run(8, milliseconds: 18)
        precondition(stream.rate() == 60 && stream.defers())
        stream.requested = 30
        stream.run(90, milliseconds: 3)
        precondition(stream.rate() == 30 && !stream.defers())
        stream.maximum = 120
        stream.requested = 60
        stream.interactive = false
        var transitions = [stream.rate()]
        for _ in 0..<70 {
            stream.run(1, milliseconds: 31)
            let fps = stream.rate()
            if fps != transitions.last { transitions.append(fps) }
        }
        precondition(transitions == [60, 48, 40, 30] && !stream.defers())
        for _ in 0..<180 {
            stream.run(1, milliseconds: 4)
            let fps = stream.rate()
            if fps != transitions.last { transitions.append(fps) }
        }
        precondition(transitions == [60, 48, 40, 30, 40, 48, 60])
        print("PASS hardware and interaction limits, stale sample, local-only prefetch, cruise", transitions)

        stream.run(70, milliseconds: 31)
        stream.interactive = true
        stream.requested = 120
        precondition(stream.rate() == 120 && !stream.defers())
        stream.run(8, milliseconds: 9)
        stream.pacing.record(at: stream.now, drawSeconds: 0.030, interactive: false, cruising: false)
        precondition(stream.rate() == 120 && !stream.defers())
        for invalid in [0.0, -1.0, .nan, .infinity, 0.8] {
            stream.pacing.record(at: stream.now, drawSeconds: invalid, interactive: true, cruising: false)
            precondition(stream.rate() == 120 && !stream.defers())
        }
        print("PASS cruise-to-drag priority, inactive frames, invalid samples")
    }
}
