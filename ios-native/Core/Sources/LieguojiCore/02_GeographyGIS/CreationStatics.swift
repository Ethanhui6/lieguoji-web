import Foundation

/// 新世界交给 Swift 引擎的静态几何（src/native-bridge/native-statics.ts nativeStatics、seaStatic，
/// native-export/diplomacy-state diplomacyStatic，original-politics originalCellProvinces）。键序与网页一致。
public enum CreationStatics {
    /// originalCellProvinces：每个 Voronoi 格所属辖区（按其周围三角重心投票，海与无人之地为 −1）。
    public static func cellProvinces(_ d: TerrainDocument, elevations: [Int], provinces: [JS], scale: Double, wastelandCells: [Bool]? = nil) -> [Int] {
        let rings = provinces.map { p in p.polygon.asArray.map { TravelPoint(x: $0.x.asNumber / scale, y: $0.y.asNumber / scale) } }
        let size = 32.0, columns = Int((d.width / size).rounded(.up)), rows = Int((d.height / size).rounded(.up))
        var buckets = [[Int]](repeating: [], count: columns * rows)
        func floorInt(_ v: Double) -> Int { Int(v.rounded(.down)) }
        for (index, ring) in rings.enumerated() {
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for v in ring { minX = min(minX, v.x); minY = min(minY, v.y); maxX = max(maxX, v.x); maxY = max(maxY, v.y) }
            let r0 = max(0, floorInt(minY / size)), r1 = min(rows - 1, floorInt(maxY / size)), c0 = max(0, floorInt(minX / size)), c1 = min(columns - 1, floorInt(maxX / size))
            if r0 > r1 || c0 > c1 { continue }
            for r in r0...r1 { for c in c0...c1 { buckets[r * columns + c].append(index) } }
        }
        func locate(_ x: Double, _ y: Double) -> Int {
            let bucket = buckets[min(rows - 1, max(0, floorInt(y / size))) * columns + min(columns - 1, max(0, floorInt(x / size)))]
            for index in bucket where CreationGeography.contains(rings[index], TravelPoint(x: x, y: y)) { return index }
            return -1
        }
        let n = d.points.count
        // v38.9.6：120K 网格下原 `[[Int: Int]](repeating: [:], count: n)` 会分配 12 万个独立字典堆对象
        // （约 25MB+ 且导致 glibc arena 碎片化）。绝大多数顶点仅接触 1–3 个州郡，使用 3 槽位平铺数组 + 极少溢出字典
        // 可将峰值降至 ~2.2MB，且按州号升序平局裁决与原字典版 100% 逐位等价。
        var k0 = [Int32](repeating: -1, count: n), c0 = [Int16](repeating: 0, count: n)
        var k1 = [Int32](repeating: -1, count: n), c1 = [Int16](repeating: 0, count: n)
        var k2 = [Int32](repeating: -1, count: n), c2 = [Int16](repeating: 0, count: n)
        var overflow = [Int: [Int32: Int16]]()
        var t = 0
        while t < d.triangles.count {
            let a = d.points[d.triangles[t]], b = d.points[d.triangles[t + 1]], c = d.points[d.triangles[t + 2]]
            let owner = locate((a.0 + b.0 + c.0) / 3, (a.1 + b.1 + c.1) / 3)
            if owner >= 0 {
                let o32 = Int32(owner)
                for k in 0..<3 {
                    let cell = d.triangles[t + k]
                    if elevations[cell] < 20 { continue }
                    if k0[cell] == o32 { c0[cell] &+= 1 }
                    else if k0[cell] < 0 { k0[cell] = o32; c0[cell] = 1 }
                    else if k1[cell] == o32 { c1[cell] &+= 1 }
                    else if k1[cell] < 0 { k1[cell] = o32; c1[cell] = 1 }
                    else if k2[cell] == o32 { c2[cell] &+= 1 }
                    else if k2[cell] < 0 { k2[cell] = o32; c2[cell] = 1 }
                    else { overflow[cell, default: [:]][o32, default: 0] &+= 1 }
                }
            }
            t += 3
        }
        buckets.removeAll(keepingCapacity: false)
        var result = [Int](repeating: -1, count: n)
        for cell in 0..<n where k0[cell] >= 0 {
            if let wl = wastelandCells, cell < wl.count, wl[cell] { continue }
            var bestOwner = Int(k0[cell]), bestVotes = Int(c0[cell])
            if k1[cell] >= 0 {
                let o1 = Int(k1[cell]), v1 = Int(c1[cell])
                if v1 > bestVotes || (v1 == bestVotes && o1 < bestOwner) { bestOwner = o1; bestVotes = v1 }
            }
            if k2[cell] >= 0 {
                let o2 = Int(k2[cell]), v2 = Int(c2[cell])
                if v2 > bestVotes || (v2 == bestVotes && o2 < bestOwner) { bestOwner = o2; bestVotes = v2 }
            }
            if let extra = overflow[cell] {
                for (o, v) in extra {
                    let oi = Int(o), vi = Int(v)
                    if vi > bestVotes || (vi == bestVotes && oi < bestOwner) { bestOwner = oi; bestVotes = vi }
                }
            }
            result[cell] = bestOwner
        }
        k0.removeAll(keepingCapacity: false); c0.removeAll(keepingCapacity: false)
        k1.removeAll(keepingCapacity: false); c1.removeAll(keepingCapacity: false)
        k2.removeAll(keepingCapacity: false); c2.removeAll(keepingCapacity: false)
        overflow.removeAll(keepingCapacity: false)
        let owned = Set(result)
        for (index, ring) in rings.enumerated() where !owned.contains(index) && !ring.isEmpty {
            var sx = 0.0, sy = 0.0; for v in ring { sx += v.x }; for v in ring { sy += v.y }
            let cx = sx / Double(ring.count), cy = sy / Double(ring.count)
            var bestCell = -1, distance = Double.infinity
            for cell in 0..<n where elevations[cell] >= 20 {
                if let wl = wastelandCells, cell < wl.count, wl[cell] { continue }
                let dx = d.points[cell].0 - cx, dy = d.points[cell].1 - cy, dd = dx * dx + dy * dy
                if dd < distance { distance = dd; bestCell = cell }
            }
            if bestCell >= 0 { result[bestCell] = index }
        }
        for _ in 0..<4 { for cell in 0..<n where elevations[cell] >= 20 && result[cell] < 0 {
            if let wl = wastelandCells, cell < wl.count, wl[cell] { continue }
            let cp = d.points[cell]
            if let next = d.neighbors[cell].first(where: { nb in
                guard result[nb] >= 0, elevations[nb] >= 20 else { return false }
                let dx = d.points[nb].0 - cp.0, dy = d.points[nb].1 - cp.1
                return dx * dx + dy * dy < 900.0
            }) { result[cell] = result[next] }
        } }
        return result
    }

    /// travelFeatures47：行军格按陆海连通分块的名字（"land/0"、"sea/3"），按插入顺序编号。
    static func features(_ g: CreationGeography.Graph) -> [Int: String] {
        var out = [Int: String](), index = 0
        for id in g.order where out[id] == nil {
            let cell = g.cells[id]!, feature = (cell.land ? "land" : "sea") + "/\(index)"; index += 1
            var queue = [id]; out[id] = feature; var i = 0
            while i < queue.count { for l in g.cells[queue[i]]!.links { let to = g.cells[l.to]!; if to.land == cell.land && out[to.id] == nil { out[to.id] = feature; queue.append(to.id) } }; i += 1 }
        }
        return out
    }

    /// nativeStatics（不含 labelGrid 与 map）。`r` 为建好海陆编制后的整局。
    public static func build(_ r: JS, _ d: TerrainDocument, elevations: [Int], sea: SeaGraph, travel g: CreationGeography.Graph, wastelandCells: [Bool]? = nil, precomputedCellProvinces: [Int]? = nil) -> JS {
        buildWithBinary(r, d, elevations: elevations, sea: sea, travel: g, wastelandCells: wastelandCells, precomputedCellProvinces: precomputedCellProvinces).statics
    }

    /// v38.7.5 / v38.9.4：同步返回原始 `travelBinary`（`Data`），供进程内直接构造 `TravelGraph`；`encodeTravelBase64 == false` 时跳过约 48MB 死 Base64 分配（`NativeEngine` 存盘直出 `travelGraph` 二进制）。
    static func buildWithBinary(_ r: JS, _ d: TerrainDocument, elevations: [Int], sea: SeaGraph, travel g: CreationGeography.Graph, wastelandCells: [Bool]? = nil, precomputedCellProvinces: [Int]? = nil, encodeTravelBase64: Bool = true) -> (statics: JS, travelBinary: Data) {
        let w = r.world, provinces = w.provinces.asArray, scale = r.scale.asNumber
        var provinceIndex = [String: Int](); for (i, p) in provinces.enumerated() { provinceIndex[p.id.asString] = i }
        let ctx = r.terrainContext.provinces, cities = w.cities.asArray
        var cityPosByProvince = [String: JS]()
        for c in cities {
            let pid = c.provinceId.asString
            if cityPosByProvince[pid] == nil { cityPosByProvince[pid] = c.position }
        }
        let targets = provinces.map { p -> TravelPoint in let v = cityPosByProvince[p.id.asString] ?? p.center; return TravelPoint(x: v.x.asNumber, y: v.y.asNumber) }
        let faces = r.forceSpeed.biomePolicy.optionalString == "native-biome-face-v1" ? r.forceSpeed.faceBiomes.asArray.map { UInt8($0.asInt) } : []
        let bin = CreationGeography.travelBinary(g, scale: scale, mountain: provinces.map { ctx[$0.id.asString].mountain.isTruthy },
                                                 plateau: provinces.map { ctx[$0.id.asString].plateau.isTruthy }, targets: targets, faceBiomes: faces)
        // borders：nativeFilterProvinceCells53 的外缘邻格所属辖区（复用预计算 cellProvinces 避免全网格重复点在多边形内判定）。
        let owners = precomputedCellProvinces ?? cellProvinces(d, elevations: elevations, provinces: provinces, scale: scale, wastelandCells: wastelandCells)
        var cellsOf = [[Int]](repeating: [], count: provinces.count)
        for (cell, o) in owners.enumerated() where o >= 0 { cellsOf[o].append(cell) }
        let borders = JS.array()
        for i in provinces.indices {
            var row = [JS]()
            for cell in cellsOf[i] { for next in d.neighbors[cell] { let o = owners[next]; if o == i || o < 0 { continue }; row.append(JS(o)) } }
            borders.push(.array(row))
        }
        cellsOf.removeAll(keepingCapacity: false)
        let homeCells = JS.object()
        for (i, p) in provinces.enumerated() {
            let c = TravelPoint(x: p.center.x.asNumber, y: p.center.y.asNumber)
            homeCells[p.id.asString] = JS(CreationGeography.locate(g, c, province: i)!.id)
        }
        let o = JS.object()
        o.travel = encodeTravelBase64 ? JS(bin.base64EncodedString()) : .null; o.borders = borders; o.homeCells = homeCells
        o.diplomacy = diplomacy(r, travel: g, provinceIndex: provinceIndex)
        let sites = r.harbors.sites.asArray
        o.seaPorts = .array(sites.map { .array([$0.provinceId.clone(), JS(sea.nodes[$0.anchor.asInt]!.component)]) })
        var components = [Int](repeating: -1, count: d.triangles.count / 3)
        for n in sea.nodes.values { components[n.id] = n.component }
        let ports = sites.map { s -> JS in let c = sea.nodes[s.anchor.asInt]!.center; return .array([s.id.clone(), s.provinceId.clone(), s.anchor.clone(), JS(c.x), JS(c.y)]) }
        let seaObject = JS.object(); seaObject.components = .array(components.map { JS($0) }); seaObject.ports = .array(ports)
        o.sea = seaObject
        return (o, bin)
    }

    /// diplomacyStatic：陆地辖区（编号 1…）与水域辖区的邻接、位置，陆地辖区的陆邻与相接海块。
    static func diplomacy(_ r: JS, travel g: CreationGeography.Graph, provinceIndex: [String: Int]) -> JS {
        let geo = r.diplomaticGeography, provinces = r.world.provinces.asArray
        var coasts = [String: [Int]]()
        for wp in geo.water.asArray { for id in wp.landIds.asArray { coasts[id.asString, default: []].append(wp.id.asInt) } }
        let features = features(g)
        let land = JS.array()
        for (i, p) in provinces.enumerated() {
            var wet = [String](), seen = Set<String>()
            for cell in g.byProvince[i] { for l in g.cells[cell]!.links { let c = g.cells[l.to]!; if !c.land, let f = features[c.id], seen.insert(f).inserted { wet.append(f) } } }
            wet.sort { $0.utf16.lexicographicallyPrecedes($1.utf16) }
            let o = JS.object(); o.id = p.id.clone()
            let neighbors = p.neighbors.asArray.map { JS(provinceIndex[$0.asString]! + 1) } + (coasts[p.id.asString] ?? []).map { JS($0) }
            o.neighbors = .array(neighbors); o.land = .array(p.neighbors.asArray.map { JS(provinceIndex[$0.asString]!) })
            o.x = p.center.x.clone(); o.y = p.center.y.clone(); o.wet = .array(wet.map { JS($0) })
            land.push(o)
        }
        let water = JS.array()
        for wp in geo.water.asArray {
            let o = JS.object(); o.id = wp.id.clone()
            o.neighbors = .array(wp.landIds.asArray.map { JS(provinceIndex[$0.asString]! + 1) } + wp.neighbors.asArray.map { $0.clone() })
            o.x = wp.center.x.clone(); o.y = wp.center.y.clone()
            water.push(o)
        }
        let o = JS.object(); o.land = land; o.water = water
        return o
    }
}
