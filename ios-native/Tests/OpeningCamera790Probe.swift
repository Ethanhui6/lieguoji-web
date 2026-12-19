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
            for duration in [2.6, 4.4] {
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
            precondition(poses[0] == .fit(map: map, viewport: vp))
            precondition(poses[0].scale < poses[1].scale && poses[1].scale < poses[2].scale)
            precondition(poses[2].scale < poses[3].scale && poses[3].scale > poses[4].scale)
            precondition(poses[4].scale > poses[5].scale && poses[5] == target)
            precondition(flight.sample(OpeningCameraFlight.departure) == poses[0])
            precondition(flight.sample(OpeningCameraFlight.settled) == target)
            // Follow a country near the far coast, not just a central capital.
            let coast = MapCamera(centerX: 1460, centerY: 220, scale: target.scale * 1.85)
            let across = OpeningCameraFlight(target: coast, map: map, viewport: vp, capitals: [])
            let start = across.sample(OpeningCameraFlight.departure), mid = across.sample(0.32), peak = across.sample(OpeningCameraFlight.peak)
            precondition(mid.centerX > (start.centerX + peak.centerX) / 2 && mid.centerX < peak.centerX)
            precondition(across.sample(OpeningCameraFlight.settled) == coast && across.sample(1) == coast)
            let near = flight.sample(OpeningCameraFlight.peak)
            precondition(near.scale >= target.scale * 1.25 - 1e-8)
            precondition(abs(near.centerX - anchor.x) < 1e-8)
            precondition(flight.sample(OpeningCameraFlight.settled) == target)
            precondition(flight.sample(.nan) == target && flight.sample(1) == target)
            if w == 390 {
                print("390x844 stage scales", poses.map { $0.scale }, "landing", target.scale,
                      "peak offset pt", (target.centerX - near.centerX) * near.scale)
            }

            for entrance in [LaunchCeremony.Entrance.newWorld, .savedWorld] {
                for fps in [15, 30, 60, 120] {
                    for easing in [true, false] {
                        let ticks = Int(entrance.duration * Double(fps))
                        var previous = poses[0]
                        var falling = false
                        for i in 0...ticks {
                            let t = Double(i) / Double(ticks)
                            let phase = Float(easing ? 0.76 * t + 0.24 * (1 - pow(1 - t, 2)) : t)
                            let time = OpeningCameraFlight.elapsed(at: phase, duration: entrance.duration, eased: easing)
                            precondition(abs(time - t * entrance.duration) < 0.000001)
                            let next = flight.sample(phase)
                            precondition(next.isValid && bounds.contains(next.scale))
                            if next.scale < previous.scale { falling = true }
                            if falling { precondition(next.scale <= previous.scale + 1e-8) }
                            precondition(abs(log(next.scale / previous.scale)) * Double(fps) < 2.2)
                            precondition(hypot(next.centerX - previous.centerX, next.centerY - previous.centerY)
                                * next.scale * Double(fps) < 0.5 * min(w, h))
                            previous = next
                            samples += 1
                        }
                        precondition(falling && previous == target)
                    }
                }
            }
            let strip = (width: 6500.0, height: 60.0)
            let stripTarget = MapCamera.cover(map: strip, viewport: vp)
            let narrow = OpeningCameraFlight(target: stripTarget, map: strip, viewport: vp, capitals: [])
            precondition(narrow.sample(0.58).scale / narrow.sample(0).scale <= 5.50001)
            precondition(narrow.sample(1) == stripTarget)
            let empty = OpeningCameraFlight(target: target, map: map, viewport: vp, capitals: [])
            precondition(empty.sample(0.59).centerX != target.centerX)
            for x in [0.0, map.width] {
                for y in [0.0, map.height] {
                    let saved = MapCamera(centerX: x, centerY: y, scale: 16)
                        .oriented(heading: 0.45, pitch: 0.40).clamped(map: map, viewport: vp)
                    let resumed = OpeningCameraFlight(target: saved, map: map, viewport: vp, capitals: [anchor])
                    for phase in stops {
                        let frame = resumed.sample(phase)
                        precondition(frame.centerX == saved.centerX && frame.centerY == saved.centerY)
                        precondition(abs(frame.heading - saved.heading) < 1e-8 && frame.pitch == saved.pitch)
                        precondition(abs(log(frame.scale / saved.scale)) < 0.15)
                    }
                    precondition(resumed.sample(1) == saved)
                }
            }
        }
        print("PASS new and saved worlds, six viewports, 15/30/60/120 Hz, eased and linear, 24 restored corners, \(samples) samples")
    }
}
