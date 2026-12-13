import Foundation
import LieguojiCore

/// A small collar cut out of the existing dry and water polygons.
/// Opposite sides share the surveyed edge. No cell is repainted as water.
enum LakeShelf {
    typealias Point = SIMD2<Float>
    typealias Vertex = SIMD4<Float> // position, inward fraction, signed bank type
    static let maxVertices = 98_304   // 1.5 MiB at 16 bytes per vertex

    struct Mesh: Equatable {
        var vertices = [Vertex]()
        // The border pass only lightens ink for a complete material.
        var lakes = false
        var sea = false
        var inkMask: Float { (lakes ? 1 : 0) + (sea ? 2 : 0) }
    }

    static func mesh(_ map: WorldMap) -> Mesh {
        let n = map.cellCount
        guard n > 0, n <= 90_000, map.sites.count == 2*n, map.elevation.count == n,
              map.offsets.count == n+1, Int(map.offsets[n]) == map.vertices.count/2,
              !map.edges.isEmpty, map.edges.count <= 540_000 else { return Mesh() }
        let lakes = Set(InlandWater.lakeCells(map))
        var result = Mesh()
        // Keep existing lake shores first. Empty, incomplete or oversized
        // coast data must never drop that layer or hide the fallback ink.
        if !lakes.isEmpty {
            result.lakes = append(map, lakes:lakes, sea:false, to:&result.vertices)
        }
        result.sea = append(map, lakes:lakes, sea:true, to:&result.vertices)
        return result
    }

    private static func append(_ map: WorldMap, lakes: Set<Int>, sea: Bool,
                               to mesh: inout [Vertex]) -> Bool {
        let n = map.cellCount, start = mesh.count
        let capacity = (maxVertices-start)/12 // at least two quads per edge
        guard capacity > 0 else { return false }
        func key(_ p: Point, _ q: Point) -> Vertex {
            p.x < q.x || (p.x == q.x && p.y < q.y)
                ? Vertex(p.x,p.y,q.x,q.y) : Vertex(q.x,q.y,p.x,p.y)
        }
        var banks = Set<Vertex>(), slope = [Point:Float]()
        var cells = Set<Int>()
        for edge in map.edges {
            let i = Int(edge.a), j = Int(edge.b)
            guard i >= 0, j >= 0, i < n, j < n, map.isLand(i) != map.isLand(j) else { continue }
            let dry = map.isLand(i) ? i : j, wet = dry == i ? j : i
            guard lakes.contains(wet) != sea else { continue }
            let a = Point(edge.x1,edge.y1), b = Point(edge.x2,edge.y2)
            guard a != b, a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { continue }
            banks.insert(key(a,b))
            if banks.count > capacity { return false }
            cells.insert(dry)
            cells.insert(wet)
            let grade = min(1,Float(map.elevation[dry]-WorldMap.seaLevel)/28)
            slope[a] = max(slope[a] ?? 0,grade)
            slope[b] = max(slope[b] ?? 0,grade)
        }

        guard !banks.isEmpty else { return false }
        var sides = 0
        mesh.reserveCapacity(min(maxVertices,start+24*banks.count))
        func corner(_ i: Int) -> Point { Point(map.vertices[i*2],map.vertices[i*2+1]) }
        for cell in cells.sorted() {
            let first = Int(map.offsets[cell]), end = Int(map.offsets[cell+1])
            guard end-first >= 3, end <= map.vertices.count/2 else { continue }
            let site = Point(map.sites[2*cell],map.sites[2*cell+1])
            // Do not project a fan outside a malformed or imported cell.
            var positive = false, negative = false
            var previous = corner(end-1)
            for k in first..<end {
                let p = corner(k), a = previous-site, b = p-site
                let cross = a.x*b.y-a.y*b.x
                positive = positive || cross > 0
                negative = negative || cross < 0
                previous = p
            }
            guard positive != negative else { continue }
            let wet = !map.isLand(cell)
            func point(_ p: Point, toward q: Point? = nil) -> Vertex {
                let grade = slope[p] ?? 0
                // Magnitude 1...2 for inland water, 3...4 for tidal shores.
                let material = (wet ? 1 : -1) * ((sea ? 3 : 1)+grade)
                guard let q else { return Vertex(p.x,p.y,0,material) }
                let d = q-p
                let reach: Float = sea ? (wet ? 2.92 : 1.84) : (wet ? 2.45 : 1.52)
                let width = reach * (1-(sea ? 0.59 : 0.42)*grade)
                // Leave a central dry core even on one-cell islands.
                let fraction: Float = sea && !wet ? 0.36 : 0.46
                let f = min(fraction,width/max(0.001,hypot(d.x,d.y)))
                let v = p + d*f
                return Vertex(v.x,v.y,1,material)
            }
            for k in first..<end {
                let a = corner(k), b = corner(k+1 == end ? first : k+1)
                if mesh.count+6 > maxVertices {
                    mesh.removeSubrange(start...)
                    return false
                }
                if banks.contains(key(a,b)) {
                    sides += 1
                    let p = point(a), q = point(b)
                    let l = point(a,toward:site), r = point(b,toward:site)
                    mesh.append(contentsOf:[p,q,l,l,q,r])
                } else {
                    // Fill only the corner wedges beside a shore. Touching
                    // cells agree on the end of each wedge along their edge.
                    if slope[a] != nil {
                        mesh.append(contentsOf:[point(a),point(a,toward:b),point(a,toward:site)])
                    }
                    if slope[b] != nil {
                        mesh.append(contentsOf:[point(b),point(b,toward:site),point(b,toward:a)])
                    }
                }
            }
        }
        return sides == banks.count*2
    }
}
