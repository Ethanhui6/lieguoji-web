import Foundation

/// Province partition (settlement25-mesh landFaces / mergeRing, settlement25-regions, settlement25-cuts,
/// settlement47-regions perimeter unions): land is clipped at h = 20 into faces, then merged into the
/// requested number of compact provinces along natural divides; each province picks its city site.
public enum Regions {
    public struct Vertex: Sendable {
        public let id: UInt64
        public let x: Double
        public let y: Double
        /// 惰性兼容字符串键（内部拓扑运算一律使用 `id` / `EdgeID`，零堆分配）。
        public var key: String {
            if (id >> 63) == 0 { return "p\(id)" }
            let a = (id >> 31) & 0xFFFF_FFFF
            let b = id & 0x7FFF_FFFF
            return "e\(a):\(b)"
        }
        @inline(__always) static func pointId(_ index: Int) -> UInt64 { UInt64(bitPattern: Int64(index)) }
        @inline(__always) static func crossingId(_ a: Int, _ b: Int) -> UInt64 {
            (UInt64(1) << 63) | (UInt64(a) << 31) | UInt64(b)
        }
        public init(id: UInt64, x: Double, y: Double) { self.id = id; self.x = x; self.y = y }
        public init(key: String, x: Double, y: Double) {
            if key.hasPrefix("p"), let p = Int(key.dropFirst()) {
                self.id = Self.pointId(p)
            } else if key.hasPrefix("e") {
                let parts = key.dropFirst().split(separator: ":")
                if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]) {
                    self.id = Self.crossingId(min(a, b), max(a, b))
                } else {
                    self.id = 0
                }
            } else {
                self.id = 0
            }
            self.x = x; self.y = y
        }
    }
    struct EdgeID: Hashable, Sendable {
        let lo: UInt64
        let hi: UInt64
        @inline(__always) init(_ a: UInt64, _ b: UInt64) {
            if a <= b { lo = a; hi = b } else { lo = b; hi = a }
        }
    }
    public struct Face: Sendable {
        public var ring: [Vertex]
        public var neighbors: [Int]
        public let height: Double
        public let source: [Int]
        /// v39.0.7：直接携带原三角索引（`offset / 3`），供 `buildTravelDetailed` 零哈希 O(1) 定位，省去 24 万项 `TriKey` 字典构建。
        public let triangleIndex: Int
        public init(ring: [Vertex], neighbors: [Int], height: Double, source: [Int], triangleIndex: Int = -1) {
            self.ring = ring; self.neighbors = neighbors; self.height = height; self.source = source; self.triangleIndex = triangleIndex
        }
    }
    public struct Region: Sendable {
        public let ring: [Vertex]; public let area: Double; public let center: (Double, Double); public let height: Double
        public let members: [Int]; public let neighbors: [Int]
    }

    @inline(__always) static func edgeId(_ a: Vertex, _ b: Vertex) -> EdgeID { EdgeID(a.id, b.id) }
    @inline(__always) static func pointEdgeId(_ a: Int, _ b: Int) -> EdgeID { EdgeID(Vertex.pointId(a), Vertex.pointId(b)) }
    static func edgeKey(_ a: Vertex, _ b: Vertex) -> String { a.key.utf16.lexicographicallyPrecedes(b.key.utf16) ? a.key + "/" + b.key : b.key + "/" + a.key }
    static func polygonArea(_ p: [Vertex]) -> Double {
        var sum = 0.0; for i in p.indices { let a = p[i], b = p[(i + 1) % p.count]; sum = sum + a.x * b.y - b.x * a.y }
        return abs(sum) / 2
    }
    static func middle(_ ring: [Vertex]) -> (Double, Double) {
        var x = 0.0, y = 0.0; for p in ring { x += p.x }; for p in ring { y += p.y }
        return (x / Double(ring.count), y / Double(ring.count))
    }

    /// landFaces: triangles clipped at the h = 20 contour, uniformly oriented, with shared-edge neighbours.
    public static func landFaces(_ d: TerrainDocument, _ elevations: [Int], cancelFlag: CancellationFlag? = nil) -> [Face] {
        var points = [Vertex]()
        points.reserveCapacity(d.points.count)
        for i in d.points.indices {
            points.append(Vertex(id: Vertex.pointId(i), x: Native.fr(d.points[i].0), y: Native.fr(d.points[i].1)))
        }
        var crossings = [UInt64: Vertex]()
        var faces = [Face]()
        faces.reserveCapacity(d.triangles.count / 6)
        @inline(__always)
        func crossing(_ a0: Int, _ b0: Int) -> Vertex {
            let a = min(a0, b0), b = max(a0, b0)
            if elevations[a] == 20 { return points[a] }
            if elevations[b] == 20 { return points[b] }
            let cid = Vertex.crossingId(a, b)
            if let old = crossings[cid] { return old }
            let t = Double(20 - elevations[a]) / Double(elevations[b] - elevations[a])
            let v = Vertex(id: cid, x: points[a].x + t * (points[b].x - points[a].x), y: points[a].y + t * (points[b].y - points[a].y))
            crossings[cid] = v; return v
        }
        var offset = 0
        var ring = [Vertex]()
        ring.reserveCapacity(6)
        var unique = [Vertex]()
        unique.reserveCapacity(6)
        while offset < d.triangles.count {
            if let cf = cancelFlag, ((offset / 3) & 1023) == 0, cf.isCancelled { return [] }
            let triIdx = offset / 3
            let i0 = d.triangles[offset], i1 = d.triangles[offset + 1], i2 = d.triangles[offset + 2]; offset += 3
            let e0 = elevations[i0], e1 = elevations[i1], e2 = elevations[i2]
            if e0 <= 20 && e1 <= 20 && e2 <= 20 { continue }
            ring.removeAll(keepingCapacity: true)
            let in0 = e0 >= 20, in1 = e1 >= 20, in2 = e2 >= 20
            if in0 { ring.append(points[i0]) }
            if in0 != in1 { ring.append(crossing(i0, i1)) }
            if in1 { ring.append(points[i1]) }
            if in1 != in2 { ring.append(crossing(i1, i2)) }
            if in2 { ring.append(points[i2]) }
            if in2 != in0 { ring.append(crossing(i2, i0)) }
            unique.removeAll(keepingCapacity: true)
            for v in ring {
                if let existing = unique.firstIndex(where: { $0.id == v.id }) {
                    unique[existing] = v
                } else {
                    unique.append(v)
                }
            }
            if unique.count < 3 || polygonArea(unique) < 1e-7 { continue }
            var signed = 0.0; for i in unique.indices { let a = unique[i], b = unique[(i + 1) % unique.count]; signed = signed + a.x * b.y - b.x * a.y }
            if signed < 0 { unique.reverse() }
            faces.append(Face(ring: unique, neighbors: [], height: Double(e0 + e1 + e2) / 3, source: [i0, i1, i2], triangleIndex: triIdx))
        }
        var owners = [EdgeID: Int](minimumCapacity: faces.count * 2)
        for i in faces.indices {
            if let cf = cancelFlag, (i & 1023) == 0, cf.isCancelled { return [] }
            let r = faces[i].ring
            let rc = r.count
            for j in 0..<rc {
                let key = edgeId(r[j], r[(j + 1) % rc])
                if let other = owners[key] { faces[other].neighbors.append(i); faces[i].neighbors.append(other) } else { owners[key] = i }
            }
        }
        return faces
    }

    /// 可复用 `mergeRing` 临时哈希缓冲，避免 120K 聚簇合并期间产生 ~50 万次临时字典/数组堆分配。
    struct MergeRingScratch {
        var keys = [EdgeID]()
        var edges = [EdgeID: (Vertex, Vertex)]()
        var outgoing = [UInt64: (Vertex, Vertex)]()
        var seenVerts = Set<UInt64>()
        init() {
            keys.reserveCapacity(64)
            edges.reserveCapacity(64)
            outgoing.reserveCapacity(64)
            seenVerts.reserveCapacity(64)
        }
    }

    /// mergeRing: union along shared edges; nil for holes, point contacts or more than `maxVertices` vertices (200 for 20K parity, 480 for 60K/120K high-res meshes).
    static func mergeRing(_ a: [Vertex], _ b: [Vertex], maxVertices: Int = 200) -> [Vertex]? {
        var scratch = MergeRingScratch()
        return mergeRing(a, b, maxVertices: maxVertices, expectedShared: 0, scratch: &scratch)
    }

    static func mergeRing(_ a: [Vertex], _ b: [Vertex], maxVertices: Int = 200, expectedShared: Int = 0, scratch: inout MergeRingScratch) -> [Vertex]? {
        let na = a.count, nb = b.count
        // v39.1.4 零字典连续公共边快路径：覆盖 95%+ 三角与中小多边形单链合并，与原哈希路径起点与顶点序 100% 逐位一致！
        if expectedShared > 0 && na >= 3 && nb >= 3 && na &* nb <= 512 {
            let s = expectedShared
            let outLen = na + nb - 2 * s
            if outLen < 3 || outLen > maxVertices { return nil }
            var foundA = -1, foundB = -1
            outer: for ia in 0..<na {
                let u = a[ia].id
                let v = a[ia + 1 == na ? 0 : ia + 1].id
                for ib in 0..<nb {
                    if b[ib].id == v && b[ib + 1 == nb ? 0 : ib + 1].id == u {
                        foundA = ia
                        foundB = ib
                        break outer
                    }
                }
            }
            if foundA >= 0 {
                var startA = foundA
                var endB = foundB
                var back = 0
                while back < s {
                    let prevA = startA == 0 ? na - 1 : startA - 1
                    let nextB = endB + 1 == nb ? 0 : endB + 1
                    let nextB2 = nextB + 1 == nb ? 0 : nextB + 1
                    if a[prevA].id == b[nextB2].id && a[startA].id == b[nextB].id {
                        startA = prevA
                        endB = nextB
                        back &+= 1
                    } else {
                        break
                    }
                }
                var runLen = 1
                var curA = startA
                var curB = endB
                while runLen < na && runLen < nb {
                    let nextA = curA + 1 == na ? 0 : curA + 1
                    let nextA2 = nextA + 1 == na ? 0 : nextA + 1
                    let prevB = curB == 0 ? nb - 1 : curB - 1
                    if a[nextA].id == b[curB].id && a[nextA2].id == b[prevB].id {
                        curA = nextA
                        curB = prevB
                        runLen &+= 1
                    } else {
                        break
                    }
                }
                if runLen == s {
                    if na == 3 && nb == 3 && s == 1 {
                        let aRemIdx = (startA + 2) % 3
                        let bRemIdx = (endB + 2) % 3
                        if a[aRemIdx].id == b[bRemIdx].id { return nil }
                        var ring = [Vertex](); ring.reserveCapacity(4)
                        if startA == 0 || startA + 1 >= 3 {
                            ring.append(a[(startA + 1) % 3])
                            ring.append(a[aRemIdx])
                            ring.append(b[(endB + 1) % 3])
                            ring.append(b[bRemIdx])
                        } else {
                            // startA == 1, s == 1, na == 3
                            ring.append(a[0])
                            ring.append(b[(endB + 1) % 3])
                            ring.append(b[bRemIdx])
                            ring.append(a[2])
                        }
                        return ring
                    }
                    let aUnshared = na - s
                    let bUnshared = nb - s
                    scratch.seenVerts.removeAll(keepingCapacity: true)
                    var ring = [Vertex](); ring.reserveCapacity(outLen)
                    if startA == 0 || startA + s >= na {
                        var idx = (startA + s) % na
                        for _ in 0..<aUnshared {
                            let v = a[idx]
                            if !scratch.seenVerts.insert(v.id).inserted { return nil }
                            ring.append(v)
                            idx += 1; if idx == na { idx = 0 }
                        }
                        var bIdx = endB + 1 == nb ? 0 : endB + 1
                        for _ in 0..<bUnshared {
                            let v = b[bIdx]
                            if !scratch.seenVerts.insert(v.id).inserted { return nil }
                            ring.append(v)
                            bIdx += 1; if bIdx == nb { bIdx = 0 }
                        }
                    } else {
                        for i in 0..<startA {
                            let v = a[i]
                            if !scratch.seenVerts.insert(v.id).inserted { return nil }
                            ring.append(v)
                        }
                        var bIdx = endB + 1 == nb ? 0 : endB + 1
                        for _ in 0..<bUnshared {
                            let v = b[bIdx]
                            if !scratch.seenVerts.insert(v.id).inserted { return nil }
                            ring.append(v)
                            bIdx += 1; if bIdx == nb { bIdx = 0 }
                        }
                        for i in (startA + s)..<na {
                            let v = a[i]
                            if !scratch.seenVerts.insert(v.id).inserted { return nil }
                            ring.append(v)
                        }
                    }
                    return ring
                }
            }
        }
        let cap = na + nb
        scratch.keys.removeAll(keepingCapacity: true)
        scratch.edges.removeAll(keepingCapacity: true)
        if scratch.keys.capacity < cap { scratch.keys.reserveCapacity(cap) }
        var shared = 0
        for i in a.indices {
            let from = a[i], to = a[(i + 1) % a.count], key = edgeId(from, to)
            if scratch.edges.removeValue(forKey: key) != nil { shared += 1 } else { scratch.edges[key] = (from, to); scratch.keys.append(key) }
        }
        for i in b.indices {
            let from = b[i], to = b[(i + 1) % b.count], key = edgeId(from, to)
            if scratch.edges.removeValue(forKey: key) != nil { shared += 1 } else { scratch.edges[key] = (from, to); scratch.keys.append(key) }
        }
        let liveCount = scratch.edges.count
        if shared == 0 || liveCount < 3 || liveCount > maxVertices { return nil }
        scratch.outgoing.removeAll(keepingCapacity: true)
        var firstStart: Vertex? = nil
        for k in scratch.keys {
            guard let e = scratch.edges[k] else { continue }
            if firstStart == nil { firstStart = e.0 }
            if scratch.outgoing[e.0.id] != nil { return nil }
            scratch.outgoing[e.0.id] = e
        }
        guard let start = firstStart else { return nil }
        var ring = [Vertex](); ring.reserveCapacity(liveCount)
        var next = start
        var visited = 0
        while visited < liveCount, let e = scratch.outgoing[next.id] {
            ring.append(next)
            next = e.1
            visited &+= 1
            if next.id == start.id { break }
        }
        return visited == liveCount && next.id == start.id ? ring : nil
    }

    struct Border { var length: Double; var resistance: Double; var edges: Int }
    /// A JavaScript Map<number, Border>: insertion order, delete-then-set appends.
    /// v39.0.7：小邻接（≤16，覆盖 99.9% 的 120K 三角与中小聚簇）使用零字典单内联数组，超 16 自动升格为墓碑索引哈希表，
    /// 彻底消除 120K 建图时 ~26 万个独立 Swift Dictionary 堆分配，并严格保持 JS Map 插入序与逐位一致性。
    struct Adjacency {
        private var inlineEntries: [(key: Int, value: Border)] = []
        private var promoted = false
        private var rawKeys: [Int] = []
        private var indexByKey: [Int: Int] = [:]
        private var tombstones = 0
        var values: [Int: Border] = [:]
        var keys: [Int] {
            if !promoted { return inlineEntries.map(\.key) }
            return tombstones == 0 ? rawKeys : rawKeys.filter { $0 >= 0 }
        }
        @inline(__always)
        func forEachKey(_ body: (Int) -> Void) {
            if !promoted {
                for e in inlineEntries { body(e.key) }
                return
            }
            for k in rawKeys where k >= 0 { body(k) }
        }
        @inline(__always)
        subscript(_ k: Int) -> Border? {
            if !promoted {
                for e in inlineEntries where e.key == k { return e.value }
                return nil
            }
            return values[k]
        }
        private mutating func promote() {
            promoted = true
            let n = inlineEntries.count
            rawKeys.reserveCapacity(n + 8)
            indexByKey.reserveCapacity(n + 8)
            values.reserveCapacity(n + 8)
            for (idx, e) in inlineEntries.enumerated() {
                rawKeys.append(e.key)
                indexByKey[e.key] = idx
                values[e.key] = e.value
            }
            inlineEntries.removeAll(keepingCapacity: false)
        }
        mutating func set(_ k: Int, _ v: Border) {
            if !promoted {
                for i in inlineEntries.indices where inlineEntries[i].key == k {
                    inlineEntries[i].value = v
                    return
                }
                if inlineEntries.count < 16 {
                    inlineEntries.append((k, v))
                    return
                }
                promote()
            }
            if values[k] == nil {
                indexByKey[k] = rawKeys.count
                rawKeys.append(k)
            }
            values[k] = v
        }
        mutating func delete(_ k: Int) {
            if !promoted {
                if let idx = inlineEntries.firstIndex(where: { $0.key == k }) {
                    inlineEntries.remove(at: idx)
                }
                return
            }
            guard values.removeValue(forKey: k) != nil else { return }
            if let pos = indexByKey.removeValue(forKey: k) {
                rawKeys[pos] = -1
                tombstones += 1
                if tombstones > 8 && tombstones * 2 >= rawKeys.count {
                    compact()
                }
            }
        }
        private mutating func compact() {
            var w = 0
            for r in 0..<rawKeys.count {
                let k = rawKeys[r]
                if k >= 0 {
                    rawKeys[w] = k
                    indexByKey[k] = w
                    w += 1
                }
            }
            rawKeys.removeLast(rawKeys.count - w)
            tombstones = 0
        }
        mutating func clear() {
            inlineEntries = []; promoted = false
            rawKeys = []; indexByKey = [:]; tombstones = 0; values = [:]
        }
    }
    struct Cluster {
        var ring: [Vertex]
        var area: Double
        var effArea: Double = 0
        var x: Double
        var y: Double
        var height: Double
        var members: [Int]
        var adjacent = Adjacency()
        var revision = 0
        var live = true
        /// v21.0.0（M2-01）行政锚点索引、优先级（3=都城 / 2=战略枢纽 / 1=府州）与历史行政大区哈希
        var anchorIdx: Int = -1
        var anchorPriority: Int = 0
        var adminRegionHash: UInt32 = 0
        /// v39.0.1 真实地级市/省州行政多边形 ID（来自 `admin_atlas_v1.lga1`，0 表示无标注）
        var adminUnitId: UInt16 = 0
    }
    struct Entry { let a: Int, b: Int, ar: Int, br: Int, cost: Double }
    struct Queue {
        var values: [Entry] = []
        func less(_ a: Entry, _ b: Entry) -> Bool { a.cost < b.cost || a.cost == b.cost && (a.a < b.a || a.a == b.a && a.b < b.b) }
        mutating func push(_ e: Entry) {
            values.append(e); var i = values.count - 1
            while i > 0 { let p = (i - 1) >> 1; if !less(e, values[p]) { break }; values[i] = values[p]; i = p }
            values[i] = e
        }
        mutating func pop() -> Entry? {
            guard !values.isEmpty else { return nil }
            let first = values[0], last = values.removeLast()
            if values.isEmpty { return first }
            var i = 0
            while i * 2 + 1 < values.count {
                var child = i * 2 + 1
                if child + 1 < values.count && less(values[child + 1], values[child]) { child += 1 }
                if !less(values[child], last) { break }
                values[i] = values[child]; i = child
            }
            values[i] = last
            return first
        }
    }

    /// App 新世界专用：清理面积极小且孤立的海上礁石/细碎微岛（避免 4 格礁石占掉 80 城名额导致 1% 面积边角小城）。
    /// 不修改原版黄金测试路径（默认不调用）。
    public static func cleanTinyIslets(_ d: TerrainDocument, elevations: [Int], cities: Int) -> [Int] {
        let faces = landFaces(d, elevations)
        guard !faces.isEmpty, cities > 0 else { return elevations }
        var visited = [Bool](repeating: false, count: faces.count)
        var comps = [(members: [Int], area: Double)]()
        var totalArea = 0.0
        for i in faces.indices where !visited[i] {
            var q = [i]; visited[i] = true; var h = 0, area = 0.0
            while h < q.count {
                let u = q[h]; h += 1
                area += polygonArea(faces[u].ring)
                for v in faces[u].neighbors where !visited[v] { visited[v] = true; q.append(v) }
            }
            totalArea += area
            comps.append((q, area))
        }
        guard comps.count > 1, totalArea > 0 else { return elevations }
        let targetArea = totalArea / Double(cities)
        let largestIdx = comps.indices.max(by: { comps[$0].area < comps[$1].area }) ?? 0
        var out = elevations
        var droppedArea = 0.0
        // 按面积从小到大清理微岛，总剔除面积不超过总陆地的 4.5%，确保大中岛屿完整保留。
        for idx in comps.indices.sorted(by: { comps[$0].area < comps[$1].area }) {
            guard idx != largestIdx else { continue }
            let c = comps[idx]
            guard c.area < targetArea * 0.16 && c.members.count < 28 else { continue }
            guard droppedArea + c.area <= totalArea * 0.045 else { break }
            droppedArea += c.area
            for f in c.members {
                for s in faces[f].source where out.indices.contains(s) && out[s] >= 20 { out[s] = 19 }
            }
        }
        return out
    }

    /// settlementRegions47: the established unions (with the cut fallback), and if they stall the
    /// perimeter-aware unions. Nil when the web also fails.
    public static func partition(_ d: TerrainDocument, elevations: [Int], cities: Int, surface known: Climate.Surface? = nil, balanceAreas: Bool = false, cancelFlag: CancellationFlag? = nil) -> (regions: [Region], perimeter: Bool, faces: [Face])? {
        let faces = landFaces(d, elevations, cancelFlag: cancelFlag)
        if cancelFlag?.isCancelled == true || faces.isEmpty { return nil }
        let surface = known ?? Climate.surface(d, elevations: elevations)
        // Only the explicit stall of the established unions falls back to the perimeter unions.
        switch unions(d, elevations, faces, surface, cities, perimeter: false, balanceAreas: balanceAreas, cancelFlag: cancelFlag) {
        case .ok(let r): return (r, false, faces)
        case .failed: return nil
        case .stalled: break
        }
        if cancelFlag?.isCancelled == true { return nil }
        if case .ok(let r) = unions(d, elevations, faces, surface, cities, perimeter: true, balanceAreas: balanceAreas, cancelFlag: cancelFlag) { return (r, true, faces) }
        return nil
    }

    /// 历史国界锁定分州（v6.0.0 真实 GIS 历史剧本专用）：
    /// 按 `ownerMask`（每格所属历史国家序号，-1 为海）将陆地三角面严格锁定在各自历史国界内聚合分州，
    /// 绝不跨国界合并；按 `sqrt(nationArea)` 公平分配各国州郡配额，保证列强与中小国均有精致版图分辨率。
    public static func partitionWithinBorders(
        _ d: TerrainDocument,
        elevations: [Int],
        ownerMask: [Int8],
        cities: Int
    ) -> (regions: [Region], owners: [Int])? {
        guard let res = partitionWithinBordersWithFaces(d, elevations: elevations, ownerMask: ownerMask, cities: cities) else {
            return nil
        }
        return (res.regions, res.owners)
    }

    /// 与 `partitionWithinBorders` 同源，并额外返回 `faces` 供计算每州真实人口/工业密度均值。
    /// v10.0.0：传入 `popDensity` 与 `historicalRegion` 时，启用**非均匀地理密度分州** + 真实大河分界阻力：
    /// 俄罗斯/西伯利亚/青藏/戈壁等低密度广袤区自然合并为疏朗大州，而欧洲核心/日本/华北江南/台湾/香港/新加坡等稠密战略区自然保持精致细分小州！
    public static func partitionWithinBordersWithFaces(
        _ d: TerrainDocument,
        elevations: [Int],
        ownerMask: [Int8],
        cities: Int,
        surface known: Climate.Surface? = nil,
        historicalRegion: HistoricalRegion? = nil,
        popDensity: [UInt8]? = nil,
        authoredAnchors: [AuthoredProvinceTopology.AuthoredProvinceAnchor] = [],
        adminUnitIds: [UInt16]? = nil,
        cancelFlag: CancellationFlag? = nil
    ) -> (regions: [Region], owners: [Int], faces: [Face], anchoredNames: [String?])? {
        let faces = landFaces(d, elevations, cancelFlag: cancelFlag)
        guard !faces.isEmpty, !ownerMask.isEmpty, cancelFlag?.isCancelled != true else { return nil }
        let surface = known ?? Climate.surface(d, elevations: elevations)
        let pointCount = min(elevations.count, ownerMask.count)

        // 1. 为每个陆地三角面按其 3 个源顶点的 ownerMask 多数表决确定所属历史国家（零堆分配 3 槽栈投票；-2 = 无人之地）
        var faceOwner = [Int](repeating: -1, count: faces.count)
        for (fi, f) in faces.enumerated() {
            var k0 = -1, c0 = 0, k1 = -1, c1 = 0, k2 = -1, c2 = 0
            var wastelandVotes = 0
            @inline(__always)
            func addVote(_ o: Int) {
                if o >= 0 {
                    if k0 == o || k0 < 0 { k0 = o; c0 += 1 }
                    else if k1 == o || k1 < 0 { k1 = o; c1 += 1 }
                    else if k2 == o || k2 < 0 { k2 = o; c2 += 1 }
                } else if o == -2 {
                    wastelandVotes += 1
                }
            }
            for v in f.source where v >= 0 && v < pointCount && elevations[v] >= 20 {
                addVote(Int(ownerMask[v]))
            }
            if c0 == 0 && wastelandVotes == 0 {
                for v in f.source where v >= 0 && v < pointCount {
                    addVote(Int(ownerMask[v]))
                }
            }
            if c0 > 0 {
                var bestKey = k0, bestCnt = c0
                @inline(__always)
                func considerVote(_ k: Int, _ c: Int) {
                    guard c > 0 else { return }
                    if c > bestCnt {
                        bestKey = k; bestCnt = c
                    } else if c == bestCnt {
                        let ha = UInt32(truncatingIfNeeded: fi &* 2654435761 ^ (bestKey &* 2246822519))
                        let hb = UInt32(truncatingIfNeeded: fi &* 2654435761 ^ (k &* 2246822519))
                        if hb > ha { bestKey = k }
                    }
                }
                considerVote(k1, c1)
                considerVote(k2, c2)
                faceOwner[fi] = (wastelandVotes > bestCnt) ? -2 : bestKey
            } else if wastelandVotes > 0 {
                faceOwner[fi] = -2
            }
        }

        // 沿陆地邻接面 BFS 填补极少数未命中面（仅填 -1 海岸微缝，严禁侵入 -2 无人之地！）
        var queue = faceOwner.indices.filter { faceOwner[$0] >= 0 || faceOwner[$0] == -2 }
        guard faceOwner.contains(where: { $0 >= 0 }) else { return nil }
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            for nb in faces[cur].neighbors where faceOwner[nb] == -1 {
                faceOwner[nb] = faceOwner[cur]
                queue.append(nb)
            }
        }
        // WAVE2-RETIRE: 历史剧本迁为离线固定 `cellProvince` 后退役此处未命中陆面最近邻索引
        if faceOwner.contains(where: { $0 == -1 }) {
            let ownedCells = (0..<pointCount).filter { elevations[$0] >= 20 && (ownerMask[$0] >= 0 || ownerMask[$0] == -2) }
            let ownedPts = ownedCells.map { d.points[$0] }
            let ownedGrid = UniformGrid2D(points: ownedPts, minX: 0, minY: 0, maxX: max(1.0, d.width), maxY: max(1.0, d.height))
            for fi in faces.indices where faceOwner[fi] == -1 {
                if let cf = cancelFlag, (fi & 1023) == 0, cf.isCancelled { return nil }
                let c = middle(faces[fi].ring)
                if let hit = ownedGrid.nearest(toX: c.0, y: c.1, distanceSq: { oi in
                    let dx = ownedPts[oi].0 - c.0, dy = ownedPts[oi].1 - c.1
                    return dx * dx + dy * dy
                }) {
                    faceOwner[fi] = Int(ownerMask[ownedCells[hit]])
                } else {
                    faceOwner[fi] = 0
                }
            }
        }

        HistoricalBoundarySites.preserveTowns(d, anchors: authoredAnchors, mask: ownerMask, faces: faces, owners: &faceOwner)

        // 预计算各陆面中心与海岸标记（供 Step 2 碎角清理与 Step 3 锚点吸附共用，零重复计算）
        var faceCenters = [(Double, Double)]()
        faceCenters.reserveCapacity(faces.count)
        var isCoastalFace = [Bool](repeating: false, count: faces.count)
        for fi in faces.indices {
            let f = faces[fi]
            faceCenters.append(middle(f.ring))
            if f.neighbors.count < f.ring.count {
                isCoastalFace[fi] = true
            } else {
                for v in f.source where v >= 0 && v < elevations.count && elevations[v] < 20 {
                    isCoastalFace[fi] = true
                    break
                }
            }
        }
        let minDim = max(1.0, min(d.width, d.height))

        // 2. 清理国界折角处与非史实纯内陆碎块（跳过 -2 无人之地，100% 保护一切海岸/海岛飞地如东普鲁士/香港/澳门/台湾/旅大/西西里及所有 Tier≥2 战略锚点块如瑞金/延安）
        do {
            var hardAnchorCoordsByOwner = [Int: [(Double, Double)]]()
            for anc in authoredAnchors where anc.tier.rawValue >= AuthoredProvinceTopology.Tier.strategicHub.rawValue && anc.ownerIndex >= 0 {
                hardAnchorCoordsByOwner[anc.ownerIndex, default: []].append((anc.x, anc.y))
            }
            let anchorProtectDistSq = 1.5 * d.width * d.height / Double(max(1, pointCount))
            let splinterFaceLimit = max(8, Int((Double(d.points.count) / 20_000.0 * 8.0).rounded()))

            for _ in 0..<2 {
                var totalByOwner = [Int: Int]()
                for o in faceOwner where o >= 0 { totalByOwner[o, default: 0] += 1 }
                var visited = [Bool](repeating: false, count: faces.count)
                var compCountsByOwner = [Int: Int]()
                var comps = [(owner: Int, members: [Int])]()
                for fi in faces.indices where !visited[fi] && faceOwner[fi] >= 0 {
                    let own = faceOwner[fi]
                    var q = [fi]; visited[fi] = true; var h = 0
                    while h < q.count {
                        let u = q[h]; h += 1
                        for nb in faces[u].neighbors where !visited[nb] && faceOwner[nb] == own {
                            visited[nb] = true; q.append(nb)
                        }
                    }
                    compCountsByOwner[own, default: 0] += 1
                    comps.append((own, q))
                }
                comps.sort { $0.members.count < $1.members.count }
                var absorbedAny = false
                for comp in comps where comp.members.count <= splinterFaceLimit {
                    guard (compCountsByOwner[comp.owner] ?? 0) > 1,
                          (totalByOwner[comp.owner] ?? 0) > comp.members.count * 5 else { continue }
                    // 若该分块包含本国 Tier≥2 史实都城/战略要城，严禁吞并
                    if let anchors = hardAnchorCoordsByOwner[comp.owner], !anchors.isEmpty {
                        var protectsAnchor = false
                        outer: for fi in comp.members {
                            let fc = faceCenters[fi]
                            for ap in anchors {
                                let dx = fc.0 - ap.0, dy = fc.1 - ap.1
                                if dx * dx + dy * dy <= anchorProtectDistSq {
                                    protectsAnchor = true
                                    break outer
                                }
                            }
                        }
                        if protectsAnchor { continue }
                    }
                    let isTinyCorner = comp.members.count <= 2
                    if !isTinyCorner {
                        // 大于 2 面的分块仅清理纯内陆、不靠海、不临边疆荒地的假飞地碎块
                        var touchesCoastOrWasteland = false
                        for fi in comp.members {
                            if isCoastalFace[fi] { touchesCoastOrWasteland = true; break }
                            for nb in faces[fi].neighbors where faceOwner[nb] < 0 {
                                touchesCoastOrWasteland = true
                                break
                            }
                            if touchesCoastOrWasteland { break }
                        }
                        if touchesCoastOrWasteland { continue }
                    }
                    var foreignVotes = [Int: Int]()
                    for fi in comp.members {
                        for nb in faces[fi].neighbors where faceOwner[nb] != comp.owner && faceOwner[nb] >= 0 {
                            foreignVotes[faceOwner[nb], default: 0] += 1
                        }
                    }
                    if let targetOwner = foreignVotes.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key {
                        for fi in comp.members { faceOwner[fi] = targetOwner }
                        compCountsByOwner[comp.owner, default: 1] -= 1
                        totalByOwner[comp.owner, default: 0] -= comp.members.count
                        totalByOwner[targetOwner, default: 0] += comp.members.count
                        absorbedAny = true
                    }
                }
                if !absorbedAny { break }
            }
        }

        // Chen (260 BCE): the verified Chu seat is a point on a disputed
        // boundary. Preserve only its containing face when its own land vertex
        // agrees with the official capital. Leave all adjacent votes intact.
        if let field = RegionalPlayfield.current, field.scenarioID == "zhanguo_260bce",
           let seat = authoredAnchors.first(where: { $0.tier == .capital && $0.name == "陈郢" }),
           let site = field.capitalCells[seat.ownerIndex], ownerMask.indices.contains(site),
           ownerMask[site] == Int8(exactly: seat.ownerIndex), elevations[site] >= 20,
           field.coast.surface(lon: seat.lon, lat: seat.lat) == .land,
           let i = faces.indices.first(where: { i in
               faces[i].source.contains(site) && CreationGeography.contains(
                   faces[i].ring.map { TravelPoint(x: $0.x, y: $0.y) }, TravelPoint(x: seat.x, y: seat.y))
           }), faceOwner[i] >= 0 {
            faceOwner[i] = seat.ownerIndex
        }

        // 3. 统计各国真实面积、地理密度加权有效面积（effArea）、面数与连通分块数（跳过 -2 无人之地）：
        // v10.0.0：低密度广袤荒原（西伯利亚/青藏/戈壁）自动压低密度权重合并为大州，稠密要冲（欧陆核心/日本/中原/台湾/香港/新加坡）自动抬高权重细分出精巧小州！
        var nationArea = [Int: Double]()
        var nationEffArea = [Int: Double]()
        var nationFaceCount = [Int: Int]()
        var nationCompCount = [Int: Int]()
        var faceAreas = [Double](repeating: 0, count: faces.count)
        var faceEffAreas = [Double](repeating: 0, count: faces.count)
        let hasPopDensity = (popDensity?.isEmpty == false)
        for (fi, f) in faces.enumerated() {
            let a = polygonArea(f.ring)
            faceAreas[fi] = a
            let densityWeight: Double
            if hasPopDensity, let popArr = popDensity {
                var sum = 0
                var cnt = 0
                for v in f.source where v >= 0 && v < popArr.count && elevations[v] >= 20 {
                    let pd = Int(popArr[v])
                    if pd > 0 { sum += pd; cnt += 1 }
                }
                let avgPop = cnt > 0 ? Double(sum) / Double(cnt) : 85.0
                let dNorm = max(0.12, avgPop / 100.0)
                densityWeight = max(0.20, min(3.50, pow(dNorm, 1.38)))
            } else {
                densityWeight = 1.0
            }
            let ea = a * densityWeight
            faceEffAreas[fi] = ea
            let o = faceOwner[fi]
            guard o >= 0 else { continue }
            nationArea[o, default: 0] += a
            nationEffArea[o, default: 0] += ea
            nationFaceCount[o, default: 0] += 1
        }
        var faceCompId = [Int](repeating: -1, count: faces.count)
        var compOwner = [Int]()
        // Several clipped faces can share a single pickable island. Count
        // distinct land sites so a fallback hub cannot split off a district
        // with no selectable cell or displace the island's capital.
        let regional = RegionalPlayfield.current != nil
        var siteCapacity = [Int]()
        do {
            var lastComponent = [Int](repeating: -1, count: regional ? elevations.count : 0)
            var visited = [Bool](repeating: false, count: faces.count)
            for fi in faces.indices where !visited[fi] && faceOwner[fi] >= 0 {
                let own = faceOwner[fi]
                let cid = compOwner.count
                compOwner.append(own)
                siteCapacity.append(0)
                var q = [fi]; visited[fi] = true; faceCompId[fi] = cid; var h = 0
                while h < q.count {
                    let u = q[h]; h += 1
                    if regional {
                        for site in faces[u].source where lastComponent.indices.contains(site)
                            && elevations[site] >= 20 && Int(ownerMask[site]) == own && lastComponent[site] != cid {
                            lastComponent[site] = cid
                            siteCapacity[cid] += 1
                        }
                    }
                    for nb in faces[u].neighbors where !visited[nb] && faceOwner[nb] == own {
                        visited[nb] = true; faceCompId[nb] = cid; q.append(nb)
                    }
                }
                nationCompCount[own, default: 0] += 1
            }
        }

        let activeOwners = nationArea.keys.sorted()
        guard !activeOwners.isEmpty else { return nil }
        var targetPerNation = [Int: Int]()
        // v21.0.0（M2-01）+ v39.3.1 按连通分块精准分配硬锚点配额，彻底消除小海岛挤占大陆名城州额导致的硬锚点吞并！
        var faceAnchorIdx = [Int](repeating: -1, count: faces.count)
        var faceAnchorPri = [Int](repeating: 0, count: faces.count)
        var faceRegionHash = [UInt32](repeating: 0, count: faces.count)
        var hardAnchorsByComp = [Int: Int]()
        // WAVE2-RETIRE: 历史剧本迁为离线固定 `cellProvince` 后退役此处锚点网格吸附
        if !authoredAnchors.isEmpty {
            let faceGrid = UniformGrid2D(points: faceCenters, minX: 0, minY: 0, maxX: max(1.0, d.width), maxY: max(1.0, d.height))
            let maxSnapDistSq = pow(minDim * 0.085, 2)
            let maxHubFallbackDistSq = pow(minDim * 0.16, 2)
            let orderedAnchors = authoredAnchors.enumerated().sorted { a, b in
                if a.element.tier.rawValue != b.element.tier.rawValue {
                    return a.element.tier.rawValue > b.element.tier.rawValue
                }
                return a.offset < b.offset
            }
            for (step, pair) in orderedAnchors.enumerated() {
                if let cf = cancelFlag, (step & 255) == 0, cf.isCancelled { return nil }
                let (aIdx, anc) = pair
                let ancOwner = anc.ownerIndex
                if ancOwner >= 0 && (nationFaceCount[ancOwner] ?? 0) == 0 { continue }
                let limit = (anc.tier == .capital && ancOwner >= 0) ? Double.infinity : maxSnapDistSq
                var bestFace = faceGrid.nearest(
                    toX: anc.x,
                    y: anc.y,
                    maxDistSq: limit,
                    filter: { fi in
                        faceOwner[fi] >= 0 && faceAnchorIdx[fi] < 0 && (ancOwner < 0 || faceOwner[fi] == ancOwner)
                    },
                    distanceSq: { fi in
                        let fc = faceCenters[fi]
                        let dx = fc.0 - anc.x, dy = fc.1 - anc.y
                        let distance = dx * dx + dy * dy
                        if anc.tier != .prefecture && distance < 400 {
                            let vertices = faces[fi].ring.map { TravelPoint(x: $0.x, y: $0.y) }
                            if CreationGeography.contains(vertices, TravelPoint(x: anc.x, y: anc.y)) { return 0 }
                        }
                        return distance
                    }
                ) ?? -1
                if bestFace < 0 && anc.tier == .strategicHub && ancOwner >= 0 {
                    bestFace = faceGrid.nearest(
                        toX: anc.x,
                        y: anc.y,
                        maxDistSq: maxHubFallbackDistSq,
                        filter: { fi in
                            faceOwner[fi] == ancOwner && faceAnchorIdx[fi] < 0
                        },
                        distanceSq: { fi in
                            let fc = faceCenters[fi]
                            let dx = fc.0 - anc.x, dy = fc.1 - anc.y
                            return dx * dx + dy * dy
                        }
                    ) ?? -1
                }
                if bestFace >= 0 {
                    let component = faceCompId[bestFace]
                    if regional, component >= 0, anc.tier != .capital,
                       hardAnchorsByComp[component, default: 0] >= siteCapacity[component] { continue }
                    faceAnchorIdx[bestFace] = aIdx
                    faceAnchorPri[bestFace] = anc.tier.rawValue
                    faceRegionHash[bestFace] = anc.adminRegionHash
                    if anc.tier.rawValue >= AuthoredProvinceTopology.Tier.strategicHub.rawValue {
                        let cid = faceCompId[bestFace]
                        if cid >= 0 {
                            hardAnchorsByComp[cid, default: 0] += 1
                        }
                    }
                }
            }
            // 同国多源 BFS 传播历史行政大区标签，促使州郡合并自然沿历史行省/大区走廊收束
            var regQ = [Int]()
            regQ.reserveCapacity(faces.count)
            for fi in faces.indices where faceRegionHash[fi] != 0 { regQ.append(fi) }
            var rHead = 0
            while rHead < regQ.count {
                let u = regQ[rHead]; rHead += 1
                let tag = faceRegionHash[u]
                let own = faceOwner[u]
                for nb in faces[u].neighbors where faceOwner[nb] == own && faceRegionHash[nb] == 0 {
                    faceRegionHash[nb] = tag
                    regQ.append(nb)
                }
            }
        }

        var minReqByOwner = [Int: Int]()
        for cid in compOwner.indices {
            let own = compOwner[cid]
            minReqByOwner[own, default: 0] += max(1, hardAnchorsByComp[cid] ?? 0)
        }
        var minTotal = 0
        for o in activeOwners {
            let minReq = max(1, minReqByOwner[o] ?? (nationCompCount[o] ?? 1))
            let m = min(nationFaceCount[o] ?? 1, minReq)
            targetPerNation[o] = m
            minTotal += m
        }
        // v21.0.0 彻底解除旧版 720/1400/2600 暗截断，与 NativeCreation.maxProvinces (960/2400/4800) 对齐！
        let provCap = d.points.count > 80_000 ? 4800 : (d.points.count > 25_000 ? 2400 : 960)
        let ringVertexCap = d.points.count > 25_000 ? 480 : 200
        let requestedTotal = max(minTotal, min(provCap, cities))
        var sqrtWeights = [Int: Double]()
        var sumSqrt = 0.0
        for o in activeOwners {
            let w = max(1e-6, (nationEffArea[o] ?? nationArea[o] ?? 1.0)).squareRoot()
            sqrtWeights[o] = w
            sumSqrt += w
        }
        let totalActiveFaces = nationFaceCount.values.reduce(0, +)
        let avgFacesPerProv = max(4.0, Double(totalActiveFaces) / Double(max(1, requestedTotal)))
        // v38.9.5：按网格密度同比缩放袖珍飞地阈值（20K=28 保持逐位兼容，60K≈84，120K≈168），防止香港/直布罗陀/澳门等高精下被切碎
        let enclaveFaceLimit = max(28, Int((28.0 * max(1.0, Double(d.points.count) / 20_000.0)).rounded()))
        var nationProvCap = [Int: Int](minimumCapacity: activeOwners.count)
        for o in activeOwners {
            let fc = nationFaceCount[o] ?? 1
            let floorM = targetPerNation[o] ?? 1
            if fc <= enclaveFaceLimit {
                // v38.8.2：袖珍城邦/港口飞地（如 1946 英属香港等）防止因 sqrt 权重与高人口密度被切碎为十余个单三角微州
                let sensible = max(1, Int((Double(fc) / max(5.0, avgFacesPerProv * 0.25)).rounded(.up)))
                nationProvCap[o] = min(fc, max(floorM, min(3, sensible)))
            } else {
                nationProvCap[o] = fc
            }
        }
        var currentTotal = minTotal
        while currentTotal < requestedTotal {
            var bestOwner = -1
            var bestPriority = -Double.infinity
            for o in activeOwners {
                let cur = targetPerNation[o] ?? 1
                let cap = nationProvCap[o] ?? (nationFaceCount[o] ?? 1)
                guard cur < cap else { continue }
                let ideal = Double(requestedTotal) * ((sqrtWeights[o] ?? 1.0) / max(1e-9, sumSqrt))
                let priority = ideal / Double(cur)
                if priority > bestPriority || (priority == bestPriority && o < bestOwner) {
                    bestPriority = priority
                    bestOwner = o
                }
            }
            if bestOwner < 0 { break }
            targetPerNation[bestOwner, default: 1] += 1
            currentTotal += 1
        }

        // 4. 初始化聚簇与全图邻接（保留跨国邻接以准确构建 Region.neighbors，但入队合并严格禁止跨国！）
        var rivers = Set<EdgeID>(minimumCapacity: surface.rivers.segments.count)
        for (a, b) in surface.rivers.segments {
            rivers.insert(pointEdgeId(a, b))
        }
        // WAVE2-RETIRE: 历史剧本迁为离线固定 `cellProvince` 后退役此处大河线段网格阻力
        struct RiverSeg2D { let x1: Double, y1: Double, x2: Double, y2: Double, minX: Double, maxX: Double, minY: Double, maxY: Double, tier: Double }
        var realRiverSegs = [RiverSeg2D]()
        if let hreg = historicalRegion, hreg != .custom {
            let lonMin = hreg.lonMin - 2.0, lonMax = hreg.lonMax + 2.0
            let latMin = hreg.latMin - 2.0, latMax = hreg.latMax + 2.0
            for rv in HistoricalGeography.realRivers where rv.points.count >= 2 {
                let inBounds = rv.points.contains { $0.lon >= lonMin && $0.lon <= lonMax && $0.lat >= latMin && $0.lat <= latMax }
                guard inBounds else { continue }
                let pts = rv.points.map { HistoricalBasemaps.project(lon: $0.lon, lat: $0.lat, region: hreg, width: d.width, height: d.height) }
                let tier = Double(rv.tier)
                for k in 0..<(pts.count - 1) {
                    let p1 = pts[k], p2 = pts[k + 1]
                    realRiverSegs.append(RiverSeg2D(
                        x1: p1.x, y1: p1.y, x2: p2.x, y2: p2.y,
                        minX: min(p1.x, p2.x) - 5.5, maxX: max(p1.x, p2.x) + 5.5,
                        minY: min(p1.y, p2.y) - 5.5, maxY: max(p1.y, p2.y) + 5.5,
                        tier: tier
                    ))
                }
            }
        }
        let riverGrid: UniformGrid2D? = realRiverSegs.isEmpty ? nil : UniformGrid2D(
            boxes: realRiverSegs.map { ($0.minX, $0.minY, $0.maxX, $0.maxY) },
            minX: -10, minY: -10, maxX: max(1.0, d.width) + 10, maxY: max(1.0, d.height) + 10,
            targetCellCount: max(256, realRiverSegs.count * 2)
        )
        func riverResistance(_ mx: Double, _ my: Double, _ c1: (Double, Double), _ c2: (Double, Double)) -> Double {
            guard let rGrid = riverGrid else { return 0 }
            var best = 0.0
            rGrid.forEachInCell(x: mx, y: my) { sIdx in
                let s = realRiverSegs[sIdx]
                if mx < s.minX || mx > s.maxX || my < s.minY || my > s.maxY { return }
                let vx = s.x2 - s.x1, vy = s.y2 - s.y1
                let l2 = vx * vx + vy * vy
                guard l2 > 1e-6 else { return }
                let t = max(0.0, min(1.0, ((mx - s.x1) * vx + (my - s.y1) * vy) / l2))
                let px = s.x1 + t * vx, py = s.y1 + t * vy
                let distSq = (mx - px) * (mx - px) + (my - py) * (my - py)
                if distSq <= 22.0 {
                    // 两侧面心若分居大河两岸，显著提升阻力，促使合并沿河岸止步
                    let s1 = (c1.0 - s.x1) * vy - (c1.1 - s.y1) * vx
                    let s2 = (c2.0 - s.x1) * vy - (c2.1 - s.y1) * vx
                    let bonus = (s1 * s2 <= 0) ? (3.2 + s.tier * 1.6) : (1.2 + s.tier * 0.5)
                    if bonus > best { best = bonus }
                }
            }
            return best
        }

        // v39.0.1：为每个陆地三角面按 3 个源顶点的真实行政区划 ID 栈投票（零堆分配），使州界贴合真实城市/州县轮廓
        var faceUnitId = [UInt16](repeating: 0, count: faces.count)
        if let adminUnitIds, !adminUnitIds.isEmpty {
            let uLimit = adminUnitIds.count
            for fi in faces.indices {
                let src = faces[fi].source
                var u0: UInt16 = 0, c0 = 0
                var u1: UInt16 = 0, c1 = 0
                var u2: UInt16 = 0, c2 = 0
                for v in src where v >= 0 && v < uLimit {
                    let uid = adminUnitIds[v]
                    if uid == 0 { continue }
                    if u0 == 0 || u0 == uid { u0 = uid; c0 += 1 }
                    else if u1 == 0 || u1 == uid { u1 = uid; c1 += 1 }
                    else if u2 == 0 || u2 == uid { u2 = uid; c2 += 1 }
                }
                if c0 > 0 {
                    var best = u0, bestC = c0
                    if c1 > bestC { best = u1; bestC = c1 }
                    if c2 > bestC { best = u2 }
                    faceUnitId[fi] = best
                }
            }
        }

        // 4. v39.1.4 按国多核确定性并行 Ward 聚簇：各国严格禁跨国界合并，各主权国仅用本国陆面与本国内部边独立归并，
        // 合并序与单核 100% 逐位等价，多核提速 3–4× 且消灭全局 36 万边哈希表与 30 万项超级堆内存峰值！
        var nationTargetEffArea = [Int: Double](minimumCapacity: activeOwners.count)
        for o in activeOwners {
            nationTargetEffArea[o] = (nationEffArea[o] ?? nationArea[o] ?? 1.0) / Double(max(1, targetPerNation[o] ?? 1))
        }
        let maxOwnerId = activeOwners.last ?? 0
        var facesByOwner = [[Int]](repeating: [], count: max(1, maxOwnerId + 1))
        for (fi, o) in faceOwner.enumerated() where o >= 0 && o < facesByOwner.count {
            facesByOwner[o].append(fi)
        }
        struct NationRegionOut: Sendable {
            let leadFace: Int
            let owner: Int
            let ring: [Vertex]
            let area: Double
            let x: Double
            let y: Double
            let height: Double
            let members: [Int]
            let anchorIdx: Int
        }
        let riversRO = rivers
        let realRiverSegsRO = realRiverSegs
        let faceAreasRO = faceAreas
        let faceEffAreasRO = faceEffAreas
        let faceAnchorIdxRO = faceAnchorIdx
        let faceAnchorPriRO = faceAnchorPri
        let faceRegionHashRO = faceRegionHash
        let faceUnitIdRO = faceUnitId
        let targetPerNationRO = targetPerNation
        let nationTargetEffAreaRO = nationTargetEffArea
        let facesByOwnerRO = facesByOwner
        let cellArea = d.width * d.height / Double(max(1, d.points.count))
        let historical = historicalRegion != nil && historicalRegion != .custom && !authoredAnchors.isEmpty

        func runOwnerPartition(_ owner: Int) -> [NationRegionOut] {
            let myFaces = facesByOwnerRO[owner]
            let m = myFaces.count
            guard m > 0 else { return [] }
            let target = targetPerNationRO[owner] ?? 1
            let tEffArea = nationTargetEffAreaRO[owner] ?? 1.0
            let floorA = tEffArea * 0.48
            let hubFloor = 6.5 * cellArea
            var localClusters = [Cluster]()
            localClusters.reserveCapacity(m)
            for li in 0..<m {
                let gi = myFaces[li]
                let f = faces[gi]
                let p = middle(f.ring)
                localClusters.append(Cluster(
                    ring: f.ring, area: faceAreasRO[gi], effArea: faceEffAreasRO[gi],
                    x: p.0, y: p.1, height: f.height, members: [gi],
                    anchorIdx: faceAnchorIdxRO[gi],
                    anchorPriority: faceAnchorPriRO[gi],
                    adminRegionHash: faceRegionHashRO[gi],
                    adminUnitId: faceUnitIdRO[gi]
                ))
            }
            var liveLocal = m
            if liveLocal > target || historical && liveLocal > 1 {
                var edgeOwner = [EdgeID: Int](minimumCapacity: m * 2)
                for li in 0..<m {
                    if let cf = cancelFlag, (li & 1023) == 0, cf.isCancelled { return [] }
                    let gi = myFaces[li]
                    let f = faces[gi]
                    for k in f.ring.indices {
                        let a = f.ring[k], b = f.ring[(k + 1) % f.ring.count]
                        let key = edgeId(a, b)
                        if let lj = edgeOwner[key] {
                            let gj = myFaces[lj]
                            let length = jsHypot(a.x - b.x, a.y - b.y)
                            let realRv = realRiverSegsRO.isEmpty ? 0.0 : riverResistance((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (localClusters[li].x, localClusters[li].y), (localClusters[lj].x, localClusters[lj].y))
                            let resistance = 1 + max(0, (f.height + faces[gj].height) / 2 - 55) / 18 + abs(f.height - faces[gj].height) / 15 + (riversRO.contains(key) ? 3 : 0) + realRv
                            let border = Border(length: length, resistance: length * resistance, edges: 1)
                            localClusters[li].adjacent.set(lj, border)
                            localClusters[lj].adjacent.set(li, border)
                        } else {
                            edgeOwner[key] = li
                        }
                    }
                }
                edgeOwner.removeAll(keepingCapacity: false)

                var heap = Queue()
                func offerLocal(_ aa: Int, _ bb: Int) {
                    let a = min(aa, bb), b = max(aa, bb)
                    let x = localClusters[a], y = localClusters[b]
                    guard x.live, y.live, let border = x.adjacent[b] else { return }
                    let dx = x.x - y.x, dy = x.y - y.y
                    let xa = x.effArea, ya = y.effArea
                    let ward = (dx * dx + dy * dy) * xa * ya / max(1e-9, xa + ya)
                    let neck = 1 + min(4, min(x.area, y.area).squareRoot() / max(border.length, 1e-9))
                    let minA = min(xa, ya)
                    let smallFactor = minA < floorA ? max(0.08, (minA / max(1e-9, floorA)) * 0.40) : 1.0
                    let boundary = Double(x.ring.count + y.ring.count - 2 * border.edges)
                    let r = boundary / 200.0
                    let anchorPenalty: Double
                    if x.anchorPriority >= 2 && y.anchorPriority >= 2 {
                        anchorPenalty = 1.0e12
                    } else if x.anchorPriority >= 1 && y.anchorPriority >= 1 {
                        anchorPenalty = 8.5
                    } else {
                        anchorPenalty = 1.0
                    }
                    let regionPenalty: Double = (x.adminRegionHash != 0 && y.adminRegionHash != 0 && x.adminRegionHash != y.adminRegionHash) ? 2.8 : 1.0
                    let unitPenalty: Double = (x.adminUnitId != 0 && y.adminUnitId != 0 && x.adminUnitId != y.adminUnitId) ? 12.5 : 1.0
                    var cost = ward * neck * border.resistance / max(border.length, 1e-9) * (1 + r * r) * smallFactor * anchorPenalty * regionPenalty * unitPenalty
                    if historical, min(x.anchorPriority, y.anchorPriority) < 2 {
                        let (hub, neighbor) = x.anchorPriority > y.anchorPriority ? (x, y) : (y, x)
                        if hub.anchorPriority >= 2, hub.area < hubFloor, authoredAnchors.indices.contains(hub.anchorIdx) {
                            let anchor = authoredAnchors[hub.anchorIdx]
                            let distance = hypot(anchor.x - neighbor.x, anchor.y - neighbor.y)
                            let mismatch = hub.adminUnitId != 0 && neighbor.adminUnitId != 0 && hub.adminUnitId != neighbor.adminUnitId
                            cost = (1 + distance) * (mismatch ? 3 : 1) * (neighbor.anchorPriority > 0 ? 2 : 1) * 0.0001
                        }
                    }
                    heap.push(Entry(a: a, b: b, ar: x.revision, br: y.revision, cost: cost))
                }
                for li in 0..<m {
                    localClusters[li].adjacent.forEachKey { lj in
                        if li < lj { offerLocal(li, lj) }
                    }
                }
                var mergeSteps = 0
                var ringScratch = MergeRingScratch()
                func needsLand(_ index: Int) -> Bool {
                    let cluster = localClusters[index]
                    guard cluster.live, cluster.anchorPriority < 2, cluster.area < cellArea * 3 else { return false }
                    if cluster.area < cellArea * 1.4 { return true }
                    var firstSite: Int?
                    for member in cluster.members {
                        for site in faces[member].source where site >= 0 && site < pointCount && Int(ownerMask[site]) == owner {
                            if let firstSite, firstSite != site { return false }
                            firstSite = site
                        }
                    }
                    return true
                }
                var compacting = false
                while liveLocal > 1 {
                    if liveLocal <= target && !compacting {
                        guard historical else { break }
                        compacting = true
                        heap = Queue()
                        for index in localClusters.indices where needsLand(index) {
                            localClusters[index].adjacent.forEachKey { offerLocal(index, $0) }
                        }
                    }
                    guard let e = heap.pop() else { break }
                    mergeSteps &+= 1
                    if let cf = cancelFlag, (mergeSteps & 1023) == 0, cf.isCancelled { return [] }
                    let ia = e.a, ib = e.b
                    guard localClusters[ia].live, localClusters[ib].live,
                          localClusters[ia].revision == e.ar, localClusters[ib].revision == e.br else { continue }
                    if compacting && !needsLand(ia) && !needsLand(ib) { continue }
                    if localClusters[ia].anchorPriority >= 2 && localClusters[ib].anchorPriority >= 2 { continue }
                    let sharedEdgesCount = localClusters[ia].adjacent[ib]?.edges ?? 0
                    if sharedEdgesCount > 0 && localClusters[ia].ring.count + localClusters[ib].ring.count - 2 * sharedEdgesCount > ringVertexCap { continue }
                    guard let ring = mergeRing(localClusters[ia].ring, localClusters[ib].ring, maxVertices: ringVertexCap, expectedShared: sharedEdgesCount, scratch: &ringScratch) else { continue }

                    let aArea = localClusters[ia].area, bArea = localClusters[ib].area
                    let aEffArea = localClusters[ia].effArea, bEffArea = localClusters[ib].effArea
                    let aX = localClusters[ia].x, bX = localClusters[ib].x
                    let aY = localClusters[ia].y, bY = localClusters[ib].y
                    let aHeight = localClusters[ia].height, bHeight = localClusters[ib].height
                    let aAncIdx = localClusters[ia].anchorIdx, bAncIdx = localClusters[ib].anchorIdx
                    let aAncPri = localClusters[ia].anchorPriority, bAncPri = localClusters[ib].anchorPriority
                    let aRegHash = localClusters[ia].adminRegionHash, bRegHash = localClusters[ib].adminRegionHash
                    let aUnitId = localClusters[ia].adminUnitId, bUnitId = localClusters[ib].adminUnitId
                    var bMembers = [Int]()
                    swap(&bMembers, &localClusters[ib].members)
                    var bAdj = Adjacency()
                    swap(&bAdj, &localClusters[ib].adjacent)
                    localClusters[ib].ring = []
                    localClusters[ib].live = false

                    let area = aArea + bArea
                    let invArea = 1.0 / max(1e-9, area)
                    localClusters[ia].x = (aX * aArea + bX * bArea) * invArea
                    localClusters[ia].y = (aY * aArea + bY * bArea) * invArea
                    localClusters[ia].height = (aHeight * aArea + bHeight * bArea) * invArea
                    localClusters[ia].area = area
                    localClusters[ia].effArea = aEffArea + bEffArea
                    localClusters[ia].ring = ring
                    if localClusters[ia].members.count < bMembers.count {
                        swap(&localClusters[ia].members, &bMembers)
                    }
                    localClusters[ia].members.append(contentsOf: bMembers)
                    if bAncPri > aAncPri || (bAncPri == aAncPri && aAncIdx < 0 && bAncIdx >= 0) {
                        localClusters[ia].anchorIdx = bAncIdx
                        localClusters[ia].anchorPriority = bAncPri
                        if bRegHash != 0 { localClusters[ia].adminRegionHash = bRegHash }
                    } else if aRegHash == 0 && bRegHash != 0 {
                        localClusters[ia].adminRegionHash = bRegHash
                    }
                    if aUnitId == 0 {
                        localClusters[ia].adminUnitId = bUnitId
                    } else if bUnitId != 0 && bArea > aArea && bAncPri >= aAncPri {
                        localClusters[ia].adminUnitId = bUnitId
                    }
                    localClusters[ia].revision += 1
                    liveLocal -= 1

                    localClusters[ia].adjacent.delete(ib)
                    bAdj.forEachKey { j in
                        guard j != ia, let border = bAdj[j] else { return }
                        let next = localClusters[ia].adjacent[j].map {
                            Border(length: $0.length + border.length, resistance: $0.resistance + border.resistance, edges: $0.edges + border.edges)
                        } ?? border
                        localClusters[ia].adjacent.set(j, next)
                        localClusters[j].adjacent.delete(ib)
                        localClusters[j].adjacent.set(ia, next)
                    }
                    if liveLocal > target || compacting {
                        localClusters[ia].adjacent.forEachKey { j in
                            if !compacting || needsLand(ia) || needsLand(j) { offerLocal(ia, j) }
                        }
                    }
                }
            }
            var out = [NationRegionOut]()
            out.reserveCapacity(liveLocal)
            for li in 0..<m where localClusters[li].live {
                let c = localClusters[li]
                out.append(NationRegionOut(
                    leadFace: myFaces[li], owner: owner, ring: c.ring, area: c.area,
                    x: c.x, y: c.y, height: c.height, members: c.members, anchorIdx: c.anchorIdx
                ))
            }
            return out
        }

        let perOwnerOutputs: [[NationRegionOut]]
        if activeOwners.count >= 2 && faces.count >= 4000 {
            // 按面数降序调度（LPT 负载均衡），最大国最先并行起跑，消除尾核拖慢；最终按 leadFace 升序汇总保证 100% 确定性！
            let workOwners = activeOwners.sorted {
                let ca = facesByOwnerRO[$0].count, cb = facesByOwnerRO[$1].count
                return ca != cb ? ca > cb : $0 < $1
            }
            perOwnerOutputs = ParallelEngine.deterministicMapPerItem(workOwners, minItems: 2) { _, owner in
                runOwnerPartition(owner)
            }
        } else {
            perOwnerOutputs = activeOwners.map { runOwnerPartition($0) }
        }
        if cancelFlag?.isCancelled == true { return nil }

        // 5. 按原始首面索引升序汇总最终 Region，并单趟 O(F) 重建含跨国界的 Region.neighbors
        var merged = [NationRegionOut]()
        merged.reserveCapacity(requestedTotal + 16)
        for arr in perOwnerOutputs { merged.append(contentsOf: arr) }
        guard !merged.isEmpty else { return nil }
        if historicalRegion == .eastAsiaJapan && !authoredAnchors.isEmpty {
            func strategicOrder(_ region: NationRegionOut) -> (Int, Int, Int) {
                guard authoredAnchors.indices.contains(region.anchorIdx), authoredAnchors[region.anchorIdx].tier != .prefecture else {
                    return (Int.max, Int.max, region.leadFace)
                }
                return (region.owner, region.anchorIdx, region.leadFace)
            }
            merged.sort { strategicOrder($0) < strategicOrder($1) }
        } else {
            merged.sort { $0.leadFace < $1.leadFace }
        }

        let rCount = merged.count
        var faceToRegion = [Int](repeating: -1, count: faces.count)
        for (ri, reg) in merged.enumerated() {
            for fi in reg.members { faceToRegion[fi] = ri }
        }
        var adjSets = [Set<Int>](repeating: [], count: rCount)
        for fi in faces.indices {
            let ra = faceToRegion[fi]
            guard ra >= 0 else { continue }
            for nb in faces[fi].neighbors {
                let rb = faceToRegion[nb]
                if rb >= 0 && rb != ra {
                    adjSets[ra].insert(rb)
                }
            }
        }

        var regions = [Region]()
        var owners = [Int]()
        var anchoredNames = [String?]()
        regions.reserveCapacity(rCount)
        owners.reserveCapacity(rCount)
        anchoredNames.reserveCapacity(rCount)

        for (ri, c) in merged.enumerated() {
            guard let firstMember = c.members.first else { continue }
            var best = firstMember, score = Double.infinity
            let radius = max(1e-3, (c.area / Double.pi).squareRoot())
            let anchorObj: AuthoredProvinceTopology.AuthoredProvinceAnchor? = (c.anchorIdx >= 0 && c.anchorIdx < authoredAnchors.count) ? authoredAnchors[c.anchorIdx] : nil
            if let anc = anchorObj {
                var bestD2 = Double.infinity
                for fi in c.members {
                    let p = middle(faces[fi].ring)
                    let dx = p.0 - anc.x, dy = p.1 - anc.y
                    let d2 = dx * dx + dy * dy
                    if d2 < bestD2 { bestD2 = d2; best = fi }
                }
            } else {
                for fi in c.members {
                    let f = faces[fi], p = middle(f.ring)
                    let hs = f.source.map { $0 >= 0 && $0 < elevations.count ? elevations[$0] : 20 }
                    let slope = Double((hs.max() ?? 20) - (hs.min() ?? 20))
                    let water = f.source.contains { j in
                        j >= 0 && j < surface.rivers.riverIds.count &&
                        (surface.rivers.riverIds[j] > 0 || (j < d.neighbors.count && d.neighbors[j].contains { $0 >= 0 && $0 < elevations.count && elevations[$0] < 20 }))
                    }
                    let value = jsHypot(p.0 - c.x, p.1 - c.y) / radius + max(0, f.height - 35) / 30 + slope / 35 - (water ? 0.15 : 0)
                    if value < score { score = value; best = fi }
                }
            }
            let nbs = adjSets[ri].sorted()
            regions.append(Region(ring: c.ring, area: c.area, center: middle(faces[best].ring), height: c.height, members: c.members, neighbors: nbs))
            owners.append(c.owner)
            anchoredNames.append(anchorObj?.tier == .prefecture && adminUnitIds != nil ? nil : anchorObj?.name)
        }
        return regions.isEmpty ? nil : (regions, owners, faces, anchoredNames)
    }

    enum Outcome { case ok([Region]), stalled, failed }
    static func unions(_ d: TerrainDocument, _ elevations: [Int], _ faces: [Face], _ surface: Climate.Surface, _ cities: Int, perimeter: Bool, balanceAreas: Bool = false, cancelFlag: CancellationFlag? = nil) -> Outcome {
        let scale = 1000 / max(d.width, d.height)
        if !perimeter {
            if faces.count < cities { return .failed }
            var visited = [Bool](repeating: false, count: faces.count), components = 0
            for i in faces.indices where !visited[i] {
                components += 1; var q = [i]; visited[i] = true; var h = 0
                while h < q.count { for j in faces[q[h]].neighbors where !visited[j] { visited[j] = true; q.append(j) }; h += 1 }
            }
            if components > cities { return .failed }
        }
        var rivers = Set<EdgeID>(minimumCapacity: surface.rivers.segments.count)
        for (a, b) in surface.rivers.segments { rivers.insert(pointEdgeId(a, b)) }
        var clusters = faces.enumerated().map { i, f -> Cluster in let p = middle(f.ring); return Cluster(ring: f.ring, area: polygonArea(f.ring), x: p.0, y: p.1, height: f.height, members: [i]) }
        let targetArea = clusters.reduce(0.0) { $0 + $1.area } / Double(max(1, cities))
        var edges = [EdgeID: Int](minimumCapacity: faces.count * 2)
        for i in faces.indices {
            if let cf = cancelFlag, (i & 1023) == 0, cf.isCancelled { return .failed }
            let f = faces[i]
            for k in f.ring.indices {
                let a = f.ring[k], b = f.ring[(k + 1) % f.ring.count], key = edgeId(a, b), length = jsHypot(a.x - b.x, a.y - b.y)
                if let j = edges[key] {
                    let resistance = 1 + max(0, (f.height + faces[j].height) / 2 - 55) / 18 + abs(f.height - faces[j].height) / 15 + (rivers.contains(key) ? 3 : 0)
                    let border = Border(length: length, resistance: length * resistance, edges: 1)
                    clusters[i].adjacent.set(j, border); clusters[j].adjacent.set(i, border)
                } else { edges[key] = i }
            }
        }
        var heap = Queue()
        func offer(_ aa: Int, _ bb: Int) {
            let a = min(aa, bb), b = max(aa, bb), x = clusters[a], y = clusters[b]
            guard x.live, y.live, let border = x.adjacent[b] else { return }
            let dx = x.x - y.x, dy = x.y - y.y
            let ward = (dx * dx + dy * dy) * x.area * y.area / (x.area + y.area)
            let neck = 1 + min(4, min(x.area, y.area).squareRoot() / max(border.length, 1e-9))
            let cost: Double
            // App 新世界面积均衡：极小边角州在合并队列中获得优先折扣，避免被山河阻力孤立成 1%–3% 细碎边角。
            let smallFactor: Double = {
                guard balanceAreas, targetArea > 0 else { return 1.0 }
                let minA = min(x.area, y.area), floorA = targetArea * 0.45
                return minA < floorA ? max(0.08, (minA / floorA) * 0.40) : 1.0
            }()
            if perimeter {
                let boundary = Double(x.ring.count + y.ring.count - 2 * border.edges), r = boundary / 200
                cost = ward * neck * border.resistance / border.length * (1 + r * r) * smallFactor
            } else {
                let r = max(0, Double(x.ring.count + y.ring.count - 2 * border.edges - 60) / 60)
                cost = ward * neck * border.resistance / border.length * (1 + r * r) * smallFactor
            }
            heap.push(Entry(a: a, b: b, ar: x.revision, br: y.revision, cost: cost))
        }
        for i in clusters.indices { clusters[i].adjacent.forEachKey { j in if i < j { offer(i, j) } } }
        let ringVertexCap = d.points.count > 25_000 ? 480 : 200
        var count = clusters.count
        var unionSteps = 0
        var unionScratch = MergeRingScratch()
        while count > cities {
            unionSteps &+= 1
            if let cf = cancelFlag, (unionSteps & 1023) == 0, cf.isCancelled { return .failed }
            guard let e = heap.pop() else {
                if perimeter { return .failed }
                guard let alternative = cuts(faces, cities) else { return .stalled }
                for i in clusters.indices { clusters[i].live = false }
                var owner = [Int](repeating: 0, count: faces.count)
                for (id, r) in alternative.enumerated() {
                    var area = 0.0, x = 0.0, y = 0.0, height = 0.0
                    for i in r.members { owner[i] = id; let a = polygonArea(faces[i].ring), p = middle(faces[i].ring); area += a; x += p.0 * a; y += p.1 * a; height += faces[i].height * a }
                    clusters[id] = Cluster(ring: r.ring, area: area, x: x / area, y: y / area, height: height / area, members: r.members)
                }
                for i in faces.indices { for j in faces[i].neighbors where owner[i] != owner[j] { clusters[owner[i]].adjacent.set(owner[j], Border(length: 1, resistance: 1, edges: 1)) } }
                break
            }
            let ia = e.a, ib = e.b
            if !clusters[ia].live || !clusters[ib].live || clusters[ia].revision != e.ar || clusters[ib].revision != e.br { continue }
            let sharedEdgesU = clusters[ia].adjacent[ib]?.edges ?? 0
            guard let ring = mergeRing(clusters[ia].ring, clusters[ib].ring, maxVertices: ringVertexCap, expectedShared: sharedEdgesU, scratch: &unionScratch) else { continue }
            let aArea = clusters[ia].area, bArea = clusters[ib].area
            let aX = clusters[ia].x, bX = clusters[ib].x
            let aY = clusters[ia].y, bY = clusters[ib].y
            let aHeight = clusters[ia].height, bHeight = clusters[ib].height
            var bMembers = [Int]()
            swap(&bMembers, &clusters[ib].members)
            var bAdj = Adjacency()
            swap(&bAdj, &clusters[ib].adjacent)
            clusters[ib].ring = []
            clusters[ib].live = false
            let area = aArea + bArea
            clusters[ia].x = (aX * aArea + bX * bArea) / area
            clusters[ia].y = (aY * aArea + bY * bArea) / area
            clusters[ia].height = (aHeight * aArea + bHeight * bArea) / area
            clusters[ia].area = area; clusters[ia].ring = ring; clusters[ia].members.append(contentsOf: bMembers)
            clusters[ia].revision += 1; count -= 1
            clusters[ia].adjacent.delete(ib)
            bAdj.forEachKey { j in
                guard j != ia else { return }
                let border = bAdj[j]!
                let next = clusters[ia].adjacent[j].map { Border(length: $0.length + border.length, resistance: $0.resistance + border.resistance, edges: $0.edges + border.edges) } ?? border
                clusters[ia].adjacent.set(j, next)
                clusters[j].adjacent.delete(ib); clusters[j].adjacent.set(ia, next)
            }
            clusters[ia].adjacent.forEachKey { j in offer(ia, j) }
        }
        let ids = clusters.indices.filter { clusters[$0].live }
        var index = [Int: Int](); for (k, id) in ids.enumerated() { index[id] = k }
        var regions = [Region]()
        for id in ids {
            let c = clusters[id]
            if c.area * scale * scale < 0.01 { return .failed }
            var best = c.members[0], score = Double.infinity
            let radius = (c.area / Double.pi).squareRoot()
            for i in c.members {
                let f = faces[i], p = middle(f.ring), heights = f.source.map { elevations[$0] }
                let slope = Double(heights.max()! - heights.min()!)
                let water = f.source.contains { j in surface.rivers.riverIds[j] > 0 || d.neighbors[j].contains { elevations[$0] < 20 } }
                let value = jsHypot(p.0 - c.x, p.1 - c.y) / radius + max(0, f.height - 35) / 30 + slope / 35 - (water ? 0.15 : 0)
                if value < score { score = value; best = i }
            }
            regions.append(Region(ring: c.ring, area: c.area, center: middle(faces[best].ring), height: c.height, members: c.members, neighbors: c.adjacent.keys.map { index[$0]! }))
        }
        if perimeter {
            var seen = [Int](repeating: 0, count: faces.count)
            for r in regions {
                if r.ring.count < 3 || r.ring.count > ringVertexCap { return .failed }
                var faceArea = 0.0
                for m in r.members { if m < 0 || m >= faces.count { return .failed }; seen[m] += 1; if seen[m] > 1 { return .failed }; faceArea += polygonArea(faces[m].ring) }
                if abs(faceArea - polygonArea(r.ring)) > max(1e-6, faceArea * 1e-8) { return .failed }
            }
            if regions.count != cities || seen.contains(where: { $0 != 1 }) { return .failed }
        }
        return .ok(regions)
    }

    /// 手绘州郡建图（v5.0 地图工坊 Step 2 专用）：
    /// 根据玩家在地图格网上手绘的 `cellProvinces`（每格一个州编号，-1 表示未划）生成完全合法、闭环无孔、可直接进入实机推演的 `[Region]`。
    public static func fromCellAssignment(
        _ d: TerrainDocument,
        elevations: [Int],
        cellProvinces: [Int],
        surface known: Climate.Surface? = nil,
        cancelFlag: CancellationFlag? = nil
    ) -> (regions: [Region], faces: [Face])? {
        let faces = landFaces(d, elevations, cancelFlag: cancelFlag)
        guard !faces.isEmpty, cancelFlag?.isCancelled != true else { return nil }
        let surface = known ?? Climate.surface(d, elevations: elevations)

        // 1. 逐面按源格多数表决初始州编号，未涂色陆面用最近邻 BFS 自动归属，确保零孤立陆面
        var faceOwner = [Int](repeating: -1, count: faces.count)
        for (fi, f) in faces.enumerated() {
            var votes = [Int: Int]()
            for s in f.source where s >= 0 && s < cellProvinces.count && elevations[s] >= 20 {
                let p = cellProvinces[s]
                if p >= 0 { votes[p, default: 0] += 1 }
            }
            if let best = votes.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key {
                faceOwner[fi] = best
            }
        }
        var queue = faceOwner.indices.filter { faceOwner[$0] >= 0 }
        if queue.isEmpty { return nil }
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            for nb in faces[cur].neighbors where faceOwner[nb] < 0 {
                faceOwner[nb] = faceOwner[cur]
                queue.append(nb)
            }
        }
        // 仍有孤立海岛未被涂色时，独立自成一州
        var nextAutoId = (faceOwner.max() ?? 0) + 1
        for fi in faces.indices where faceOwner[fi] < 0 {
            var q = [fi]; faceOwner[fi] = nextAutoId; var h = 0
            while h < q.count {
                let cur = q[h]; h += 1
                for nb in faces[cur].neighbors where faceOwner[nb] < 0 {
                    faceOwner[nb] = nextAutoId; q.append(nb)
                }
            }
            nextAutoId += 1
        }

        // 2. 拆分为严格连通的州域片区，并将过碎（< 4 面）孤片并入最长公共边界邻州
        var compId = [Int](repeating: -1, count: faces.count)
        var groups = [[Int]]()
        for fi in faces.indices where compId[fi] < 0 {
            let pid = faceOwner[fi], cid = groups.count
            var q = [fi]; compId[fi] = cid; var h = 0
            while h < q.count {
                let cur = q[h]; h += 1
                for nb in faces[cur].neighbors where compId[nb] < 0 && faceOwner[nb] == pid {
                    compId[nb] = cid; q.append(nb)
                }
            }
            groups.append(q)
        }
        func simpleRing(_ ids: [Int]) -> [Vertex]? {
            var keys = [EdgeID](), edges = [EdgeID: (Vertex, Vertex)]()
            for id in ids {
                let r = faces[id].ring
                for i in r.indices {
                    let a = r[i], b = r[(i + 1) % r.count], key = edgeId(a, b)
                    if edges.removeValue(forKey: key) != nil { continue }
                    edges[key] = (a, b); keys.append(key)
                }
            }
            if edges.count < 3 { return nil }
            var out = [UInt64: (Vertex, Vertex)](minimumCapacity: edges.count)
            var firstStart: Vertex? = nil
            for k in keys {
                guard let e = edges[k] else { continue }
                if firstStart == nil { firstStart = e.0 }
                if out[e.0.id] != nil { return nil }
                out[e.0.id] = e
            }
            guard let start = firstStart else { return nil }
            var result = [Vertex](), p = start
            while let e = out.removeValue(forKey: p.id) { result.append(e.0); p = e.1 }
            return p.id == start.id && out.isEmpty ? result : nil
        }
        func mergeSmallOrHoled() {
            var changed = true, passes = 0
            while changed && passes < 6 {
                changed = false; passes += 1
                for g in groups.indices where !groups[g].isEmpty {
                    let needsMerge = groups[g].count < 4 || simpleRing(groups[g]) == nil
                    guard needsMerge else { continue }
                    var borderCounts = [Int: Int]()
                    for fi in groups[g] {
                        for nb in faces[fi].neighbors {
                            let og = compId[nb]
                            if og != g && og >= 0 && !groups[og].isEmpty { borderCounts[og, default: 0] += 1 }
                        }
                    }
                    guard let target = borderCounts.max(by: { $0.value < $1.value })?.key else { continue }
                    for fi in groups[g] { compId[fi] = target }
                    groups[target].append(contentsOf: groups[g])
                    groups[g].removeAll()
                    changed = true
                }
            }
        }
        mergeSmallOrHoled()

        // 3. 构造最终 Region 列表（超大无环片自动退回安全切分，确保 100% 合法闭合多边形）
        var finalMemberGroups = [[Int]]()
        var finalRings = [[Vertex]]()
        for g in groups where !g.isEmpty {
            if let ring = simpleRing(g), ring.count <= 200 {
                finalMemberGroups.append(g)
                finalRings.append(ring)
            } else if let split = cuts(faces, max(2, min(8, g.count / 12))) {
                // 若玩家手绘了环抱孔洞的巨州，借用安全切割保证多边形简单闭合
                let subset = Set(g)
                let filtered = split.filter { $0.members.contains(where: { subset.contains($0) }) }
                if !filtered.isEmpty {
                    for s in filtered { finalMemberGroups.append(s.members); finalRings.append(s.ring) }
                } else if let r = simpleRing(g) {
                    finalMemberGroups.append(g); finalRings.append(r)
                }
            } else if let r = simpleRing(g) {
                finalMemberGroups.append(g); finalRings.append(r)
            }
        }
        guard finalMemberGroups.count >= 2 else { return nil }

        // 重新映射每面归属与邻接表
        var ownerOfFace = [Int](repeating: -1, count: faces.count)
        for (ri, mems) in finalMemberGroups.enumerated() {
            for fi in mems { ownerOfFace[fi] = ri }
        }
        var adjSets = [Set<Int>](repeating: [], count: finalMemberGroups.count)
        for fi in faces.indices {
            let a = ownerOfFace[fi]; guard a >= 0 else { continue }
            for nb in faces[fi].neighbors {
                let b = ownerOfFace[nb]
                if b >= 0 && b != a { adjSets[a].insert(b); adjSets[b].insert(a) }
            }
        }
        var regions = [Region]()
        regions.reserveCapacity(finalMemberGroups.count)
        for (ri, mems) in finalMemberGroups.enumerated() {
            let ring = finalRings[ri]
            var area = 0.0, cx = 0.0, cy = 0.0, hSum = 0.0
            for fi in mems {
                let a = polygonArea(faces[fi].ring), p = middle(faces[fi].ring)
                area += a; cx += p.0 * a; cy += p.1 * a; hSum += faces[fi].height * a
            }
            let safeArea = max(1e-6, area)
            let mx = cx / safeArea, my = cy / safeArea, mh = hSum / safeArea
            var best = mems[0], score = Double.infinity
            let radius = max(1e-3, (safeArea / Double.pi).squareRoot())
            for fi in mems {
                let f = faces[fi], p = middle(f.ring), hs = f.source.map { elevations[$0] }
                let slope = Double((hs.max() ?? 20) - (hs.min() ?? 20))
                let water = f.source.contains { j in surface.rivers.riverIds[j] > 0 || d.neighbors[j].contains { elevations[$0] < 20 } }
                let value = jsHypot(p.0 - mx, p.1 - my) / radius + max(0, f.height - 35) / 30 + slope / 35 - (water ? 0.15 : 0)
                if value < score { score = value; best = fi }
            }
            regions.append(Region(ring: ring, area: safeArea, center: middle(faces[best].ring), height: mh, members: mems, neighbors: adjSets[ri].sorted()))
        }
        return (regions, faces)
    }

    /// cutSettlementFaces: the bounded recursive splitter used when unions get stuck at low counts.
    static func cuts(_ faces: [Face], _ count: Int) -> [(ring: [Vertex], members: [Int])]? {
        let areas = faces.map { polygonArea($0.ring) }, points = faces.map { middle($0.ring) }
        func components(_ ids: [Int]) -> [[Int]] {
            var left = OrderedSet(ids), out = [[Int]]()
            while let first = left.first {
                var q = [first]; left.remove(first); var h = 0
                while h < q.count { for j in faces[q[h]].neighbors where left.remove(j) { q.append(j) }; h += 1 }
                out.append(q)
            }
            return out
        }
        func ring(_ ids: [Int]) -> [Vertex]? {
            var keys = [EdgeID](), edges = [EdgeID: (Vertex, Vertex)]()
            for id in ids { let r = faces[id].ring; for i in r.indices {
                let a = r[i], b = r[(i + 1) % r.count], key = edgeId(a, b)
                if edges.removeValue(forKey: key) != nil { continue }
                edges[key] = (a, b); keys.append(key)
            } }
            if edges.count < 3 || edges.count > 200 { return nil }
            var out = [UInt64: (Vertex, Vertex)](minimumCapacity: edges.count)
            var firstStart: Vertex? = nil
            for k in keys {
                guard let e = edges[k] else { continue }
                if firstStart == nil { firstStart = e.0 }
                if out[e.0.id] != nil { return nil }
                out[e.0.id] = e
            }
            guard let start = firstStart else { return nil }
            var result = [Vertex](), p = start
            while let e = out.removeValue(forKey: p.id) { result.append(e.0); p = e.1 }
            return p.id == start.id && out.isEmpty ? result : nil
        }
        var work = 0
        func weight(_ g: [Int]) -> Double { g.reduce(0) { $0 + areas[$1] } }
        func allocate(_ groups: [[Int]], _ quota: Int) -> [Int]? {
            if groups.count > quota { return nil }
            var counts = groups.map { _ in 1 }; let weights = groups.map(weight)
            for _ in groups.count..<max(groups.count, quota) {
                var best = -1
                for i in groups.indices where counts[i] < groups[i].count && (best < 0 || weights[i] / Double(counts[i]) > weights[best] / Double(counts[best])) { best = i }
                if best < 0 { return nil }
                counts[best] += 1
            }
            return counts
        }
        func divide(_ ids: [Int], _ quota: Int) -> [(ring: [Vertex], members: [Int])]? {
            work += 1; if work > max(2048, count * 32) { return nil }
            if quota == 1 { return ring(ids).map { [($0, ids)] } }
            let total = weight(ids)
            var cx = 0.0, cy = 0.0; for i in ids { cx += points[i].0 * areas[i] }; for i in ids { cy += points[i].1 * areas[i] }; cx /= total; cy /= total
            var xx = 0.0, yy = 0.0, xy = 0.0
            for i in ids { let x = points[i].0 - cx, y = points[i].1 - cy; xx += x * x * areas[i]; yy += y * y * areas[i]; xy += x * y * areas[i] }
            let angle = 0.5 * atan2(2 * xy, xx - yy), leftQuota = quota / 2
            for rotate in [0, Double.pi / 2] {
                let ux = cos(angle + rotate), uy = sin(angle + rotate)
                let order = ids.sorted { a, b in
                    let v = (points[a].0 - points[b].0) * ux + (points[a].1 - points[b].1) * uy
                    return v != 0 && !v.isNaN ? v < 0 : a < b
                }
                for adjustment in [0, -0.04, 0.04] {
                    let goal = total * (Double(leftQuota) / Double(quota) + adjustment)
                    var sum = 0.0, cut = 0
                    while cut < order.count - 1 && sum < goal { sum += areas[order[cut]]; cut += 1 }
                    var left = components(Array(order[0..<cut])), right = components(Array(order[cut...]))
                    if left.count != 1 || right.count != 1 {
                        left = left.enumerated().sorted { weight($0.element) != weight($1.element) ? weight($0.element) > weight($1.element) : $0.offset < $1.offset }.map(\.element)
                        right = right.enumerated().sorted { weight($0.element) != weight($1.element) ? weight($0.element) > weight($1.element) : $0.offset < $1.offset }.map(\.element)
                        let a = left[0] + right.dropFirst().flatMap { $0 }, b = right[0] + left.dropFirst().flatMap { $0 }
                        left = components(a); right = components(b)
                        if left.count != 1 || right.count != 1 { continue }
                    }
                    guard let lq = allocate(left, leftQuota), let rq = allocate(right, quota - leftQuota) else { continue }
                    let groups = left + right, quotas = lq + rq
                    var result = [(ring: [Vertex], members: [Int])](), valid = true
                    for i in groups.indices { guard let pieces = divide(groups[i], quotas[i]) else { valid = false; break }; result.append(contentsOf: pieces) }
                    if valid { return result }
                }
            }
            return nil
        }
        let groups = components(Array(faces.indices))
        guard let quotas = allocate(groups, count) else { return nil }
        var result = [(ring: [Vertex], members: [Int])]()
        for i in groups.indices { guard let pieces = divide(groups[i], quotas[i]) else { return nil }; result.append(contentsOf: pieces) }
        return result
    }
}

/// A Set iterating in insertion order with removal (JavaScript Set used as a work list).
struct OrderedSet {
    private var items: [Int]; private var alive: Set<Int>; private var head = 0
    init(_ ids: [Int]) { items = ids; alive = Set(ids) }
    var first: Int? { mutating get { while head < items.count && !alive.contains(items[head]) { head += 1 }; return head < items.count ? items[head] : nil } }
    @discardableResult mutating func remove(_ id: Int) -> Bool { alive.remove(id) != nil }
}

extension Regions {
    /// A selectable seat can lie in a triangle whose other corners belong to a
    /// different province. Move only that shared boundary, after picking and
    /// ownership have been fixed. Never merge islands or split a province.
    static func alignCapitalFaces(_ regions: inout [Region], faces: [Face], coverage: inout [Int],
                                  field: RegionalPlayfield, scenario: HistoricalScenario,
                                  seeds: inout [Int], owners: [Int], doc: TerrainDocument) {
        guard let geo = field.geography else { return }
        var cells = [Int](repeating: -1, count: faces.count)
        for i in regions.indices { for f in regions[i].members { cells[f] = i } }
        alignLakeDistricts(&regions, faces: faces, coverage: coverage, field: field, seeds: seeds,
                           owners: owners, doc: doc, cells: &cells)
        var candidates = [(face: Int, seat: Int, site: Int, nation: Int)]()
        var reserved = Set<Int>()
        for (nation, cap) in scenario.nations.enumerated() {
            guard let site = field.capitalCells[nation], coverage.indices.contains(site), seeds.indices.contains(nation),
                  geo.ownerMask[site] == Int8(exactly: nation), field.coast.surface(lon: cap.capitalLon, lat: cap.capitalLat) == .land,
                  let p = field.projection.point(lon: cap.capitalLon, lat: cap.capitalLat, width: doc.width, height: doc.height) else { continue }
            let seat = coverage[site]
            guard regions.indices.contains(seat), owners[seat] == nation, seeds[nation] == seat else { continue }
            let point = TravelPoint(x: p.x, y: p.y)
            guard let i = faces.indices.first(where: { i in
                faces[i].source.contains(site) && CreationGeography.contains(
                    faces[i].ring.map { TravelPoint(x: $0.x, y: $0.y) }, point)
            }) else { continue }
            if !reserved.insert(i).inserted {
                candidates.removeAll { $0.face == i }
            } else if cells[i] != seat { candidates.append((i,seat,site,nation)) }
        }
        for (f, original, site, nation) in candidates {
            let donor = cells[f], face = faces[f]
            guard regions.indices.contains(donor), regions[donor].members.count > 1 else { continue }
            var seat = original
            if !face.neighbors.contains(where: { cells[$0] == original }) {
                // A pointed boundary can meet the selected district only at a
                // vertex. Use a bordering domestic district, never a point join.
                let neighbors = face.neighbors.map { cells[$0] }.filter {
                    owners.indices.contains($0) && owners[$0] == nation && regions[original].neighbors.contains($0)
                }
                guard let neighbor = neighbors.min(),
                      coverage.indices.contains(where: { $0 != site && coverage[$0] == original }) else { continue }
                seat = neighbor
            }
            guard let added = mergeRing(regions[seat].ring, face.ring, maxVertices: 480),
                  let left = mergeRing(regions[donor].ring, Array(face.ring.reversed()), maxVertices: 480) else { continue }
            let amount = polygonArea(face.ring)
            guard abs(polygonArea(added) - regions[seat].area - amount) < 1e-6,
                  abs(polygonArea(left) - regions[donor].area + amount) < 1e-6 else { continue }
            var changed: Set<Int> = [donor, seat]
            for n in face.neighbors where cells[n] >= 0 { changed.insert(cells[n]) }
            cells[f] = seat
            coverage[site] = seat
            seeds[nation] = seat
            for id in changed {
                let r = regions[id]
                var members = r.members, ring = r.ring, center = r.center
                if id == seat { members.append(f); ring = added }
                if id == donor {
                    members.removeAll { $0 == f }
                    ring = left
                    if !CreationGeography.contains(left.map { TravelPoint(x: $0.x, y: $0.y) }, TravelPoint(x: center.0, y: center.1)) {
                        center = middle(faces[members[0]].ring)
                    }
                }
                var neighbors = Set<Int>()
                for m in members {
                    for n in faces[m].neighbors where cells[n] >= 0 && cells[n] != id { neighbors.insert(cells[n]) }
                }
                regions[id] = Region(ring: ring, area: polygonArea(ring), center: center, height: r.height,
                                     members: members, neighbors: neighbors.sorted())
            }
        }
    }

    /// A one-face district can have its sole selectable site two triangles
    /// farther along a lake. Extend the district around that same lake vertex
    /// only if both triangles share its sole domestic neighbour. There is no
    /// change to the pick map, neighbour list, land graph or lake barriers.
    private static func alignLakeDistricts(_ regions: inout [Region], faces: [Face], coverage: [Int],
                                           field: RegionalPlayfield, seeds: [Int], owners: [Int],
                                           doc: TerrainDocument, cells: inout [Int]) {
        guard let mask = field.geography?.ownerMask else { return }
        var singles = [Int: Int]()
        for i in regions.indices where regions[i].members.count == 1 && regions[i].neighbors.count == 1 {
            let f = regions[i].members[0]
            if !faces[f].source.contains(where: { coverage[$0] == i }) { singles[i] = -1 }
        }
        guard !singles.isEmpty else { return }
        for (site, i) in coverage.enumerated() {
            if let first = singles[i] { singles[i] = first == -1 ? site : -2 }
        }
        for i in singles.keys.sorted() {
            guard let site = singles[i], site >= 0, !field.capitalCells.values.contains(site) else { continue }
            let old = regions[i], f = old.members[0], j = old.neighbors[0], donor = regions[j]
            guard owners[i] == owners[j], mask[site] == Int8(exactly: owners[i]),
                  !seeds.contains(i), !seeds.contains(j), donor.members.count > 2,
                  let lake = faces[f].source.first(where: { mask[$0] == -1 }),
                  let ll = field.projection.coordinates(x: doc.points[lake].0, y: doc.points[lake].1,
                                                        width: doc.width, height: doc.height),
                  field.coast.surface(lon: ll.lon, lat: ll.lat) == .lake else { continue }
            for step in faces[f].neighbors where cells[step] == j && faces[step].source.contains(lake) {
                guard let end = faces[step].neighbors.first(where: {
                    cells[$0] == j && faces[$0].source.contains(site) && faces[$0].source.contains(lake)
                }), (faces[step].neighbors + faces[end].neighbors).allSatisfy({
                    cells[$0] < 0 || cells[$0] == i || cells[$0] == j
                }), let a = mergeRing(old.ring, faces[step].ring, maxVertices: 480),
                    let shared = mergeRing(a, faces[end].ring, maxVertices: 480),
                    let b = mergeRing(donor.ring, Array(faces[step].ring.reversed()), maxVertices: 480),
                    let rest = mergeRing(b, Array(faces[end].ring.reversed()), maxVertices: 480),
                    abs(polygonArea(rest) + polygonArea(shared) - donor.area - old.area) < 1e-6,
                    CreationGeography.contains(rest.map { TravelPoint(x: $0.x, y: $0.y) },
                                               TravelPoint(x: donor.center.0, y: donor.center.1)) else { continue }
                regions[i] = Region(ring: shared, area: polygonArea(shared), center: old.center,
                                    height: old.height, members: old.members + [step, end], neighbors: old.neighbors)
                regions[j] = Region(ring: rest, area: polygonArea(rest), center: donor.center, height: donor.height,
                                    members: donor.members.filter { $0 != step && $0 != end }, neighbors: donor.neighbors)
                cells[step] = i
                cells[end] = i
                break
            }
        }
    }
}
