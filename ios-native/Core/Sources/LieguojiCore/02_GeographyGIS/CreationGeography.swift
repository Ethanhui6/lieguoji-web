import Foundation

/// ECMAScript Number::toString(10)：最短往返数字，按 JS 规则选择定点或指数写法（1e21 起、1e-7 以下用指数）。
/// Swift 的 description 给出同样的最短数字，这里只换写法。
func jsNumberText(_ v: Double) -> String {
    if v.isNaN { return "NaN" }
    if v.isInfinite { return v < 0 ? "-Infinity" : "Infinity" }
    if v == 0 { return "0" }
    if v == v.rounded() && abs(v) < 1e21 { return abs(v) < 9.2e18 ? String(Int64(v)) : bigInteger(v) }
    let sign = v < 0 ? "-" : ""
    let text = "\(abs(v))"
    // 拆成数字串与十进制指数：value = 0.d1d2…dk × 10^n。
    var mantissa = Substring(text), exp = 0
    if let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }) { mantissa = text[..<e]; exp = Int(text[text.index(after: e)...].replacingOccurrences(of: "+", with: ""))! }
    var digits = "", pointAt = mantissa.count
    if let dot = mantissa.firstIndex(of: ".") { pointAt = mantissa.distance(from: mantissa.startIndex, to: dot) }
    digits = mantissa.replacingOccurrences(of: ".", with: "")
    var n = pointAt + exp
    // 去掉前导与末尾的零。
    while digits.hasPrefix("0") && digits.count > 1 { digits.removeFirst(); n -= 1 }
    while digits.hasSuffix("0") && digits.count > 1 { digits.removeLast() }
    let k = digits.count
    if k <= n && n <= 21 { return sign + digits + String(repeating: "0", count: n - k) }
    if 0 < n && n <= 21 { return sign + digits.prefix(n) + "." + digits.dropFirst(n) }
    if -6 < n && n <= 0 { return sign + "0." + String(repeating: "0", count: -n) + digits }
    let e = n - 1
    let head = String(digits.prefix(1)), tail: String = k > 1 ? "." + String(digits.dropFirst(1)) : ""
    let power: String = (e < 0 ? "-" : "+") + String(abs(e))
    return sign + head + tail + "e" + power
}
private func bigInteger(_ v: Double) -> String {
    // 9.2e18 ≤ |v| < 1e21 的整数：用十进制大数展开。
    var x = abs(v), out = [Character]()
    while x >= 1 { let q = (x / 10).rounded(.down); out.append(Character(String(Int(x - q * 10)))); x = q }
    return (v < 0 ? "-" : "") + String(out.reversed())
}

/// 新世界地理（war30-geography geographyBinding、army-travel47-graph buildArmyTravelGraph47、
/// army-presence47 initialArmyPositions47、native-statics 的 travel.bin）。
public enum CreationGeography {
    /// geographyBinding：地形与辖区轮廓 JSON 文本的长度与两个 32 位散列（v39.1.5 零堆分配栈整数喂哈希，与 JS 版 100% 逐位一致且提速 ~10×）。
    static func binding(_ d: TerrainDocument, elevations: [Int], provinces: [JS]) -> String {
        var a: UInt32 = 2166136261, b: UInt32 = 0x9e3779b9, length = 0
        var intBuf = [UInt8](repeating: 0, count: 24)
        @inline(__always) func feedASCII(_ byte: UInt8) {
            let x = UInt32(byte)
            a = (a ^ x) &* 16777619
            b = (b ^ x) &* 0x85ebca6b
            b ^= b >> 13
            length &+= 1
        }
        @inline(__always) func feed(_ s: String) {
            for c in s.utf16 { let x = UInt32(c); a = (a ^ x) &* 16777619; b = (b ^ x) &* 0x85ebca6b; b ^= b >> 13 }
            length &+= s.utf16.count
        }
        @inline(__always) func feedInt64(_ v: Int64) {
            if v == 0 { feedASCII(48); return }
            var n = v.magnitude
            if v < 0 { feedASCII(45) }
            var k = 0
            while n > 0 {
                intBuf[k] = UInt8(48 &+ (n % 10))
                n /= 10
                k &+= 1
            }
            while k > 0 {
                k &-= 1
                feedASCII(intBuf[k])
            }
        }
        @inline(__always) func feedNum(_ v: Double) {
            if v == 0 { feedASCII(48); return }
            if v.isFinite && v == v.rounded() && abs(v) < 9.2e18 {
                feedInt64(Int64(v))
                return
            }
            feed(jsNumberText(v))
        }
        feedASCII(91) // '['
        feedNum(d.width); feedASCII(44) // ','
        feedNum(d.height); feed(",[")
        for (i, p) in d.points.enumerated() {
            if i > 0 { feedASCII(44) }
            feedASCII(91); feedNum(p.0); feedASCII(44); feedNum(p.1); feedASCII(93)
        }
        feed("],[")
        for (i, t) in d.triangles.enumerated() {
            if i > 0 { feedASCII(44) }
            feedInt64(Int64(t))
        }
        feed("],[")
        for (i, h) in elevations.enumerated() {
            if i > 0 { feedASCII(44) }
            feedInt64(Int64(h))
        }
        feed("],[")
        for (i, p) in provinces.enumerated() {
            if i > 0 { feedASCII(44) }
            let row = JS.array([p.id, p.polygon, p.neighbors]); feed(row.json)
        }
        feed("]]")
        return "\(length):\(String(a, radix: 16)):\(String(b, radix: 16))"
    }

    public struct Link { public let to: Int; public let gate: TravelPoint; public let distance: Double; public let toGate: Double }
    public final class Cell {
        public let id: Int, face: Int, land: Bool, province: Int, center: TravelPoint, polygon: [TravelPoint]
        public var links = [Link]()
        init(id: Int, face: Int, land: Bool, province: Int, center: TravelPoint, polygon: [TravelPoint]) {
            self.id = id; self.face = face; self.land = land; self.province = province; self.center = center; self.polygon = polygon
        }
    }
    /// buildArmyTravelGraph47 的结果：按插入顺序的格子（陆面在前、海面在后），以及各辖区的格子。
    public struct Graph {
        public let order: [Int], cells: [Int: Cell], byProvince: [[Int]]
    }

    static func contains(_ poly: [TravelPoint], _ p: TravelPoint) -> Bool {
        var inside = false, j = poly.count - 1
        for i in 0..<poly.count { let a = poly[i], b = poly[j]; if (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }; j = i }
        return inside
    }

    /// 结构化行军图构建失败码（v38.9.2），供诊断与降级弹窗使用。
    public enum TravelBuildFailure: String, Error, Sendable {
        case unassignedFace
        case ambiguousFace
        case emptyProvince
        case areaMismatch
        case nonManifoldEdge
        case cancelled
    }

    private struct TriKey: Hashable {
        let a: UInt32
        let b: UInt32
        let c: UInt32
        @inline(__always) init(_ x0: Int, _ x1: Int, _ x2: Int) {
            var a = UInt32(truncatingIfNeeded: x0)
            var b = UInt32(truncatingIfNeeded: x1)
            var c = UInt32(truncatingIfNeeded: x2)
            if a > b { swap(&a, &b) }
            if b > c { swap(&b, &c) }
            if a > b { swap(&a, &b) }
            self.a = a; self.b = b; self.c = c
        }
    }

    public static func travelGraph(_ d: TerrainDocument, elevations: [Int], provinces: [JS], sea: SeaGraph, allowWasteland: Bool = false) -> Graph { buildTravel(d, elevations: elevations, provinces: provinces, sea: sea, allowWasteland: allowWasteland)! }
    /// 同上；陆面无法唯一归属辖区或面积不符时为 nil（网页抛出含“辖区”的错误，建世界时加州数重试）。
    /// v9.0.0：`allowWasteland = true` 时，剧本外无人之地陆面不纳入行军图，物理杜绝任何陆海部队进入、穿越或登岸！
    public static func buildTravel(_ d: TerrainDocument, elevations: [Int], provinces: [JS], sea: SeaGraph, allowWasteland: Bool = false, precomputedFaces: [Regions.Face]? = nil, cancelFlag: CancellationFlag? = nil) -> Graph? {
        if case .success(let g) = buildTravelDetailed(d, elevations: elevations, provinces: provinces, sea: sea, allowWasteland: allowWasteland, precomputedFaces: precomputedFaces, cancelFlag: cancelFlag) {
            return g
        }
        return nil
    }

    /// v38.9.2 / v39.0.7：复用预计算 `faces`（直读 `triangleIndex` 省去 24 万项 `TriKey` 哈希）、直传 `precomputedFaceProvince`
    /// 跳过 95% 内部陆面射线判定，并用平铺 `[Cell?]` 取代 24 万项字典查询。
    public static func buildTravelDetailed(
        _ d: TerrainDocument,
        elevations: [Int],
        provinces: [JS],
        sea: SeaGraph,
        allowWasteland: Bool = false,
        precomputedFaces: [Regions.Face]? = nil,
        precomputedFaceProvince: [Int]? = nil,
        cancelFlag: CancellationFlag? = nil
    ) -> Result<Graph, TravelBuildFailure> {
        let scale = 1000 / max(d.width, d.height)
        struct Group { let poly: [TravelPoint]; let minX: Double, maxX: Double, minY: Double, maxY: Double }
        let groups = provinces.map { p -> Group in
            let poly = p.polygon.asArray.map { TravelPoint(x: $0.x.asNumber, y: $0.y.asNumber) }
            var x0 = Double.infinity, x1 = -Double.infinity, y0 = Double.infinity, y1 = -Double.infinity
            for pt in poly {
                if pt.x < x0 { x0 = pt.x }; if pt.x > x1 { x1 = pt.x }
                if pt.y < y0 { y0 = pt.y }; if pt.y > y1 { y1 = pt.y }
            }
            return Group(poly: poly, minX: x0, maxX: x1, minY: y0, maxY: y1)
        }
        let gridDim = provinces.count > 1600 ? 128 : (provinces.count > 480 ? 64 : 32)
        let gridDimD = Double(gridDim)
        @inline(__always) func bin(_ v: Double) -> Int { min(gridDim - 1, max(0, Int((v / 1000 * gridDimD).rounded(.down)))) }
        var bins = [[Int]](repeating: [], count: gridDim * gridDim)
        for (k, g) in groups.enumerated() {
            let y0 = bin(g.minY), y1 = bin(g.maxY), x0 = bin(g.minX), x1 = bin(g.maxX)
            for y in y0...y1 {
                let rowOff = y * gridDim
                for x in x0...x1 { bins[rowOff + x].append(k) }
            }
        }
        let landFaces = precomputedFaces ?? Regions.landFaces(d, elevations, cancelFlag: cancelFlag)
        if cancelFlag?.isCancelled == true { return .failure(.cancelled) }
        let needSources = landFaces.contains { $0.triangleIndex < 0 }
        var sources = [TriKey: Int]()
        if needSources {
            sources.reserveCapacity(d.triangles.count / 3)
            var t = 0
            while t < d.triangles.count {
                if let cf = cancelFlag, ((t / 3) & 1023) == 0, cf.isCancelled { return .failure(.cancelled) }
                sources[TriKey(d.triangles[t], d.triangles[t + 1], d.triangles[t + 2])] = t / 3
                t += 3
            }
        }
        let triCount = d.triangles.count / 3
        let maxCellId = max(1, triCount * 2)
        var cellTable = [Cell?](repeating: nil, count: maxCellId)
        var cells = [Int: Cell](minimumCapacity: landFaces.count + sea.order.count)
        var order = [Int](); order.reserveCapacity(landFaces.count + sea.order.count)
        var byProvince = [[Int]](repeating: [], count: provinces.count)
        var areas = [Double](repeating: 0, count: provinces.count)
        var faceToLandCell = [Cell?](repeating: nil, count: landFaces.count)
        var strictInteriorLand = [Bool](repeating: false, count: landFaces.count)
        let elevCount = elevations.count
        let hasPreProv = (precomputedFaceProvince?.count == landFaces.count)
        for (fi, face) in landFaces.enumerated() {
            if let cf = cancelFlag, (fi & 1023) == 0, cf.isCancelled { return .failure(.cancelled) }
            let id: Int
            if face.triangleIndex >= 0 {
                id = face.triangleIndex
            } else if face.source.count == 3, let hit = sources[TriKey(face.source[0], face.source[1], face.source[2])] {
                id = hit
            } else {
                return .failure(.unassignedFace)
            }
            let polygon = face.ring.map { TravelPoint(x: $0.x * scale, y: $0.y * scale) }
            var sx = 0.0, sy = 0.0; for p in polygon { sx += p.x; sy += p.y }
            let center = TravelPoint(x: sx / Double(polygon.count), y: sy / Double(polygon.count))
            let bucket = bins[bin(center.y) * gridDim + bin(center.x)]
            var matched = -1
            var matchCount = 0
            if hasPreProv, let pred = precomputedFaceProvince?[fi] {
                if pred < 0 && allowWasteland {
                    continue
                }
                if pred >= 0 && pred < groups.count {
                    let pg = groups[pred]
                    if center.x >= pg.minX && center.x <= pg.maxX && center.y >= pg.minY && center.y <= pg.maxY {
                        var otherOverlap = false
                        for k in bucket where k != pred {
                            let g = groups[k]
                            if center.x >= g.minX && center.x <= g.maxX && center.y >= g.minY && center.y <= g.maxY {
                                otherOverlap = true; break
                            }
                        }
                        if !otherOverlap {
                            matched = pred
                            matchCount = 1
                        }
                    }
                }
            }
            if matchCount == 0 {
                for k in bucket {
                    let g = groups[k]
                    if center.x < g.minX || center.x > g.maxX || center.y < g.minY || center.y > g.maxY { continue }
                    if contains(g.poly, center) {
                        matched = k
                        matchCount += 1
                        if matchCount > 1 { break }
                    }
                }
            }
            if matchCount == 0 {
                if allowWasteland { continue }
                return .failure(.unassignedFace)
            }
            if matchCount != 1 { return .failure(.ambiguousFace) }
            areas[matched] += CreationForces.polygonArea(polygon)
            let cell = Cell(id: id * 2, face: id, land: true, province: matched, center: center, polygon: polygon)
            if cell.id < maxCellId { cellTable[cell.id] = cell }
            faceToLandCell[fi] = cell
            if face.source.count == 3 {
                let s0 = face.source[0], s1 = face.source[1], s2 = face.source[2]
                if s0 >= 0 && s0 < elevCount && s1 >= 0 && s1 < elevCount && s2 >= 0 && s2 < elevCount
                    && elevations[s0] > 20 && elevations[s1] > 20 && elevations[s2] > 20 {
                    strictInteriorLand[fi] = true
                }
            }
            cells[cell.id] = cell; order.append(cell.id); byProvince[matched].append(cell.id)
        }
        for (k, g) in groups.enumerated() {
            if byProvince[k].isEmpty { return .failure(.emptyProvince) }
            if abs(areas[k] - CreationForces.polygonArea(g.poly)) > max(1e-7, areas[k] * 1e-7) { return .failure(.areaMismatch) }
        }
        sources.removeAll(keepingCapacity: false)
        bins.removeAll(keepingCapacity: false)
        var seaCellByTri = [Cell?](repeating: nil, count: max(1, triCount))
        var strictInteriorSea = [Bool](repeating: false, count: max(1, triCount))
        let tr = d.triangles
        for nid in sea.order {
            let n = sea.nodes[nid]!
            let cell = Cell(id: n.id * 2 + 1, face: n.id, land: false, province: -1, center: n.center, polygon: n.polygon)
            if cell.id < maxCellId { cellTable[cell.id] = cell }
            if nid >= 0 && nid < triCount {
                seaCellByTri[nid] = cell
                let off = nid * 3
                if off + 2 < tr.count {
                    let v0 = tr[off], v1 = tr[off + 1], v2 = tr[off + 2]
                    if v0 < elevCount && v1 < elevCount && v2 < elevCount
                        && elevations[v0] < 20 && elevations[v1] < 20 && elevations[v2] < 20 {
                        strictInteriorSea[nid] = true
                    }
                }
            }
            cells[cell.id] = cell; order.append(cell.id)
        }
        // v39.1.4 严格内陆/深海直连快路径：90%+ 内部三角跳过 EdgeKey 哈希字典直接沿拓扑邻接建边，仅 ~8% 海岸线三角入小字典！
        @inline(__always)
        func sharedSegment(_ pa: [TravelPoint], _ pb: [TravelPoint]) -> (TravelPoint, TravelPoint)? {
            var p0: TravelPoint? = nil
            for a in pa {
                let ax = a.x == 0 ? 0.0 : a.x, ay = a.y == 0 ? 0.0 : a.y
                for b in pb {
                    let bx = b.x == 0 ? 0.0 : b.x, by = b.y == 0 ? 0.0 : b.y
                    if ax == bx && ay == by {
                        if let first = p0 {
                            if first.x != a.x || first.y != a.y { return (first, a) }
                        } else {
                            p0 = a
                        }
                        break
                    }
                }
            }
            return nil
        }
        var boundaryCells = [Cell]()
        boundaryCells.reserveCapacity(order.count / 6 + 64)
        for fi in landFaces.indices {
            if let cf = cancelFlag, (fi & 1023) == 0, cf.isCancelled { return .failure(.cancelled) }
            guard let cellA = faceToLandCell[fi] else { continue }
            let intA = strictInteriorLand[fi]
            if !intA { boundaryCells.append(cellA) }
            for nb in landFaces[fi].neighbors where fi < nb {
                guard intA || strictInteriorLand[nb], let cellB = faceToLandCell[nb] else { continue }
                guard let (a, b) = sharedSegment(cellA.polygon, cellB.polygon) else { continue }
                if jsHypot(a.x - b.x, a.y - b.y) <= 0 { continue }
                let gate = TravelPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                let left = jsHypot(cellA.center.x - gate.x, cellA.center.y - gate.y)
                let right = jsHypot(cellB.center.x - gate.x, cellB.center.y - gate.y)
                cellA.links.append(Link(to: cellB.id, gate: gate, distance: left + right, toGate: left))
                cellB.links.append(Link(to: cellA.id, gate: gate, distance: left + right, toGate: right))
            }
        }
        for (si, nid) in sea.order.enumerated() {
            if let cf = cancelFlag, (si & 1023) == 0, cf.isCancelled { return .failure(.cancelled) }
            guard nid >= 0 && nid < triCount, let cellA = seaCellByTri[nid], let sn = sea.nodes[nid] else { continue }
            let intA = strictInteriorSea[nid]
            if !intA { boundaryCells.append(cellA) }
            for lk in sn.links where nid < lk.to {
                guard lk.to >= 0 && lk.to < triCount, (intA || strictInteriorSea[lk.to]), let cellB = seaCellByTri[lk.to] else { continue }
                guard let (a, b) = sharedSegment(cellA.polygon, cellB.polygon) else { continue }
                if jsHypot(a.x - b.x, a.y - b.y) <= 0 { continue }
                let gate = TravelPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                let left = jsHypot(cellA.center.x - gate.x, cellA.center.y - gate.y)
                let right = jsHypot(cellB.center.x - gate.x, cellB.center.y - gate.y)
                cellA.links.append(Link(to: cellB.id, gate: gate, distance: left + right, toGate: left))
                cellB.links.append(Link(to: cellA.id, gate: gate, distance: left + right, toGate: right))
            }
        }
        faceToLandCell.removeAll(keepingCapacity: false)
        seaCellByTri.removeAll(keepingCapacity: false)
        var edges = [SeaGraph.EdgeKey: (cell: Cell, paired: Bool)](minimumCapacity: boundaryCells.count * 2)
        for (bi, cell) in boundaryCells.enumerated() {
            if let cf = cancelFlag, (bi & 1023) == 0, cf.isCancelled { return .failure(.cancelled) }
            for i in 0..<cell.polygon.count {
                let a = cell.polygon[i], b = cell.polygon[(i + 1) % cell.polygon.count]
                if jsHypot(a.x - b.x, a.y - b.y) <= 0 { continue }
                let k = SeaGraph.EdgeKey(a, b)
                guard let old = edges[k] else { edges[k] = (cell, false); continue }
                guard !old.paired && old.cell.id != cell.id else { return .failure(.nonManifoldEdge) }
                edges[k] = (old.cell, true)
                if !old.cell.land && !cell.land && !sea.nodes[old.cell.face]!.links.contains(where: { $0.to == cell.face }) { continue }
                if old.cell.land != cell.land && !sea.blockedSeaIds.isEmpty {
                    let seaFace = old.cell.land ? cell.face : old.cell.face
                    if sea.blockedSeaIds.contains(seaFace) { continue }
                }
                let gate = TravelPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                let left = jsHypot(old.cell.center.x - gate.x, old.cell.center.y - gate.y), right = jsHypot(cell.center.x - gate.x, cell.center.y - gate.y)
                old.cell.links.append(Link(to: cell.id, gate: gate, distance: left + right, toGate: left))
                cell.links.append(Link(to: old.cell.id, gate: gate, distance: left + right, toGate: right))
            }
        }
        edges.removeAll(keepingCapacity: false)
        boundaryCells.removeAll(keepingCapacity: false)
        // 零分配原地稳定插入排序（每格仅 3–4 条边，省去 48 万次临时数组分配）
        for id in order {
            let c = (id < maxCellId ? cellTable[id] : nil) ?? cells[id]!
            let lc = c.links.count
            if lc > 1 {
                var i = 1
                while i < lc {
                    let cur = c.links[i]
                    var j = i - 1
                    while j >= 0 && c.links[j].to > cur.to {
                        c.links[j + 1] = c.links[j]
                        j -= 1
                    }
                    c.links[j + 1] = cur
                    i += 1
                }
            }
        }
        return .success(Graph(order: order, cells: cells, byProvince: byProvince))
    }

    /// insideTravelCell47：多边形内或边上（1e-8）。
    static func inside(_ cell: Cell, _ p: TravelPoint) -> Bool {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in cell.polygon { minX = min(minX, v.x); maxX = max(maxX, v.x); minY = min(minY, v.y); maxY = max(maxY, v.y) }
        if p.x < minX - 1e-8 || p.x > maxX + 1e-8 || p.y < minY - 1e-8 || p.y > maxY + 1e-8 { return false }
        if contains(cell.polygon, p) { return true }
        for i in 0..<cell.polygon.count {
            let a = cell.polygon[i], b = cell.polygon[(i + 1) % cell.polygon.count], dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy
            let t = len2 != 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2)) : 0
            if jsHypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy)) <= 1e-8 { return true }
        }
        return false
    }
    /// locateTravelCell47（限定辖区）：包含该点的最小编号格子。
    static func locate(_ g: Graph, _ p: TravelPoint, province: Int) -> Cell? {
        var found: Cell?
        for id in g.byProvince[province] { let c = g.cells[id]!; if (found == nil || c.id < found!.id) && inside(c, p) { found = c } }
        return found
    }

    /// initialArmyPositions47：每支军队停在其所在辖区中心所在的格子上。
    static func armyPositions(_ r: JS, graph g: Graph, binding: String) -> JS {
        let index = Dictionary(uniqueKeysWithValues: r.world.provinces.asArray.enumerated().map { ($0.element.id.asString, $0.offset) })
        let records = JS.object()
        for a in r.world.armies.asArray {
            let pi = index[a.provinceId.asString]!, center = r.world.provinces[pi].center
            let point = TravelPoint(x: center.x.asNumber, y: center.y.asNumber)
            let cell = locate(g, point, province: pi)!
            let o = JS.object(), origin = JS.object()
            origin.x = JS(point.x); origin.y = JS(point.y)
            o.version = JS(1); o.armyId = a.id; o.origin = origin; o.nodes = .array([JS(cell.id)]); o.leg = JS(0); o.offset = JS(0); o.crossed = JS(false); o.status = JS("arrived")
            records[a.id.asString] = o
        }
        let v = JS.object(); v.version = JS(1); v.binding = JS(binding); v.revision = JS(0); v.records = records
        return v
    }

    /// native-statics travel.bin（布局见 TravelGraph）。`mountain`/`plateau`/`targets` 按辖区顺序，`faceBiomes` 为 forceSpeed.faceBiomes。
    /// native-war/army-path nativeArmyCellDistance（单精度八向距离）。
    static func cellDistance(_ a: TravelPoint, _ b: TravelPoint) -> Double {
        let f = Native.fr, dx = abs(f(f(a.x) - f(b.x))), dy = abs(f(f(a.y) - f(b.y)))
        return f(f(dx + dy) + f(min(dx, dy) * f(-0.5859999656677246)))
    }
    /// nativeArmyRouteCost(d, 非海路, 不偏好港口)：至少 0.05。
    static func routeCost(_ d: Double) -> Double { let f = Native.fr; return f(max(f(0.05), f(f(d) * 1)) + 0) }

    static func travelBinary(_ g: Graph, scale: Double, mountain: [Bool], plateau: [Bool], targets: [TravelPoint], faceBiomes: [UInt8]) -> Data {
        let ids = g.order.sorted()
        let maxId = (ids.last ?? 0) + 1
        var indexTable = [Int32](repeating: -1, count: max(1, maxId))
        var orderedCells = [Cell]()
        orderedCells.reserveCapacity(ids.count)
        var links = 0
        for (i, id) in ids.enumerated() {
            let c = g.cells[id]!
            orderedCells.append(c)
            if id >= 0 && id < maxId { indexTable[id] = Int32(i) }
            links += c.links.count
        }
        let totalBytes = 24 + ids.count * 32 + 4 + links * 44 + mountain.count * 18 + faceBiomes.count
        var out = Data(count: totalBytes)
        out.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            var off = 0
            @inline(__always) func putU32(_ v: UInt32) {
                var x = v.littleEndian
                base.advanced(by: off).copyMemory(from: &x, byteCount: 4)
                off += 4
            }
            @inline(__always) func putI32(_ v: Int) { putU32(UInt32(bitPattern: Int32(truncatingIfNeeded: v))) }
            @inline(__always) func putF64(_ v: Double) {
                var x = v.bitPattern.littleEndian
                base.advanced(by: off).copyMemory(from: &x, byteCount: 8)
                off += 8
            }
            @inline(__always) func putU8(_ v: UInt8) {
                base.storeBytes(of: v, toByteOffset: off, as: UInt8.self)
                off += 1
            }
            putU32(0x5654474c); putU32(1); putU32(UInt32(ids.count)); putU32(UInt32(links)); putU32(UInt32(mountain.count)); putU32(UInt32(faceBiomes.count))
            var k = 0
            for (i, id) in ids.enumerated() {
                let c = orderedCells[i]
                putI32(id); putI32(c.face); putI32(c.province); putF64(c.center.x); putF64(c.center.y); putU32(UInt32(k))
                k += c.links.count
            }
            putU32(UInt32(k))
            let invScale = 1.0 / scale
            for a in orderedCells {
                let ax = a.center.x * invScale, ay = a.center.y * invScale
                for l in a.links {
                    let bIdx = Int(indexTable[l.to])
                    let b = orderedCells[bIdx]
                    let d = cellDistance(TravelPoint(x: ax, y: ay), TravelPoint(x: b.center.x * invScale, y: b.center.y * invScale))
                    let cost = routeCost(d)
                    putI32(bIdx); putF64(l.gate.x); putF64(l.gate.y); putF64(l.distance); putF64(l.toGate); putF64(cost)
                }
            }
            for i in mountain.indices {
                putU8(mountain[i] ? 1 : 0); putU8(plateau[i] ? 1 : 0); putF64(targets[i].x); putF64(targets[i].y)
            }
            if !faceBiomes.isEmpty {
                faceBiomes.withUnsafeBytes { fb in
                    if let src = fb.baseAddress { base.advanced(by: off).copyMemory(from: src, byteCount: faceBiomes.count) }
                }
                off += faceBiomes.count
            }
        }
        return out
    }
}
