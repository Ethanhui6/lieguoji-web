import Foundation

/// Estimate the actual legs of the current order with today's movement modifiers.
/// The cost after the current leg is unchanged when only the offset advances.
struct MarchEstimate {
    let key: NativeEngine.RouteNoteKey
    let note: String
    let tail: MarchRouteReading.Accumulator

    static func read(_ key: NativeEngine.RouteNoteKey, graph g: TravelGraph, previous: Self?) -> Self? {
        if let previous, previous.key == key { return previous }
        let travel = key.travel
        guard travel.status == .moving, travel.nodes.indices.contains(travel.leg),
              travel.offset.isFinite, travel.offset >= 0, key.secondsPerTick > 0,
              let leg = g.segment(travel), travel.offset <= leg.distance else { return nil }

        func add(_ distance: Double, in cell: Int, to reading: inout MarchRouteReading.Accumulator) -> Bool {
            if distance == 0 { return true }
            guard distance > 0, g.provinces.indices.contains(cell), g.faces.indices.contains(cell) else { return false }
            let p = Int(g.provinces[cell]), face = Int(g.faces[cell])
            guard p < 0 || (g.mountain.indices.contains(p) && g.plateau.indices.contains(p) &&
                            g.faceBiomes.indices.contains(face)) else { return false }
            let mountain = p >= 0 && g.mountain[p]
            let rough = p >= 0 && !mountain && (g.plateau[p] || [1, 2, 11, 12].contains(Int(g.faceBiomes[face])))
            let speed = ForceMotion.armySpeed(base: key.baseSpeed, unitSpeed: key.unitSpeed, cell: cell,
                                             graph: g, secondsPerTick: key.secondsPerTick)
            return reading.add(distance: distance, speedPerTick: speed, sea: p < 0, mountain: mountain, rough: rough)
        }

        var reading = MarchRouteReading.Accumulator()
        // ForceMotion.phase switches to the far cell's pace only after crossing its gate.
        if !travel.crossed {
            guard add(leg.toGate - travel.offset, in: leg.a, to: &reading) else { return nil }
        }
        guard add(leg.distance - max(leg.toGate, travel.offset), in: leg.b, to: &reading) else { return nil }
        var rest = MarchRouteReading.Accumulator()
        if let previous, key.sameTail(as: previous.key) {
            rest = previous.tail
        } else if travel.leg + 2 < travel.nodes.count {
            var part = travel
            for j in (travel.leg + 1)..<(travel.nodes.count - 1) {
                part.leg = j
                guard let segment = g.segment(part),
                      add(segment.toGate, in: segment.a, to: &rest),
                      add(segment.distance - segment.toGate, in: segment.b, to: &rest) else { return nil }
            }
        }
        guard reading.append(rest), let summary = reading.finish(ticksPerDay: SimState.ticksPerDay) else { return nil }
        return Self(key: key, note: summary.text(retreating: key.retreating), tail: rest)
    }
}

private extension NativeEngine.RouteNoteKey {
    func sameTail(as other: Self) -> Bool {
        baseSpeed == other.baseSpeed && unitSpeed == other.unitSpeed && secondsPerTick == other.secondsPerTick &&
            travel.leg == other.travel.leg && travel.destination == other.travel.destination &&
            travel.nodes == other.travel.nodes
    }
}
