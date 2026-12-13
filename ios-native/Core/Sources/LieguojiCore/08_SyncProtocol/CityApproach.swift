import Foundation

/// Read-only projection of the final land leg. A gate is a drawing hint, never an
/// arrival, an order, a pathfinding edge or permission to enter another province.
enum CityApproach {
    static func gate(graph: TravelGraph, travel: ArmyTravel, cell: Int,
                     province: Int, city: TravelPoint) -> CityGate? {
        guard graph.targets.indices.contains(province),
              let target = graph.targetCell(province: province),
              travel.nodes.last == target, !graph.isSea(cell),
              let end = travel.destination, end.x.isFinite, end.y.isFinite,
              city.x.isFinite, city.y.isFinite else { return nil }
        // Moving a run to a compute-only host can round the graph to Float32
        // without rewriting its active Double journeys, or vice versa on return.
        // Accept only these two exact representations of the same first city.
        let targetPoint = graph.targets[province]
        if end != city || targetPoint != city {
            let compact = TravelPoint(x: Double(Float(city.x)), y: Double(Float(city.y)))
            guard (end == city || end == compact),
                  (targetPoint == city || targetPoint == compact) else { return nil }
        }

        let last = travel.nodes.count - 1
        let source: TravelPoint
        if last == 0 {
            // A genuine in-cell move has a point destination and a nonempty leg.
            // A newly raised army with a v1 stationary record has neither.
            source = travel.origin
        } else {
            let previous = travel.nodes[last - 1]
            guard !graph.isSea(previous), previous != target,
                  let link = graph.link(from: previous, to: target) else { return nil }
            let gate = graph.gates[link]
            // A shared edge may end exactly on the city. Use the preceding half
            // of this same leg, never a decorative road or a neighbouring city.
            source = gate == end ? (last == 1 ? travel.origin : graph.centers[previous]) : gate
        }
        switch travel.status {
        case .moving:
            guard travel.leg == max(0, last - 1), graph.location(travel).cell == cell else { return nil }
        case .arrived:
            guard travel.leg == last, cell == target,
                  EncounterGeometry.touching(graph.location(travel).point, end) else { return nil }
        case .blocked, .halted:
            return nil
        }
        return direction(from: source, to: end)
    }

    static func direction(from source: TravelPoint, to end: TravelPoint) -> CityGate? {
        let dx = source.x - end.x, dy = source.y - end.y
        guard dx.isFinite, dy.isFinite, dx != 0 || dy != 0 else { return nil }
        if abs(dx) > abs(dy) { return dx > 0 ? .east : .west }
        return dy > 0 ? .south : .north
    }
}
