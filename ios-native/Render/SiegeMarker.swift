import Foundation
#if canImport(LieguojiCore)
import LieguojiCore
#endif

/// This is marker geometry only. The route, contact and settlement walk keep
/// their actual map coordinates even while the two sides flank a city.
struct SiegeMarker: Equatable {
    let city: SIMD2<Float>
    let attacking: Bool
    let rank: Int

    struct Roster {
        private struct Site {
            let city: SIMD2<Float>
            let defender: Int
            let attacker: Int
        }
        private struct Member {
            let index: Int
            let key: String
            let province: Int
            let attacking: Bool
        }
        private var sites = [Int: Site]()
        private var candidates = [Member]()

        mutating func add(province: Int, city: SIMD2<Float>, defender: Int, attacker: Int?) {
            guard province >= 0, city.x.isFinite, city.y.isFinite, defender >= 0,
                  let attacker, attacker >= 0, attacker != defender else { return }
            if let old = sites[province] {
                // Conflicting captures in the same frame cannot establish sides.
                if old.attacker != attacker || old.defender != defender {
                    sites[province] = Site(city: city, defender: -1, attacker: -1)
                }
                return
            }
            sites[province] = Site(city: city, defender: defender, attacker: attacker)
        }

        mutating func consider(index: Int, key: String, province: Int, nation: Int, position: SIMD2<Float>,
                               status: String, travel: String, unavailable: Bool, contact: Bool = false) {
            guard !sites.isEmpty, let site = sites[province], !unavailable, nation >= 0, !key.isEmpty,
                  nation == site.defender || nation == site.attacker,
                  status != "retreating", status != "destroyed",
                  travel == "arrived" || travel == "halted" || (contact && travel == "moving"),
                  contact || status == "fighting" || (status == "sieging" && nation == site.attacker)
                    || (status == "idle" && travel == "arrived") else { return }
            // NativeView divides physical coordinates by the run scale. The
            // same conversion maps ForceBridge.siegeReach to 18 map units.
            // Even at far zoom, do not count a garrison elsewhere in the province.
            let d = position - site.city
            guard d.x * d.x + d.y * d.y <= 18 * 18 else { return }
            candidates.append(Member(index: index, key: key, province: province, attacking: nation == site.attacker))
        }

        /// Stable across roster reorder, player selection and camera motion.
        /// Sort just the participants at snapshot time, never during a gesture.
        mutating func assign(_ apply: (Int, SiegeMarker) -> Void) {
            candidates.sort {
                if $0.province != $1.province { return $0.province < $1.province }
                if $0.attacking != $1.attacking { return !$0.attacking }
                return $0.key < $1.key
            }
            var previous: Member?
            var rank = 0
            for member in candidates {
                guard let site = sites[member.province] else { continue }
                if previous?.province != member.province || previous?.attacking != member.attacking { rank = 0 }
                apply(member.index, SiegeMarker(city: site.city, attacking: member.attacking, rank: rank))
                previous = member
                rank += 1
            }
        }
    }

    struct View: Equatable {
        let camera: MapCamera
        let viewport: CGSize
        let icon: Float
    }

    /// Snapshot of just the stationary candidates inside the padded frustum.
    /// A normal pan changes neither the offsets nor the army vertex buffer.
    struct Projection {
        let marker: SiegeMarker
        let position: SIMD2<Float>
        let selected: Bool
        let offset: SIMD2<Float>?
        private let fallback: SIMD2<Float>

        init(marker: SiegeMarker, position: SIMD2<Float>, selected: Bool, view: View,
             fallback: SIMD2<Float> = .zero) {
            self.marker = marker
            self.position = position
            self.selected = selected
            self.fallback = fallback
            self.offset = marker.offset(at: position, selected: selected, view: view, fallback: fallback)
        }

        func needsLayout(in view: View) -> Bool {
            let next = marker.offset(at: position, selected: selected, view: view, fallback: fallback)
            // Crossing the visibility boundary alone no longer moves a unit.
            // Compare rendered locations so tiny pinches do not rebuild every army.
            let error = ((next ?? fallback) - (offset ?? fallback)) * (selected ? view.icon * 1.3 : view.icon)
            return abs(error.x) > 1 || abs(error.y) > 1
        }
    }

    /// Return a screen-space displacement in the very same units used by the
    /// Metal quad, its badge, box selection and tap target. No map snapping.
    func offset(at position: SIMD2<Float>, selected: Bool, view: View,
                fallback: SIMD2<Float> = .zero) -> SIMD2<Float>? {
        let icon = view.icon
        let width = Float(view.viewport.width), height = Float(view.viewport.height)
        guard icon.isFinite, icon > 0, width.isFinite, height.isFinite, width > 1, height > 1,
              rank >= 0, position.x.isFinite, position.y.isFinite else { return nil }
        let delta = view.camera.screenDelta(Double(position.x - city.x), Double(position.y - city.y))
        let fromCity = SIMD2(Float(delta.x), Float(delta.y))
        // Do not pull a distant garrison across the province at close zoom.
        let reach = max(24, icon * 1.8)
        let distanceSquared = fromCity.x * fromCity.x + fromCity.y * fromCity.y
        guard distanceSquared < reach * reach else { return nil }
        let screen = view.camera.toScreen(x: Double(city.x), y: Double(city.y),
                                         viewport: (Double(width), Double(height)))
        let center = SIMD2(Float(screen.x), Float(screen.y))
        let origin = center + fromCity
        func edgeDistance(_ p: SIMD2<Float>) -> Float {
            min(min(p.x, width - p.x), min(p.y, height - p.y))
        }
        let visible = min(edgeDistance(center), edgeDistance(origin))
        guard visible > 0 else { return nil }
        // 城防余 100% is 116 pt wide. Reserve its central lane once a second
        // row reaches the label. A small overview icon stays closer to town.
        let size = selected ? icon * 1.3 : icon
        let clearance = min(61, max(23, icon * 2.75))
        let slot = SiegeFormationLayout.slot(attacking: attacking, rank: rank, icon: icon,
                                             clearance: clearance + (size - icon) * 0.6)
        let target = center + slot
        let margin = size * 0.6
        let room = min(visible, edgeDistance(target) - margin)
        guard slot != .zero, room > 0 else { return nil }

        // A one-pixel pinch used to switch the entire city offset on and off.
        // Approach the ordinary stack position before either limit. Derive
        // both directions from the current camera, even when play is paused.
        let radial = (reach - distanceSquared.squareRoot()) / (reach * 0.6)
        let t = min(1, min(radial, room / (size * 1.5)))
        let targetShift = (slot - fromCity) / size
        if t >= 1 { return targetShift }
        return fallback + (targetShift - fallback) * (t * t * (3 - 2 * t))
    }
}

/// Contact on the approaches to a city can be outside the siege slots and
/// straddle two ordinary stack cells. Work in screen space without changing
/// the world anchors. The resulting offsets are also the siege fallback.
struct ContactMarkerLayout {
    private typealias Point = SIMD2<Float>
    private struct Member {
        let index: Int
        let key: String
        let world: Point
        let size: Float
        var start = Point.zero
        var point = Point.zero
    }
    private var members = [Member]()
    private var lens: MapCamera?

    mutating func begin() {
        members.removeAll(keepingCapacity: true)
        lens = nil
    }

    mutating func add(index: Int, key: String, position: SIMD2<Float>, selected: Bool) {
        members.append(Member(index: index, key: key, world: position, size: selected ? 1.3 : 1))
    }

    // Translation cancels between two contacts. Accumulate sub-pixel changes
    // against the last built frame, so panning alone never rebuilds the mesh.
    func needsLayout(camera: MapCamera) -> Bool {
        guard let lens, max(lens.scale, camera.scale) > 1.2 else { return false }
        let turn = camera.basis - lens.basis
        return abs(camera.scale / lens.scale - 1) > 0.012 ||
            max(abs(turn.x), abs(turn.y), abs(turn.z)) > 0.012
    }

    mutating func resolve(camera: MapCamera, icon: Float, offsets: inout [SIMD2<Float>]) {
        guard members.count > 1, icon.isFinite, icon > 0 else { return }
        lens = camera
        guard camera.scale > 1.2 else { return }
        let t = Float(min(1, camera.scale - 1.2))
        let weight = t * t * (3 - 2 * t)
        // World order is independent of the input roster, heading and selection.
        members.sort {
            if $0.world.x != $1.world.x { return $0.world.x < $1.world.x }
            if $0.world.y != $1.world.y { return $0.world.y < $1.world.y }
            return $0.key < $1.key
        }
        let reference = members[0].world
        for i in members.indices {
            let m = members[i]
            let d = m.world - reference
            let projected = camera.screenDelta(Double(d.x), Double(d.y))
            let start = Point(Float(projected.x), Float(projected.y)) / icon + offsets[m.index] * m.size
            members[i].start = start
            members[i].point = start
        }
        // Sweep the nearby world-X interval. At maximum pitch even selected
        // tokens with the largest ordinary spread and correction fit this bound.
        // Very dense battles get a bounded local pass, never an all-pairs scan.
        let reach = 13 * icon / Float(camera.scale)
        for pass in 0..<6 {
            var moved = false
            for i in members.indices {
                for j in (i + 1)..<min(members.count, i + 25) {
                    guard members[j].world.x - members[i].world.x <= reach else { break }
                    let d = members[j].point - members[i].point
                    let spacing = (members[i].size + members[j].size) * 0.56
                    let distance2 = d.x * d.x + d.y * d.y
                    guard distance2 < spacing * spacing - 0.0001 else { continue }
                    let shift: Point
                    if pass == 0, members[i].world != members[j].world,
                       offsets[members[i].index] != .zero || offsets[members[j].index] != .zero {
                        // A cell's spiral can exactly cancel the map separation
                        // during a pinch. Push along the true axis in that case,
                        // preserving the component perpendicular to it.
                        let delta = members[j].world - members[i].world
                        let p = camera.screenDelta(Double(delta.x), Double(delta.y))
                        let axis = Point(Float(p.x), Float(p.y)) / Float(hypot(p.x, p.y))
                        let along = d.x * axis.x + d.y * axis.y
                        let target = (spacing * spacing - distance2 + along * along).squareRoot()
                        shift = axis * ((target - along) * 0.5)
                    } else {
                        let distance = distance2.squareRoot()
                        let axis = distance > 0.0001 ? d / distance : (j.isMultiple(of: 2) ? Point(0, 1) : Point(1, 0))
                        shift = axis * ((spacing - distance) * 0.5)
                    }
                    members[i].point -= shift
                    members[j].point += shift
                    moved = true
                }
            }
            if !moved { break }
        }
        for m in members {
            let d = m.point - m.start
            let length2 = d.x * d.x + d.y * d.y
            guard length2 > 0 else { continue }
            let limit: Float = length2 > 4 ? 2 / length2.squareRoot() : 1
            offsets[m.index] += d * (weight * limit / m.size)
        }
    }
}
