// swiftc MapCamera.swift SiegeFormationLayout.swift SiegeMarker.swift SiegeContinuity786Probe.swift
import Foundation

@main
enum SiegeContinuity786Probe {
    typealias Point = SIMD2<Float>
    static let city = Point(200, 130)
    static let icon: Float = 24
    static let portrait = CGSize(width: 390, height: 844)
    static let camera = MapCamera(centerX: 200, centerY: 130, scale: 4)

    static func main() {
        var worst: Float = 0
        var frames = 0
        let marker = SiegeMarker(city: city, attacking: true, rank: 0)

        // Two sides of a 0.10 pt shake at the original hard cutoff.
        let edge = Double(portrait.width / 2) - 61 - Double(icon) * 1.2
        let shifted = city - Point(4, 0)
        let edgePair = [-0.05, 0.05].map { camera.panned(dx: edge + $0, dy: 0) }
        let zoomPair = [-0.05, 0.05].map { MapCamera(centerX: 200, centerY: 130, scale: (43.2 + $0) / 4) }
        for (lenses, position) in [(edgePair, city), (zoomPair, shifted)] {
            let views = lenses.map { SiegeMarker.View(camera: $0, viewport: portrait, icon: icon) }
            for base in [Point.zero, Point(0.31, -0.22)] {
                let pose = SiegeMarker.Projection(marker: marker, position: position, selected: false,
                                                  view: views[0], fallback: base)
                let start = pose.offset ?? base
                let end = marker.offset(at: position, selected: false, view: views[1], fallback: base) ?? base
                let jump = (start - end) * icon
                precondition(hypot(jump.x, jump.y) < 0.005)
                for i in 0..<240 {
                    precondition(!pose.needsLayout(in: views[i % 2]))
                }
                // Suppressed subpixel changes must still accumulate relative to the last draw.
                precondition(pose.needsLayout(in: .init(camera: camera, viewport: portrait, icon: icon)))
            }
        }

        // Test the full approach, including the middle of the blend. All
        // markers should converge to their own stack slot, not to one point.
        for viewport in [portrait, CGSize(width: 844, height: 390)] {
            for attacking in [false, true] {
                for selected in [false, true] {
                    for rank in [0, 1, 4, 6] {
                        let marker = SiegeMarker(city: city, attacking: attacking, rank: rank)
                        let size = selected ? icon * 1.3 : icon
                        let sign: Float = attacking ? 1 : -1
                        let base = Point(-sign * 0.29, 0.26)
                        let lens = camera.oriented(heading: 0.67, pitch: 0.54)
                        func offset(_ camera: MapCamera, _ position: Point) -> Point {
                            let view = SiegeMarker.View(camera: camera, viewport: viewport, icon: icon)
                            return marker.offset(at: position, selected: selected, view: view, fallback: base) ?? base
                        }
                        let slot = SiegeFormationLayout.slot(attacking: attacking, rank: rank,
                            icon: icon, clearance: 61 + (size - icon) * 0.6)
                        let initial = offset(lens, city) * size
                        precondition(hypot(initial.x - slot.x, initial.y - slot.y) < 0.001)
                        for axis in [Point(sign, 0), Point(-sign, 0), Point(0, -1), Point(0, 1)] {
                            var last = offset(lens, city)
                            let half = axis.x == 0 ? viewport.height / 2 : viewport.width / 2
                            let count = Int(half * 10) + 1
                            for step in 1...count {
                                let delta = axis * (Float(step) * 0.1)
                                let next = offset(lens.panned(dx: Double(delta.x), dy: Double(delta.y)), city)
                                let change = (next - last) * size
                                let distance = hypot(change.x, change.y)
                                precondition(distance < 0.75)
                                worst = max(worst, distance)
                                last = next
                                frames += 1
                            }
                            precondition(last == base)
                        }
                        let unit = city - Point(4 * sign, 0)
                        var last = offset(camera, unit)
                        for i in 161...460 {
                            let scale = Double(i) / 40
                            let next = offset(MapCamera(centerX: 200, centerY: 130, scale: scale), unit)
                            let change = (next - last) * size
                            let distance = hypot(change.x, change.y)
                            precondition(distance < 1.25)
                            worst = max(worst, distance)
                            last = next
                            frames += 1
                        }
                        precondition(last == base)
                    }
                }
            }
        }
        print("PASS 960 boundary checks,", frames, "continuous pan/zoom frames, max offset step", worst, "pt")
    }
}
