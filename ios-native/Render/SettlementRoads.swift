import Foundation
import LieguojiCore

/// Geometry for land approaches only. A drawn deck carries no routing privileges.
struct SettlementRoads: Sendable {
    typealias P = SIMD2<Float>
    struct Span: Equatable, Sendable {
        let first, last: Float
    }
    struct Lane: Equatable, Sendable {
        enum Surface: UInt8, Sendable { case earth, gravel, stone }
        let city: Int
        let road: CityRoad
        let gate: CityGate
        let points: [P]
        let bridges: [Span]
        let rise: Float
        let halfWidth: Float
        let surface: Surface
        var streetMouth: Float? = nil
        var finalLegOnly: Bool { road.start != road.crossing && points.first == road.crossing }
    }
    let links: [Int:[CityRoad]]
    private let dry: CellPicker
    private let map: WorldMap
    private let coast: RoadCoast
    private let water: RiverCrossings
    private let junctions: Set<Int32>
    private var towns: [(city: Int, center: P, radius: Float)] = []
    private var townGrid: UniformGrid2D?
    private var townRadius: Float = 0

    /// Immutable flat-field exits sorted by x. zw points out of the parcel.
    /// The same snapshot lives as long as the corresponding Metal buffer.
    final class FieldExits: Sendable {
        let sorted: [SIMD4<Float>]
        init(_ sorted: [SIMD4<Float>]) { self.sorted = sorted }
    }
    var fieldExits: FieldExits?

    init(map: WorldMap, picker: CellPicker, roads: [CityRoad]) {
        self.map = map
        dry = picker
        links = Dictionary(grouping:roads, by:\.city)
        var nodes = Set<Int32>(), shared = Set<Int32>()
        for road in roads where !nodes.insert(road.fromID).inserted { shared.insert(road.fromID) }
        junctions = shared
        coast = RoadCoast(map)
        water = RiverCrossings(map.rivers)
    }

    // Include off-screen towns as well. Panning the camera must never
    // open or close an approach through a previously culled neighbourhood.
    mutating func reserveTowns(_ lots: [(city: Int, center: P, radius: Float)]) {
        towns = lots
        townRadius = lots.reduce(0) { max($0,$1.radius) }
        townGrid = lots.isEmpty ? nil : UniformGrid2D(
            points:lots.map { (Double($0.center.x),Double($0.center.y)) },
            minX:0,minY:0,maxX:Double(map.width),maxY:Double(map.height))
    }

    private func onLand(_ a: P, _ b: P, normal n: P) -> Bool {
        dry.isDryCrossSection(at:a,normal:n) && dry.isDryCrossSection(at:b,normal:n)
            && !coast.crosses(a-n,b-n) && !coast.crosses(a,b) && !coast.crosses(a+n,b+n)
    }

    private func clearGround(_ a: P, _ b: P, width: Float, at site: SettlementLayout.Instance) -> Bool {
        let d = b-a, length = hypot(d.x,d.y)
        guard length > 0.01, length <= 32, let townGrid else { return false }
        func touches(_ point: P, _ radius: Float) -> Bool {
            let v = point-a
            let t = min(1,max(0,(v.x*d.x+v.y*d.y)/(length*length)))
            let s = v-d*t, r = radius+width
            return s.x*s.x+s.y*s.y <= r*r
        }
        // Always test this city's actual ward and quay. A long landing can
        // extend past the town's centre bin even when neither endpoint does.
        if touches(site.center,hypot(site.half.x,site.half.y)) { return false }
        if let edge = site.bank {
            let lane = site.quayLane(to:edge), u = lane.start-lane.end
            let quay = site.factor*edge.quayScale
            if touches(edge.point,2.15*quay) ||
               touches((lane.start+lane.end)*0.5,hypot(u.x,u.y)*0.5+0.23*quay) { return false }
        }
        // Reject streets through neighbouring lots before surveying water.
        // Query in two dimensions, including every off-screen reservation.
        let margin = townRadius+width
        var obstructed = false
        townGrid.forEachInBox(minX:Double(min(a.x,b.x)-margin),minY:Double(min(a.y,b.y)-margin),
                              maxX:Double(max(a.x,b.x)+margin),maxY:Double(max(a.y,b.y)+margin)) { i in
            if !obstructed && towns[i].city != site.city {
                obstructed = touches(towns[i].center,towns[i].radius)
            }
        }
        guard !obstructed, water.roadway(from:a,to:b,halfWidth:width)?.isEmpty == true else { return false }
        return onLand(a,b,normal:P(-d.y,d.x)*(width/length))
    }

    struct CountryEnd {
        let upstream: CityRoad.Upstream?
    }

    /// A footpath is decoration in the existing road batch, never a Lane.
    /// Check the entire strip against rivers, sea, lakes and reserved towns.
    func fieldPath(_ lane: Lane, at site: SettlementLayout.Instance, end: CountryEnd?) -> FieldPath? {
        guard let exits = fieldExits?.sorted, !exits.isEmpty, !towns.isEmpty,
              !lane.finalLegOnly, lane.bridges.isEmpty, lane.points.count >= 3 else { return nil }
        let points = end?.upstream.map { [$0.start,$0.crossing] + lane.points } ?? lane.points
        var nearest: FieldPath?
        var limit: Float = 7.5
        for i in 0..<(points.count-2) {
            let a = points[i], b = points[i+1], d = b-a
            let length = hypot(d.x,d.y)
            // Leave the taper, bend, and the entire raised city ramp untouched.
            let start: Float = i == 0 && end != nil ? min(2.8,length*0.78)+0.12 : 0.22
            let stop = length - (i == points.count-3 ? 1.2 : 0.22)
            guard stop > start else { continue }
            let axis = d/length
            let left = min(a.x,b.x)-limit, right = max(a.x,b.x)+limit
            var lo = 0, hi = exits.count
            while lo < hi {
                let mid = (lo+hi)/2
                if exits[mid].x < left { lo = mid+1 } else { hi = mid }
            }
            for e in exits[lo...] {
                if e.x > right { break }
                let q = P(e.x,e.y), offset = q-a
                let t = min(stop,max(start,offset.x*axis.x+offset.y*axis.y))
                let foot = a+axis*t, v = foot-q
                let sq = v.x*v.x+v.y*v.y
                guard sq < limit*limit, sq > 0.25, v.x*e.z+v.y*e.w > 0,
                      abs(axis.x*v.y-axis.y*v.x) > 0.55,
                      clearGround(q,foot,width:FieldPath.radius,at:site) else { continue }
                nearest = FieldPath(bank:q,road:foot)
                limit = sqrt(sq)
            }
        }
        return nearest
    }

    struct FieldPath {
        static let radius: Float = 0.072
        let bank, road: P

        func appendMesh(to data: inout [Float]) {
            let d = road-bank
            let n = P(-d.y,d.x)/hypot(d.x,d.y)
            func verge(_ width: Float, _ paint: SIMD4<Float>) {
                func vertex(_ p: P) {
                    data.append(p.x); data.append(p.y); data.append(0)
                    data.append(paint.x); data.append(paint.y); data.append(paint.z); data.append(paint.w)
                }
                let a = n*(width*0.56), b = n*width
                vertex(bank-a); vertex(bank+a); vertex(road+b)
                vertex(road+b); vertex(road-b); vertex(bank-a)
            }
            verge(Self.radius,SIMD4(0.32,0.32,0.18,0.66))
            verge(0.046,SIMD4(0.76,0.63,0.42,0.85))
        }
    }

    /// Only the mesh follows the preceding link. The gate, unit progress
    /// and distance along the authenticated final leg all stay unchanged.
    func countryEnd(_ lane: Lane, at site: SettlementLayout.Instance) -> CountryEnd? {
        guard lane.surface == .earth, !lane.finalLegOnly,
              !junctions.contains(lane.road.fromID),
              lane.points.count > 1, lane.points.first == lane.road.start else { return nil }
        // Leave a short dry approach intact in front of a close abutment.
        // A verified upstream extension may still join the original node.
        let isolated: CountryEnd? = (lane.bridges.first?.first ?? 1) >= 0.48 ? CountryEnd(upstream:nil) : nil
        let start = lane.road.start, width = lane.halfWidth
        guard let link = lane.road.upstream, !towns.isEmpty,
              clearGround(link.start,link.crossing,width:width,at:site),
              clearGround(link.crossing,start,width:width,at:site) else { return isolated }
        let a = start-link.crossing, b = lane.points[1]-start
        guard a.x*b.x+a.y*b.y > 0 else { return isolated }
        return CountryEnd(upstream:link)
    }

    private static func gate(for road: CityRoad) -> CityGate? {
        let approach = (road.crossing == road.end ? road.start : road.crossing)-road.end
        guard approach != .zero else { return nil }
        return abs(approach.x)>abs(approach.y) ? (approach.x>0 ? .east:.west) : (approach.y>0 ? .south:.north)
    }

    /// A road may have a bridge. A town's visual setback never may.
    func drySetback(from a: P, to b: P) -> Bool {
        !coast.crosses(a,b) && water.spans(from:a,to:b).isEmpty
    }

    /// Pick a real, usable entrance for the prominent facade, once at world
    /// setup. A longer graph edge is not necessarily a more important street.
    /// Prefer a broad approach, a straight run and a gentle climb into town.
    func mainStreet(at site: SettlementLayout.Instance) -> P? {
        guard let roads = links[site.city], !site.displayOnly, site.shape != 3 else { return nil }
        var candidates: [(road: CityRoad, score: Float, tie: UInt32, axis: P)] = []
        candidates.reserveCapacity(roads.count)
        for road in roads {
            guard let gate = Self.gate(for:road) else { continue }
            let apron = SettlementMarch.Street(gate: gate, palace: false, medium: site.medium).apron
            let axis = apron / max(abs(apron.x), abs(apron.y))
            let delta = road.start - site.center
            let straight = (axis.x * delta.x + axis.y * delta.y) / max(0.001, hypot(delta.x, delta.y))
            let grade = abs(axis.x * site.grade.x + axis.y * site.grade.y)
            let tie = (UInt32(gate.rawValue) &+ site.variation) & 3
            candidates.append((road, straight - grade * 4, tie, axis))
        }
        // Try the straightest route first. As soon as a full-width approach
        // wins, none of the others needs an extra coastline or bridge query.
        candidates.sort { $0.score == $1.score ? $0.tie > $1.tie : $0.score > $1.score }
        let full = min(0.16,site.factor*0.36)
        var best: (score: Float, axis: P)?
        for candidate in candidates {
            if let best, best.score >= candidate.score { break }
            guard let path = lane(candidate.road, site:site) else { continue }
            let score = candidate.score - (full-path.halfWidth) * 8
            if let best, best.score >= score { continue }
            best = (score, candidate.axis)
        }
        return best?.axis
    }

    /// Join intervals by chainage before accepting dry abutments. A bend at
    /// the middle of a river splits a single span across two graph segments.
    static func spans(points: [P], water: RiverCrossings, halfWidth: Float = 0.16) -> [Span]? {
        guard points.count > 1 else { return nil }
        var result = [Span](), distance: Float = 0
        for (a,b) in zip(points,points.dropFirst()) {
            let delta = b-a, len = hypot(delta.x,delta.y)
            guard len.isFinite else { return nil }
            if len <= 1e-5 { continue }
            guard let wet = water.roadway(from:a,to:b,halfWidth:halfWidth) else { return nil }
            for interval in wet {
                let lo = distance+len*interval.lowerBound, hi = distance+len*interval.upperBound
                if let prior = result.last, lo <= prior.last + 0.0002 {
                    result[result.count-1] = Span(first:prior.first,last:max(prior.last,hi))
                } else { result.append(Span(first:lo,last:hi)) }
            }
            distance += len
        }
        guard distance > 0.2 else { return nil }
        // A road starting on water, a lake or two spans too close for piers
        // must not be portrayed as a functioning crossing.
        for (i, span) in result.enumerated() {
            if span.first < 0.18 || span.last > distance-0.18 || span.last-span.first > 5.5 { return nil }
            if i > 0 && span.first-result[i-1].last < 0.36 { return nil }
        }
        return result
    }

    func lane(_ road: CityRoad, site: SettlementLayout.Instance) -> Lane? {
        guard !site.displayOnly, road.city == site.city, road.province == site.province, site.factor > 0,
              map.meta.cities.indices.contains(site.city), map.meta.cities[site.city].province == site.province,
              abs(road.end.x-site.anchor.x) <= 0.002, abs(road.end.y-site.anchor.y) <= 0.002 else { return nil }
        guard let side = Self.gate(for:road) else { return nil }
        let apron = SettlementMarch.Street(gate:side,palace:site.shape == 3,medium:site.medium).apron * site.factor
        let door = site.center + apron
        // Tight shore plots have a reduced gate as well as a smaller courtyard.
        // Scale the whole cross-section, including its water and dry-land tests.
        let normalWidth = min(0.16,site.factor*0.36)
        let outward: P = abs(apron.x)>abs(apron.y) ? P(apron.x>0 ? 1:-1,0) : P(0,apron.y>0 ? 1:-1)
        func distance(_ p:P) -> Float { let d = p-door; return d.x*outward.x + d.y*outward.y }
        let room = distance(road.start)
        guard room > 0 else { return nil }
        // A short forecourt can use a narrower walk and shorter landing.
        // Never invert the entrance or move the simulation's start point.
        let tight = room <= site.factor * 0.36
        let landing = min(site.factor * 0.28, tight ? room * 0.55 : room)
        let width = tight ? min(normalWidth, landing * 0.72) : normalWidth
        guard !tight || width >= 0.055 else { return nil }
        // Keep the real shared edge if it lies outside the drawn wall. The
        // short threshold connection on the inside must never grant passage.
        var points = [road.start]
        if road.start != road.crossing && distance(road.crossing) > site.factor*0.42 {
            points.append(road.crossing)
        }
        points.append(door + outward * landing)
        points.append(door)
        if let main = verifiedLane(points,road:road,site:site,door:door,side:side,halfWidth:width) {
            return main
        }
        // Retry the identical polyline as a footway. Both shoulders, both
        // abutments and the water crossing still need to pass in full.
        guard width >= 0.095 else { return nil }
        return verifiedLane(points,road:road,site:site,door:door,side:side,halfWidth:width*0.6)
    }

    /// Rounding is a close-up presentation choice. Plot selection and gate
    /// eligibility use the original lane, without building any curve.
    func approach(_ road: CityRoad, site: SettlementLayout.Instance) -> Lane? {
        guard let original = lane(road,site:site) else { return nil }
        let points = original.points
        guard points.count == 4, original.bridges.isEmpty else { return original }
        let turn = points[1], landing = points[2], door = points[3]
        let a = turn-points[0], b = landing-turn, apron = landing-door
        let before = hypot(a.x,a.y), after = hypot(b.x,b.y)
        // Leave the entire sloping entrance, threshold and straight run-in
        // alone. Tight hairpins and nearly straight crossings gain nothing.
        let reach = min(1.55,before*0.48,after*0.48,after-1.2)
        guard reach >= 0.68 else { return original }
        let u = a/before, v = b/after, cosine = u.x*v.x+u.y*v.y
        let offset = turn-door, margin = reach+original.halfWidth+0.12
        guard cosine < 0.97, cosine > -0.35,
              offset.x*apron.x+offset.y*apron.y > margin*hypot(apron.x,apron.y) else { return original }

        // A river or harbour occupies one side of town. Only round a gate
        // facing away from it, with the whole clearance square behind the
        // centre. The reserved direction persists when the quay is culled.
        if let n = site.bank?.outward ?? site.frontageDirection {
            let fromCentre = turn-site.center
            let support = margin*(abs(n.x)+abs(n.y))
            guard apron.x*n.x+apron.y*n.y < -0.20*hypot(apron.x,apron.y),
                  fromCentre.x*n.x+fromCentre.y*n.y < -support else { return original }
        }

        // Require a dry square around the whole turn, not just a dry centre
        // line. A coastline, river or lake nearby keeps the original route.
        let x = P(margin,0), y = P(0,margin)
        guard water.roadway(from:turn-x,to:turn+x,halfWidth:margin)?.isEmpty == true,
              !coast.crosses(turn-x-y,turn+x-y), !coast.crosses(turn-x+y,turn+x+y),
              !coast.crosses(turn-x-y,turn-x+y), !coast.crosses(turn+x-y,turn+x+y) else { return original }

        // Two cubic Hermite pieces share a tangent at the true border point.
        // Each joins its original straight segment with its original heading.
        let sum = u+v, tangent = sum/hypot(sum.x,sum.y)
        func bend(_ axis: P, _ t: Float) -> P {
            let k = 1-abs(t)
            return turn + (axis+(tangent-axis)*(k*k))*(reach*t)
        }
        let path = [points[0],bend(u,-1),bend(u,-0.55),bend(u,-0.2),turn,
                    bend(v,0.2),bend(v,0.55),bend(v,1),landing,door]
        guard let rounded = verifiedLane(path,road:road,site:site,door:door,side:original.gate,
                                         halfWidth:original.halfWidth),
              rounded.bridges.isEmpty else { return original }
        return rounded
    }

    /// A rejected upstream segment cannot authorize a crossing. A short
    /// dry street can still join the actual last boundary to its own gate.
    /// Never feed these partial lanes into plot scoring or route selection.
    func shoreConnection(_ road: CityRoad, site: SettlementLayout.Instance,
                         avoiding sites: [SettlementLayout.Instance]) -> Lane? {
        guard site.bank != nil, !site.displayOnly, site.factor > 0,
              links[site.city]?.contains(road) == true, road.province == site.province,
              map.meta.cities.indices.contains(site.city), map.meta.cities[site.city].province == site.province,
              abs(road.end.x-site.anchor.x) <= 0.002, abs(road.end.y-site.anchor.y) <= 0.002,
              let gate = Self.gate(for:road) else { return nil }
        let apron = SettlementMarch.Street(gate:gate,palace:site.shape == 3,medium:site.medium).apron * site.factor
        let door = site.center+apron
        let axis = abs(apron.x)>abs(apron.y) ? P(apron.x>0 ? 1:-1,0) : P(0,apron.y>0 ? 1:-1)
        func room(_ p: P) -> Float {
            let d = p-door
            return d.x*axis.x+d.y*axis.y
        }
        let lead = min(site.factor*0.28,room(road.start)*0.55)
        guard lead > 0.06 else { return nil }
        let landing = door+axis*lead
        let through = road.start != road.crossing && room(road.crossing) > site.factor*0.42
        let walk = through ? [road.start,road.crossing,landing,door] : [road.start,landing,door]
        func verified(_ path: [P], width: Float) -> Lane? {
            guard width >= 0.055, path.dropLast().allSatisfy({ room($0) > width }),
                  let lane = verifiedLane(path,road:road,site:site,door:door,side:gate,halfWidth:width),
                  lane.bridges.isEmpty else { return nil }
            for other in sites {
                if other.city != site.city && lane.overlaps(centre:other.center,half:other.half) { return nil }
                if let edge = other.bank {
                    let n = edge.outward
                    let extent = P(abs(n.x)*1.45+abs(n.y)*1.62,abs(n.y)*1.45+abs(n.x)*1.62)
                    if lane.overlaps(centre:edge.point,half:extent*(other.factor*edge.quayScale)) { return nil }
                }
            }
            return lane
        }
        // First try to keep the complete alignment with two narrow shoulders.
        if let full = verified(walk,width:0.055) { return full }
        let incoming = road.crossing-road.start, last = road.end-road.crossing
        guard through, incoming.x*last.x+incoming.y*last.y > 0,
              room(road.crossing)-lead >= 0.25 else { return nil }
        return verified(Array(walk.dropFirst()),width:min(0.095,lead*0.85))
    }

    private func verifiedLane(_ points:[P], road:CityRoad, site:SettlementLayout.Instance,
                              door:P, side:CityGate, halfWidth:Float) -> Lane? {
        for (a,b) in zip(points,points.dropFirst()) {
            let d = b-a, length = hypot(d.x,d.y)
            guard length.isFinite, length > 1e-5, length <= 40 else { return nil }
            let n = P(-d.y,d.x) * (halfWidth/length)
            guard onLand(a,b,normal:n) else { return nil }
        }
        guard let spans = Self.spans(points:points,water:water,halfWidth:halfWidth) else { return nil }
        // Shape 2 is the active modern settlement kit. Keep the landing's
        // frontage at both detail levels, even when its pier is culled.
        let paved = site.medium || site.frontageDirection != nil || site.bank != nil
        let surface: Lane.Surface = site.shape == 2 ? (paved ? .stone : .gravel) : .earth
        var lane = Lane(city:site.city,road:road,gate:side,points:points,bridges:spans,
                        rise:(door.x-site.center.x)*site.grade.x+(door.y-site.center.y)*site.grade.y,
                        halfWidth:halfWidth,surface:surface)
        // Match the two actual outer-ward street widths after a quarter turn.
        // Keep the entire cobbled threshold inside the validated shoulders.
        if site.medium && site.shape == 2 && site.frontageDirection != nil && spans.isEmpty {
            let cross = (side == .east || side == .west) == (site.quarterTurn.x != 0)
            lane.streetMouth = min(halfWidth,site.factor * (cross ? 0.15 : 0.195))
        }
        return lane
    }

    /// Reserve a complete dry square around a real graph node. The curb
    /// must not merge into the quay, its footpath or an adjacent town.
    fileprivate func roomForPaving(at p: P, radius r: Float, avoiding sites: [SettlementLayout.Instance]) -> Bool {
        let x = P(r,0), y = P(0,r)
        let a = p-x-y, b = p+x-y, c = p+x+y, d = p-x+y
        guard water.roadway(from:p-x,to:p+x,halfWidth:r)?.isEmpty == true,
              !coast.crosses(a,b), !coast.crosses(b,c), !coast.crosses(c,d), !coast.crosses(d,a) else { return false }
        for q in [p,a,b,c,d] {
            guard let cell = dry.cell(atX:q.x,y:q.y), map.isLand(cell) else { return false }
        }
        for site in sites {
            let delta = p-site.center, half = site.half
            if abs(delta.x) <= half.x+r && abs(delta.y) <= half.y+r { return false }
            guard let bank = site.bank else { continue }
            let offset = bank.point-p
            let quay = site.factor*bank.quayScale
            let padding = 2.2*quay+r
            if abs(offset.x) <= padding && abs(offset.y) <= padding { return false }
            let lane = site.quayLane(to:bank), margin = quay*0.22+r
            if abs(delta.x) <= max(abs(lane.start.x-site.center.x),abs(lane.end.x-site.center.x))+margin &&
               abs(delta.y) <= max(abs(lane.start.y-site.center.y),abs(lane.end.y-site.center.y))+margin { return false }
        }
        return true
    }
}


extension SettlementRoads.Lane {
    /// Clip each centreline segment against the occupied lot plus both
    /// shoulders. Endpoints alone miss a street passing through a corner.
    func overlaps(centre: P, half: P, normal: P? = nil) -> Bool {
        let radius = half + P(repeating:halfWidth)
        for (a,b) in zip(points,points.dropFirst()) {
            var lo: Float = 0, hi: Float = 1
            var p = a-centre, d = b-a
            if let n = normal {
                p = P(p.x*n.y-p.y*n.x, p.x*n.x+p.y*n.y)
                d = P(d.x*n.y-d.y*n.x, d.x*n.x+d.y*n.y)
            }
            for axis in 0..<2 {
                if d[axis] == 0 {
                    if abs(p[axis]) > radius[axis] { hi = -1; break }
                } else {
                    let u = (-radius[axis]-p[axis])/d[axis], v = (radius[axis]-p[axis])/d[axis]
                    lo = max(lo,min(u,v))
                    hi = min(hi,max(u,v))
                }
            }
            if lo <= hi { return true }
        }
        return false
    }

    /// 7 tightly packed floats per vertex. The camera projects road and roof
    /// elevations in the same pass coordinates, including during rotation.
    func appendMesh(to data: inout [Float], countryEnd: SettlementRoads.CountryEnd? = nil) {
        typealias P = SIMD2<Float>
        typealias C = SIMD4<Float>
        let points = countryEnd?.upstream.map { [$0.start,$0.crossing] + self.points } ?? self.points
        // Keep distance zero at the original graph node. Negative distances
        // belong to the extra dry link, never to a bridge or its entrance.
        let entrance = points.count-self.points.count
        var lead: Float = 0, length: Float = 0
        for i in 0..<(points.count-1) {
            let d = points[i+1]-points[i]
            if i < entrance { lead += hypot(d.x,d.y) }
            else { length += hypot(d.x,d.y) }
        }
        guard length.isFinite, length > 0.2 else { return }
        func vertex(_ p: P, _ h: Float, _ c: C) {
            data.append(p.x); data.append(p.y); data.append(h)
            data.append(c.x); data.append(c.y); data.append(c.z); data.append(c.w)
        }
        let ramp = min(1.15,length)
        func height(_ s: Float) -> Float { rise*max(0,1-(length-s)/ramp) }
        // Both sides of a bend must reuse the *same* end section. Independent
        // perpendicular caps expose a wedge in the pavement when viewed from above.
        let width = halfWidth / 0.16
        func normal(_ i: Int) -> P {
            let d = points[i+1]-points[i]
            return P(-d.y,d.x)/max(1e-6,hypot(d.x,d.y))
        }
        func crossSection(_ i: Int) -> P {
            // Never rotate a bridge coping to face a newly attached road.
            if i == 0 || (i == entrance && !bridges.isEmpty) { return normal(i)*width }
            if i == points.count-1 { return normal(i-1)*(streetMouth.map { $0/0.126 } ?? width) }
            let average = normal(i-1)+normal(i)
            return average*(width/max(1e-5,hypot(average.x,average.y)))
        }
        var base = -lead
        for i in 0..<(points.count-1) {
            if i == entrance { base = 0 }
            let a = points[i], b = points[i+1]
            let d = b-a, len = hypot(d.x,d.y)
            guard len > 1e-5 else { continue }
            let left = crossSection(i), right = crossSection(i+1)
            let limit = base+len
            let dryLength = (bridges.first?.first ?? .infinity)-0.20-base
            let taper: Float = i == 0 && countryEnd != nil ? min(2.8,len*0.78,dryLength) : 0
            func stripe(_ s: Float,_ t: Float,_ l: Float,_ r: Float,_ color: C,
                        _ z0: Float = 0, _ z1: Float = 0) {
                let u = (s-base)/len, v = (t-base)/len
                let p = s == base ? a : a+d*u
                let q = t == limit ? b : a+d*v
                var n = s == base ? left : left+(right-left)*u
                let m = t == limit ? right : left+(right-left)*v
                var near = color
                if taper > 0 && s == base {
                    n *= 0.32
                    near.w = 0
                }
                let pl = p+n*l, pr = p+n*r, ql = q+m*l, qr = q+m*r
                let hs = height(s)+z0, ht = height(t)+z1
                vertex(pl,hs,near); vertex(pr,hs,near); vertex(qr,ht,color)
                vertex(qr,ht,color); vertex(ql,ht,color); vertex(pl,hs,near)
            }
            func track(_ s: Float,_ t: Float) {
                guard t > s else { return }
                switch surface {
                case .earth:
                    stripe(s,t,-0.126,0.126,C(0.27,0.21,0.14,0.54))
                    stripe(s,t,-0.093,0.093,C(0.81,0.68,0.46,0.86))
                    stripe(s,t,-0.058,-0.039,C(0.52,0.39,0.25,0.54))
                    stripe(s,t,0.039,0.058,C(0.52,0.39,0.25,0.54))
                case .gravel:
                    stripe(s,t,-0.126,0.126,C(0.35,0.36,0.34,0.49))
                    stripe(s,t,-0.108,0.108,C(0.57,0.57,0.53,0.79))
                    stripe(s,t,-0.074,0.074,C(0.71,0.70,0.65,0.52))
                case .stone:
                    stripe(s,t,-0.126,0.126,C(0.30,0.32,0.32,0.84))
                    stripe(s,t,-0.103,0.103,C(0.65,0.65,0.62,0.96))
                    let curb = C(0.81,0.80,0.75,0.96)
                    stripe(s,t,-0.122,-0.106,curb)
                    stripe(s,t,0.106,0.122,curb)
                    if streetMouth != nil && t == length {
                        stripe(max(s,t-0.076),t,-0.103,0.103,C(0.75,0.72,0.63,0.92))
                    }
                    // Three transverse stone joints at the city threshold.
                    // Use whole-lane distances so a bend can't restart them.
                    for row in 1...3 {
                        let joint = length-Float(row)*0.29
                        if joint >= s && joint+0.014 <= t {
                            stripe(joint,joint+0.014,-0.103,0.103,C(0.35,0.37,0.37,0.55))
                        }
                    }
                }
            }
            var cursor=base
            if taper > 0 { track(base,base+taper); cursor = base+taper }
            for span in bridges {
                let start = span.first-0.14, end = span.last+0.14
                let s=max(base,start), t=min(limit,end)
                if t<=s { continue }
                track(cursor,s)
                // A gently crowned bridge with two copings and cross joints.
                // Section heights are evaluated on the full span across bends.
                let intervals=max(4,min(28,Int(ceil((end-start)/0.14))))
                let step=(end-start)/Float(intervals)
                func arch(_ x: Float) -> Float {
                    let u=(x-start)/(end-start)
                    return 4*u*(1-u)*min(0.16,(end-start)*0.16)
                }
                for j in 0..<intervals {
                    let x=max(s,start+Float(j)*step), y=min(t,start+Float(j+1)*step)
                    guard y>x else { continue }
                    let h=arch(x), k=arch(y)
                    // Each plank, joint and coping owns its own strip. Overlapping
                    // full-width triangles sort differently when the lens rotates.
                    let u = min(x+0.014,y)
                    let joint: Float = arch(u)
                    stripe(x,u,-0.121,0.121,C(0.46,0.36,0.24,1),h,joint)
                    if u < y {
                        stripe(u,y,-0.121,0.121,C(0.75,0.64,0.49,1),joint,k)
                    }
                    let rim = width*0.026
                    stripe(x,y,-0.154,-0.121,C(0.92,0.81,0.61,1),h+rim,k+rim)
                    stripe(x,y,0.121,0.154,C(0.47,0.36,0.23,1),h+rim,k+rim)
                    let p = a+d*((x-base)/len), q = a+d*((y-base)/len)
                    let nx = left+(right-left)*((x-base)/len)
                    let ny = left+(right-left)*((y-base)/len)
                    for side: Float in [-0.154,0.154] {
                        let low = height(x)+h, high = height(y)+k
                        let from = p+nx*side, to = q+ny*side
                        let shade = C(0.34,0.26,0.18,1)
                        vertex(from,low+rim,shade); vertex(to,high+rim,shade); vertex(to,high-rim,shade)
                        vertex(to,high-rim,shade); vertex(from,low-rim,shade); vertex(from,low+rim,shade)
                    }
                }
                cursor=t
            }
            track(cursor,limit)
            base=limit
        }
    }
}

/// Project only a confirmed incoming order that lies on one of this city's
/// exact last legs. No nearest-city/nearest-gate selection. Unmatched and
/// ambiguous cases retain the original map position.
struct SettlementRoutes: Sendable {
    typealias P = SIMD2<Float>
    typealias Lane = SettlementRoads.Lane
    static let gateCount = 4
    private struct Entry: Sendable {
        let site: SettlementLayout.Instance
        let lanes: [Lane]
        let vertices: [Float]
        let drawnGates: UInt8
        let checksNeighbours: Bool
    }
    private var byCity: [Int:Entry] = [:]
    private var fieldExits: SettlementRoads.FieldExits?
    /// A small paved turning space or a common opening between rendered
    /// roads. It is intentionally absent from movement and path selection.
    struct StreetEnd: Sendable {
        let city: Int
        let point: P
        let radius: Float
        let branches: [P] // unit direction scaled by the road half-width

        func appendMesh(to data: inout [Float]) {
            typealias C = SIMD4<Float>
            func vertex(_ p: P, _ color: C) {
                data.append(p.x); data.append(p.y); data.append(0)
                data.append(color.x); data.append(color.y); data.append(color.z); data.append(color.w)
            }
            let tile = C(0.65,0.65,0.62,0.98)
            let first = branches[0]
            let direction = first / hypot(first.x,first.y)
            let normal = P(-direction.y,direction.x)
            func radial(_ i: Int) -> P {
                let a = Float(i)*Float.pi/6
                return direction*cos(a) + normal*sin(a)
            }
            for i in 0..<12 {
                let a = radial(i), b = radial(i+1), mid = (a+b)*0.5
                let opening = branches.contains { branch in
                    let width = branch.x*branch.x+branch.y*branch.y
                    return branch.x*mid.x+branch.y*mid.y > 0 &&
                           abs(branch.x*mid.y-branch.y*mid.x)*radius < width*0.8
                }
                let u = point+a*radius, v = point+b*radius
                let inset = radius * (opening ? 1 : 0.84)
                let l = point+a*inset, r = point+b*inset
                vertex(point,tile); vertex(l,tile); vertex(r,tile)
                if opening { continue }
                let curb = i.isMultiple(of:2) ? C(0.81,0.80,0.75,0.97) : C(0.74,0.73,0.68,0.97)
                vertex(l,curb); vertex(u,curb); vertex(v,curb)
                vertex(v,curb); vertex(r,curb); vertex(l,curb)
            }
        }
    }
    private(set) var streetEnds = [StreetEnd]()
    private init() {}

    // A visibility change on one side of the lens does not change the banks,
    // clearance or deck of a city still in frame. Retain only this frame's
    // visible entries. Map edits and world replacement drop the whole cache.
    init(_ sites: [SettlementLayout.Instance], roads: SettlementRoads, previous: Self? = nil) {
        _ = populate(sites, roads: roads, previous: previous, isCancelled: { false })
    }

    /// Background snapshot builder with cooperative cancellation so dragging at
    /// 13×+ never stalls the render thread or finishes obsolete work.
    static func prepare(
        _ sites: [SettlementLayout.Instance],
        roads: SettlementRoads,
        previous: Self? = nil,
        isCancelled: () -> Bool
    ) -> (routes: Self, mesh: [Float])? {
        var routes = Self()
        guard routes.populate(sites, roads: roads, previous: previous, isCancelled: isCancelled) else {
            return nil
        }
        guard !isCancelled() else { return nil }
        let vertices = routes.mesh(for: sites)
        guard !isCancelled() else { return nil }
        return (routes, vertices)
    }

    private mutating func populate(
        _ sites: [SettlementLayout.Instance],
        roads: SettlementRoads,
        previous: Self?,
        isCancelled: () -> Bool
    ) -> Bool {
        guard !isCancelled() else { return false }
        fieldExits = roads.fieldExits
        byCity.reserveCapacity(sites.count)
        for site in sites {
            if isCancelled() { return false }
            if previous?.fieldExits === fieldExits,
               let hit = previous?.byCity[site.city], hit.site == site, !hit.checksNeighbours {
                byCity[site.city] = hit
                continue
            }
            guard let candidates = roads.links[site.city] else { continue }
            var checksNeighbours = false
            var lanes = [Lane]()
            lanes.reserveCapacity(candidates.count)
            for road in candidates {
                if isCancelled() { return false }
                if let lane = roads.approach(road,site:site) {
                    lanes.append(lane)
                } else if site.bank != nil, !site.displayOnly {
                    checksNeighbours = true
                    if let shore = roads.shoreConnection(road,site:site,avoiding:sites) {
                        lanes.append(shore)
                    }
                }
            }
            var data = [Float]()
            data.reserveCapacity(lanes.count*504)
            var gates: UInt8 = 0
            for lane in lanes {
                if isCancelled() { return false }
                let count = data.count
                let end = roads.countryEnd(lane,at:site)
                if roads.fieldExits != nil, let path = roads.fieldPath(lane,at:site,end:end) {
                    path.appendMesh(to:&data)
                }
                lane.appendMesh(to:&data,countryEnd:end)
                if data.count > count { gates |= 1 << (lane.gate.rawValue-1) }
            }
            byCity[site.city] = Entry(site:site,lanes:lanes,vertices:data,drawnGates:gates,
                                      checksNeighbours:checksNeighbours)
        }
        // Join only coincident starts with the same graph identity. A
        // boundary-only section is never a junction or an upstream street.
        let ports = sites.filter { $0.shape == 2 && $0.bank?.sea == true && $0.bank?.lake != true && !$0.displayOnly }
        guard !ports.isEmpty else { return true }
        var starts = [Int32:[Lane]]()
        for site in sites {
            if isCancelled() { return false }
            guard let entry = byCity[site.city] else { continue }
            for lane in entry.lanes where !lane.finalLegOnly {
                starts[lane.road.fromID,default:[]].append(lane)
            }
        }
        for site in ports {
            if isCancelled() { return false }
            guard let entry = byCity[site.city] else { continue }
            for lane in entry.lanes where !lane.finalLegOnly {
                if isCancelled() { return false }
                let p = lane.road.start, d = p-site.center
                guard hypot(d.x,d.y) < 2.5*site.half.x,
                      let group = starts.removeValue(forKey:lane.road.fromID),
                      group.allSatisfy({ $0.points.first == p && $0.bridges.isEmpty && $0.surface == .stone }) else { continue }
                let width = group.map(\.halfWidth).min() ?? 0
                guard width >= 0.085 else { continue }
                let rays = group.map { $0.points[1]-p }
                for ratio: Float in [1.78,1.26] {
                    if isCancelled() { return false }
                    let radius = width*ratio
                    guard rays.allSatisfy({ hypot($0.x,$0.y) > radius*1.5 }),
                          !touchesUnrelatedRoad(at:p,radius:radius,node:lane.road.fromID),
                          roads.roomForPaving(at:p,radius:radius,avoiding:sites) else { continue }
                    let branches = zip(rays,group).map { ray,road in ray*(road.halfWidth/hypot(ray.x,ray.y)) }
                    streetEnds.append(StreetEnd(city:site.city,point:p,radius:radius,branches:branches))
                    break
                }
            }
        }
        return !isCancelled()
    }

    private func touchesUnrelatedRoad(at p: P, radius: Float, node: Int32) -> Bool {
        for entry in byCity.values {
            for lane in entry.lanes where lane.road.fromID != node || lane.finalLegOnly {
                let clearance = radius+lane.halfWidth
                for (a,b) in zip(lane.points,lane.points.dropFirst()) {
                    let d = b-a, v = p-a
                    let t = max(0,min(1,(v.x*d.x+v.y*d.y)/(d.x*d.x+d.y*d.y)))
                    let e = v-d*t
                    if e.x*e.x+e.y*e.y <= clearance*clearance { return true }
                }
            }
        }
        return false
    }

    /// The apron is already in map axes. Do not rotate it a second time
    /// with the local shop fronts. Multiple roads can meet the same gate.
    func marketEntrances(at site: SettlementLayout.Instance, visit: (Int,P) -> Void) {
        guard site.shape == 0, site.medium, !site.displayOnly, site.bank == nil, site.frontageDirection == nil,
              let entry = byCity[site.city], entry.site == site, entry.drawnGates != 0 else { return }
        for slot in 0..<Self.gateCount where entry.drawnGates & (1 << slot) != 0 {
            guard let gate = CityGate(rawValue:UInt8(slot+1)) else { continue }
            let apron = SettlementMarch.Street(gate:gate,palace:false,medium:true).apron
            visit(slot,P(apron.y,-apron.x) / max(abs(apron.x),abs(apron.y)))
        }
    }

    func mesh(for sites: [SettlementLayout.Instance]) -> [Float] {
        var data = [Float]()
        if streetEnds.isEmpty, sites.count == 1, let first = sites.first { return byCity[first.city]?.vertices ?? [] }
        data.reserveCapacity(byCity.values.reduce(0) { $0+$1.vertices.count })
        for site in sites {
            guard let entry = byCity[site.city] else { continue }
            data.append(contentsOf:entry.vertices)
        }
        for end in streetEnds where sites.contains(where: { $0.city == end.city }) { end.appendMesh(to:&data) }
        return data
    }

    func position(city: Int, gate: CityGate, confirmed: P, display: P,
                  camera: MapCamera) -> P? {
        guard let lanes = byCity[city]?.lanes else { return nil }
        var selection: (Lane,Float)?
        for lane in lanes where lane.gate == gate {
            if let fraction = lane.progress(at:confirmed,strict:true) {
                if selection != nil { return nil }
                selection = (lane, fraction)
            }
        }
        guard let (lane,fraction) = selection else { return nil }
        // Smooth only on the same authenticated link. Never put the unit
        // in the courtyard until the engine reports the actual arrival.
        let shown = lane.progress(at:display,strict:false)
        if lane.finalLegOnly && shown == nil { return nil }
        let t = min(fraction, shown ?? fraction)
        return lane.position(at:t,camera:camera)
    }
}

extension SettlementRoads.Lane {
    typealias P = SIMD2<Float>
    func progress(at p: P, strict: Bool) -> Float? {
        guard p.x.isFinite, p.y.isFinite else { return nil }
        let a = road.start, b = road.crossing, c = road.end
        let u = b-a, v = c-b
        let first = hypot(u.x,u.y), last = hypot(v.x,v.y)
        let total = finalLegOnly ? last : first+last
        guard total > 0.001 else { return nil }
        var best: Float = strict ? 0.002*0.002 : 0.22*0.22
        var value: Float?
        func check(_ start: P, _ delta: P, _ length: Float, _ base: Float) {
            guard length > 0.00001 else { return }
            let q = p-start
            let t = min(1,max(0,(q.x*delta.x + q.y*delta.y)/(length*length)))
            let d = q - delta*t, error = d.x*d.x + d.y*d.y
            guard error <= best else { return }
            best = error
            value = (base+t*length)/total
        }
        if finalLegOnly {
            if p == c { return 1 }
            let relative = p-b
            guard relative.x*v.x+relative.y*v.y >= 0 else { return nil }
            check(b,v,last,0)
        } else {
            check(a,u,first,0)
            check(b,v,last,first)
        }
        return value
    }

    func position(at fraction: Float, camera: MapCamera) -> P? {
        guard let last = points.last, let first = points.first, fraction.isFinite else { return nil }
        let a = road.crossing-road.start, b = road.end-road.crossing
        let l1 = hypot(a.x,a.y), l2 = hypot(b.x,b.y)
        var prefix: Float = 0
        // The route and the unit use the same drawn distance on each side
        // of the boundary. The simulation reaches it at the original time.
        var length: Float = 0
        for i in 1..<points.count {
            let d = points[i]-points[i-1]
            length += hypot(d.x,d.y)
            if i < points.count-2 && points[i] == road.crossing { prefix = length }
        }
        if fraction <= 0 { return first }
        var chainage = length*min(1,fraction)
        if prefix > 0, l1 > 0, l2 > 0 {
            let d = fraction*(l1+l2)
            chainage = d <= l1 ? d*(prefix/l1) : prefix+(length-prefix)*((d-l1)/l2)
        }
        var ground = last, base: Float = 0
        for i in 1..<points.count {
            let d = points[i]-points[i-1], len = hypot(d.x,d.y)
            if chainage <= base+len && len > 0 {
                ground = points[i-1] + d*((chainage-base)/len)
                break
            }
            base += len
        }
        var z = rise * max(0,1-(length-chainage)/min(length,1.15))
        for span in bridges where chainage >= span.first-0.14 && chainage <= span.last+0.14 {
            let width = span.last-span.first+0.28
            let t = (chainage-span.first+0.14)/width
            z += 4*t*(1-t)*min(0.16,width*0.16)
        }
        let basis = SIMD4<Float>(camera.basis)
        return ground - P(basis.y,basis.x)*(z*basis.w/max(basis.z,0.1))
    }
}
