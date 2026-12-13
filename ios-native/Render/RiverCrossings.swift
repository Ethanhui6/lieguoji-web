import Foundation

/// Static index of *raw* WorldMap.rivers triangles, in map coordinates.
/// Intervals describe wet ground only. Navigation rights and bridges are caller policy.
struct RiverCrossings: Sendable {
    private typealias Point = SIMD2<Float>
    private typealias D = SIMD2<Double>
    private typealias Span = ClosedRange<Double>
    private struct Triangle: Sendable {
        let a, b, c: Point
        let lake: Bool
        func center(_ axis: Int) -> Double {
            (Double(a[axis]) + Double(b[axis]) + Double(c[axis])) / 3
        }
    }
    private struct Node: Sendable {
        var lo, hi: Point
        let range: Range<Int>
        var end: Int   // First node outside this subtree in depth-first order.
    }
    private let triangles: [Triangle]
    private let nodes: [Node]
    private let validSurface: Bool

    init(_ rivers: [Float]) {
        var data = [Triangle]()
        var intact = rivers.count.isMultiple(of: 6)
        data.reserveCapacity(rivers.count / 6)
        for k in 0..<(rivers.count / 6) {
            let i = k * 6
            let a = Point(rivers[i],rivers[i+1]), b = Point(rivers[i+2],rivers[i+3])
            let c = Point(rivers[i+4],rivers[i+5])
            // Six repetitions of the off-map sentinel start a lake shore. Point
            // queries can skip a broken triangle; a road must fail closed on bad data.
            if a.x < -90_000, a.x.isFinite, a.y.isFinite, a == b, b == c {
                let other = k.isMultiple(of: 2) ? i+6 : i-6
                if other+5 >= rivers.count || a != Point(rivers[other], rivers[other+1]) ||
                   a != Point(rivers[other+2], rivers[other+3]) ||
                   a != Point(rivers[other+4], rivers[other+5]) { intact = false }
                continue
            }
            guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite, c.x.isFinite, c.y.isFinite,
                  min(a.x,b.x,c.x) >= -90_000 else { intact = false; continue }
            // [A,B,C,A,B,C] denotes one lake-interior triangle, not an empty ribbon.
            if !k.isMultiple(of: 2), a == Point(rivers[i-6],rivers[i-5]),
               b == Point(rivers[i-4],rivers[i-3]), c == Point(rivers[i-2],rivers[i-1]) { continue }
            let area = Self.cross(D(b)-D(a),D(c)-D(a))
            guard area != 0 else { continue }
            let lake = k.isMultiple(of: 2) && i+11 < rivers.count &&
                a == Point(rivers[i+6],rivers[i+7]) && b == Point(rivers[i+8],rivers[i+9]) &&
                c == Point(rivers[i+10],rivers[i+11])
            data.append(area > 0 ? Triangle(a:a,b:b,c:c,lake:lake) : Triangle(a:a,b:c,c:b,lake:lake))
        }

        // A flat bounding-volume tree avoids both per-query scratch sets and the
        // explosion of tile references for a single long diagonal / large lake.
        var tree = [Node]()
        func build(_ range: Range<Int>, _ depth: Int) {
            var lo = data[range.lowerBound].a, hi = lo
            for i in range {
                let t = data[i]
                for axis in 0..<2 {
                    lo[axis] = min(lo[axis],t.a[axis],t.b[axis],t.c[axis])
                    hi[axis] = max(hi[axis],t.a[axis],t.b[axis],t.c[axis])
                }
            }
            let index = tree.count
            tree.append(Node(lo:lo,hi:hi,range:range,end:index+1))
            guard range.count > 8 else { return }
            let size = D(hi)-D(lo), axis = size.x >= size.y ? 0 : 1
            let split = (Double(lo[axis])+Double(hi[axis]))*0.5
            var cut = range.lowerBound
            if depth < 32 {
                for i in range where data[i].center(axis) < split {
                    if i != cut { data.swapAt(cut,i) }
                    cut += 1
                }
            }
            if cut == range.lowerBound || cut == range.upperBound {
                cut = range.lowerBound + range.count/2
            }
            build(range.lowerBound..<cut, depth+1)
            build(cut..<range.upperBound, depth+1)
            tree[index].end = tree.count
        }
        if !data.isEmpty { build(data.indices,0) }
        self.nodes = tree
        self.triangles = data
        self.validSurface = intact
    }

    /// Sorted disjoint positive-length intersections, including partial crossings
    /// starting at 0 or ending at 1. A point touch or following a dry bank is not water.
    func spans(from a: SIMD2<Float>, to b: SIMD2<Float>) -> [ClosedRange<Float>] {
        guard a != b, a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { return [] }
        let p = D(a), q = D(b), delta = q-p
        var wet = [Span](), left = [Span](), right = [Span]()
        var index = 0
        while index < nodes.count {
            let node = nodes[index]
            if !Self.overlaps(node,p,delta) { index = node.end; continue }
            index += 1
            guard node.end == index else { continue }
            for i in node.range {
                let t = triangles[i]
                var low = 0.0, high = 1.0, side = 0
                func clip(_ start: Point, _ end: Point) -> Bool {
                    let origin = D(start), edge = D(end)-origin
                    let u = Self.cross(edge,p-origin), v = Self.cross(edge,q-origin)
                    if u == 0 && v == 0 {
                        side = edge.x*delta.x + edge.y*delta.y > 0 ? 1 : -1
                    } else if u < 0 {
                        if v <= 0 { return false }
                        low = max(low,u/(u-v))
                    } else if v < 0 {
                        if u == 0 { return false }
                        high = min(high,u/(u-v))
                    }
                    return low < high
                }
                guard clip(t.a,t.b), clip(t.b,t.c), clip(t.c,t.a) else { continue }
                if side == 0 { wet.append(low...high) }
                else if side > 0 { left.append(low...high) }
                else { right.append(low...high) }
            }
        }
        // Along an edge, positive length alone is insufficient. Only count water
        // shared by triangles on opposite sides, even if one side subdivides the edge.
        if !left.isEmpty && !right.isEmpty {
            let l = Self.union(left), r = Self.union(right)
            var i = 0, j = 0
            while i < l.count && j < r.count {
                let lo = max(l[i].lowerBound,r[j].lowerBound), hi = min(l[i].upperBound,r[j].upperBound)
                if lo < hi { wet.append(lo...hi) }
                if l[i].upperBound < r[j].upperBound { i += 1 } else { j += 1 }
            }
        }
        return Self.union(wet).compactMap {
            let lo = Float($0.lowerBound), hi = Float($0.upperBound)
            return lo < hi ? lo...hi : nil
        }
    }

    /// Project the positive-area intersection of a flat-ended road rectangle
    /// and the raw water surface onto the road's center axis. Nil rejects invalid
    /// geometry or overlap with a tagged lake. Pure tangency is dry.
    func roadway(from a: SIMD2<Float>, to b: SIMD2<Float>, halfWidth: Float) -> [ClosedRange<Float>]? {
        guard validSurface, halfWidth.isFinite, halfWidth > 0, a != b,
              a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { return nil }
        let p = D(a), d = D(b)-p
        let length2 = d.x*d.x + d.y*d.y
        let radius = Double(halfWidth)*length2.squareRoot()
        // In this coordinate frame u is distance along the road times its
        // length, v is signed lateral distance times the same length.
        func local(_ point: Point) -> D {
            let q = D(point)-p
            return D(d.x*q.x + d.y*q.y, Self.cross(d,q))
        }
        var wet = [Span]()
        var index = 0
        while index < nodes.count {
            let node = nodes[index]
            if !Self.overlaps(node,p,d,padding:Double(halfWidth)) { index = node.end; continue }
            index += 1
            guard node.end == index else { continue }
            for i in node.range {
                let t = triangles[i]
                let x = local(t.a), y = local(t.b), z = local(t.c)
                guard min(x.y,y.y,z.y) < radius, max(x.y,y.y,z.y) > -radius,
                      min(x.x,y.x,z.x) < length2, max(x.x,y.x,z.x) > 0 else { continue }
                var lo = length2, hi = 0.0
                // A clipped triangle is convex. Its projected extrema are among
                // vertices inside the strip and intersections with either shoulder.
                func edge(_ s: D, _ e: D) {
                    if abs(s.y) <= radius { lo = min(lo,s.x); hi = max(hi,s.x) }
                    func cut(_ v: Double) {
                        guard (s.y < v && v < e.y) || (e.y < v && v < s.y) else { return }
                        let u = s.x + (e.x-s.x)*((v-s.y)/(e.y-s.y))
                        lo = min(lo,u)
                        hi = max(hi,u)
                    }
                    cut(-radius)
                    cut(radius)
                }
                edge(x,y); edge(y,z); edge(z,x)
                lo = max(0,lo)
                hi = min(length2,hi)
                guard lo < hi else { continue }
                if t.lake { return nil }
                wet.append((lo/length2)...(hi/length2))
            }
        }
        return Self.union(wet).map { Float($0.lowerBound)...Float($0.upperBound) }
    }

    private static func cross(_ a: D, _ b: D) -> Double { a.x*b.y-a.y*b.x }

    private static func overlaps(_ n: Node, _ p: D, _ d: D, padding: Double = 0) -> Bool {
        var lo = 0.0, hi = 1.0
        for k in 0..<2 {
            let l = Double(n.lo[k])-p[k]-padding, r = Double(n.hi[k])-p[k]+padding
            if d[k] == 0 {
                if l > 0 || r < 0 { return false }
            } else {
                let u = l/d[k], v = r/d[k]
                lo = max(lo,min(u,v))
                hi = min(hi,max(u,v))
                if lo >= hi { return false }
            }
        }
        return true
    }

    private static func union(_ ranges: [Span]) -> [Span] {
        guard ranges.count > 1 else { return ranges }
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var result = [Span](), current = sorted[0]
        for next in sorted.dropFirst() {
            // Merge arithmetic roundoff at shared edges, not measurable dry gaps.
            if next.lowerBound <= current.upperBound + 8*Double.ulpOfOne ||
                Float(next.lowerBound) <= Float(current.upperBound) {
                current = current.lowerBound...max(current.upperBound,next.upperBound)
            } else {
                result.append(current)
                current = next
            }
        }
        result.append(current)
        return result
    }
}
