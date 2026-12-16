import Foundation
import LieguojiCore

/// A local heading for a retreat marker. The current snapshot owns the order.
/// A notice, yesterday's displacement and the target province centre cannot give its bearing.
enum RetreatDirection {
    static func heading(for army: GameState.Army, map: WorldMap, picker: CellPicker,
                        manifest: PassageManifest) -> SIMD2<Float>? {
        guard army.status == "retreating", army.travel == "moving", army.troops > 0,
              !army.id.isEmpty, army.nation >= 0, army.reorganizing != true,
              army.embarked != true, (army.landingDays ?? 0) == 0, manifest.trip(for: army.id) == nil,
              map.meta.provinces.indices.contains(army.province), let target = army.destination,
              map.meta.provinces.indices.contains(target),
              let hash = army.pathHash, hash != 0, let speed = army.pathSpeed, speed.isFinite, speed > 0,
              let path = army.pathPoints, path.count >= 2, path.count.isMultiple(of: 2),
              path.allSatisfy(\.isFinite) else { return nil }

        let origin = SIMD2(army.x, army.y)
        let next = SIMD2(path[0], path[1])
        let end = SIMD2(path[path.count - 2], path[path.count - 1])
        let delta = next - origin
        let distance = hypot(delta.x, delta.y)
        // Allow four steps of the 1/16-unit wire precision. Do not skip a short leg to point
        // beyond a turn or draw the route again after the unit reaches its endpoint.
        guard distance.isFinite, distance >= 0.25, hypot(end.x - origin.x, end.y - origin.y) >= 0.25,
              map.province.count == map.cellCount, map.offsets.count == map.cellCount + 1 else { return nil }
        // A sharp turn within one day's current travel budget can reverse the very
        // next frame's motion. Leave the heading blank until the bend is behind us.
        if path.count >= 4, distance < speed {
            let outgoing = SIMD2(path[2], path[3]) - next
            guard delta.x * outgoing.x + delta.y * outgoing.y > 0 else { return nil }
        }
        func ground(_ point: SIMD2<Float>) -> Int? {
            guard let cell = picker.cell(atX: point.x, y: point.y),
                  map.elevation.indices.contains(cell), map.isLand(cell), map.province[cell] >= 0 else { return nil }
            return cell
        }
        // At a province boundary the travel gate can have switched the logical
        // province before the displayed point has left its original polygon.
        guard let here = ground(origin), let ahead = ground(next), let finish = ground(end),
              Int(map.province[here]) == army.province || Int(map.province[ahead]) == army.province,
              Int(map.province[finish]) == target,
              let from = coverage(map, cell: here, start: origin, end: next),
              let to = coverage(map, cell: ahead, start: next, end: origin),
              from + to >= 1 - 1e-9 else { return nil }
        return delta / distance
    }

    /// The first waypoint normally lies in this cell or the very next one. Require
    /// their dry polygons to cover the whole lead segment, including narrow inlets.
    /// A cropped path, a corner-only join or a gap gets the plain retreat label.
    private static func coverage(_ map: WorldMap, cell: Int, start: SIMD2<Float>, end: SIMD2<Float>) -> Double? {
        let first = Int(map.offsets[cell]), limit = Int(map.offsets[cell + 1])
        guard limit - first >= 3, limit <= map.vertices.count / 2 else { return nil }
        let p = SIMD2<Double>(start), ray = SIMD2<Double>(end) - p
        func vertex(_ i: Int) -> SIMD2<Double> {
            SIMD2(Double(map.vertices[i * 2]), Double(map.vertices[i * 2 + 1])) - p
        }
        func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.y - a.y * b.x }
        var a = vertex(limit - 1), distance = 1.0
        for i in first..<limit {
            let b = vertex(i), edge = b - a
            let det = cross(ray, edge)
            if abs(det) > 1e-12 {
                let t = cross(a, edge) / det, u = cross(a, ray) / det
                if t >= 0, t <= 1, u >= 0, u <= 1 {
                    guard u > 1e-9, u < 1 - 1e-9 else { return nil }
                    distance = min(distance, t)
                }
            } else if abs(cross(a, ray)) <= 1e-12 { return nil }
            a = b
        }
        return distance
    }
}
