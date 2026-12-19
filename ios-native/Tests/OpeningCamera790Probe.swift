import Foundation
import LieguojiCore

/// Link Render/OpeningCameraFlight.swift and App/LaunchCeremony.swift with LieguojiCore.
/// Exercises camera geometry at the reveal stages shared by the display link and ShotTour.
@main enum OpeningCamera790Probe {
    static let map = (width: 1600.0, height: 900.0)
    static let stops: [Float] = [0.03, 0.19, 0.42, 0.60, 0.75, 0.90]

    static func main() {
        for delay in [0.0, 0.016, 0.080, 0.23, 0.40, 0.55, 1.5] {
            var clock = OpeningFrameClock(requested: 10, serial: 4, moving: true)
            clock.submitted(at: 10, serial: 3)
            clock.submitted(at: .nan, serial: 4)
            clock.submitted(at: 9, serial: 4)
            let first = 10 + delay
            precondition(abs(clock.elapsed(at: first) - max(0, delay - 0.25)) < 1e-8)
            clock.submitted(at: first, serial: 4)
            clock.submitted(at: first + 0.25, serial: 4)
            for duration in [1.4, 3.0] {
                let end = 10 + min(0.25, delay) + duration
                precondition(abs(clock.elapsed(at: end) - duration) < 1e-8)
                let direct = OpeningFrameClock(requested: 10, serial: 4, moving: false)
                precondition(abs(direct.elapsed(at: first) - delay) < 1e-8)
            }
        }
        var samples = 0
        for (w, h) in [(320.0, 568.0), (390, 844), (430, 932), (844, 390), (1024, 1366), (1194, 834)] {
            let vp = (width: w, height: h)
            let bounds = MapCamera.scaleBounds(map: map, viewport: vp)
            let target = MapCamera.cover(map: map, viewport: vp)
            let anchor = SIMD2(target.centerX - 0.13 * min(w, h) / target.scale, target.centerY)
            let flight = OpeningCameraFlight(target: target, map: map, viewport: vp,
                capitals: [.init(.nan, 0), .init(1e6, 1e6), .init(800, 450), anchor])
            let poses = stops.map(flight.sample)
            // Serene 1.06× -> 1.00× settle: never shrinks to a fit strip, never detours, strictly monotonic.
            precondition(poses[0].scale >= target.scale * 1.05 - 1e-8)
            for idx in 0..<(poses.count - 1) {
                precondition(poses[idx].scale >= poses[idx + 1].scale - 1e-8)
            }
            precondition(poses[5] == target)
            precondition(flight.sample(OpeningCameraFlight.departure) == poses[0])
            precondition(flight.sample(OpeningCameraFlight.settled) == target)
            precondition(flight.sample(.nan) == target && flight.sample(1) == target)
            // Follow a country near the far coast without swinging across the world.
            let coast = MapCamera(centerX: 1460, centerY: 220, scale: target.scale * 1.85).clamped(map: map, viewport: vp)
            let across = OpeningCameraFlight(target: coast, map: map, viewport: vp, capitals: [])
            precondition(across.sample(OpeningCameraFlight.departure).scale >= coast.scale - 1e-8)
            precondition(across.sample(OpeningCameraFlight.settled) == coast && across.sample(1) == coast)

            for entrance in [LaunchCeremony.Entrance.newWorld, .savedWorld] {
                for fps in [15, 30, 60, 120] {
                    for easing in [true, false] {
                        let ticks = Int(entrance.duration * Double(fps))
                        var previous = poses[0]
                        for i in 0...ticks {
                            let t = Double(i) / Double(ticks)
                            let phase = Float(easing ? 0.76 * t + 0.24 * (1 - pow(1 - t, 2)) : t)
                            let time = OpeningCameraFlight.elapsed(at: phase, duration: entrance.duration, eased: easing)
                            precondition(abs(time - t * entrance.duration) < 0.000001)
                            let next = flight.sample(phase)
                            precondition(next.isValid && bounds.contains(next.scale))
                            precondition(next.scale <= previous.scale + 1e-8)
                            precondition(abs(log(next.scale / previous.scale)) * Double(fps) < 0.5)
                            previous = next
                            samples += 1
                        }
                        precondition(previous == target)
                    }
                }
            }
            let strip = (width: 6500.0, height: 60.0)
            let stripTarget = MapCamera.cover(map: strip, viewport: vp)
            let narrow = OpeningCameraFlight(target: stripTarget, map: strip, viewport: vp, capitals: [])
            precondition(narrow.sample(0).scale >= stripTarget.scale - 1e-8)
            precondition(narrow.sample(1) == stripTarget)
            for x in [0.0, map.width] {
                for y in [0.0, map.height] {
                    let saved = MapCamera(centerX: x, centerY: y, scale: 16)
                        .oriented(heading: 0.45, pitch: 0.40).clamped(map: map, viewport: vp)
                    let resumed = OpeningCameraFlight(target: saved, map: map, viewport: vp, capitals: [anchor])
                    for phase in stops {
                        let frame = resumed.sample(phase)
                        precondition(abs(frame.heading - saved.heading) < 1e-8 && frame.pitch == saved.pitch)
                        precondition(frame.scale >= saved.scale - 1e-8 && abs(log(frame.scale / saved.scale)) < 0.05)
                    }
                    precondition(resumed.sample(1) == saved)
                }
            }
        }
        print("PASS new and saved worlds, six viewports, 15/30/60/120 Hz, eased and linear, 24 restored corners, \(samples) samples")
    }
}
