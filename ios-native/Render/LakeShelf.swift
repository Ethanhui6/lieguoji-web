import Foundation
import LieguojiCore

/// A small collar cut out of the existing dry and water polygons.
/// Opposite sides share the surveyed edge. No cell is repainted as water.
enum LakeShelf {
    typealias Point = SIMD2<Float>
    typealias Vertex = SIMD4<Float> // position, inward fraction or signed turn, signed bank type
    // 120K world alone has 10,842 surveyed edges (two six-vertex
    // strips per edge), before filling a single corner. One shared GPU
    // buffer per map, at most 3 MiB. Smaller tiers keep their 1.5 MiB cap.
    static let maxVertices = 196_608
    static func budget(for cells: Int) -> Int {
        cells > 90_000 ? maxVertices : 98_304
    }

    struct Mesh: Equatable {
        var vertices = [Vertex]()
        // The border pass only lightens ink for a complete material.
        var lakes = false
        var sea = false
        var inkMask: Float { (lakes ? 1 : 0) + (sea ? 2 : 0) }
    }

    static func mesh(_ map: WorldMap, harbours: [Point] = []) -> Mesh {
        let n = map.cellCount
        guard n > 0, n <= MapResolutionTier.ultra120K.expectedCells, map.sites.count == 2*n, map.elevation.count == n,
              map.offsets.count == n+1, Int(map.offsets[n]) == map.vertices.count/2,
              !map.edges.isEmpty, map.edges.count <= 540_000 else { return Mesh() }
        let lakes = Set(InlandWater.displayLakeCells(map))
        var result = Mesh()
        // Keep existing lake shores first. Empty, incomplete or oversized
        // coast data must never drop that layer or hide the fallback ink.
        let limit = budget(for: n)
        if !lakes.isEmpty {
            // Reserve paired strips before allocating optional lake wedges.
            // For unsupported input that cannot fit both, retain lake priority.
            var lakeCount = 0, seaCount = 0
            for edge in map.edges {
                let a = Int(edge.a), b = Int(edge.b)
                guard a >= 0, b >= 0, a < n, b < n, map.isLand(a) != map.isLand(b) else { continue }
                if lakes.contains(map.isLand(a) ? b : a) { lakeCount += 1 } else { seaCount += 1 }
            }
            let reserve = 12 * (seaCount + lakeCount) <= limit ? 12 * seaCount : 0
            result.lakes = append(map, lakes:lakes, sea:false, limit:limit-reserve, harbours:harbours, to:&result.vertices)
        }
        result.sea = append(map, lakes:lakes, sea:true, limit:limit, harbours:harbours, to:&result.vertices)
        roundFans(&result.vertices, limit:limit)
        return result
    }

    private static func ease(_ value: Float) -> Float {
        let progress = min(1,max(0,value))
        return progress*progress*(3-2*progress)
    }

    private static func roundFans(_ mesh: inout [Vertex], limit: Int) {
        for index in stride(from:0,to:mesh.count,by:3) {
            guard mesh.count+3 <= limit else { break }
            let tip = mesh[index], left = mesh[index+1], right = mesh[index+2]
            guard abs(tip.z) >= 2, left.z == 1, right.z == 1 else { continue }
            let first = Point(left.x-tip.x,left.y-tip.y), second = Point(right.x-tip.x,right.y-tip.y)
            guard let arc = ShoreCornerSmoother.midpoint(first,second) else { continue }
            let middle = Vertex(tip.x+arc.x,tip.y+arc.y,1,tip.w)
            mesh[index+2] = middle
            mesh.append(contentsOf:[tip,middle,right])
        }
    }

    // A shared land site marks a headland. A shared water site marks
    // an inlet. Give both sides exactly the same turn, independently of
    // winding order. Leave junctions, pinched passages and slivers alone.
    private struct Join {
        let dry, wet: Int
        let tangent: Point
        let clearance, length: Float
        var turn: Float?
        var encoded: Float = 0
    }

    // One descriptor per surveyed tip, reused by every triangle on both
    // banks. Keep the existing 16-byte vertex and its 2..<4 turn marker.
    // The mantissa holds strength (5), bisector (7+7) and arm length (4).
    // The mean of unit tangents gives the bisector scaled by cos(angle/2).
    // The arm ends before the midpoint even with the shader's 1.25x fade.
    private static func encodeTurn(_ turn: Float, axis: Point, length: Float, clearance: Float) -> Float {
        func component(_ value: Float) -> UInt32 {
            UInt32(min(126, max(0, (value * 63 + 63).rounded())))
        }
        let cosine = hypot(axis.x, axis.y)
        let span = min(0.375 * length, 1.05 * clearance, 1.8 / max(0.1, cosine))
        let arm: UInt32 = abs(turn) > 0.82 && span >= 0.75 ? UInt32(min(15, span * 4)) : 0
        let energy = UInt32(min(31, max(0, ((abs(turn) - 0.5) * 62).rounded())))
        let bits = (energy << 18) | (component(axis.x) << 11) | (component(axis.y) << 4) | arm
        let marker = Float(bitPattern: 0x40000000 | bits)
        return turn < 0 ? -marker : marker
    }

    // Keep the original colour at a town anchor and where the last
    // sections of a river cross the strand. This runs once per map.
    private static func protectedCorners(_ map: WorldMap, joins: [Point:Join], harbours: [Point] = []) -> Set<Point> {
        // Look up only candidate bends. A broad 3x3 bin veto used to
        // suppress a whole headland beside a town while missing the middle
        // of a long river reach whose two endpoints were in other bins.
        let tips = joins.compactMap { p, join in (join.turn ?? 0) == 0 ? nil : p }
        guard !tips.isEmpty else { return [] }
        guard map.width.isFinite, map.height.isFinite, map.width > 0, map.height > 0 else { return Set(tips) }
        func valid(_ p: Point) -> Bool {
            p.x >= 0 && p.y >= 0 && p.x <= map.width && p.y <= map.height
        }
        guard tips.allSatisfy(valid) else { return Set(tips) }
        let index = UniformGrid2D(points: tips.map { (Double($0.x),Double($0.y)) },
                                  minX: 0, minY: 0, maxX: Double(map.width), maxY: Double(map.height))
        var blocked = Set<Point>()
        func protect(_ a: Point, _ b: Point, radius: Float) {
            guard valid(a), valid(b), radius.isFinite else { return }
            let d = b-a, size = max(0.000001,d.x*d.x+d.y*d.y)
            index.forEachInBox(minX: Double(min(a.x,b.x)-radius), minY: Double(min(a.y,b.y)-radius),
                               maxX: Double(max(a.x,b.x)+radius), maxY: Double(max(a.y,b.y)+radius)) { i in
                let p = tips[i], v = p-a
                let u = min(1,max(0,(d.x*v.x+d.y*v.y)/size))
                let offset = v-u*d
                if offset.x*offset.x + offset.y*offset.y <= radius*radius { blocked.insert(p) }
            }
        }
        for city in map.meta.cities {
            let p = Point(city.x,city.y)
            protect(p,p,radius:1.6)
        }
        for point in harbours {
            protect(point, point, radius: CombatLayerPolicy.harbourCornerProtectionRadius)
        }
        let river = map.rivers
        for i in stride(from:0,to:river.count - 11,by:12) {
            func vertex(_ k: Int) -> Point { Point(river[i+k],river[i+k+1]) }
            let l = vertex(0), r = vertex(2), nextL = vertex(4), nextR = vertex(8)
            // Exclude lake triangles and the sentinel introducing a lake ring.
            guard r == vertex(6), nextL == vertex(10), valid(l), valid(r), valid(nextL), valid(nextR) else { continue }
            let w = max(hypot(l.x-r.x,l.y-r.y),hypot(nextL.x-nextR.x,nextL.y-nextR.y))
            protect((l+r)*0.5,(nextL+nextR)*0.5,radius:0.58+0.71*w)
        }
        return blocked
    }

    private static func append(_ map: WorldMap, lakes: Set<Int>, sea: Bool, limit: Int,
                               harbours: [Point] = [], to mesh: inout [Vertex]) -> Bool {
        let n = map.cellCount, start = mesh.count
        let capacity = (limit-start)/12 // at least two quads per edge
        guard capacity > 0 else { return false }
        func key(_ p: Point, _ q: Point) -> Vertex {
            p.x < q.x || (p.x == q.x && p.y < q.y)
                ? Vertex(p.x,p.y,q.x,q.y) : Vertex(q.x,q.y,p.x,p.y)
        }
        var banks = Set<Vertex>(), grades = [Point:SIMD2<Float>]()
        var cells = Set<Int>()
        let turns = map.rivers.count <= 1_200_000 && map.meta.cities.count <= 90_000
        var joins = [Point:Join]()
        func record(_ p: Point, _ q: Point, dry: Int, wet: Int) {
            let d = q-p, size = hypot(d.x,d.y)
            let tangent = d / max(0.001,size)
            func depth(_ i: Int) -> Float {
                let v = Point(map.sites[2*i],map.sites[2*i+1]) - p
                return abs(tangent.x*v.y - tangent.y*v.x)
            }
            // Short Voronoi edges can have plenty of room on both sides.
            // The shader already limits the tip to its half of the edge.
            // Use the actual two-sided clearance for the cross-shore fade.
            let room = min(size,depth(dry),depth(wet))
            guard let other = joins[p] else {
                joins[p] = Join(dry:dry,wet:wet,tangent:tangent,clearance:room,length:size)
                return
            }
            let cosine = tangent.x*other.tangent.x + tangent.y*other.tangent.y
            let width = min(room,other.clearance)
            guard other.turn == nil, (other.dry == dry) != (other.wet == wet),
                  width > 0.26, cosine > -0.965, cosine < 0.83 else {
                joins[p]?.turn = 0
                return
            }
            let arc = ease((cosine+0.965)/0.90) * ease((0.83-cosine)/0.35)
            let strength = arc * ease((width-0.26)/0.78)
            let turn: Float = (other.dry == dry ? 1 : -1) * (0.50+0.50*strength)
            var joint = other
            joint.turn = turn
            joint.encoded = encodeTurn(turn, axis: (tangent + other.tangent) * 0.5,
                                       length: min(size, other.length), clearance: width)
            joins[p] = joint
        }
        for edge in map.edges {
            let i = Int(edge.a), j = Int(edge.b)
            guard i >= 0, j >= 0, i < n, j < n, map.isLand(i) != map.isLand(j) else { continue }
            let dry = map.isLand(i) ? i : j, wet = dry == i ? j : i
            guard lakes.contains(wet) != sea else { continue }
            let a = Point(edge.x1,edge.y1), b = Point(edge.x2,edge.y2)
            guard a != b, a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { continue }
            guard banks.insert(key(a,b)).inserted else { continue }
            if banks.count > capacity { return false }
            if turns {
                record(a,b,dry:dry,wet:wet)
                record(b,a,dry:dry,wet:wet)
            }
            cells.insert(dry)
            cells.insert(wet)
            let grade = min(1,Float(map.elevation[dry]-WorldMap.seaLevel)/28)
            let weight = min(4,max(0.25,hypot(b.x-a.x,b.y-a.y)))
            let sample = Point(grade*weight,weight)
            grades[a,default:.zero] += sample
            grades[b,default:.zero] += sample
        }

        guard !banks.isEmpty else { return false }
        if turns {
            for p in protectedCorners(map,joins:joins,harbours:harbours) { joins[p]?.turn = 0 }
        }
        let slope = grades.mapValues { sample -> Float in
            let mean = min(1,sample.x/sample.y)
            return 0.56*mean + 0.44*ease(mean)
        }
        // Keep both faces of every surveyed shore in the budget before
        // adding optional corner fill. At 120K a long coastline can otherwise
        // exhaust the buffer partway through and drop all its beaches.
        let spare = limit - start - 12 * banks.count
        let fullCorners = spare >= 12 * banks.count
        var extra = spare
        var sides = 0
        mesh.reserveCapacity(min(limit,start+24*banks.count))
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
                let joint = joins[p]
                let bend = joint?.turn ?? 0
                // Magnitude 1...2 for inland water, 3...4 for tidal shores.
                let material = (wet ? 1 : -1) * ((sea ? 3 : 1)+grade)
                guard let q else {
                    // The actual distance at either end is zero. Encode a
                    // turn outside the shared river vertex range [-1,1].
                    return Vertex(p.x,p.y,bend == 0 ? 0 : (joint?.encoded ?? 0),material)
                }
                let d = q-p
                let reach: Float = sea ? (wet ? 2.92 : 1.84) : (wet ? 2.45 : 1.52)
                let exposure = (wet ? -bend : bend) * max(0,2*abs(bend)-1)
                let width = reach * (1-(sea ? 0.56 : 0.42)*grade) * (1+0.18*exposure)
                // Leave a central dry core even on one-cell islands.
                let fraction: Float = sea && !wet ? 0.36 : 0.46
                let distance = max(0.001,hypot(d.x,d.y))
                let limit = fraction*distance
                let softness = 0.36*min(limit,width)
                let overlap = max(0,softness-abs(limit-width))
                let length = min(limit,width) - overlap*overlap/(4*softness)
                let v = p + d*(length/distance)
                return Vertex(v.x,v.y,1,material)
            }
            for k in first..<end {
                let a = corner(k), b = corner(k+1 == end ? first : k+1)
                if banks.contains(key(a,b)) {
                    guard sides < 2 * banks.count else {
                        mesh.removeSubrange(start...)
                        return false
                    }
                    sides += 1
                    let p = point(a), q = point(b)
                    let l = point(a,toward:site), r = point(b,toward:site)
                    mesh.append(contentsOf:[p,q,l,l,q,r])
                } else {
                    // Fill only the corner wedges beside a shore. Touching
                    // cells agree on the end of each wedge along their edge.
                    // On dense coastlines spend the remaining allowance on
                    // headlands and bays, leaving straight edges continuous.
                    if extra >= 3, slope[a] != nil, fullCorners || (joins[a]?.turn ?? 0) != 0 {
                        mesh.append(contentsOf:[point(a),point(a,toward:b),point(a,toward:site)])
                        extra -= 3
                    }
                    if extra >= 3, slope[b] != nil, fullCorners || (joins[b]?.turn ?? 0) != 0 {
                        mesh.append(contentsOf:[point(b),point(b,toward:site),point(b,toward:a)])
                        extra -= 3
                    }
                }
            }
        }
        return sides == banks.count*2
    }
}
