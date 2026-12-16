// Compile with MapCamera.swift, SiegeFormationLayout.swift and SiegeMarker.swift.
import Foundation

@main
enum SiegeFormation710Probe {
    static let city = SIMD2<Float>(200, 130)
    static let camera = MapCamera(centerX: 200, centerY: 130, scale: 4)
    static let portrait = CGSize(width: 390, height: 844)

    static func main() {
        let keys = ["A2", "D1", "A1", "D2", "A3"]
        func ranked(_ order: [String]) -> [String: SiegeMarker] {
            var roster = SiegeMarker.Roster()
            roster.add(province: 1, city: city, defender: 3, attacker: 4)
            roster.add(province: 2, city: city, defender: 3, attacker: 4)
            for (i, key) in order.enumerated() {
                let attacking = key.hasPrefix("A")
                roster.consider(index: i, key: key, province: key == "A3" ? 2 : 1,
                                nation: attacking ? 4 : 3, position: city, status: attacking ? "sieging" : "idle",
                                travel: "arrived", unavailable: false)
            }
            var result = [String: SiegeMarker]()
            roster.assign { result[order[$0]] = $1 }
            return result
        }
        let first = ranked(keys)
        precondition(first.count == 5 && first == ranked(Array(keys.reversed())))
        precondition(first["A1"]?.rank == 0 && first["A2"]?.rank == 1 && first["A3"]?.rank == 0)
        precondition(first["D1"]?.rank == 0 && first["D2"]?.rank == 1)
        precondition(first["D2"]?.attacking == false && first["A2"]?.attacking == true)

        var invalid = SiegeMarker.Roster()
        invalid.add(province: 1, city: city, defender: 3, attacker: 4)
        invalid.add(province: 2, city: city, defender: 3, attacker: nil)
        invalid.add(province: 3, city: city, defender: 3, attacker: 4)
        invalid.add(province: 3, city: city, defender: 3, attacker: 5)
        invalid.add(province: 4, city: SIMD2(.nan, 0), defender: 3, attacker: 4)
        for province in [2, 3, 4, 5] {
            invalid.consider(index: 0, key: "A", province: province, nation: 4, position: city,
                             status: "fighting", travel: "halted", unavailable: false)
        }
        for (nation, status, travel, unavailable) in [
            (1, "fighting", "arrived", false), (3, "retreating", "arrived", false),
            (4, "fighting", "moving", false), (4, "sieging", "blocked", false),
            (3, "sieging", "arrived", false), (4, "idle", "arrived", true)
        ] {
            invalid.consider(index: 0, key: "X", province: 1, nation: nation, position: city,
                             status: status, travel: travel, unavailable: unavailable)
        }
        invalid.consider(index: 0, key: "remote", province: 1, nation: 3, position: city + SIMD2(17, 7),
                         status: "idle", travel: "arrived", unavailable: false)
        invalid.assign { _, _ in preconditionFailure("unverified or departed unit in formation") }
        // A physically held contact can retain a live route in the snapshot.
        invalid.consider(index: 2, key: "held", province: 1, nation: 4, position: city,
                         status: "fighting", travel: "moving", unavailable: false, contact: true)
        var held = 0
        invalid.assign { index, marker in
            precondition(index == 2 && marker.attacking && marker.rank == 0)
            held += 1
        }
        precondition(held == 1)

        for viewport in [portrait, CGSize(width: 844, height: 390)] {
            for heading in [0.0, 1.1, 2.7, -1.5] {
                let lens = camera.oriented(heading: heading, pitch: 0.57)
                let view = SiegeMarker.View(camera: lens, viewport: viewport, icon: 24)
                let pos = city + SIMD2(2.2, -1.7)
                for attacking in [true, false] {
                    for rank in 0..<6 {
                        let marker = SiegeMarker(city: city, attacking: attacking, rank: rank)
                        for selected in [false, true] {
                            let offset = marker.offset(at: pos, selected: selected, view: view)!
                            let size = selected ? view.icon * 1.3 : view.icon
                            let diff = lens.screenDelta(Double(pos.x - city.x), Double(pos.y - city.y))
                            let target = SIMD2(Float(diff.x), Float(diff.y)) + offset * size
                            let edge = abs(target.x) - size * 0.58
                            precondition(edge >= 60 && (attacking ? target.x > 0 : target.x < 0))
                            if rank == 0 { precondition(abs(target.y) < 0.001) }
                            if rank == 1 { precondition(target.y < -size * 0.8) }
                            if rank == 2 { precondition(target.y > size * 0.8) }
                        }
                    }
                }
            }
        }
        let view = SiegeMarker.View(camera: camera, viewport: portrait, icon: 24)
        let attacker = first["A1"]!
        let projection = SiegeMarker.Projection(marker: attacker, position: city + SIMD2(2, 1),
                                                selected: true, view: view)
        precondition(!projection.needsLayout(in: view))
        precondition(!projection.needsLayout(in: .init(camera: camera.panned(dx: 20, dy: 10), viewport: portrait, icon: 24)))
        precondition(projection.needsLayout(in: .init(camera: camera.oriented(heading: 1.5, pitch: 0.5),
                                                      viewport: portrait, icon: 24)))
        for dx: Float in [36, .infinity, .nan] {
            precondition(attacker.offset(at: city + SIMD2(dx, 0), selected: false, view: view) == nil)
        }
        for width: CGFloat in [0, 40, .nan] {
            let tiny = SiegeMarker.View(camera: camera, viewport: CGSize(width: width, height: 300), icon: 24)
            precondition(attacker.offset(at: city, selected: false, view: tiny) == nil)
        }
        for rank in [6, 7, 10, 1000] {
            let p = SiegeFormationLayout.slot(attacking: true, rank: rank, icon: 24, clearance: 61)
            precondition(p.x > 0 && p.x <= 61 + 3 * 24 && p.y.isFinite)
        }
        print("PASS siege roles, stable slots, camera, selection, edges, withdrawal and legacy fallback")
    }
}
