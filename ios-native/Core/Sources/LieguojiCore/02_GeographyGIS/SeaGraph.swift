import Foundation

/// Sea geography (src/fms/play/sea-path.ts seaGraph) and capital harbours
/// (src/fms/play/war46-geography.ts buildHarbors46). Renderer triangles clipped at h=20;
/// face centres connect through their shared wet-edge midpoint.
public struct SeaLink: Sendable { public let to: Int; public let gate: TravelPoint; public let distance: Double }
public final class SeaNode: @unchecked Sendable {
    public let id: Int, center: TravelPoint, polygon: [TravelPoint]
    public var links: [SeaLink] = [], component = -1, ocean = false
    init(id: Int, center: TravelPoint, polygon: [TravelPoint]) { self.id = id; self.center = center; self.polygon = polygon }
}
public struct SeaPort: Sendable { public let id: String, provinceId: String, node: Int, shore: TravelPoint }
public struct HarborSite: Sendable {
    public let id: String, provinceId: String, capitalId: String, capitalCell: Int, anchor: Int
    public let shore: TravelPoint, component: Int, seeds: [Int], cells: [Int]
    public var js: JS {
        let o = JS.object(), sh = JS.object(); sh["x"] = JS(shore.x); sh["y"] = JS(shore.y)
        o["id"] = JS(id); o["provinceId"] = JS(provinceId); o["capitalId"] = JS(capitalId); o["capitalCell"] = JS(capitalCell); o["anchor"] = JS(anchor)
        o["shore"] = sh; o["component"] = JS(component); o["seeds"] = .array(seeds.map { JS($0) }); o["cells"] = .array(cells.map { JS($0) })
        return o
    }
}

public struct SeaGraph: @unchecked Sendable {
    public let order: [Int]
    public let nodes: [Int: SeaNode]
    public let ports: [SeaPort]
    /// v8.0.0 区域历史剧本外缘禁航海域编号集合（空集合表示开放世界全图，零影响原有世界与黄金基准）。
    public let blockedSeaIds: Set<Int>

    /// Point-pair key equal iff the web's `${x},${y}` string key is equal (-0 prints as 0).
    /// v38.9.6：4×UInt64 扁平值类型替代双 `[UInt64]` 堆数组，120K 网格建图直接削减 ~100MB 堆碎片与 70 万+ 次 ARC 分配。
    struct EdgeKey: Hashable {
        let ax: UInt64, ay: UInt64, bx: UInt64, by: UInt64
        @inline(__always)
        init(_ p: TravelPoint, _ q: TravelPoint) {
            @inline(__always) func bits(_ v: Double) -> UInt64 { (v == 0 ? 0.0 : v).bitPattern }
            let x0 = bits(p.x), y0 = bits(p.y), x1 = bits(q.x), y1 = bits(q.y)
            if x0 < x1 || (x0 == x1 && y0 < y1) {
                ax = x0; ay = y0; bx = x1; by = y1
            } else {
                ax = x1; ay = y1; bx = x0; by = y0
            }
        }
    }
    static func dist(_ a: TravelPoint, _ b: TravelPoint) -> Double { jsHypot(a.x - b.x, a.y - b.y) }
    static func mid(_ a: TravelPoint, _ b: TravelPoint) -> TravelPoint { TravelPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    static func point(_ v: JS) -> TravelPoint { TravelPoint(x: v.x.asNumber, y: v.y.asNumber) }

    public init(_ d: TerrainDocument, elevations: [Int], provinces: [JS], blockedRegion: HistoricalRegion? = nil, cancelFlag: CancellationFlag? = nil) {
        let f = Native.fr, scale = 1000 / max(d.width, d.height)
        let pts = d.points.map { TravelPoint(x: f($0.0), y: f($0.1)) }, h = elevations.map { f(Double($0)) }
        let triCount = d.triangles.count / 3
        var nodes = [Int: SeaNode](minimumCapacity: triCount / 2), order = [Int]()
        order.reserveCapacity(triCount / 2)
        var nodeTable = [SeaNode?](repeating: nil, count: max(1, triCount))
        var blockedSeaIds = Set<Int>()
        struct RawEdge { var id0: Int32; var id1: Int32; var count: UInt8; let a: Int32; let b: Int32 }
        var edgeIndex = [Int: Int](minimumCapacity: triCount * 3 / 2), edges = [RawEdge](), coasts = [(node: Int, a: TravelPoint, b: TravelPoint)]()
        edges.reserveCapacity(triCount * 3 / 2)
        let n = pts.count
        @inline(__always) func scaled(_ p: TravelPoint) -> TravelPoint { TravelPoint(x: p.x * scale, y: p.y * scale) }
        @inline(__always) func crossing(_ a0: Int, _ b0: Int) -> TravelPoint {
            var a = a0, b = b0; if a > b { swap(&a, &b) }
            if h[a] == 20 { return pts[a] }; if h[b] == 20 { return pts[b] }
            let t = (20 - h[a]) / (h[b] - h[a])
            return TravelPoint(x: pts[a].x + (pts[b].x - pts[a].x) * t, y: pts[a].y + (pts[b].y - pts[a].y) * t)
        }
        let tr = d.triangles
        var off = 0
        var ring = [(p: TravelPoint, shore: Bool)]()
        ring.reserveCapacity(6)
        while off < tr.count {
            if let cf = cancelFlag, ((off / 3) & 1023) == 0, cf.isCancelled {
                self.order = []; self.nodes = [:]; self.ports = []; self.blockedSeaIds = []
                return
            }
            let i0 = tr[off], i1 = tr[off + 1], i2 = tr[off + 2], id = off / 3
            off += 3
            let w0 = h[i0] < 20, w1 = h[i1] < 20, w2 = h[i2] < 20
            if !w0 && !w1 && !w2 { continue }
            ring.removeAll(keepingCapacity: true)
            for i in 0..<3 {
                let a = i == 0 ? i0 : (i == 1 ? i1 : i2)
                let b = i == 0 ? i1 : (i == 1 ? i2 : i0)
                let wa = h[a] < 20, wb = h[b] < 20
                if wa || wb {
                    let k = min(a, b) * n + max(a, b)
                    if let e = edgeIndex[k] {
                        if edges[e].count == 1 { edges[e].id1 = Int32(id) }
                        if edges[e].count < 2 { edges[e].count &+= 1 }
                    } else {
                        edgeIndex[k] = edges.count
                        edges.append(RawEdge(id0: Int32(id), id1: -1, count: 1, a: Int32(a), b: Int32(b)))
                    }
                }
                if wa { ring.append((pts[a], false)) }
                if wa != wb { ring.append((crossing(a, b), true)) }
            }
            if ring.count < 3 { continue }
            let polygon = ring.map { scaled($0.p) }, o = polygon[0]
            var area = 0.0
            for i in 0..<polygon.count { let a = polygon[i], b = polygon[(i + 1) % polygon.count]; area = area + (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
            if abs(area) <= 0 { continue }
            var sx = 0.0, sy = 0.0; for p in polygon { sx += p.x }; for p in polygon { sy += p.y }
            let centerPt = TravelPoint(x: sx / Double(polygon.count), y: sy / Double(polygon.count))
            let nd = SeaNode(id: id, center: centerPt, polygon: polygon)
            nodes[id] = nd; nodeTable[id] = nd; order.append(id)
            if let reg = blockedRegion,
               HistoricalBasemaps.isBlockedTheaterSea(region: reg, x: centerPt.x / scale, y: centerPt.y / scale, width: d.width, height: d.height) {
                blockedSeaIds.insert(id)
            }
            for i in 0..<ring.count { let a = ring[i], b = ring[(i + 1) % ring.count]; if a.shore && b.shore && SeaGraph.dist(a.p, b.p) > 0 { coasts.append((id, scaled(a.p), scaled(b.p))) } }
        }
        edgeIndex.removeAll(keepingCapacity: false)
        var exterior = Set<Int>()
        let w = f(d.width), ht = f(d.height)
        for e in edges {
            let ea = Int(e.a), eb = Int(e.b)
            if h[ea] >= 20 && h[eb] >= 20 { continue }
            let a = h[ea] < 20 ? pts[ea] : crossing(ea, eb), b = h[eb] < 20 ? pts[eb] : crossing(ea, eb)
            if SeaGraph.dist(a, b) <= 0 { continue }
            let gate = scaled(SeaGraph.mid(a, b)), left = nodeTable[Int(e.id0)], right = e.count > 1 ? nodeTable[Int(e.id1)] : nil
            let onBoundary = (a.x == 0 && b.x == 0) || (a.y == 0 && b.y == 0) || (a.x == w && b.x == w) || (a.y == ht && b.y == ht)
            if e.count == 1, let l = left, onBoundary { exterior.insert(l.id) }
            guard let l = left, let r = right else { continue }
            // v8.0.0 区域历史剧本边缘禁航带：切断边缘假海域链路，杜绝舰队与部队绕着地图边缘下海偷渡！
            if blockedSeaIds.contains(l.id) || blockedSeaIds.contains(r.id) { continue }
            let cost = SeaGraph.dist(l.center, gate) + SeaGraph.dist(gate, r.center)
            l.links.append(SeaLink(to: r.id, gate: gate, distance: cost)); r.links.append(SeaLink(to: l.id, gate: gate, distance: cost))
        }
        edges.removeAll(keepingCapacity: false)
        var component = 0
        for sid in order {
            guard let start = nodeTable[sid], start.component < 0 else { continue }
            var queue = [start]; start.component = component; var ocean = false, i = 0
            while i < queue.count { let x = queue[i]; i += 1; if exterior.contains(x.id) { ocean = true }; for l in x.links { if let nx = nodeTable[l.to], nx.component < 0 { nx.component = component; queue.append(nx) } } }
            // 区域历史剧本中，处于内部真实海域且规模 >= 18 格的水域视为可航行海（如地中海/黑海/波罗的海/日本海），而被封堵的边缘禁航带强制标记不可航行！
            let navigable = blockedRegion != nil ? (!blockedSeaIds.contains(start.id) && queue.count >= 18) : ocean
            for x in queue { x.ocean = navigable }; component += 1
        }
        exterior.removeAll(keepingCapacity: false)
        var owners = [EdgeKey: String](minimumCapacity: provinces.count * 10)
        for p in provinces { let poly = p.polygon.asArray.map(SeaGraph.point); for i in 0..<poly.count { owners[EdgeKey(poly[i], poly[(i + 1) % poly.count])] = p.id.asString } }
        var best = [String: (port: SeaPort, length: Double)](), bestOrder = [String]()
        for c in coasts {
            guard let nd = nodeTable[c.node], let pid = owners[EdgeKey(c.a, c.b)], nd.ocean, !blockedSeaIds.contains(nd.id) else { continue }
            let id = "port-\(pid)-\(nd.component)", length = SeaGraph.dist(c.a, c.b)
            if length > (best[id]?.length ?? 0) { if best[id] == nil { bestOrder.append(id) }; best[id] = (SeaPort(id: id, provinceId: pid, node: nd.id, shore: SeaGraph.mid(c.a, c.b)), length) }
        }
        nodeTable.removeAll(keepingCapacity: false)
        self.order = order; self.nodes = nodes; self.ports = bestOrder.map { best[$0]!.port }; self.blockedSeaIds = blockedSeaIds
    }

    /// buildHarbors46 for 'capital-neighbor-v1' / 'capital-neighbor-v2'.
    /// v38.9.6：使用扁平 `TriFace` + 3 槽位邻接数组 + 单字典 `edgeOwner`（替代 24 万个 `[TravelPoint]`/`Set<Int>` 堆对象与 `uses` 字典），120K 削减 ~90MB 峰值内存。
    public func harbors(_ d: TerrainDocument, provinces: [JS], cities: [JS], method: String, cancelFlag: CancellationFlag? = nil) -> [HarborSite] {
        struct TriFace { let p0: TravelPoint; let p1: TravelPoint; let p2: TravelPoint }
        let f = Native.fr, scale = 1000 / max(d.width, d.height), tr = d.triangles, n = d.points.count
        let triCount = tr.count / 3
        var faces = [TriFace](); faces.reserveCapacity(triCount)
        var faceBoxes = [(minX: Double, minY: Double, maxX: Double, maxY: Double)](); faceBoxes.reserveCapacity(triCount)
        var gMinX = Double.infinity, gMinY = Double.infinity, gMaxX = -Double.infinity, gMaxY = -Double.infinity
        var near0 = [Int32](repeating: -1, count: triCount)
        var near1 = [Int32](repeating: -1, count: triCount)
        var near2 = [Int32](repeating: -1, count: triCount)
        var nearOverflow = [Int: [Int]]()
        func addNear(_ a: Int, _ b: Int) {
            if a == b { return }
            let b32 = Int32(b)
            if near0[a] == b32 || near1[a] == b32 || near2[a] == b32 { return }
            if near0[a] < 0 { near0[a] = b32; return }
            if near1[a] < 0 { near1[a] = b32; return }
            if near2[a] < 0 { near2[a] = b32; return }
            var arr = nearOverflow[a] ?? []
            if !arr.contains(b) { arr.append(b); nearOverflow[a] = arr }
        }
        @inline(__always)
        func isNear(_ cell: Int, _ node: Int) -> Bool {
            if node == cell { return true }
            let n32 = Int32(node)
            if near0[cell] == n32 || near1[cell] == n32 || near2[cell] == n32 { return true }
            return nearOverflow[cell]?.contains(node) ?? false
        }
        // 单字典同时承担原 owners 与 uses：首次见边存非负 Int32(id)（即 uses == 1），二次及以上存 ~raw（负值，仍保留首三角 id）。
        var edgeOwner = [Int: Int32](minimumCapacity: triCount * 3 / 2)
        var off = 0
        while off < tr.count {
            let id = off / 3
            if let cf = cancelFlag, (id & 1023) == 0, cf.isCancelled { return [] }
            let i0 = tr[off], i1 = tr[off + 1], i2 = tr[off + 2]
            let p0 = TravelPoint(x: f(d.points[i0].0) * scale, y: f(d.points[i0].1) * scale)
            let p1 = TravelPoint(x: f(d.points[i1].0) * scale, y: f(d.points[i1].1) * scale)
            let p2 = TravelPoint(x: f(d.points[i2].0) * scale, y: f(d.points[i2].1) * scale)
            faces.append(TriFace(p0: p0, p1: p1, p2: p2))
            let pad = 1e-5
            let bx0 = min(p0.x, min(p1.x, p2.x)) - pad, bx1 = max(p0.x, max(p1.x, p2.x)) + pad
            let by0 = min(p0.y, min(p1.y, p2.y)) - pad, by1 = max(p0.y, max(p1.y, p2.y)) + pad
            faceBoxes.append((bx0, by0, bx1, by1))
            if bx0 < gMinX { gMinX = bx0 }; if bx1 > gMaxX { gMaxX = bx1 }
            if by0 < gMinY { gMinY = by0 }; if by1 > gMaxY { gMaxY = by1 }
            for j in 0..<3 {
                let a = j == 0 ? i0 : (j == 1 ? i1 : i2)
                let b = j == 0 ? i1 : (j == 1 ? i2 : i0)
                let k = min(a, b) * n + max(a, b)
                if let raw = edgeOwner[k] {
                    let other: Int
                    if raw >= 0 {
                        other = Int(raw)
                        edgeOwner[k] = ~raw
                    } else {
                        other = Int(~raw)
                    }
                    addNear(id, other)
                    addNear(other, id)
                } else {
                    edgeOwner[k] = Int32(id)
                }
            }
            off += 3
        }
        let v2 = method == "capital-neighbor-v2"
        var openComponents = Set<Int>()
        if v2 {
            off = 0
            while off < tr.count {
                for j in 0..<3 {
                    let a = tr[off + j], b = tr[off + (j + 1) % 3]
                    if let raw = edgeOwner[min(a, b) * n + max(a, b)], raw >= 0, let nd = nodes[off / 3] {
                        openComponents.insert(nd.component)
                    }
                }
                off += 3
            }
        }
        edgeOwner.removeAll(keepingCapacity: false)
        func open(_ id: Int) -> Bool {
            let nd = nodes[id]!
            // v11.0.0 致命修复：区域历史剧本将地图外框 2.6% 切入 blockedSeaIds 后，原 openComponents 仅收外框孤格，
            // 导致全部 11 个区域历史剧本生成 0 港口、0 海军！存在禁航带时直接以真实可航海域 nd.ocean 为准。
            if !blockedSeaIds.isEmpty { return nd.ocean && !blockedSeaIds.contains(id) }
            return v2 ? openComponents.contains(nd.component) : nd.ocean
        }
        var shoreOwners = [EdgeKey: String]()
        for p in provinces { let poly = p.polygon.asArray.map(SeaGraph.point); for i in 0..<poly.count { shoreOwners[EdgeKey(poly[i], poly[(i + 1) % poly.count])] = p.id.asString } }
        var coasts = [String: [(node: Int, shore: TravelPoint)]](), sizes = [Int: Int]()
        for id in order { let nd = nodes[id]!; sizes[nd.component, default: 0] += 1
            for i in 0..<nd.polygon.count { let a = nd.polygon[i], b = nd.polygon[(i + 1) % nd.polygon.count]; if let o = shoreOwners[EdgeKey(a, b)] { coasts[o, default: []].append((id, SeaGraph.mid(a, b))) } } }
        shoreOwners.removeAll(keepingCapacity: false)
        @inline(__always)
        func inside(_ p: TravelPoint, _ tri: TriFace) -> Bool {
            let a = tri.p0, b = tri.p1, c = tri.p2
            let s0 = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            let s1 = (c.x - b.x) * (p.y - b.y) - (c.y - b.y) * (p.x - b.x)
            let s2 = (a.x - c.x) * (p.y - c.y) - (a.y - c.y) * (p.x - c.x)
            return (s0 >= -1e-8 && s1 >= -1e-8 && s2 >= -1e-8) || (s0 <= 1e-8 && s1 <= 1e-8 && s2 <= 1e-8)
        }
        let faceGrid = UniformGrid2D(
            boxes: faceBoxes,
            minX: gMinX.isFinite ? gMinX : 0,
            minY: gMinY.isFinite ? gMinY : 0,
            maxX: gMaxX.isFinite ? gMaxX : 1000,
            maxY: gMaxY.isFinite ? gMaxY : 1000
        )
        faceBoxes.removeAll(keepingCapacity: false)
        var firstCityByProvince = [String: JS](minimumCapacity: cities.count)
        for c in cities {
            let cpid = c.provinceId.asString
            if firstCityByProvince[cpid] == nil { firstCityByProvince[cpid] = c }
        }
        var sites = [HarborSite]()
        for (pIdx, province) in provinces.enumerated() {
            if let cf = cancelFlag, (pIdx & 1023) == 0, cf.isCancelled { return [] }
            let pid = province.id.asString
            guard let city = firstCityByProvince[pid] else { continue }
            let pos = SeaGraph.point(city.position)
            var matchedCell = -1
            faceGrid.forEachInCell(x: pos.x, y: pos.y) { fi in
                if (matchedCell < 0 || fi < matchedCell) && inside(pos, faces[fi]) {
                    matchedCell = fi
                }
            }
            guard matchedCell >= 0 else { continue }
            let cell = matchedCell
            let candidates = (coasts[pid] ?? []).filter { isNear(cell, $0.node) && open($0.node) && (sizes[nodes[$0.node]!.component] ?? 0) >= 20 }
            guard let first = candidates.first else { continue }
            let component = nodes[first.node]!.component
            var seeds = [Int](), seen = Set<Int>()
            for c in candidates where nodes[c.node]!.component == component && seen.insert(c.node).inserted { seeds.append(c.node) }
            var cells = seeds, inCells = Set(seeds), q = seeds.map { ($0, 0) }, i = 0
            while i < q.count { let (id, depth) = q[i]; i += 1; if depth >= 5 { continue }
                for e in nodes[id]!.links { let nx = nodes[e.to]!; if open(nx.id) && nx.component == component && !inCells.contains(nx.id) { inCells.insert(nx.id); cells.append(nx.id); q.append((nx.id, depth + 1)) } } }
            sites.append(HarborSite(id: "port-\(pid)-\(component)", provinceId: pid, capitalId: city.id.asString, capitalCell: cell, anchor: first.node, shore: first.shore, component: component, seeds: seeds, cells: cells))
        }
        return sites
    }
}
