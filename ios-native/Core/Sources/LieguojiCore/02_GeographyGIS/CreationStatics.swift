import Foundation

/// 新世界交给 Swift 引擎的静态几何（src/native-bridge/native-statics.ts nativeStatics、seaStatic，
/// native-export/diplomacy-state diplomacyStatic，original-politics originalCellProvinces）。键序与网页一致。
public enum CreationStatics {
    /// originalCellProvinces：每个 Voronoi 格所属辖区（按其周围三角重心投票，海与无人之地为 −1）。
    /// v39.0.7：预计算每个州郡包围盒 AABB + 16 单元细桶，跳过 ~90% 无关射线判定，100% 逐位等价。
    public static func cellProvinces(_ d: TerrainDocument, elevations: [Int], provinces: [JS], scale: Double, wastelandCells: [Bool]? = nil, precomputedTravel: CreationGeography.Graph? = nil) -> [Int] {
        let invScale = 1.0 / scale
        return cellProvinces(d, elevations: elevations, count: provinces.count, wastelandCells: wastelandCells,
                             precomputedTravel: precomputedTravel) { index in
            provinces[index].polygon.asArray.map { TravelPoint(x: $0.x.asNumber * invScale, y: $0.y.asNumber * invScale) }
        }
    }

    /// 舆图预览直接使用分区环，避免为几千州的每个节点组装 JS 对象。保持与 Creation.base 相同的换算顺序。
    static func cellProvinces(_ d: TerrainDocument, elevations: [Int], regions: [Regions.Region],
                              wastelandCells: [Bool]? = nil, faces: [Regions.Face]? = nil) -> [Int] {
        let scale = 1000 / max(d.width, d.height)
        let invScale = 1.0 / scale
        var triangles: [Int32]?
        if let faces {
            var bindings = [Int32](repeating: -2, count: d.triangles.count / 3)
            for (index, region) in regions.enumerated() {
                for member in region.members where faces.indices.contains(member) {
                    let tri = faces[member].triangleIndex
                    if bindings.indices.contains(tri) { bindings[tri] = Int32(index) }
                }
            }
            triangles = bindings
        }
        return cellProvinces(d, elevations: elevations, count: regions.count, wastelandCells: wastelandCells,
                             precomputedTravel: nil, triangles: triangles) { index in
            regions[index].ring.map { TravelPoint(x: $0.x * scale * invScale, y: $0.y * scale * invScale) }
        }
    }

    private static func cellProvinces(_ d: TerrainDocument, elevations: [Int], count: Int, wastelandCells: [Bool]?,
                                      precomputedTravel: CreationGeography.Graph?, triangles: [Int32]? = nil, ringAt: (Int) -> [TravelPoint]) -> [Int] {
        struct RingBox { let ring: [TravelPoint]; let minX: Double, minY: Double, maxX: Double, maxY: Double }
        var ringBoxes = [RingBox]()
        ringBoxes.reserveCapacity(count)
        let size = 16.0, columns = max(1, Int((d.width / size).rounded(.up))), rows = max(1, Int((d.height / size).rounded(.up)))
        var buckets = [[Int]](repeating: [], count: columns * rows)
        @inline(__always) func floorInt(_ v: Double) -> Int { Int(v.rounded(.down)) }
        for index in 0..<count {
            let ring = ringAt(index)
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for v in ring {
                if v.x < minX { minX = v.x }; if v.x > maxX { maxX = v.x }
                if v.y < minY { minY = v.y }; if v.y > maxY { maxY = v.y }
            }
            ringBoxes.append(RingBox(ring: ring, minX: minX, minY: minY, maxX: maxX, maxY: maxY))
            let r0 = max(0, floorInt(minY / size)), r1 = min(rows - 1, floorInt(maxY / size)), c0 = max(0, floorInt(minX / size)), c1 = min(columns - 1, floorInt(maxX / size))
            if r0 > r1 || c0 > c1 { continue }
            for r in r0...r1 {
                let off = r * columns
                for c in c0...c1 { buckets[off + c].append(index) }
            }
        }
        @inline(__always) func locate(_ x: Double, _ y: Double) -> Int {
            let bucket = buckets[min(rows - 1, max(0, floorInt(y / size))) * columns + min(columns - 1, max(0, floorInt(x / size)))]
            let pt = TravelPoint(x: x, y: y)
            for index in bucket {
                let rb = ringBoxes[index]
                if x < rb.minX || x > rb.maxX || y < rb.minY || y > rb.maxY { continue }
                if CreationGeography.contains(rb.ring, pt) { return index }
            }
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
        let triCount = d.triangles.count / 3
        var triProv: [Int32]? = triangles
        if let g = precomputedTravel {
            var tp = [Int32](repeating: -2, count: triCount)
            for id in g.order {
                guard let c = g.cells[id], c.land, c.face >= 0 && c.face < triCount else { continue }
                tp[c.face] = Int32(c.province)
            }
            triProv = tp
        }
        var t = 0
        while t < d.triangles.count {
            let i0 = d.triangles[t], i1 = d.triangles[t + 1], i2 = d.triangles[t + 2]
            let e0 = elevations[i0], e1 = elevations[i1], e2 = elevations[i2]
            if e0 < 20 && e1 < 20 && e2 < 20 { t += 3; continue }
            let owner: Int
            if let tp = triProv, e0 >= 20 && e1 >= 20 && e2 >= 20 {
                let fast = tp[t / 3]
                if fast >= 0 {
                    owner = Int(fast)
                } else {
                    let a = d.points[i0], b = d.points[i1], c = d.points[i2]
                    owner = locate((a.0 + b.0 + c.0) / 3, (a.1 + b.1 + c.1) / 3)
                }
            } else {
                let a = d.points[i0], b = d.points[i1], c = d.points[i2]
                owner = locate((a.0 + b.0 + c.0) / 3, (a.1 + b.1 + c.1) / 3)
            }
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
        for (index, rb) in ringBoxes.enumerated() where !owned.contains(index) && !rb.ring.isEmpty {
            let ring = rb.ring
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

    /// travelFeatures47：行军格按陆海连通分块（v39.0.7：以平铺 `[Int32]` 与 `[Cell?]` 取代 24 万项 `[Int: String]` 堆字典，直降 ~45MB 峰值并提速 10×）。
    static func featureComponents(_ g: CreationGeography.Graph) -> (compById: [Int32], cellById: [CreationGeography.Cell?]) {
        let maxId = (g.order.max() ?? 0) + 1
        var cellById = [CreationGeography.Cell?](repeating: nil, count: max(1, maxId))
        for (id, cell) in g.cells where id >= 0 && id < maxId { cellById[id] = cell }
        var compById = [Int32](repeating: -1, count: max(1, maxId))
        var nextComp: Int32 = 0
        var queue = [Int]()
        queue.reserveCapacity(4096)
        for id in g.order {
            guard id >= 0 && id < maxId, compById[id] < 0, let startCell = cellById[id] else { continue }
            let cid = nextComp; nextComp &+= 1
            let isLand = startCell.land
            queue.removeAll(keepingCapacity: true)
            queue.append(id); compById[id] = cid
            var head = 0
            while head < queue.count {
                let u = queue[head]; head += 1
                guard let uCell = cellById[u] else { continue }
                for l in uCell.links {
                    let toId = l.to
                    guard toId >= 0 && toId < maxId, compById[toId] < 0, let toCell = cellById[toId], toCell.land == isLand else { continue }
                    compById[toId] = cid
                    queue.append(toId)
                }
            }
        }
        return (compById, cellById)
    }

    /// nativeStatics（不含 labelGrid 与 map）。`r` 为建好海陆编制后的整局。
    public static func build(_ r: JS, _ d: TerrainDocument, elevations: [Int], sea: SeaGraph, travel g: CreationGeography.Graph, wastelandCells: [Bool]? = nil, precomputedCellProvinces: [Int]? = nil) -> JS {
        buildWithBinary(r, d, elevations: elevations, sea: sea, travel: g, wastelandCells: wastelandCells, precomputedCellProvinces: precomputedCellProvinces).statics
    }

    /// Four consecutive triangle IDs per byte, low pair first.
    static func landformBands(triangles: [Int], elevations: [Int]) -> String {
        let count = triangles.count / 3
        var bytes = [UInt8](repeating: 0, count: (count + 3) / 4)
        for face in 0..<count {
            let offset = face * 3
            let band = Landform.grade(elevations[triangles[offset]], elevations[triangles[offset + 1]],
                                      elevations[triangles[offset + 2]])
            bytes[face / 4] |= band << ((face & 3) * 2)
        }
        return Data(bytes).base64EncodedString()
    }

    /// v38.7.5 / v38.9.4 / v39.0.7：同步返回原始 `travelBinary`（`Data`）并复用 `precomputedFaceBiomes` 跳过 24 万项 `JS` 拆箱。
    static func buildWithBinary(_ r: JS, _ d: TerrainDocument, elevations: [Int], sea: SeaGraph, travel g: CreationGeography.Graph, wastelandCells: [Bool]? = nil, precomputedCellProvinces: [Int]? = nil, precomputedFaceBiomes: [UInt8]? = nil, encodeTravelBase64: Bool = true) -> (statics: JS, travelBinary: Data) {
        let w = r.world, provinces = w.provinces.asArray, scale = r.scale.asNumber
        var provinceIndex = [String: Int](); for (i, p) in provinces.enumerated() { provinceIndex[p.id.asString] = i }
        let ctx = r.terrainContext.provinces, cities = w.cities.asArray
        var cityPosByProvince = [String: JS]()
        for c in cities {
            let pid = c.provinceId.asString
            if cityPosByProvince[pid] == nil { cityPosByProvince[pid] = c.position }
        }
        let targets = provinces.map { p -> TravelPoint in let v = cityPosByProvince[p.id.asString] ?? p.center; return TravelPoint(x: v.x.asNumber, y: v.y.asNumber) }
        let faces: [UInt8]
        if let pre = precomputedFaceBiomes {
            faces = pre
        } else {
            faces = r.forceSpeed.biomePolicy.optionalString == "native-biome-face-v1" ? r.forceSpeed.faceBiomes.asArray.map { UInt8($0.asInt) } : []
        }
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
        // NativeHost requests binary statics. The eager JSON exporter must
        // keep the web-compatible statics keys, ordering and bytes unchanged.
        if !encodeTravelBase64, !faces.isEmpty, faces.count == d.triangles.count / 3 {
            o.landformBandsV1 = JS(landformBands(triangles: d.triangles, elevations: elevations))
        }
        return (o, bin)
    }

    /// diplomacyStatic：陆地辖区（编号 1…）与水域辖区的邻接、位置，陆地辖区的陆邻与相接海块。
    static func diplomacy(_ r: JS, travel g: CreationGeography.Graph, provinceIndex: [String: Int]) -> JS {
        let geo = r.diplomaticGeography, provinces = r.world.provinces.asArray
        var coasts = [String: [Int]]()
        for wp in geo.water.asArray { for id in wp.landIds.asArray { coasts[id.asString, default: []].append(wp.id.asInt) } }
        let (compById, cellById) = featureComponents(g)
        let maxId = compById.count
        var seaNameCache = [Int32: String]()
        let land = JS.array()
        for (i, p) in provinces.enumerated() {
            var wet = [String](), seen = Set<Int32>()
            for cellId in g.byProvince[i] {
                guard cellId >= 0 && cellId < maxId, let cell = cellById[cellId] else { continue }
                for l in cell.links {
                    let toId = l.to
                    guard toId >= 0 && toId < maxId, let c = cellById[toId], !c.land else { continue }
                    let comp = compById[toId]
                    if comp >= 0 && seen.insert(comp).inserted {
                        let nm = seaNameCache[comp] ?? { let s = "sea/\(comp)"; seaNameCache[comp] = s; return s }()
                        wet.append(nm)
                    }
                }
            }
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
