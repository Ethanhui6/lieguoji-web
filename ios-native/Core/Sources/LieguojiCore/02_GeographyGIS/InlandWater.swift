import Foundation

/// Display-only classification of the water cells drawn under the land mesh.
/// Rivers and vector lake fills are separate geometry. Neither these flags nor
/// the sea texture are evidence that a ship can enter or leave a body of water.
public enum InlandWater {
    /// A byte per texel, one inside an enclosed basin and zero elsewhere.
    /// Empty means there is no usable lake overlay. Cache with the coast mask.
    public static func mask(_ map: WorldMap) -> [UInt8] {
        mask(map, cells: displayLakeCells(map))
    }

    static func mask(_ map: WorldMap, cells: [Int]) -> [UInt8] {
        let w = map.seaWidth, h = map.seaHeight
        guard w > 0, h > 0, map.seaRGBA.count / 4 / h == w, map.seaRGBA.count == w * h * 4 else { return [] }
        guard !cells.isEmpty else { return [] }

        // Only scan the lake polygons. Connectivity was determined before
        // rasterization, so even a strait narrower than a texel stays open.
        let dx = map.width / Float(w), dy = map.height / Float(h)
        guard dx > 0, dy > 0 else { return [] }
        var output = [UInt8](repeating: 0, count: w * h)
        var cuts = [Float]()
        func firstPixel(_ value: Float, step: Float, limit: Int) -> Int {
            Int(max(0, min(Float(limit), ceil(value / step - 0.5))))
        }
        for cell in cells {
            let start = Int(map.offsets[cell]), end = Int(map.offsets[cell + 1])
            var low = map.height, high: Float = 0
            for i in start..<end {
                let y = map.vertices[2 * i + 1]
                low = min(low, y)
                high = max(high, y)
            }
            let first = firstPixel(low, step: dy, limit: h)
            let past = firstPixel(high, step: dy, limit: h)
            for row in first..<past {
                let y = (Float(row) + 0.5) * dy
                cuts.removeAll(keepingCapacity: true)
                var j = end - 1
                for i in start..<end {
                    let yi = map.vertices[i * 2 + 1], yj = map.vertices[j * 2 + 1]
                    // Same half-open edge convention as CellPicker, including vertices.
                    if (yi > y) != (yj > y) {
                        let xi = map.vertices[i * 2], xj = map.vertices[j * 2]
                        cuts.append((xj - xi) * (y - yi) / (yj - yi) + xi)
                    }
                    j = i
                }
                guard cuts.count.isMultiple(of: 2) else { continue }
                cuts.sort()
                for i in stride(from: 0, to: cuts.count, by: 2) {
                    let left = firstPixel(cuts[i], step: dx, limit: w)
                    let right = firstPixel(cuts[i + 1], step: dx, limit: w)
                    for x in left..<right { output[row * w + x] = 1 }
                }
            }
        }
        return output
    }

    /// Topological basins used by LakeBarrier. Always independent of installed
    /// art and projections so replay and travel keep the original geometry.
    public static func lakeCells(_ map: WorldMap) -> [Int] {
        closedCells(map, displayCoast: nil)
    }

    /// A strait narrower than the mesh can leave an entire sea enclosed.
    /// Only apply atlas evidence to the display of a saved regional projection.
    public static func displayLakeCells(
        _ map: WorldMap, atlas: URL? = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil)
    ) -> [Int] {
        guard let region = map.meta.regionalMapRegion, let atlas,
              map.sites.count == map.cellCount * 2,
              let coast = RegionalCoastline.map(for: region, atlas: atlas) else { return lakeCells(map) }
        return closedCells(map, displayCoast: coast)
    }

    /// Edge-sharing water cells belong to one basin. Vertex contact alone is
    /// not a channel. Incomplete coast data must not manufacture a closed lake.
    private static func closedCells(_ map: WorldMap, displayCoast: RegionalCoastline?) -> [Int] {
        let n = map.cellCount
        guard n > 0, map.width.isFinite, map.width > 0, map.height.isFinite, map.height > 0,
              map.offsets.count == n + 1, !map.edges.isEmpty else { return [] }
        var parent = [Int](repeating: -1, count: n)
        var degree = [Int](repeating: 0, count: n)
        func root(_ cell: Int) -> Int {
            var p = cell
            while parent[p] >= 0 { p = parent[p] }
            return p
        }
        for e in map.edges {
            let a = Int(e.a), b = Int(e.b)
            guard a >= 0, b >= 0, a < n, b < n, a != b,
                  e.x1.isFinite, e.y1.isFinite, e.x2.isFinite, e.y2.isFinite,
                  e.x1 != e.x2 || e.y1 != e.y2 else { continue }
            degree[a] += 1
            degree[b] += 1
            guard !map.isLand(a), !map.isLand(b) else { continue }
            var p = root(a), q = root(b)
            guard p != q else { continue }
            if parent[p] > parent[q] { swap(&p, &q) }
            parent[p] += parent[q]
            parent[q] = p
        }

        var exterior = [Bool](repeating: false, count: n)
        for c in 0..<n where !map.isLand(c) {
            let p = root(c)
            if exterior[p] { continue }
            let start = Int(map.offsets[c]), end = Int(map.offsets[c + 1])
            guard end <= map.vertices.count / 2, end - start >= 3, degree[c] == end - start else {
                exterior[p] = true
                continue
            }
            for i in start..<end {
                let x = map.vertices[2 * i], y = map.vertices[2 * i + 1]
                if !(x > 0 && y > 0 && x < map.width && y < map.height) {
                    exterior[p] = true
                    break
                }
            }
        }
        if let coast = displayCoast {
            // A narrow coastal spit can disappear from the mesh and join a
            // lagoon to a sea (e.g. the Baltic). Preserve each verified lake
            // site. A land or missing sample vetoes changes to the whole basin.
            var uncertain = [Bool](repeating: false, count: n)
            var marine = [Bool](repeating: false, count: n)
            for c in 0..<n where !map.isLand(c) {
                let p = root(c)
                guard !exterior[p], !uncertain[p] else { continue }
                let ll = coast.projection.coordinates(x: Double(map.sites[2*c]), y: Double(map.sites[2*c+1]),
                                                      width: Double(map.width), height: Double(map.height))
                switch ll.flatMap({ coast.surface(lon: $0.lon, lat: $0.lat) }) {
                case .sea: marine[c] = true
                case .lake: break
                case .land, nil: uncertain[p] = true
                }
            }
            return (0..<n).filter { c in
                guard !map.isLand(c) else { return false }
                let p = root(c)
                return !exterior[p] && (uncertain[p] || !marine[c])
            }
        }
        return (0..<n).filter { !map.isLand($0) && !exterior[root($0)] }
    }
}

/// Immutable collision surface in unscaled world coordinates. Rendering, ship
/// access and bridge permissions are independent of the lake geometry.
struct LakeBarrier: Sendable {
    private typealias Point = SIMD2<Float>
    private typealias D = SIMD2<Double>
    private struct Triangle: Sendable {
        let a, b, c: Point

        init?(_ a: Point, _ b: Point, _ c: Point, extent: Point) {
            for p in [a, b, c] {
                guard p.x >= 0, p.x <= extent.x, p.y >= 0, p.y <= extent.y else { return nil }
            }
            let area = LakeBarrier.cross(D(b) - D(a), D(c) - D(a))
            guard area != 0 else { return nil }
            self.a = a
            self.b = area > 0 ? b : c
            self.c = area > 0 ? c : b
        }
    }

    // A flat bounds tree needs one reference per face, even for a long
    // shoreline. Reorder references only, to keep the saved bytes stable.
    private struct Node: Sendable {
        let lo, hi: Point
        let range: Range<Int>
        var past: Int
    }
    private let extent: Point
    private let faces: [Triangle]
    private let order: [Int]
    private let nodes: [Node]
    var isEmpty: Bool { faces.isEmpty }

    init(_ map: WorldMap, rivers: [Float]? = nil) {
        let extent = Point(map.width, map.height)
        var faces = [Triangle]()
        if map.width.isFinite, map.height.isFinite {
            // Each enclosed Voronoi face is convex. Using the actual faces
            // rather than a lake hull preserves islands and narrow dry necks.
            func vertex(_ i: Int) -> Point { Point(map.vertices[2*i], map.vertices[2*i+1]) }
            for cell in InlandWater.lakeCells(map) {
                let start = Int(map.offsets[cell]), end = Int(map.offsets[cell+1])
                for i in (start+1)..<(end-1) {
                    if let t = Triangle(vertex(start), vertex(i), vertex(i+1), extent: extent) {
                        faces.append(t)
                    }
                }
            }
            // Both historical and generated lakes use paired identical
            // triangles. River strips, feathered edges and restart sentinels
            // have no collision area here.
            let mesh = rivers ?? map.rivers
            for k in 0..<(mesh.count / 12) {
                let i = k * 12
                guard mesh[i] >= 0, mesh[i..<(i+6)].elementsEqual(mesh[(i+6)..<(i+12)]) else { continue }
                if let t = Triangle(Point(mesh[i],mesh[i+1]), Point(mesh[i+2],mesh[i+3]),
                                    Point(mesh[i+4],mesh[i+5]), extent: extent) {
                    faces.append(t)
                }
            }
        }
        self.init(faces, extent: extent)
    }

    /// lakeBarrierV1: little-endian count, width, height, then six Float32
    /// coordinates per triangle. The server needs neither world.bin nor a GPU.
    var encoded: String? {
        guard !faces.isEmpty else { return nil }
        var words = [UInt32]()
        words.reserveCapacity(3 + faces.count * 6)
        words.append(UInt32(faces.count).littleEndian)
        func put(_ p: Point) {
            words.append(p.x.bitPattern.littleEndian)
            words.append(p.y.bitPattern.littleEndian)
        }
        put(extent)
        for t in faces { put(t.a); put(t.b); put(t.c) }
        return words.withUnsafeBytes { Data($0).base64EncodedString() }
    }

    init(encoded: String) throws {
        guard let bytes = Data(base64Encoded: encoded), bytes.count >= 36 else {
            throw TravelGraph.LoadError.format
        }
        var reader = ByteReader(bytes)
        let count = Int(try reader.u32())
        let extent = Point(try reader.f32(), try reader.f32())
        guard count * 24 == reader.remaining,
              extent.x.isFinite, extent.y.isFinite, extent.x > 0, extent.y > 0 else {
            throw TravelGraph.LoadError.format
        }
        let mesh = try reader.f32s(count * 6)
        var faces = [Triangle]()
        faces.reserveCapacity(count)
        for i in stride(from: 0, to: mesh.count, by: 6) {
            guard let t = Triangle(Point(mesh[i],mesh[i+1]), Point(mesh[i+2],mesh[i+3]),
                                   Point(mesh[i+4],mesh[i+5]), extent: extent) else {
                throw TravelGraph.LoadError.format
            }
            faces.append(t)
        }
        self.init(faces, extent: extent)
    }

    private init(_ faces: [Triangle], extent: Point) {
        var order = Array(faces.indices)
        var tree = [Node]()
        func build(_ range: Range<Int>, depth: Int) {
            var lo = faces[order[range.lowerBound]].a, hi = lo
            for k in range {
                let t = faces[order[k]]
                for j in 0..<2 {
                    lo[j] = min(lo[j],t.a[j],t.b[j],t.c[j])
                    hi[j] = max(hi[j],t.a[j],t.b[j],t.c[j])
                }
            }
            let index = tree.count
            tree.append(Node(lo: lo, hi: hi, range: range, past: index + 1))
            guard range.count > 8 else { return }
            let axis = hi.x - lo.x >= hi.y - lo.y ? 0 : 1
            let split = 1.5 * (Double(hi[axis]) + Double(lo[axis]))
            var mid = range.lowerBound
            if depth < 32 {
                for k in range {
                    let t = faces[order[k]]
                    if Double(t.a[axis]) + Double(t.b[axis]) + Double(t.c[axis]) < split {
                        order.swapAt(mid, k)
                        mid += 1
                    }
                }
            }
            if mid == range.lowerBound || mid == range.upperBound { mid = range.lowerBound + range.count / 2 }
            build(range.lowerBound..<mid, depth: depth + 1)
            build(mid..<range.upperBound, depth: depth + 1)
            tree[index].past = tree.count
        }
        if !faces.isEmpty { build(faces.indices, depth: 0) }
        self.extent = extent
        self.faces = faces
        self.order = order
        self.nodes = tree
    }

    @inline(__always) private static func cross(_ a: D, _ b: D) -> Double { a.x * b.y - a.y * b.x }

    private func intersects(_ lo: D, _ hi: D, test: (Triangle) -> Bool) -> Bool {
        var index = 0
        while index < nodes.count {
            let node = nodes[index]
            if Double(node.lo.x) > hi.x || Double(node.hi.x) < lo.x ||
                Double(node.lo.y) > hi.y || Double(node.hi.y) < lo.y {
                index = node.past
                continue
            }
            index += 1
            if index == node.past {
                for k in node.range where test(faces[order[k]]) { return true }
            }
        }
        return false
    }

    /// Placement uses closed faces. A seat exactly on the waterline is unsafe.
    func contains(_ p: TravelPoint) -> Bool {
        let point = D(p.x, p.y)
        return intersects(point, point) { t in
            let a = D(t.a), b = D(t.b), c = D(t.c)
            return Self.cross(b-a, point-a) >= 0 && Self.cross(c-b, point-b) >= 0 &&
                   Self.cross(a-c, point-c) >= 0
        }
    }

    /// Follow a saved march backwards. The first dry interval can be a
    /// narrow strip between two lakes, so a binary search over the whole
    /// segment, or a fixed step, could put the army on the wrong bank.
    func firstDryFraction(from a: TravelPoint, toward b: TravelPoint) -> Double? {
        let p = D(a.x, a.y), q = D(b.x, b.y), delta = q - p
        let length = max(abs(delta.x), abs(delta.y))
        guard length.isFinite, length > 1e-9 else { return nil }
        var cuts = [1.0]
        func edge(_ x: Point, _ y: Point) {
            let direction = D(y) - D(x)
            let divisor = Self.cross(direction, delta)
            guard divisor != 0 else { return }
            let t = Self.cross(direction, D(x) - p) / divisor
            if t > 0 && t < 1 { cuts.append(t) }
        }
        _ = intersects(D(min(p.x,q.x),min(p.y,q.y)), D(max(p.x,q.x),max(p.y,q.y))) { face in
            edge(face.a, face.b); edge(face.b, face.c); edge(face.c, face.a)
            return false
        }
        cuts.sort()
        var lower = 0.0
        for upper in cuts where upper > lower {
            let half = (upper - lower) * 0.5
            let mid = p + delta * (lower + half)
            if half * length > 1e-9, !contains(TravelPoint(x: mid.x, y: mid.y)) {
                // Stay just inside the bank, not exactly on its closed edge.
                return lower + min(half, 1e-5 / length)
            }
            lower = upper
        }
        return nil
    }

    /// Both ends move linearly over one motion step. A segment can enter
    /// or leave a triangle only at an endpoint/edge or line/vertex event.
    /// Inspect the resulting intervals, including dry gaps much shorter
    /// than one frame. Only called for an already obstructed close pair.
    func firstClearFraction(from a: TravelPoint, _ b: TravelPoint,
                            to c: TravelPoint, _ d: TravelPoint) -> Double? {
        let p = D(a.x, a.y), q = D(b.x, b.y), r = D(c.x, c.y), s = D(d.x, d.y)
        let u = r - p, v = s - q, line = q - p, change = v - u
        let lo = D(min(p.x,q.x,r.x,s.x), min(p.y,q.y,r.y,s.y))
        let hi = D(max(p.x,q.x,r.x,s.x), max(p.y,q.y,r.y,s.y))
        let quadratic = -Self.cross(change, u)
        var events = [1.0]
        func append(_ t: Double) {
            if t > 0 && t < 1 { events.append(t) }
        }
        func vertex(_ corner: D) {
            // cross(line + t * change, corner - p - t * u) == 0
            let offset = corner - p
            let linear = Self.cross(change, offset) - Self.cross(line, u)
            let constant = Self.cross(line, offset)
            if quadratic == 0 {
                if linear != 0 { append(-constant / linear) }
                return
            }
            let disc = linear * linear - 4 * quadratic * constant
            guard disc >= 0 else { return }
            let root = disc.squareRoot()
            let z = -0.5 * (linear + (linear < 0 ? -root : root))
            if z != 0 {
                append(z / quadratic)
                append(constant / z)
            }
        }
        func edge(_ x: D, _ y: D) {
            let segment = y - x
            let left = Self.cross(segment, u), right = Self.cross(segment, v)
            if left != 0 { append(Self.cross(segment, x - p) / left) }
            if right != 0 { append(Self.cross(segment, x - q) / right) }
        }
        _ = intersects(lo, hi) { face in
            let x = D(face.a), y = D(face.b), z = D(face.c)
            vertex(x); vertex(y); vertex(z)
            edge(x, y); edge(y, z); edge(z, x)
            return false
        }
        func blocked(_ t: Double) -> Bool {
            let x = p + u * t, y = q + v * t
            return blocks(TravelPoint(x: x.x, y: x.y), TravelPoint(x: y.x, y: y.y))
        }
        events.sort()
        var start = 0.0
        for end in events where end > start {
            let middle = (start + end) * 0.5
            if !blocked(middle) {
                if start > 0 && !blocked(start) { return start }
                // Roundoff can leave the computed corner just inside water.
                var lower = start, upper = middle
                for _ in 0..<32 {
                    let t = (lower + upper) * 0.5
                    if blocked(t) { lower = t } else { upper = t }
                }
                return upper
            }
            start = end
        }
        return blocked(1) ? nil : 1
    }

    /// Reject only positive-length crossings of the union's interior.
    /// One bank is walkable, but following a seam with water on both sides
    /// is not. A seam may be subdivided differently on its two sides.
    func blocks(_ a: TravelPoint, _ b: TravelPoint) -> Bool {
        let p = D(a.x,a.y), q = D(b.x,b.y), delta = q-p
        let length = max(abs(delta.x),abs(delta.y))
        let eps = 1e-9 // map units, independent of zoom and segment length
        guard length > eps else { return false }
        let tolerance = eps / length
        let lo = D(min(p.x,q.x)-eps,min(p.y,q.y)-eps), hi = D(max(p.x,q.x)+eps,max(p.y,q.y)+eps)
        var edges = [(lower: Double, upper: Double, left: Bool)]()
        return intersects(lo,hi) { t in
            var lower = 0.0, upper = 1.0, left: Bool?
            func clip(_ start: Point, _ end: Point) -> Bool {
                let origin = D(start), edge = D(end)-origin
                let threshold = eps * max(abs(edge.x),abs(edge.y))
                var u = Self.cross(edge, p-origin), v = Self.cross(edge, q-origin)
                if abs(u) <= threshold { u = 0 }
                if abs(v) <= threshold { v = 0 }
                if u == 0 && v == 0 {
                    left = edge.x*delta.x + edge.y*delta.y > 0
                } else if u < 0 {
                    guard v > 0 else { return false }
                    lower = max(lower, u/(u-v))
                } else if v < 0 {
                    guard u > 0 else { return false }
                    upper = min(upper, u/(u-v))
                }
                return upper-lower > tolerance
            }
            guard clip(t.a,t.b), clip(t.b,t.c), clip(t.c,t.a) else { return false }
            guard let left else { return true }
            for e in edges where e.left != left {
                if min(upper,e.upper) - max(lower,e.lower) > tolerance { return true }
            }
            edges.append((lower,upper,left))
            return false
        }
    }
}
