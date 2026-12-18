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
        let slot = SiegeFormationLayout.slot(attacking: attacking, rank: rank, icon: icon, clearance: clearance)
        let target = center + slot
        // Reserve the selected outline even before the tap. Switching the
        // highlighted regiment must not shift the slot or its edge fade.
        let margin = icon * 0.78
        let room = min(visible, edgeDistance(target) - margin)
        guard slot != .zero, room > 0 else { return nil }

        // A one-pixel pinch used to switch the entire city offset on and off.
        // Approach the ordinary stack position before either limit. Derive
        // both directions from the current camera, even when play is paused.
        let radial = (reach - distanceSquared.squareRoot()) / (reach * 0.6)
        let t = min(1, min(radial, room / (icon * 1.4)))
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
        var anchor = Point.zero
        var point = Point.zero
    }
    private var members = [Member]()
    private var lens: MapCamera?

    private var heads = [Int](repeating: 0, count: 256)
    private var links = [Int]()
    private struct Contact {
        let i: Int, j: Int
        let axis: Point
        let spacing: Float, weight: Float
    }
    private var neighbors = [Contact]()

    // Preserve the established spiral only within one shared anchor. Work
    // at local zero so another army or a camera gesture cannot change it.
    private mutating func separateShared(_ group: Range<Int>) {
        for _ in 0..<6 {
            var moved = false
            for i in group {
                for j in (i + 1)..<min(group.upperBound, i + 25) {
                    let d = members[j].point - members[i].point
                    let spacing = (members[i].size + members[j].size) * 0.56
                    let distance2 = d.x * d.x + d.y * d.y
                    guard distance2 < spacing * spacing - 0.0001 else { continue }
                    let distance = distance2.squareRoot()
                    let axis = distance > 0.0001 ? d / distance
                        : ((j - group.lowerBound).isMultiple(of: 2) ? Point(0, 1) : Point(1, 0))
                    let shift = axis * ((spacing - distance) * 0.5)
                    members[i].point -= shift
                    members[j].point += shift
                    moved = true
                }
            }
            if !moved { break }
        }
    }

    // Bin the screen axis mostly perpendicular to the world-X sweep. Merge
    // the three row lists in original order, so crossing a bucket edge during
    // a pinch or turn never changes the order of the collision corrections.
    private mutating func separateRows(camera: MapCamera, icon: Float) {
        let count = members.count
        if links.count < count {
            links = [Int](repeating: 0, count: max(count, links.count * 2))
        }
        for i in heads.indices { heads[i] = count }
        neighbors.removeAll(keepingCapacity: true)
        let vertical = abs(camera.basis.x) >= abs(camera.basis.y)
        // Even two selected icons need only 1.456 diameters. Fade the
        // remaining clearance before a pair crosses the edge of the search.
        let radius: Float = 1.6
        let mask = heads.count - 1
        let reach = 13 * icon / Float(camera.scale)
        func row(_ p: Point) -> Int {
            let band = ((vertical ? p.y : p.x) / radius).rounded(.down)
            return Int(max(-1_000_000, min(1_000_000, band))) & mask
        }
        var end = count
        while end > 0 {
            var start = end - 1
            let world = members[start].world
            while start > 0 && members[start - 1].world == world { start -= 1 }
            if end - start > 1 { separateShared(start..<end) }
            let projected = camera.screenDelta(Double(world.x), Double(world.y))
            let anchor = Point(Float(projected.x), Float(projected.y)) / icon
            for i in (start..<end).reversed() {
                members[i].anchor = anchor
                members[i].point += anchor
                let p = members[i].point
                let r = row(p)
                var a = heads[(r - 1) & mask], b = heads[r], c = heads[(r + 1) & mask]
                let first = neighbors.count
                while neighbors.count - first < 12 {
                    let j = min(a, b, c)
                    guard j < count, members[j].world.x - members[i].world.x <= reach else { break }
                    if j == a { a = links[j] }
                    else if j == b { b = links[j] }
                    else { c = links[j] }
                    let d = members[j].point - p
                    let distance2 = d.x * d.x + d.y * d.y
                    guard distance2 < radius * radius else { continue }
                    let length = distance2.squareRoot()
                    let left = members[i], right = members[j]
                    let raw = right.anchor - left.anchor
                    let norm = (raw.x * raw.x + raw.y * raw.y).squareRoot()
                    let axis = norm > 0.0001 ? raw / norm : Point(1, 0)
                    let spacing = (left.size + right.size) * 0.56
                    let weight = min(1, (radius - length) / (radius - spacing))
                    neighbors.append(Contact(i: i, j: j, axis: axis, spacing: spacing, weight: weight))
                }
            }
            // Only expose a stack to other anchors once all its own slots
            // have been settled. Hash collisions are rejected by distance.
            for i in (start..<end).reversed() {
                let r = row(members[i].point)
                links[i] = heads[r]
                heads[r] = i
            }
            end = start
        }
        // Recomputing the direction after every push can swap two ranks
        // under a tiny zoom change. Keep the original axis for all sweeps.
        for _ in 0..<4 {
            var moved = false
            for pair in neighbors {
                let d = members[pair.j].point - members[pair.i].point
                let gap = pair.spacing - (d.x * pair.axis.x + d.y * pair.axis.y)
                guard gap > 0.0001 else { continue }
                let shift = pair.axis * (gap * 0.5 * pair.weight)
                members[pair.i].point -= shift
                members[pair.j].point += shift
                moved = true
            }
            if !moved { break }
        }
    }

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
        for i in members.indices {
            members[i].point = offsets[members[i].index] * members[i].size
        }
        separateRows(camera: camera, icon: icon)
        for m in members {
            let d = m.point - (m.anchor + offsets[m.index] * m.size)
            let length2 = d.x * d.x + d.y * d.y
            guard length2 > 0 else { continue }
            let limit: Float = length2 > 4 ? 2 / length2.squareRoot() : 1
            offsets[m.index] += d * (weight * limit / m.size)
        }
    }
}
