import Foundation

/// A directed, existing final land link. Coordinates use display-map units.
/// This is derived from the installed graph and is never encoded in a save.
public struct CityRoad: Equatable, Sendable {
    public typealias Point = SIMD2<Float>
    public let city: Int
    public let province: Int
    public let fromID: Int32
    public let toID: Int32
    public let start: Point
    public let crossing: Point
    public let end: Point

    public init(city: Int, province: Int, fromID: Int32, toID: Int32,
                start: Point, crossing: Point, end: Point) {
        self.city = city
        self.province = province
        self.fromID = fromID
        self.toID = toID
        self.start = start
        self.crossing = crossing
        self.end = end
    }
}

/// Reuse the geography module's exact coast segments for approach clearance.
public struct RoadCoast: Sendable {
    private let coast: MapEngraving.CoastIndex
    public init(_ map: WorldMap) { coast = MapEngraving.CoastIndex(map) }
    public func crosses(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        coast.crosses(a,b)
    }
}

extension TravelGraph {
    /// Only real inbound ground edges ending on the first city's order target.
    /// The graph may also have province centres without a city, directed links,
    /// and sea nodes. None of those is a reason to add a transport connection.
    public func cityRoads(for map: WorldMap, scale: Double) -> [CityRoad] {
        guard scale.isFinite, scale > 1e-6 else { return [] }
        var roads = [CityRoad](), seen = Set<Int>()
        func point(_ q: TravelPoint) -> CityRoad.Point { SIMD2(Float(q.x/scale),Float(q.y/scale)) }
        func inside(_ p: CityRoad.Point) -> Bool {
            p.x >= 0 && p.x <= map.width && p.y >= 0 && p.y <= map.height
        }
        for (i, city) in map.meta.cities.enumerated() {
            let p = city.province
            guard seen.insert(p).inserted, map.meta.provinces.indices.contains(p),
                  targets.indices.contains(p), let target = targetCell(province:p),
                  !isSea(target), provinces[target] == Int32(p) else { continue }
            let end = point(targets[p])
            guard inside(end), abs(city.x-end.x) < 0.002, abs(city.y-end.y) < 0.002 else { continue }
            // Never build an inbound road from an outbound-only link.
            for k in linkStart[target]..<linkStart[target+1] {
                let prev = linkTo[k]
                guard !isSea(prev), prev != target, let incoming = link(from:prev,to:target) else { continue }
                let start = point(centers[prev]), gate = point(gates[incoming])
                guard inside(start), inside(gate), start != end,
                      !crossesLake(centers[prev], gates[incoming]),
                      !crossesLake(gates[incoming], targets[p]) else { continue }
                roads.append(CityRoad(city:i, province:p, fromID:ids[prev], toID:ids[target],
                                      start:start, crossing:gate, end:end))
            }
        }
        return roads
    }

    /// A journey, not a map icon, determines the active end of the road. Reject
    /// impossible, stale and disconnected records before offering a render path.
    public func roadProgress(_ travel: ArmyTravel, on road: CityRoad, scale: Double)
        -> (at: CityRoad.Point, remaining: Float, arrived: Bool)? {
        guard scale.isFinite,scale > 1e-6,travel.nodes.count >= 2, let dest = travel.destination,
              travel.leg >= 0,travel.leg < travel.nodes.count,travel.offset.isFinite,travel.offset >= 0,
              let end = targetCell(province:road.province), !isSea(end), ids[end] == road.toID,
              let prev = cell(id:Int(road.fromID)), !isSea(prev), prev != end,
              travel.nodes.last == end, travel.nodes[travel.nodes.count-2] == prev,
              let k = link(from:prev,to:end), targets.indices.contains(road.province) else { return nil }
        let target = targets[road.province]
        func point(_ p:TravelPoint)->CityRoad.Point { SIMD2(Float(p.x/scale),Float(p.y/scale)) }
        guard point(gates[k]) == road.crossing, point(centers[prev]) == road.start, point(target) == road.end,
              Float(dest.x) == Float(target.x),Float(dest.y) == Float(target.y) else { return nil }
        let last = travel.nodes.count - 1
        switch travel.status {
        case .arrived:
            guard travel.leg == last, !travel.crossed, travel.offset == 0 else { return nil }
            return (point(dest),0,true)
        case .moving:
            guard travel.leg == last-1, let s = segment(travel), !s.local, s.b == end,
                  s.distance.isFinite, travel.offset <= s.distance,
                  travel.crossed ? travel.offset >= s.toGate : travel.offset <= s.toGate else { return nil }
            return (point(location(travel).point),Float((s.distance-travel.offset)/scale),false)
        case .blocked,.halted: return nil
        }
    }
}
