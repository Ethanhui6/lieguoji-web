import Foundation

/// Built with the settlement layout, never during camera movement. The source is the
/// saved water footprint, excluding the extra feathering drawn by the river shader.
struct RiverBankIndex: Sendable {
    private typealias Point = SIMD2<Float>
    private struct Triangle: Sendable {
        let a: Point, b: Point, c: Point

        func closest(_ p: Point) -> Point {
            let ab = b - a, bc = c - b, ca = a - c
            let s = cross(ab, p - a), t = cross(bc, p - b), u = cross(ca, p - c)
            if (s >= 0 && t >= 0 && u >= 0) || (s <= 0 && t <= 0 && u <= 0) { return p }
            func project(_ base: Point, _ edge: Point) -> Point {
                let d = p - base
                let f = (edge.x * d.x + edge.y * d.y) / square(edge)
                return base + edge * min(1, max(0, f))
            }
            let x = project(a, ab), y = project(b, bc), z = project(c, ca)
            let q = square(x - p) <= square(y - p) ? x : y
            return square(q - p) <= square(z - p) ? q : z
        }
    }

    private static func cross(_ a: Point, _ b: Point) -> Float { a.x * b.y - a.y * b.x }
    private static func square(_ v: Point) -> Float { v.x * v.x + v.y * v.y }
    private static func valid(_ p: Point) -> Bool {
        // Outside all supported maps. Also rejects the -99999 shore marker, infinities and NaNs.
        abs(p.x) <= 65_536 && abs(p.y) <= 65_536
    }

    // Coarser bins keep large lake triangles from allocating thousands of fine cells.
    private struct Level: Sendable {
        let span: Float
        var bins = [SIMD2<Int>: [Triangle]]()
        func cell(_ x: Float) -> Int { Int(floor(x / span)) }
    }
    private var levels = [16, 128, 1024, 8192, 65536].map { Level(span: Float($0)) }

    init(_ rivers: [Float]) {
        func add(_ a: Point, _ b: Point, _ c: Point) {
            guard abs(Self.cross(b - a, c - a)) > 1e-9 else { return }
            let x0 = min(a.x, b.x, c.x), x1 = max(a.x, b.x, c.x)
            let y0 = min(a.y, b.y, c.y), y1 = max(a.y, b.y, c.y)
            let extent = max(x1 - x0, y1 - y0)
            var k = 0
            while extent > levels[k].span * 2 { k += 1 }
            let xs = levels[k].cell(x0)...levels[k].cell(x1)
            let ys = levels[k].cell(y0)...levels[k].cell(y1)
            let triangle = Triangle(a: a, b: b, c: c)
            for x in xs {
                for y in ys { levels[k].bins[SIMD2(x, y), default: []].append(triangle) }
            }
        }
        for slot in 0..<(rivers.count / 12) {
            let i = slot * 12
            func p(_ j: Int) -> Point { Point(rivers[i + j], rivers[i + j + 1]) }
            let a = p(0), b = p(2), c = p(4), d = p(6), e = p(8), f = p(10)
            guard Self.valid(a), Self.valid(b), Self.valid(c), Self.valid(e), f == c else { continue }
            // Lake interiors repeat a single triangle. River and shore ribbons share a diagonal.
            if d == a && e == b { add(a, b, c) }
            else if d == b { add(a, b, c); add(d, e, f) }
        }
        levels.removeAll { $0.bins.isEmpty }
    }

    func nearest(to point: SIMD2<Float>, within radius: Float) -> SIMD2<Float>? {
        guard Self.valid(point), radius.isFinite, radius >= 0 else { return nil }
        var best: Point?
        var distance = radius * radius
        func consider(_ list: [Triangle]) -> Bool {
            for triangle in list {
                let q = triangle.closest(point)
                let d = Self.square(q - point)
                guard d <= distance else { continue }
                if d == 0 { return true }
                if d == distance, let prior = best {
                    // Stable choice on an island between equidistant banks, regardless of bin order.
                    if prior.x < q.x || (prior.x == q.x && prior.y <= q.y) { continue }
                }
                distance = d
                best = q
            }
            return false
        }
        for level in levels {
            let r = min(131_072, distance.squareRoot())
            let xs = level.cell(point.x - r)...level.cell(point.x + r)
            let ys = level.cell(point.y - r)...level.cell(point.y + r)
            if xs.count * ys.count > level.bins.count {
                // Bound work for an oversized search radius, including on a tiny or empty map.
                for (key, list) in level.bins where xs.contains(key.x) && ys.contains(key.y) {
                    if consider(list) { return point }
                }
            } else {
                for x in xs {
                    for y in ys {
                        if let list = level.bins[SIMD2(x, y)], consider(list) { return point }
                    }
                }
            }
        }
        return best
    }
}
