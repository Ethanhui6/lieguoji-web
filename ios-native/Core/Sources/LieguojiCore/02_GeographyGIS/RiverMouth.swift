import Foundation

/// Display-only sediment and current at an actual river outlet. The river
/// raster, province boundaries and navigability are never changed.
public struct RiverMouth: Sendable {
    private struct Outlet: Sendable {
        let origin, inward: SIMD2<Float>
        let reach, lean, opening: Float
    }
    private var outlets: [Outlet] = []
    public private(set) var tips: Set<SIMD2<Float>> = []
    public var focus: SIMD2<Float>? { outlets.max { $0.reach < $1.reach }?.origin }

    private typealias Point = SIMD2<Float>
    private static func dot(_ a: Point, _ b: Point) -> Float { a.x * b.x + a.y * b.y }
    private static func normal(_ a: Point) -> Point { Point(-a.y, a.x) }

    public static func append(_ map: WorldMap, to mesh: inout ColoredMesh) {
        guard map.rivers.count >= 12 else { return }
        find(map, lakes: Set(InlandWater.displayLakeCells(map))).append(to: &mesh)
    }

    public func append(to mesh: inout ColoredMesh) {
        for hit in outlets {
            Self.paint(&mesh, origin: hit.origin, inward: hit.inward, reach: hit.reach, lean: hit.lean, opening: hit.opening)
        }
    }

    public static func find(_ map: WorldMap, lakes: Set<Int>) -> RiverMouth {
        var result = RiverMouth()
        let raw = map.rivers, count = map.cellCount
        guard raw.count >= 12, map.width.isFinite, map.height.isFinite, map.width > 0, map.height > 0,
              map.offsets.count == count + 1, map.sites.count == 2 * count else { return result }
        func valid(_ p: Point) -> Bool { p.x >= 0 && p.y >= 0 && p.x <= map.width && p.y <= map.height }
        let coast = map.edges.filter { e in
            let a = Int(e.a), b = Int(e.b)
            guard a >= 0, b >= 0, a < count, b < count, map.isLand(a) != map.isLand(b),
                  valid(Point(e.x1, e.y1)), valid(Point(e.x2, e.y2)) else { return false }
            return !lakes.contains(map.isLand(a) ? b : a)
        }
        guard !coast.isEmpty else { return result }
        let boxes = coast.map { e in
            (Double(min(e.x1, e.x2)), Double(min(e.y1, e.y2)), Double(max(e.x1, e.x2)), Double(max(e.y1, e.y2)))
        }
        let index = UniformGrid2D(boxes: boxes, minX: 0, minY: 0, maxX: Double(map.width), maxY: Double(map.height))
        var used = [Int: [Point]]()
        func center(_ i: Int) -> Point {
            (Point(raw[i], raw[i+1]) + Point(raw[i+2], raw[i+3])) * 0.5
        }
        func outlet(_ i: Int, through last: Int) -> Bool {
            let start = center(i)
            let left = Point(raw[i+4], raw[i+5]), right = Point(raw[i+8], raw[i+9])
            let tip = (left + right) * 0.5, delta = tip - start
            let width = hypot(left.x - right.x, left.y - right.y), length = hypot(delta.x, delta.y)
            guard width > 0.0001, length > 0.0001 else { return false }
            // A single section can cross several shore edges. The last
            // contact must receive the entire remaining centreline.
            var best: (edge: Int, t: Float, p: Point, n: Point, water: Int)?
            index.forEachInBox(minX: Double(min(start.x, tip.x)) - 0.001, minY: Double(min(start.y, tip.y)) - 0.001,
                               maxX: Double(max(start.x, tip.x)) + 0.001, maxY: Double(max(start.y, tip.y)) + 0.001) { i in
                let e = coast[i], a = Point(e.x1, e.y1), line = Point(e.x2, e.y2) - a
                let size = hypot(line.x, line.y)
                guard size > 0.001 else { return }
                let water = map.isLand(Int(e.a)) ? Int(e.b) : Int(e.a)
                let sea = Point(map.sites[water*2], map.sites[water*2+1])
                let tangent = line / size
                var n = normal(tangent)
                if dot(n, sea - a) < 0 { n = -n }
                let d0 = dot(start - a, n), d1 = dot(tip - a, n)
                // The two banks are rounded separately in world.bin. Permit
                // a rounding error in the centre only if the cap hits the edge.
                guard d0 < 0, d1 > d0, d1 >= -0.0002 else { return }
                let t = min(1, -d0 / (d1 - d0))
                var contact = start + delta * t
                if d1 < 0 {
                    let l = dot(left - a, n), r = dot(right - a, n)
                    guard max(l, r) >= 0, l != r else { return }
                    contact = left + (right - left) * (l / (l - r))
                }
                let u = dot(contact - a, tangent)
                guard u > 0, u < size else { return }
                if let old = best, t < old.t || (t == old.t && i >= old.edge) { return }
                best = (i, t, a + tangent * u, n, water)
            }
            guard let hit = best else { return false }
            if used[hit.edge]?.contains(where: { dot($0 - hit.p, $0 - hit.p) < 0.25 }) == true { return true }
            // The last section can project past the coast. Follow the
            // incoming jet into the sea, subject to the same cell clearance.
            let cap = (Point(raw[last+4], raw[last+5]) + Point(raw[last+8], raw[last+9])) * 0.5
            var tail = [Point]()
            if i < last {
                for j in stride(from: i + 12, through: last, by: 12) { tail.append(center(j)) }
                tail.append(cap)
            }
            let extensionLength = min(1.2,max(0,dot(cap-hit.p,hit.n)))
            let span = min(4.8,0.75 + width*1.9 + extensionLength*0.5)
            let (reach,opening) = clearance(map,cell:hit.water,origin:hit.p,inward:hit.n,
                                            limit:span,halfWidth:width*0.62,tail:tail)
            guard reach > 0.18 else { return true }
            used[hit.edge, default: []].append(hit.p)
            let lean = dot(delta / length, normal(hit.n))
            result.tips.insert(cap)
            result.outlets.append(Outlet(origin: hit.p, inward: hit.n, reach: reach, lean: lean, opening: opening))
            return true
        }

        var shore = false, previousLeft = Point.zero, previousRight = Point.zero
        var firstSection: Int?, lastSection: Int?
        func finish() {
            if !shore, let first = firstSection, let last = lastSection {
                // A smoothed delta can cross the shore before its last
                // section. Search at most one ten-sample source span.
                for slot in stride(from: last, through: max(first, last - 9 * 12), by: -12) {
                    if outlet(slot, through: last) { break }
                }
            }
            firstSection = nil
            lastSection = nil
            shore = false
        }
        for slot in 0..<(raw.count / 12) {
            let i = slot * 12
            func point(_ k: Int) -> Point { Point(raw[i+k], raw[i+k+1]) }
            let a = point(0), b = point(2), c = point(4), d = point(6), e = point(8), f = point(10)
            if a.x < -90_000 && a == b && a == c && a == d && a == e && a == f {
                finish()
                shore = true
                continue
            }
            // A lake interior repeats [A,B,C] twice instead of sharing a diagonal.
            guard b == d, c == f, valid(a), valid(b), valid(c), valid(e) else { finish(); continue }
            if lastSection != nil && (a != previousLeft || b != previousRight) { finish() }
            if a + b != c + e {
                guard abs(dot(normal(c - b), a - b)) > 1e-8 || abs(dot(normal(c - b), e - b)) > 1e-8 else {
                    finish()
                    continue
                }
                if firstSection == nil { firstSection = i }
                lastSection = i
            }
            previousLeft = c
            previousRight = e
        }
        finish()
        return result
    }

    /// Fit the whole fan, not just its centre, into the inward half-planes
    /// of the receiving Voronoi cell. Leave space in narrow bays and straits.
    private static func clearance(_ map: WorldMap, cell: Int, origin: Point, inward: Point,
                                  limit: Float, halfWidth: Float, tail: [Point]) -> (reach: Float, opening: Float) {
        let first = Int(map.offsets[cell]), end = Int(map.offsets[cell + 1])
        guard end - first >= 3, end <= map.vertices.count / 2 else { return (0,0) }
        let site = Point(map.sites[cell*2], map.sites[cell*2+1])
        func vertex(_ i: Int) -> Point { Point(map.vertices[i*2], map.vertices[i*2+1]) }
        var reach = limit, opening = halfWidth, a = vertex(end - 1)
        for i in first..<end {
            let b = vertex(i), edge = b - a
            let len = hypot(edge.x, edge.y)
            guard len.isFinite, len > 0 else { return (0,0) }
            var n = normal(edge / len)
            if dot(site - a, n) < 0 { n = -n }
            let margin = dot(origin - a, n)
            guard margin >= -0.001 else { return (0,0) }
            // Convex receiving cell: testing every remaining endpoint
            // also excludes crossing a narrow spit and returning offshore.
            for point in tail where dot(point - a, n) < -0.0002 { return (0,0) }
            // Intersect the opening with the same water half-planes as
            // the outer fan. Its base may not cross either end of an inlet.
            let across = abs(dot(normal(inward),n))
            if across > 0.0001 { opening = min(opening,0.77*max(0,margin)/across) }
            let closing = across - dot(inward, n)
            if closing > 0 { reach = min(reach, 0.77 * margin / closing) }
            a = b
        }
        return (reach,opening)
    }

    private static func paint(_ mesh: inout ColoredMesh, origin: Point, inward: Point, reach: Float,
                              lean: Float, opening: Float) {
        let axis = normal(inward)
        let spread = min(1, reach / 4.2)
        let throat = min(0.38,opening/reach)
        let drift = lean * 0.74 + inward.x * 0.16 + inward.y * 0.10
        let lee: Float = drift < 0 ? -1 : 1
        // The wash spreads first. The two banks of silt appear farther out,
        // at different distances, then curl back into the fading current.
        for layer in 0...2 {
            let wash = layer == 0, long = layer == 1
            let side: Float = long ? lee : -lee
            // Keep a subpixel inset even at a wide mouth, while leaving the
            // first cross-section strictly inside the receiving cell.
            let start: Float = wash ? min(0.004,0.001/reach) : (long ? 0.11 + 0.07 * spread : 0.28 + 0.12 * abs(drift))
            let end: Float = wash ? 1 : (long ? 0.79 + 0.18 * spread : 0.73 - 0.15 * abs(drift))
            let tint = RGB(hex: wash ? 0x418D8E : (long ? 0xDFE2B6 : 0xC3D4B7))
            var previous = Point.zero, radius = Point.zero, alpha: Float = 0
            for i in 0...5 {
                let u = Float(i) * 0.2, t = start + (end - start) * (wash ? u*(0.62+0.38*u) : u)
                let arch = 4 * u * (1 - u)
                let flow = drift * t * (0.58 - 0.44*t)
                let turn = long ? t * (0.46 - 0.30 * u) + 0.085 * arch : 0.16 + 0.075 * arch
                let bar = side * min(t * 0.57, turn * (0.78 + 0.28 * spread))
                let offset = wash ? flow : flow + bar
                // Blend between the safe mouth and the two tested outer
                // corners. Every intermediate cross-section lies in water.
                let room = 0.98*t + (wash ? throat*(1-t) : 0)
                let width: Float = wash ? 0.38 + 0.16*arch : (long ? 0.18 : 0.14)*(0.54+0.46*arch)
                let r = axis * (reach * min(width,max(0,room-abs(offset))))
                let center = origin + (inward * t + axis * offset) * reach
                let strength: Float = wash ? 0.44*(1-u*u)*(0.80+0.20*arch) : (long ? 0.36 : 0.24)*arch
                if i > 0 {
                    mesh.slope(previous, center, center - r, previous - radius, tint, alpha, strength)
                    mesh.slope(previous, center, center + r, previous + radius, tint, alpha, strength)
                }
                previous = center
                radius = r
                alpha = strength
            }
        }
    }
}
