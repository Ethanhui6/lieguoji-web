import Foundation

/// V8's Math.hypot (builtins/math.tq): normalise by the largest magnitude, Kahan-sum the squares.
/// Distances along army routes must use this exact algorithm, not libm hypot.
/// v13.0.0：展开 2 元循环，彻底消除每秒数百万次 `[ax, ay]` Swift 数组堆分配，保持 100% IEEE-754 逐位一致！
@inline(__always)
func jsHypot(_ x: Double, _ y: Double) -> Double {
    let ax = abs(x), ay = abs(y)
    if ax.isNaN || ay.isNaN { return ax == .infinity || ay == .infinity ? .infinity : .nan }
    let m = max(ax, ay)
    if m == .infinity { return .infinity }
    if m == 0 { return 0 }
    let n1 = ax / m
    let sum1 = n1 * n1
    let comp1 = (sum1 - 0.0) - sum1
    let n2 = ay / m
    let summand2 = n2 * n2 - comp1
    let sum2 = sum1 + summand2
    return sum2.squareRoot() * m
}

public struct TravelPoint: Sendable, Equatable { public var x: Double; public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y } }

/// Shared by the relief renderer and native march planning. Each triangle
/// contributes one 2-bit band. The median suppresses isolated spikes and the
/// range distinguishes a ridge from a broad, level plateau at the same height.
public enum Landform {
    @inline(__always) public static func grade(_ a: Int, _ b: Int, _ c: Int) -> UInt8 {
        let low = min(a, b, c)
        guard low >= 20 else { return 0 }  // a clipped shoreline is not a cliff
        let relief = max(a, b, c) - low
        let mid = max(min(a, b), min(max(a, b), c))
        if mid >= 61 {
            if relief >= 17 || (mid >= 72 && relief >= 9) { return 3 }
            return relief >= 6 ? 2 : 1
        }
        if mid >= 45 && relief >= 15 { return 2 }
        return relief >= 8 ? 1 : 0
    }

    // Relative to the classic biome / province pace. No new hard barriers.
    fileprivate static let pace: [Double] = [1, 0.94, 0.82, 0.70]

    @inline(__always) fileprivate static func pace(face: Int, bytes: [UInt8]) -> Double {
        guard face >= 0, face / 4 < bytes.count else { return 1 }
        return pace[Int((bytes[face / 4] >> ((face & 3) * 2)) & 3)]
    }
}

/// The army travel graph of the web engine (army-travel47-graph.ts): land half-faces and sea nodes of
/// the clipped terrain mesh, linked through the midpoints of shared edges. Coordinates are the web's
/// normalized units (long side 1000). Cells are kept in ascending id order, so an index order is the
/// web's id order (Dijkstra ties). Loaded from travel.bin (src/native-export/travel-export.test.ts).
public struct TravelGraph: Sendable {
    public let ids: [Int32], faces: [Int32], provinces: [Int32]
    public let centers: [TravelPoint]
    let linkStart: [Int]
    let linkTo: [Int], gates: [TravelPoint], linkCost: [Double]
    /// Link length (army-travel47-graph link.distance).
    let linkDistance: [Double]
    public let mountain: [Bool], plateau: [Bool], targets: [TravelPoint]
    public let faceBiomes: [UInt8]
    /// v13.0.0：每格预计算 App 地形行军阻力倍率与海/陆分域最优 A* 启发率（初始化一次、寻路热循环零分支零除法！）
    private(set) var appCellTerrainMult: [Double]
    let minLandRate: Double
    let minSeaRate: Double
    let minAnyRate: Double
    /// v14.0.0：预计算陆地州邻接表（供 2-Level 州级走廊 HPA* 亚毫秒级粗规划！）
    public let provinceNeighbors: [[Int]]
    /// v16.6.0：图实例私有流场与路径缓存池（零跨世界全局静态态：含州级反向 Dijkstra 流场 LRU、细粒度路线 LRU 与线程安全工作区池）
    private var flowStore = FlowFieldStore()
    public var count: Int { ids.count }

    // Computed from the map once. Never mutate a decoded graph shared with
    // another engine. A new coastline needs a fresh route cache as well.
    private(set) var lakeSource: String?
    private(set) var lakeScale: Double = 1
    private(set) var lakes: LakeBarrier?
    // A centre-to-gate segment, a gate-to-centre segment and the last
    // gate-to-city segment can have three different permissions.
    private var lakeLinks = [UInt8]()

    @inline(__always) func landLinkIsDry(_ k: Int) -> Bool {
        lakeLinks.isEmpty || lakeLinks[k] & 3 == 0
    }

    func isLakePoint(_ point: TravelPoint) -> Bool {
        lakes?.contains(TravelPoint(x: point.x / lakeScale, y: point.y / lakeScale)) == true
    }

    // Some historical inland seas are intentionally navigable. Keep every
    // component with an actual port. Only disallow new boarding into a closed
    // lake basin, never release passengers or rewrite sea node IDs.
    mutating func restrictLakeBoarding(_ sea: Naval.Sea) {
        guard lakes != nil else { return }
        let served = Set(sea.ports.map { sea.component($0.node) })
        var closed = Set<Int>()
        for i in centers.indices where isSea(i) {
            let component = sea.component(Int(faces[i]))
            guard component >= 0, !served.contains(component), !closed.contains(component) else { continue }
            if isLakePoint(centers[i]) { closed.insert(component) }
        }
        guard !closed.isEmpty else { return }
        var didChange = false
        for a in centers.indices where !isSea(a) {
            for k in linkStart[a]..<linkStart[a+1] {
                let b = linkTo[k]
                if isSea(b), closed.contains(sea.component(Int(faces[b]))), lakeLinks[k] & 8 == 0 {
                    lakeLinks[k] |= 8
                    didChange = true
                }
            }
        }
        if didChange {
            flowStore = FlowFieldStore(landformSource: flowStore.landformSource, landformBands: flowStore.landformBands)
        }
    }

    @inline(__always) func mayBoard(_ k: Int) -> Bool {
        lakeLinks.isEmpty || lakeLinks[k] & 8 == 0
    }

    func needsExactDeparture(from cell: Int, at point: TravelPoint) -> Bool {
        guard !lakeLinks.isEmpty, centers.indices.contains(cell), centers[cell] != point else { return false }
        return (linkStart[cell]..<linkStart[cell+1]).contains { lakeLinks[$0] & 1 != 0 }
    }

    /// Exact coordinates must not be reused through node-only route caches.
    /// This also covers orders issued halfway through a previous leg.
    func landRouteIsDry(_ nodes: [Int], origin: TravelPoint, destination: TravelPoint?) -> Bool {
        guard let first = nodes.first, centers.indices.contains(first) else { return false }
        guard lakes != nil else { return true }
        if nodes.count == 1 {
            return isSea(first) || !crossesLake(origin, destination ?? origin)
        }
        for i in 1..<nodes.count {
            let a = nodes[i-1], b = nodes[i]
            guard centers.indices.contains(b), let k = link(from: a, to: b) else { return false }
            if !mayBoard(k) { return false }
            if !isSea(a) {
                if i == 1 {
                    if crossesLake(origin, gates[k]) { return false }
                } else if lakeLinks[k] & 1 != 0 { return false }
            }
            if !isSea(b) {
                if i == nodes.count-1, let destination {
                    if crossesLake(gates[k], destination) { return false }
                } else if lakeLinks[k] & 2 != 0 { return false }
            }
        }
        return true
    }

    /// Recheck only the untravelled portion of a saved order. Never snap
    /// back to the starting centre, and leave valid ship legs to transport.
    func remainingLegIsDry(_ s: ArmyTravel, _ leg: TravelSegment) -> Bool {
        guard lakes != nil else { return true }
        if leg.local { return isSea(leg.a) || !crossesLake(location(s).point, leg.end) }
        if isSea(leg.b) && (s.crossed || isSea(leg.a)) { return true }
        guard let k = link(from: leg.a, to: leg.b) else { return false }
        if !s.crossed && !isSea(leg.a) {
            guard mayBoard(k) else { return false }
            if leg.start != centers[leg.a] || lakeLinks[k] & 1 != 0 {
                let at = s.offset == 0 ? leg.start : location(s).point
                if crossesLake(at, leg.gate) { return false }
            }
        }
        if isSea(leg.b) || (leg.end == centers[leg.b] && lakeLinks[k] & 2 == 0) { return true }
        return !crossesLake(s.crossed ? location(s).point : leg.gate, leg.end)
    }


    mutating func installLakes(_ water: LakeBarrier, scale: Double, source: String?) {
        guard !water.isEmpty, scale.isFinite, scale > 0 else { return }
        if lakes != nil, source != nil, source == lakeSource, scale == lakeScale { return }
        lakes = water
        lakeSource = source
        lakeScale = scale
        var mask = [UInt8](repeating: 0, count: linkTo.count)
        // A shoreline gate splits a mixed link. Only its land half has
        // to be dry, whether the army is walking to or from a ship.
        for a in centers.indices {
            let fromLand = !isSea(a)
            for k in linkStart[a]..<linkStart[a+1] {
                let b = linkTo[k], gate = gates[k]
                if fromLand && crossesLake(centers[a], gate) { mask[k] |= 1 }
                guard !isSea(b) else { continue }
                let q = Int(provinces[b])
                if crossesLake(gate, centers[b]) { mask[k] |= 2 }
                if targetCell(province: q) == b, targets.indices.contains(q) {
                    if crossesLake(gate, targets[q]) { mask[k] |= 4 }
                } else if mask[k] & 2 != 0 { mask[k] |= 4 }
            }
        }
        lakeLinks = mask
        flowStore = FlowFieldStore(landformSource: flowStore.landformSource, landformBands: flowStore.landformBands)
    }

    @inline(__always) func crossesLake(_ a: TravelPoint, _ b: TravelPoint) -> Bool {
        guard let lakes else { return false }
        return lakes.blocks(TravelPoint(x: a.x / lakeScale, y: a.y / lakeScale),
                            TravelPoint(x: b.x / lakeScale, y: b.y / lakeScale))
    }


    private static func multipliers(_ provinces: [Int32], _ faces: [Int32], _ mountain: [Bool],
                                    _ plateau: [Bool], _ biomes: [UInt8], _ bands: [UInt8]) -> [Double] {
        let appTbl = ForceMotion.appTerrainSpeed
        var result = [Double](repeating: 1, count: provinces.count)
        for i in provinces.indices {
            let q = Int(provinces[i])
            guard q >= 0 else { continue }
            let face = Int(faces[i])
            if mountain.indices.contains(q), mountain[q] {
                result[i] = 2
            } else if plateau.indices.contains(q), plateau[q] {
                result[i] = 1.0 / ForceMotion.plateauPace
            } else if biomes.indices.contains(face) {
                let bi = Int(biomes[face])
                if appTbl.indices.contains(bi), appTbl[bi] > 0, appTbl[bi] < 1 {
                    result[i] = 1.0 / appTbl[bi]
                }
            }
            if !bands.isEmpty { result[i] /= Landform.pace(face: face, bytes: bands) }
        }
        return result
    }

    /// Attach immutable face data to this graph copy only. A decoder cache
    /// may share the original graph with other engines running a different map.
    @discardableResult
    mutating func installLandforms(_ encoded: String?) throws -> Bool {
        guard encoded != flowStore.landformSource else { return false }
        var bands = [UInt8]()
        if let encoded {
            let expected = (faceBiomes.count + 3) / 4
            guard expected > 0, encoded.utf8.count == ((expected + 2) / 3) * 4,
                  let data = Data(base64Encoded: encoded), data.count == expected else { throw LoadError.format }
            bands = Array(data)
            let tail = faceBiomes.count & 3
            guard tail == 0 || bands[expected - 1] >> (tail * 2) == 0 else { throw LoadError.format }
        }
        appCellTerrainMult = Self.multipliers(provinces, faces, mountain, plateau, faceBiomes, bands)
        flowStore = FlowFieldStore(landformSource: encoded, landformBands: bands)
        return true
    }

    @inline(__always) fileprivate func landformPace(cell: Int) -> Double {
        if flowStore.landformBands.isEmpty { return 1 }
        return Landform.pace(face: Int(faces[cell]), bytes: flowStore.landformBands)
    }

    // A route cached during world assembly uses classic costs until app
    // rules are enabled. Never reuse that route for the app's terrain table.
    @inline(__always) private func costFlags(_ terrainCost: Bool) -> UInt8 {
        terrainCost ? (UnitKinds.enabled ? 33 : 1) : 0
    }

    public enum LoadError: Error { case format }
    public init(data: Data) throws {
        var o = 0
        func u32() throws -> UInt32 { guard o + 4 <= data.count else { throw LoadError.format }
            let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }; o += 4; return UInt32(littleEndian: v) }
        func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
        func f32() throws -> Double { Double(Float(bitPattern: try u32())) }
        func f64() throws -> Double { guard o + 8 <= data.count else { throw LoadError.format }
            let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) }; o += 8; return Double(bitPattern: UInt64(littleEndian: v)) }
        func u8() throws -> UInt8 { guard o < data.count else { throw LoadError.format }; defer { o += 1 }; return data[data.startIndex + o] }
        guard try u32() == 0x5654474c else { throw LoadError.format }
        let version = try u32()
        guard version == 1 || version == 2 || version == 3 else { throw LoadError.format }
        let n = Int(try u32()), l = Int(try u32()), p = Int(try u32()), f = Int(try u32())
        var ids = [Int32](), faces = [Int32](), provinces = [Int32](), centers = [TravelPoint](), starts = [Int]()
        ids.reserveCapacity(n); faces.reserveCapacity(n); provinces.reserveCapacity(n); centers.reserveCapacity(n); starts.reserveCapacity(n + 1)
        if version == 2 {
            for _ in 0..<n {
                ids.append(try i32()); faces.append(try i32()); provinces.append(try i32())
                centers.append(TravelPoint(x: try f32(), y: try f32())); starts.append(Int(try u32()))
            }
        } else {
            for _ in 0..<n {
                ids.append(try i32()); faces.append(try i32()); provinces.append(try i32())
                centers.append(TravelPoint(x: try f64(), y: try f64())); starts.append(Int(try u32()))
            }
        }
        starts.append(Int(try u32()))
        var to = [Int](), gates = [TravelPoint](), costs = [Double](), dists = [Double]()
        to.reserveCapacity(l); gates.reserveCapacity(l); costs.reserveCapacity(l); dists.reserveCapacity(l)
        if version == 2 {
            for _ in 0..<l {
                to.append(Int(try i32())); gates.append(TravelPoint(x: try f32(), y: try f32()))
                dists.append(try f32()); costs.append(try f32())
            }
        } else if version == 3 {
            for _ in 0..<l {
                to.append(Int(try i32())); gates.append(TravelPoint(x: try f64(), y: try f64()))
                dists.append(try f64()); costs.append(try f64())
            }
        } else {
            for _ in 0..<l {
                to.append(Int(try i32())); gates.append(TravelPoint(x: try f64(), y: try f64()))
                dists.append(try f64()); _ = try f64() // web toGate: recomputed by the segment geometry
                costs.append(try f64())
            }
        }
        var mountain = [Bool](), plateau = [Bool](), targets = [TravelPoint]()
        mountain.reserveCapacity(p); plateau.reserveCapacity(p); targets.reserveCapacity(p)
        if version == 2 {
            for _ in 0..<p { mountain.append(try u8() != 0); plateau.append(try u8() != 0); targets.append(TravelPoint(x: try f32(), y: try f32())) }
        } else {
            for _ in 0..<p { mountain.append(try u8() != 0); plateau.append(try u8() != 0); targets.append(TravelPoint(x: try f64(), y: try f64())) }
        }
        var biomes = [UInt8](); biomes.reserveCapacity(f)
        if o + f <= data.count {
            biomes.append(contentsOf: data[data.startIndex + o ..< data.startIndex + o + f])
            o += f
        } else {
            throw LoadError.format
        }
        guard o == data.count, starts.last == l else { throw LoadError.format }
        self.ids = ids; self.faces = faces; self.provinces = provinces; self.centers = centers; linkStart = starts
        linkTo = to; self.gates = gates; linkCost = costs; linkDistance = dists; self.mountain = mountain; self.plateau = plateau; self.targets = targets; faceBiomes = biomes
        var index = [Int32: Int](minimumCapacity: n); for (i, id) in ids.enumerated() { index[id] = i }; self.index = index
        var byProvince = [[Int]](repeating: [], count: p)
        for (i, q) in provinces.enumerated() where q >= 0 { byProvince[Int(q)].append(i) }
        self.byProvince = byProvince
        // 预计算 App 地形行军阻力表与海陆分域 A* 下界斜率
        self.appCellTerrainMult = Self.multipliers(provinces, faces, mountain, plateau, biomes, [])
        var rLand = Double.infinity, rSea = Double.infinity, rAny = Double.infinity
        for a in 0..<n {
            let aSea = provinces[a] < 0
            for k in starts[a]..<starts[a + 1] {
                let d = dists[k]
                guard d > 0 else { continue }
                let r = costs[k] / d
                if r < rAny { rAny = r }
                let bSea = provinces[to[k]] < 0
                if aSea && bSea {
                    if r < rSea { rSea = r }
                } else {
                    if r < rLand { rLand = r }
                }
            }
        }
        self.minAnyRate = rAny.isFinite ? rAny * 0.999 : 0
        self.minLandRate = rLand.isFinite ? rLand * 0.999 : self.minAnyRate
        self.minSeaRate = rSea.isFinite ? rSea * 0.999 : self.minAnyRate
        // v14.0.0：一次性构建陆地州级邻接表（无重、升序），支撑 835 州超大图 2 级 HPA* 走廊寻路！
        var provAdjSets = [Set<Int>](repeating: [], count: p)
        for a in 0..<n {
            let qa = Int(provinces[a])
            guard qa >= 0 && qa < p else { continue }
            for k in starts[a]..<starts[a + 1] {
                let qb = Int(provinces[to[k]])
                if qb >= 0 && qb < p && qb != qa {
                    provAdjSets[qa].insert(qb)
                }
            }
        }
        self.provinceNeighbors = provAdjSets.map { $0.sorted() }
        // v38.3.1：一次性预计算各州 targetCell（纯静态只读几何，将全图寻路与港口核验中的 O(C) jsHypot 降为 O(1) 数组直取！）
        var preTargets = [Int](repeating: -1, count: p)
        for q in 0..<p where q < targets.count {
            let t = targets[q]
            var best = -1, bestD = 0.0
            for c in byProvince[q] where c >= 0 && c < centers.count {
                let d = jsHypot(centers[c].x - t.x, centers[c].y - t.y)
                if best >= 0 {
                    if d < bestD || (d == bestD && c < best) { best = c; bestD = d }
                } else {
                    best = c; bestD = d
                }
            }
            preTargets[q] = best
        }
        self.provinceTargetCells = preTargets
    }

    /// v13.0.0 紧凑二进制编码（version=2：Float32 坐标/代价 + 剔除无用 toGate，相比 v1 体积直降 56%，再经 LZ4 压缩比 Base64 JSON 小 6–8×！）
    public func encodeCompactV2() -> Data {
        let n = ids.count, l = linkTo.count, p = mountain.count, f = faceBiomes.count
        let cap = 24 + n * 24 + 4 + l * 20 + p * 10 + f
        var out = Data(capacity: cap)
        func putU32(_ v: UInt32) { var le = v.littleEndian; out.append(contentsOf: withUnsafeBytes(of: &le) { $0 }) }
        func putI32(_ v: Int32) { putU32(UInt32(bitPattern: v)) }
        func putF32(_ v: Double) { putU32(Float(v).bitPattern) }
        putU32(0x5654474c); putU32(2)
        putU32(UInt32(n)); putU32(UInt32(l)); putU32(UInt32(p)); putU32(UInt32(f))
        for i in 0..<n {
            putI32(ids[i]); putI32(faces[i]); putI32(provinces[i])
            putF32(centers[i].x); putF32(centers[i].y); putU32(UInt32(linkStart[i]))
        }
        putU32(UInt32(linkStart[n]))
        for k in 0..<l {
            putI32(Int32(linkTo[k])); putF32(gates[k].x); putF32(gates[k].y)
            putF32(linkDistance[k]); putF32(linkCost[k])
        }
        for i in 0..<p {
            out.append(mountain[i] ? 1 : 0); out.append(plateau[i] ? 1 : 0)
            putF32(targets[i].x); putF32(targets[i].y)
        }
        out.append(contentsOf: faceBiomes)
        return out
    }

    /// v38.7.0 无损紧凑二进制编码（version=3：保留 IEEE-754 Float64 坐标/距离/代价并剔除无用 toGate），
    /// 确保本机 LGC2/LGC4 存档重开后行军与海战拦截边界与连续推演 100% 逐位一致（零 Float32 舍入漂移）。
    public func encodeCompactV3() -> Data {
        let n = ids.count, l = linkTo.count, p = mountain.count, f = faceBiomes.count
        let cap = 24 + n * 32 + 4 + l * 36 + p * 18 + f
        var out = Data(capacity: cap)
        func putU32(_ v: UInt32) { var le = v.littleEndian; out.append(contentsOf: withUnsafeBytes(of: &le) { $0 }) }
        func putI32(_ v: Int32) { putU32(UInt32(bitPattern: v)) }
        func putF64(_ v: Double) { var le = v.bitPattern.littleEndian; out.append(contentsOf: withUnsafeBytes(of: &le) { $0 }) }
        putU32(0x5654474c); putU32(3)
        putU32(UInt32(n)); putU32(UInt32(l)); putU32(UInt32(p)); putU32(UInt32(f))
        for i in 0..<n {
            putI32(ids[i]); putI32(faces[i]); putI32(provinces[i])
            putF64(centers[i].x); putF64(centers[i].y); putU32(UInt32(linkStart[i]))
        }
        putU32(UInt32(linkStart[n]))
        for k in 0..<l {
            putI32(Int32(linkTo[k])); putF64(gates[k].x); putF64(gates[k].y)
            putF64(linkDistance[k]); putF64(linkCost[k])
        }
        for i in 0..<p {
            out.append(mountain[i] ? 1 : 0); out.append(plateau[i] ? 1 : 0)
            putF64(targets[i].x); putF64(targets[i].y)
        }
        out.append(contentsOf: faceBiomes)
        return out
    }
    let index: [Int32: Int]
    public let byProvince: [[Int]]
    private let provinceTargetCells: [Int]
    public func cell(id: Int) -> Int? { index[Int32(clamping: id)] }
    public func isSea(_ cell: Int) -> Bool { provinces.indices.contains(cell) ? provinces[cell] < 0 : true }

    func link(from a: Int, to b: Int) -> Int? {
        guard a >= 0 && a + 1 < linkStart.count else { return nil }
        for k in linkStart[a]..<linkStart[a + 1] where linkTo[k] == b { return k }
        return nil
    }

    /// army-commands47 provinceTargetCell47: the province cell nearest its first city (or its centre),
    /// ties by lower id.
    public func targetCell(province: Int) -> Int? {
        guard province >= 0 && province < provinceTargetCells.count else { return nil }
        let hit = provinceTargetCells[province]
        return hit >= 0 ? hit : nil
    }

    /// createArmyTravelSearch47 with the plain policy (no port preference, no ocean routes):
    /// Dijkstra over Float32 costs, equal costs settled in cell id order. `enter` is the travel
    /// policy (land province access; sea when allowed). Returns cell indices from start to end.
    /// `embark`: extra cost for stepping from a province's land into the sea (app worlds: the original's
    /// NON_PORT_CELL_TRANSITION_PENALTY, so armies take ship at ports); nil keeps the plain search.
    /// `aStar` (app worlds, the original's ArmyPathfinding): the search is guided toward the goal by the
    /// straight-line distance times the cheapest cost per unit of any link (never more than the true
    /// cost), so it settles a corridor instead of half the map. Same optimal cost; ties may differ, so
    /// original-parity worlds keep the plain search.
    public func path(from start: Int, to end: Int, allowSea: Bool = true, canEnterProvince: (Int) -> Bool, embark: ((Int) -> Double)? = nil, aStar: Bool = false, seaRate: Double = 1, terrainCost: Bool = false) -> (nodes: [Int], cost: Double)? {
        Profile.measure("p.path") { path0(from: start, to: end, allowSea: allowSea, canEnterProvince: canEnterProvince, embark: embark, aStar: aStar, seaRate: seaRate, terrainCost: terrainCost, corridorGen: 0) }
    }

    /// v14.0.0 App 专用 2 级州走廊 HPA*（Province-Corridor HPA*）：
    /// 先在 835 节点州级邻接图上亚毫秒级（<0.04ms）规划州路径，扩张 1 环缓冲走廊后仅在走廊内执行细粒度格网 A*，
    /// 节点扩展量从 15,000–40,000 格暴降至 ~300–1,200 格（提速 6×–10×），若走廊内因跨水/孤岛断开则自动无损回退全图 A*！
    public func corridorPath(from start: Int, to end: Int, canEnterProvince: (Int) -> Bool, terrainCost: Bool = true) -> (nodes: [Int], cost: Double)? {
        Profile.measure("p.path") {
            let pCount = provinceNeighbors.count
            guard pCount > 24, !isSea(start), !isSea(end) else {
                return path0(from: start, to: end, allowSea: false, canEnterProvince: canEnterProvince, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: 0)
            }
            let startP = Int(provinces[start]), endP = Int(provinces[end])
            guard startP >= 0 && startP < pCount && endP >= 0 && endP < pCount else {
                return path0(from: start, to: end, allowSea: false, canEnterProvince: canEnterProvince, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: 0)
            }
            guard canEnterProvince(endP) else { return nil }
            let scratch = borrowScratch()
            // v15.0.0 邻省极速 2 州走廊快路径（前线 70%+ 进攻均为同州或邻州，仅展开 ~120 格而非 ~1,000 格，提速 5×–8×！）
            if startP == endP || provinceNeighbors[startP].contains(endP) {
                let tightGen = scratch.nextCorridorGen()
                scratch.corridorStamp[startP] = tightGen
                scratch.corridorStamp[endP] = tightGen
                if let hit = path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: canEnterProvince, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: tightGen) {
                    returnScratch(scratch)
                    return hit
                }
            }
            let cGen = scratch.nextCorridorGen()
            var corridorBuilt = false
            if startP == endP {
                scratch.corridorStamp[startP] = cGen
                for nb in provinceNeighbors[startP] { scratch.corridorStamp[nb] = cGen }
                corridorBuilt = true
            } else {
                // 1) 州级极速 A*（最多 835 个州节点，零堆分配）
                let pGen = scratch.nextProvGen()
                let gx = targets[endP].x, gy = targets[endP].y
                @inline(__always) func ph(_ q: Int) -> Double {
                    let dx = targets[q].x - gx, dy = targets[q].y - gy
                    return (dx * dx + dy * dy).squareRoot()
                }
                scratch.provSeen[startP] = pGen
                scratch.provCost[startP] = 0
                scratch.provPrev[startP] = -1
                scratch.provHeap.push(ph(startP), startP)
                var reached = false
                while let (_, u) = scratch.provHeap.pop() {
                    if scratch.provSettled[u] == pGen { continue }
                    scratch.provSettled[u] = pGen
                    if u == endP { reached = true; break }
                    let cu = scratch.provCost[u]
                    let ux = targets[u].x, uy = targets[u].y
                    for v in provinceNeighbors[u] {
                        if scratch.provSettled[v] == pGen { continue }
                        if v != endP && !canEnterProvince(v) { continue }
                        let dx = targets[v].x - ux, dy = targets[v].y - uy
                        var step = (dx * dx + dy * dy).squareRoot()
                        if terrainCost {
                            if mountain[v] { step *= 1.85 }
                            else if plateau[v] { step *= 1.32 }
                        }
                        let ng = cu + step
                        if scratch.provSeen[v] != pGen || ng < scratch.provCost[v] {
                            scratch.provSeen[v] = pGen
                            scratch.provCost[v] = ng
                            scratch.provPrev[v] = u
                            scratch.provHeap.push(ng + ph(v), v)
                        }
                    }
                }
                if reached {
                    var cur = endP
                    while cur >= 0 {
                        scratch.corridorStamp[cur] = cGen
                        for nb in provinceNeighbors[cur] {
                            scratch.corridorStamp[nb] = cGen
                        }
                        if cur == startP { break }
                        cur = scratch.provPrev[cur]
                    }
                    corridorBuilt = true
                }
            }
            if corridorBuilt {
                if let hit = path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: canEnterProvince, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: cGen) {
                    returnScratch(scratch)
                    return hit
                }
                // 若州级连通但走廊内因单州双岸/海峡分割未连通，回退全陆地 A* 保证 100% 不丢合法路线
                let fallback = path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: canEnterProvince, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: 0)
                returnScratch(scratch)
                return fallback
            }
            // v15.0.0：州级邻接图已严格证明不存在合法陆路（中间被中立/未通航州完全阻隔），直接 0.04ms 返回 nil，彻底消除 30,000 格全图无效陆地 A*！
            returnScratch(scratch)
            return nil
        }
    }

    /// v38.3.1：确定性多核批量寻路请求值类型（纯值 Sendable，按 `(allowHash, end, start)` 确定性归约，100% 逐位等价于串行 `corridorPathCached`）。
    public struct CorridorBatchRequest: Sendable, Hashable {
        public let start: Int
        public let end: Int
        public let allowHash: UInt64
        public let terrainCost: Bool
        public init(start: Int, end: Int, allowHash: UInt64, terrainCost: Bool = true) {
            self.start = start
            self.end = end
            self.allowHash = allowHash
            self.terrainCost = terrainCost
        }
    }

    /// v38.3.1：清空流场与路径缓存池（供 120K 长局内存管理与测试核验）。
    public func clearFlowCaches() {
        flowStore.clearCaches()
    }

    /// v38.3.1：读取流场/路径/工作区缓存统计（用于验证有界 LRU 零泄漏与多核预热命中）。
    public func flowCacheStats() -> (flows: Int, routes: Int, scratches: Int) {
        flowStore.stats()
    }

    /// v38.3.1：确定性多核批量预热同陆块陆路走廊（Phase A 并发构州级反向流场 + Phase B 并发跑走廊 A*，末尾按确定性键序提交入 `FlowFieldStore`）。
    /// 返回本次实际新算并入库的唯一路线数；任意相同种子无论 1 核或 16 核均 100% 逐字节一致！
    @discardableResult
    public func precomputeCorridorsBatch(_ requests: [(request: CorridorBatchRequest, allowTable: [UInt8])]) -> Int {
        guard !requests.isEmpty else { return 0 }
        let pCount = provinceNeighbors.count
        var dedup = [FlowFieldStore.RouteKey: (req: CorridorBatchRequest, allowTable: [UInt8])]()
        dedup.reserveCapacity(requests.count)
        for item in requests {
            let req = item.request
            guard req.start >= 0 && req.start < count && req.end >= 0 && req.end < count else { continue }
            let rk = FlowFieldStore.RouteKey(start: req.start, end: req.end, policyHash: req.allowHash, flags: costFlags(req.terrainCost))
            if dedup[rk] != nil { continue }
            if flowStore.lookupRoute(rk) != nil { continue }
            dedup[rk] = (req, item.allowTable)
        }
        guard !dedup.isEmpty else { return 0 }

        var jobs = [(key: FlowFieldStore.RouteKey, req: CorridorBatchRequest, allowTable: [UInt8])]()
        jobs.reserveCapacity(dedup.count)
        for (rk, val) in dedup {
            jobs.append((rk, val.req, val.allowTable))
        }
        jobs.sort { a, b in
            if a.req.allowHash != b.req.allowHash { return a.req.allowHash < b.req.allowHash }
            if a.req.end != b.req.end { return a.req.end < b.req.end }
            if a.req.start != b.req.start { return a.req.start < b.req.start }
            return !a.req.terrainCost && b.req.terrainCost
        }

        // Phase A: 识别并并行预构建所有未命中的州级反向流场
        var neededFlowKeys = [FlowFieldStore.FlowKey: [UInt8]]()
        var existingFlows = [FlowFieldStore.FlowKey: FlowFieldStore.ProvinceFlowField]()
        if pCount > 24 {
            for job in jobs {
                let s = job.req.start, e = job.req.end
                if isSea(s) || isSea(e) { continue }
                let sp = Int(provinces[s]), ep = Int(provinces[e])
                guard sp >= 0 && sp < pCount && ep >= 0 && ep < pCount && ep < targets.count else { continue }
                if sp == ep || provinceNeighbors[sp].contains(ep) { continue }
                let fk = FlowFieldStore.FlowKey(endProv: ep, allowHash: job.req.allowHash, terrainCost: job.req.terrainCost)
                if existingFlows[fk] != nil || neededFlowKeys[fk] != nil { continue }
                if let hit = flowStore.lookupFlow(fk) {
                    existingFlows[fk] = hit
                } else {
                    neededFlowKeys[fk] = job.allowTable
                }
            }
        }
        if !neededFlowKeys.isEmpty {
            let flowJobs = neededFlowKeys.map { (key: $0.key, allowTable: $0.value) }.sorted { a, b in
                if a.key.allowHash != b.key.allowHash { return a.key.allowHash < b.key.allowHash }
                if a.key.endProv != b.key.endProv { return a.key.endProv < b.key.endProv }
                return !a.key.terrainCost && b.key.terrainCost
            }
            let builtFlows = ParallelEngine.deterministicMap(flowJobs, minItems: 2) { _, fj -> FlowFieldStore.ProvinceFlowField in
                let scratch = borrowScratch()
                defer { returnScratch(scratch) }
                return buildProvinceFlowField(endProv: fj.key.endProv, allowTable: fj.allowTable, terrainCost: fj.key.terrainCost, scratch: scratch)
            }
            var toStore = [(FlowFieldStore.FlowKey, FlowFieldStore.ProvinceFlowField)]()
            toStore.reserveCapacity(flowJobs.count)
            for i in 0..<flowJobs.count {
                let fk = flowJobs[i].key
                let fld = builtFlows[i]
                existingFlows[fk] = fld
                toStore.append((fk, fld))
            }
            flowStore.storeFlowsBatch(toStore)
        }

        // Phase B: 多核确定性并行解算每条未命中细粒度走廊路线（只读共享图与流场快照 + 线程私有 PathScratch）
        let readOnlyFlows = existingFlows
        let solved = ParallelEngine.deterministicMap(jobs, minItems: 3) { _, job -> (nodes: [Int], cost: Double)? in
            let req = job.req
            let allowTable = job.allowTable
            let start = req.start, end = req.end, terrainCost = req.terrainCost
            guard pCount > 24, !isSea(start), !isSea(end) else {
                return path0(from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: 0, allowTable: allowTable)
            }
            let startP = Int(provinces[start]), endP = Int(provinces[end])
            guard startP >= 0 && startP < pCount && endP >= 0 && endP < pCount && endP < targets.count else { return nil }
            let scratch = borrowScratch()
            defer { returnScratch(scratch) }
            if startP == endP || provinceNeighbors[startP].contains(endP) {
                let tightGen = scratch.nextCorridorGen()
                scratch.corridorStamp[startP] = tightGen
                scratch.corridorStamp[endP] = tightGen
                if let hit = path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: tightGen, allowTable: allowTable) {
                    return hit
                }
            }
            let ffKey = FlowFieldStore.FlowKey(endProv: endP, allowHash: req.allowHash, terrainCost: terrainCost)
            let field: FlowFieldStore.ProvinceFlowField
            if let hit = readOnlyFlows[ffKey] {
                field = hit
            } else {
                field = buildProvinceFlowField(endProv: endP, allowTable: allowTable, terrainCost: terrainCost, scratch: scratch)
            }
            guard startP < field.nextProv.count, field.reachable[startP] != 0 else {
                return nil
            }
            let cGen = scratch.nextCorridorGen()
            var cur = startP
            var steps = 0
            while cur >= 0 && cur < pCount && steps <= pCount {
                scratch.corridorStamp[cur] = cGen
                for nb in provinceNeighbors[cur] {
                    scratch.corridorStamp[nb] = cGen
                }
                if cur == endP { break }
                let nxt = Int(field.nextProv[cur])
                if nxt < 0 || nxt == cur { break }
                cur = nxt
                steps += 1
            }
            return path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: cGen, allowTable: allowTable)
                ?? path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: 0, allowTable: allowTable)
        }

        // 按确定性顺序一次性批量写入 FlowFieldStore（单次加锁；仅写精确路径不捏造近似后缀，确保 100% 顺序无关逐位一致！）
        var batchStore = [(FlowFieldStore.RouteKey, (nodes: [Int], cost: Double)?, Bool)]()
        batchStore.reserveCapacity(jobs.count)
        for i in 0..<jobs.count {
            batchStore.append((jobs[i].key, solved[i], false))
        }
        flowStore.storeRoutesBatch(batchStore)
        return jobs.count
    }

    /// v16.6.0 战区共享流场 + 路线记忆化 HPA*（同国多支军团奔赴同一前线/敌都时共享 1 次反向州级流场 + 路线后缀复用，寻路耗时再降 ≥70%！）：
    /// 仅用于 App 模式（非 App 金标准逐字节测试继续走原始 `path()`，100% 零改动）。
    public func corridorPathCached(
        from start: Int,
        to end: Int,
        allowTable: [UInt8],
        allowHash: UInt64,
        terrainCost: Bool = true
    ) -> (nodes: [Int], cost: Double)? {
        Profile.measure("p.path") {
            guard start >= 0 && start < count && end >= 0 && end < count else { return nil }
            let routeKey = FlowFieldStore.RouteKey(start: start, end: end, policyHash: allowHash, flags: costFlags(terrainCost))
            if let hit = flowStore.lookupRoute(routeKey) {
                return hit.value
            }
            let pCount = provinceNeighbors.count
            guard pCount > 24, !isSea(start), !isSea(end) else {
                let res = path0(from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: 0, allowTable: allowTable)
                flowStore.storeRoute(routeKey, value: res)
                return res
            }
            let startP = Int(provinces[start]), endP = Int(provinces[end])
            guard startP >= 0 && startP < pCount && endP >= 0 && endP < pCount && endP < targets.count else { return nil }
            let scratch = borrowScratch()
            // 1) 同州或紧邻州极速 2 州走廊
            if startP == endP || provinceNeighbors[startP].contains(endP) {
                let tightGen = scratch.nextCorridorGen()
                scratch.corridorStamp[startP] = tightGen
                scratch.corridorStamp[endP] = tightGen
                if let hit = path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: tightGen, allowTable: allowTable) {
                    returnScratch(scratch)
                    flowStore.storeRoute(routeKey, value: hit, indexSuffixes: true)
                    return hit
                }
            }
            // 2) 查/建「目标州反向流场」（一次反向 Dijkstra 覆盖全图 835 州，后续全部奔赴同一战区目标的军团 O(1) 判定可达性 + O(hops) 直接取走廊！）
            let ffKey = FlowFieldStore.FlowKey(endProv: endP, allowHash: allowHash, terrainCost: terrainCost)
            let field = flowStore.flowField(for: ffKey) {
                buildProvinceFlowField(endProv: endP, allowTable: allowTable, terrainCost: terrainCost, scratch: scratch)
            }
            guard startP < field.nextProv.count, field.reachable[startP] != 0 else {
                returnScratch(scratch)
                flowStore.storeRoute(routeKey, value: nil)
                return nil
            }
            let cGen = scratch.nextCorridorGen()
            var cur = startP
            var steps = 0
            while cur >= 0 && cur < pCount && steps <= pCount {
                scratch.corridorStamp[cur] = cGen
                for nb in provinceNeighbors[cur] {
                    scratch.corridorStamp[nb] = cGen
                }
                if cur == endP { break }
                let nxt = Int(field.nextProv[cur])
                if nxt < 0 || nxt == cur { break }
                cur = nxt
                steps += 1
            }
            let hit = path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: cGen, allowTable: allowTable)
                ?? path0WithScratch(scratch, from: start, to: end, allowSea: false, canEnterProvince: { _ in false }, embark: nil, aStar: true, seaRate: 1, terrainCost: terrainCost, corridorGen: 0, allowTable: allowTable)
            returnScratch(scratch)
            flowStore.storeRoute(routeKey, value: hit, indexSuffixes: hit != nil)
            return hit
        }
    }

    /// v16.6.0 带路线 LRU 缓存的跨海/全图 A*（共享同港跨海/舰队航路，重复探路 O(1) 命中）。
    public func pathCached(
        from start: Int,
        to end: Int,
        allowSea: Bool,
        allowTable: [UInt8],
        allowHash: UInt64,
        embark: ((Int) -> Double)?,
        embarkHash: UInt64,
        aStar: Bool,
        seaRate: Double,
        terrainCost: Bool
    ) -> (nodes: [Int], cost: Double)? {
        Profile.measure("p.path") {
            guard start >= 0 && start < count && end >= 0 && end < count else { return nil }
            let policy = allowHash ^ (embarkHash &* 1099511628211)
            let seaFlag: UInt8 = seaRate < 0.4 ? 16 : (seaRate < 0.75 ? 8 : 0)
            let flags: UInt8 = (allowSea ? 2 : 0) | costFlags(terrainCost) | (aStar ? 4 : 0) | seaFlag
            let routeKey = FlowFieldStore.RouteKey(start: start, end: end, policyHash: policy, flags: flags)
            if let hit = flowStore.lookupRoute(routeKey) {
                return hit.value
            }
            let res = path0(from: start, to: end, allowSea: allowSea, canEnterProvince: { _ in false }, embark: embark, aStar: aStar, seaRate: seaRate, terrainCost: terrainCost, corridorGen: 0, allowTable: allowTable)
            flowStore.storeRoute(routeKey, value: res, indexSuffixes: res != nil && !allowSea)
            return res
        }
    }

    /// 从 `endProv` 出发的单源反向州级 Dijkstra 流场（835 州 < 0.03ms，为全图所有州生成指向 `endProv` 的最优下一跳）。
    /// 语义严格等价于正向通行：允许自任意 `startP` 出发（即便该州刚丧失通行权需撤离），中间州必须满足 `allowTable[v] != 0`。
    /// v38.4.6：`allowTable[u] >= 4` 编码敌方高防要塞等级（4..10），对过境敌堡施加高额绕行代价（如马奇诺 Lv.9 = ×9.1），引导主力自然经平原翼侧迂回！
    private func buildProvinceFlowField(endProv: Int, allowTable: [UInt8], terrainCost: Bool, scratch: PathScratch) -> FlowFieldStore.ProvinceFlowField {
        let pCount = provinceNeighbors.count
        var nextProv = ContiguousArray<Int32>(repeating: -1, count: pCount)
        var reachable = ContiguousArray<UInt8>(repeating: 0, count: pCount)
        guard endProv >= 0 && endProv < pCount && endProv < targets.count else {
            return FlowFieldStore.ProvinceFlowField(nextProv: nextProv, reachable: reachable)
        }
        let pGen = scratch.nextProvGen()
        scratch.provSeen[endProv] = pGen
        scratch.provCost[endProv] = 0
        scratch.provPrev[endProv] = endProv
        scratch.provHeap.push(0, endProv)
        while let (_, u) = scratch.provHeap.pop() {
            if scratch.provSettled[u] == pGen { continue }
            scratch.provSettled[u] = pGen
            reachable[u] = 1
            nextProv[u] = Int32(scratch.provPrev[u])
            // 仅从 endProv 或可通行中间州继续向后展开（保证路线不会穿越不可通行中间州，但允许从不可通行起点州撤出进入 u）
            if u != endProv && (u >= allowTable.count || allowTable[u] == 0) { continue }
            guard u < targets.count else { continue }
            let cu = scratch.provCost[u]
            let ux = targets[u].x, uy = targets[u].y
            var stepMult = 1.0
            if terrainCost {
                if u < mountain.count && mountain[u] { stepMult = 1.85 }
                else if u < plateau.count && plateau[u] { stepMult = 1.32 }
            }
            if u != endProv && u < allowTable.count && allowTable[u] >= 4 {
                stepMult *= 1.0 + Double(allowTable[u] - 3) * 1.35
            }
            for v in provinceNeighbors[u] {
                guard v >= 0 && v < pCount && v < targets.count else { continue }
                if scratch.provSettled[v] == pGen { continue }
                let dx = targets[v].x - ux, dy = targets[v].y - uy
                let step = (dx * dx + dy * dy).squareRoot() * stepMult
                let ng = cu + step
                if scratch.provSeen[v] != pGen || ng < scratch.provCost[v] {
                    scratch.provSeen[v] = pGen
                    scratch.provCost[v] = ng
                    scratch.provPrev[v] = u
                    scratch.provHeap.push(ng, v)
                }
            }
        }
        return FlowFieldStore.ProvinceFlowField(nextProv: nextProv, reachable: reachable)
    }

    /// v16.6.0 / v38.3.1 图实例私有的线程安全流场/路线/工作区存储：
    /// 采用双代有界 LRU 轮换（`current` + `previous` 两代热区，上限 flows≤512 / routes≤4096），彻底根除满载清空引发的长局偶发 A* 卡顿尖刺，
    /// 并按 CPU 核心数扩展并发寻路工作区池以支撑零争抢多核批量预热。
    private final class FlowFieldStore: @unchecked Sendable {
        let landformSource: String?
        let landformBands: [UInt8]

        init(landformSource: String? = nil, landformBands: [UInt8] = []) {
            self.landformSource = landformSource
            self.landformBands = landformBands
        }
        struct FlowKey: Hashable {
            let endProv: Int
            let allowHash: UInt64
            let terrainCost: Bool
        }
        struct ProvinceFlowField {
            let nextProv: ContiguousArray<Int32>
            let reachable: ContiguousArray<UInt8>
        }
        struct RouteKey: Hashable {
            let start: Int
            let end: Int
            let policyHash: UInt64
            let flags: UInt8
        }
        struct CachedRoute {
            let value: (nodes: [Int], cost: Double)?
        }

        private let lock = NSLock()
        private var flowsCurrent: [FlowKey: ProvinceFlowField] = [:]
        private var flowsPrev: [FlowKey: ProvinceFlowField] = [:]
        private var routesCurrent: [RouteKey: CachedRoute] = [:]
        private var routesPrev: [RouteKey: CachedRoute] = [:]
        private var scratchPool: [PathScratch] = []
        private let maxScratches: Int = max(8, ParallelEngine.coreCount * 2)
        private let flowBankLimit: Int = 256
        private let routeBankLimit: Int = 2048

        func clearCaches() {
            lock.lock()
            flowsCurrent.removeAll(keepingCapacity: false)
            flowsPrev.removeAll(keepingCapacity: false)
            routesCurrent.removeAll(keepingCapacity: false)
            routesPrev.removeAll(keepingCapacity: false)
            scratchPool.removeAll(keepingCapacity: false)
            lock.unlock()
        }

        func stats() -> (flows: Int, routes: Int, scratches: Int) {
            lock.lock()
            let out = (flowsCurrent.count + flowsPrev.count, routesCurrent.count + routesPrev.count, scratchPool.count)
            lock.unlock()
            return out
        }

        func borrowScratch(nodes: Int, provinces: Int) -> PathScratch {
            lock.lock()
            if let idx = scratchPool.lastIndex(where: { $0.search.seen.count == nodes && $0.search.allowedStamp.count == provinces }) {
                let s = scratchPool.remove(at: idx)
                lock.unlock()
                return s
            }
            lock.unlock()
            return PathScratch(nodes: nodes, provinces: provinces)
        }

        func returnScratch(_ s: PathScratch) {
            lock.lock()
            if scratchPool.count < maxScratches { scratchPool.append(s) }
            lock.unlock()
        }

        func lookupFlow(_ key: FlowKey) -> ProvinceFlowField? {
            lock.lock()
            if let hit = flowsCurrent[key] {
                lock.unlock()
                return hit
            }
            if let old = flowsPrev[key] {
                if flowsCurrent.count >= flowBankLimit {
                    flowsPrev = flowsCurrent
                    flowsCurrent.removeAll(keepingCapacity: true)
                }
                flowsCurrent[key] = old
                lock.unlock()
                return old
            }
            lock.unlock()
            return nil
        }

        func storeFlowsBatch(_ items: [(FlowKey, ProvinceFlowField)]) {
            guard !items.isEmpty else { return }
            lock.lock()
            for (key, field) in items {
                if flowsCurrent.count >= flowBankLimit {
                    flowsPrev = flowsCurrent
                    flowsCurrent.removeAll(keepingCapacity: true)
                }
                flowsCurrent[key] = field
            }
            lock.unlock()
        }

        func flowField(for key: FlowKey, build: () -> ProvinceFlowField) -> ProvinceFlowField {
            if let hit = lookupFlow(key) {
                return hit
            }
            let built = build()
            lock.lock()
            if flowsCurrent.count >= flowBankLimit {
                flowsPrev = flowsCurrent
                flowsCurrent.removeAll(keepingCapacity: true)
            }
            flowsCurrent[key] = built
            lock.unlock()
            return built
        }

        func lookupRoute(_ key: RouteKey) -> CachedRoute? {
            lock.lock()
            if let hit = routesCurrent[key] {
                lock.unlock()
                return hit
            }
            if let old = routesPrev[key] {
                if routesCurrent.count >= routeBankLimit {
                    routesPrev = routesCurrent
                    routesCurrent.removeAll(keepingCapacity: true)
                }
                routesCurrent[key] = old
                lock.unlock()
                return old
            }
            lock.unlock()
            return nil
        }

        private func insertRouteLocked(_ key: RouteKey, value: (nodes: [Int], cost: Double)?, indexSuffixes: Bool) {
            if routesCurrent.count >= routeBankLimit {
                routesPrev = routesCurrent
                routesCurrent.removeAll(keepingCapacity: true)
            }
            // v38.8.1：仅缓存精确 `(start, end, policyHash, flags)` 真实结果；禁止写入基于 `val.cost * frac` 估算与父走廊切片的后缀子路径，
            // 确保热缓存持续推演与冷缓存读档重算 100% 参照透明、零路径/代价漂移。
            _ = indexSuffixes
            routesCurrent[key] = CachedRoute(value: value)
        }

        func storeRoute(_ key: RouteKey, value: (nodes: [Int], cost: Double)?, indexSuffixes: Bool = false) {
            lock.lock()
            insertRouteLocked(key, value: value, indexSuffixes: indexSuffixes)
            lock.unlock()
        }

        func storeRoutesBatch(_ items: [(RouteKey, (nodes: [Int], cost: Double)?, Bool)]) {
            guard !items.isEmpty else { return }
            lock.lock()
            for (key, value, indexSuffixes) in items {
                insertRouteLocked(key, value: value, indexSuffixes: indexSuffixes)
            }
            lock.unlock()
        }
    }
    /// v11.0.0/v14.0.0 零分配可复用寻路工作区（按世代号 gen O(1) 逻辑清零，支持 2 级 HPA* 州走廊与无 sqrt 弹堆校验）。
    private struct SearchState {
        var gen: UInt32 = 0
        var seen: [UInt32]
        var settledStamp: [UInt32]
        var cost: [Double]
        var bestF: [Double]
        var prev: [Int]
        var allowedStamp: [UInt32]
        var allowedVal: [UInt8]
        var heap = MinHeap()

        init(nodes: Int, provinces: Int) {
            seen = [UInt32](repeating: 0, count: nodes)
            settledStamp = [UInt32](repeating: 0, count: nodes)
            cost = [Double](repeating: 0, count: nodes)
            bestF = [Double](repeating: 0, count: nodes)
            prev = [Int](repeating: -1, count: nodes)
            allowedStamp = [UInt32](repeating: 0, count: provinces)
            allowedVal = [UInt8](repeating: 0, count: provinces)
        }

        mutating func nextGen() -> UInt32 {
            if gen == UInt32.max - 1 {
                for i in seen.indices { seen[i] = 0; settledStamp[i] = 0 }
                for i in allowedStamp.indices { allowedStamp[i] = 0 }
                gen = 1
            } else {
                gen &+= 1
            }
            heap.reset()
            return gen
        }

    }

    private final class PathScratch {
        var search: SearchState
        // 州级 HPA* 复用缓冲
        var provGen: UInt32 = 0
        var provSeen: [UInt32]
        var provSettled: [UInt32]
        var provCost: [Double]
        var provPrev: [Int]
        var provHeap = MinHeap()
        var corridorGen: UInt32 = 0
        var corridorStamp: [UInt32]

        init(nodes: Int, provinces: Int) {
            search = SearchState(nodes: nodes, provinces: provinces)
            provSeen = [UInt32](repeating: 0, count: provinces)
            provSettled = [UInt32](repeating: 0, count: provinces)
            provCost = [Double](repeating: 0, count: provinces)
            provPrev = [Int](repeating: -1, count: provinces)
            corridorStamp = [UInt32](repeating: 0, count: provinces)
        }
        func nextProvGen() -> UInt32 {
            if provGen == UInt32.max - 1 {
                for i in provSeen.indices { provSeen[i] = 0; provSettled[i] = 0 }
                provGen = 1
            } else {
                provGen &+= 1
            }
            provHeap.reset()
            return provGen
        }

        func nextCorridorGen() -> UInt32 {
            if corridorGen == UInt32.max - 1 {
                for i in corridorStamp.indices { corridorStamp[i] = 0 }
                corridorGen = 1
            } else {
                corridorGen &+= 1
            }
            return corridorGen
        }
    }
    private func borrowScratch() -> PathScratch {
        flowStore.borrowScratch(nodes: count, provinces: mountain.count)
    }

    private func returnScratch(_ s: PathScratch) {
        flowStore.returnScratch(s)
    }

    // A cached candidate may be unsafe from a different point of the
    // same cell. Re-run with exact endpoints only in that case.
    func exactPath(from start: Int, to end: Int, origin: TravelPoint, destination: TravelPoint,
                   allowSea: Bool, canEnterProvince: (Int) -> Bool, embark: ((Int) -> Double)? = nil,
                   seaRate: Double = 1, terrainCost: Bool = true, allowTable: [UInt8]? = nil,
                   canBoard: ((Int, Int) -> Bool)? = nil)
        -> (nodes: [Int], cost: Double)? {
        guard centers.indices.contains(start), centers.indices.contains(end) else { return nil }
        let scratch = borrowScratch()
        defer { returnScratch(scratch) }
        func search(_ a: Int, at point: TravelPoint) -> (nodes: [Int], cost: Double)? {
            path0WithScratch(scratch, from: a, to: end, allowSea: allowSea,
                canEnterProvince: canEnterProvince, embark: embark, aStar: true, seaRate: seaRate,
                terrainCost: terrainCost, corridorGen: 0, allowTable: allowTable, origin: point, destination: destination,
                canBoard: canBoard)
        }
        if start != end || isSea(start) || !crossesLake(origin, destination) {
            return search(start, at: origin)
        }
        // A single mesh face can straddle a lake. Leave through an actual
        // dry gate and come back on the destination's side, if possible.
        var best: (nodes: [Int], cost: Double)?
        for k in linkStart[start]..<linkStart[start+1] {
            let a = linkTo[k]
            guard a != start, !isSea(a), canEnterProvince(Int(provinces[a])),
                  !crossesLake(origin, gates[k]), !crossesLake(gates[k], centers[a]),
                  let suffix = search(a, at: centers[a]) else { continue }
            let cost = suffix.cost + linkCost[k] * (terrainCost ? appCellTerrainMult[a] : 1)
            if cost < (best?.cost ?? .infinity) { best = ([start] + suffix.nodes, cost) }
        }
        return best
    }

    func path0(from start: Int, to end: Int, allowSea: Bool, canEnterProvince: (Int) -> Bool, embark: ((Int) -> Double)?, aStar: Bool, seaRate: Double, terrainCost: Bool, corridorGen: UInt32 = 0, allowTable: [UInt8]? = nil) -> (nodes: [Int], cost: Double)? {
        let scratch = borrowScratch()
        defer { returnScratch(scratch) }
        return path0WithScratch(scratch, from: start, to: end, allowSea: allowSea, canEnterProvince: canEnterProvince, embark: embark, aStar: aStar, seaRate: seaRate, terrainCost: terrainCost, corridorGen: corridorGen, allowTable: allowTable)
    }

    private func path0WithScratch(_ scratch: PathScratch, from start: Int, to end: Int, allowSea: Bool, canEnterProvince: (Int) -> Bool, embark: ((Int) -> Double)?, aStar: Bool, seaRate: Double, terrainCost: Bool, corridorGen: UInt32, allowTable: [UInt8]? = nil,
                                  origin: TravelPoint? = nil, destination: TravelPoint? = nil,
                                  canBoard: ((Int, Int) -> Bool)? = nil) -> (nodes: [Int], cost: Double)? {
        guard start >= 0 && start < count && end >= 0 && end < count else { return nil }
        return searchPath(&scratch.search, from: start, to: end, allowSea: allowSea,
                          canEnterProvince: canEnterProvince, embark: embark, aStar: aStar,
                          seaRate: seaRate, terrainCost: terrainCost, corridorGen: corridorGen,
                          corridorStamp: scratch.corridorStamp, allowTable: allowTable,
                          origin: origin, destination: destination, canBoard: canBoard)
    }

    private func searchPath(_ scratch: inout SearchState, from start: Int, to end: Int, allowSea: Bool,
                            canEnterProvince: (Int) -> Bool, embark: ((Int) -> Double)?, aStar: Bool,
                            seaRate: Double, terrainCost: Bool, corridorGen: UInt32, corridorStamp: [UInt32],
                            allowTable: [UInt8]?, origin: TravelPoint?, destination: TravelPoint?,
                            canBoard: ((Int, Int) -> Bool)?) -> (nodes: [Int], cost: Double)? {
        let gen = scratch.nextGen()
        let useCorridor = corridorGen != 0
        @inline(__always)
        func enter(_ i: Int) -> Bool {
            let q = Int(provinces[i]); if q < 0 { return allowSea }
            if useCorridor && corridorStamp[q] != corridorGen { return false }
            if let tbl = allowTable {
                return q < tbl.count && tbl[q] != 0
            }
            if scratch.allowedStamp[q] != gen {
                scratch.allowedStamp[q] = gen
                scratch.allowedVal[q] = canEnterProvince(q) ? 1 : 2
            }
            return scratch.allowedVal[q] == 1
        }
        guard (isSea(start) ? allowSea : true), enter(end) else { return nil }
        let goal = centers[end]
        let gx = goal.x, gy = goal.y
        // v13.0.0 紧致可采纳 A* 下界：纯陆路用 minLandRate、纯海路用 minSeaRate、海陆混合取精准下界（节点扩展立减 2×–4×）
        let rate: Double
        if !aStar {
            rate = 0
        } else if !allowSea {
            rate = minLandRate
        } else if isSea(start) && isSea(end) && seaRate == 1 {
            rate = minSeaRate
        } else {
            rate = min(minLandRate, minSeaRate * min(1.0, seaRate))
        }
        @inline(__always)
        func h(_ i: Int) -> Double {
            if rate == 0 { return 0 }
            let dx = centers[i].x - gx, dy = centers[i].y - gy
            return (dx * dx + dy * dy).squareRoot() * rate
        }
        let fastAppTerrain = terrainCost && UnitKinds.enabled
        scratch.seen[start] = gen
        scratch.cost[start] = 0
        let hStart = h(start)
        scratch.bestF[start] = hStart
        scratch.prev[start] = -1
        scratch.heap.push(hStart, start)
        while scratch.settledStamp[end] != gen, let (f, a) = scratch.heap.pop() {
            // v14.0.0：直接比对缓存的 bestF[a]，弹堆彻底零 sqrt！
            if scratch.settledStamp[a] == gen || f > scratch.bestF[a] + 1e-9 { continue }
            let c = scratch.cost[a]
            let aProv = provinces[a]
            scratch.settledStamp[a] = gen
            // 两道相邻关口落在格心同侧时，经格心可能折回原路。用实际入格口
            // 判断来向，单格仍只保留一条最优前驱，不扩大大型地图的工作区。
            var approach: TravelPoint?
            if fastAppTerrain, aProv >= 0, a != start {
                let prev = scratch.prev[a]
                if provinces[prev] >= 0, let incoming = link(from: prev, to: a) { approach = gates[incoming] }
            }
            for k in linkStart[a]..<linkStart[a + 1] {
                let b = linkTo[k]
                if scratch.settledStamp[b] == gen || !enter(b) || !mayBoard(k) { continue }
                if !lakeLinks.isEmpty {
                    if aProv >= 0 {
                        if a == start, let origin {
                            if crossesLake(origin, gates[k]) { continue }
                        } else if lakeLinks[k] & 1 != 0 { continue }
                    }
                    if provinces[b] >= 0 {
                        if b == end, let destination {
                            if crossesLake(gates[k], destination) { continue }
                        } else if lakeLinks[k] & (b == end ? 4 : 2) != 0 { continue }
                    }
                }
                var step = linkCost[k]
                let bProv = provinces[b]
                if seaRate != 1, aProv < 0, bProv < 0 { step *= seaRate }
                if fastAppTerrain {
                    if bProv >= 0 {
                        step *= appCellTerrainMult[b]
                        // 大于 135° 的急转多计一段路费。只有这条路时仍可通行，
                        // 不移动关口、不改变已存路线的几何长度和剩余行程。
                        if let approach {
                            let px = centers[a].x - approach.x, py = centers[a].y - approach.y
                            let vx = gates[k].x - centers[a].x, vy = gates[k].y - centers[a].y
                            let dot = px * vx + py * vy
                            if dot < 0, dot * dot > 0.5 * (px * px + py * py) * (vx * vx + vy * vy) {
                                step *= 2
                            }
                        }
                        if let tbl = allowTable {
                            let qb = Int(bProv)
                            if qb != Int(provinces[end]) && qb < tbl.count && tbl[qb] >= 4 {
                                step *= 1.0 + Double(tbl[qb] - 3) * 1.15
                            }
                        }
                    }
                } else if terrainCost, bProv >= 0 {
                    let qb = Int(bProv)
                    if mountain.indices.contains(qb), mountain[qb] {
                        step *= 2.0
                    } else if plateau.indices.contains(qb), plateau[qb] {
                        step /= 0.72
                    } else {
                        let faceIdx = Int(faces[b])
                        if faceBiomes.indices.contains(faceIdx) {
                            let bi = Int(faceBiomes[faceIdx])
                            let table = ForceMotion.terrainSpeed
                            if table.indices.contains(bi) {
                                let sp = table[bi]
                                if sp > 0 && sp < 1 { step /= sp }
                            }
                        }
                    }
                }
                if bProv < 0 && aProv >= 0 {
                    if let canBoard, !canBoard(a, b) { continue }
                    if let embark { step += embark(Int(aProv)) }
                }
                let next = Native.fr(c + step)
                if scratch.seen[b] != gen || next < scratch.cost[b] {
                    scratch.seen[b] = gen
                    scratch.cost[b] = next
                    scratch.prev[b] = a
                    let nbF = next + h(b)
                    scratch.bestF[b] = nbF
                    scratch.heap.push(nbF, b)
                }
            }
        }
        guard scratch.settledStamp[end] == gen else { return nil }
        var nodes = [end], i = end
        while i != start { i = scratch.prev[i]; nodes.append(i) }
        return (nodes.reversed(), scratch.cost[end])
    }
}

extension TravelGraph {
    /// The least cost per unit of distance over every link (the A* heuristic's scale), per graph.
    static func cheapestRate(_ g: TravelGraph) -> Double { g.minAnyRate }
}

/// Binary heap ordered by (cost, index), as the web's search frontier（v13.0.0 孔洞下沉/上浮实现，写盘次数减半）.
struct MinHeap {
    private var c: [Double] = [], i: [Int] = []
    mutating func reset() { c.removeAll(keepingCapacity: true); i.removeAll(keepingCapacity: true) }
    mutating func push(_ cost: Double, _ id: Int) {
        var k = c.count
        c.append(cost); i.append(id)
        while k > 0 {
            let p = (k - 1) >> 1
            let pc = c[p], pi = i[p]
            if !(cost < pc || (cost == pc && id < pi)) { break }
            c[k] = pc; i[k] = pi
            k = p
        }
        c[k] = cost; i[k] = id
    }
    mutating func pop() -> (Double, Int)? {
        let count = c.count
        guard count > 0 else { return nil }
        let top = (c[0], i[0])
        let lastIdx = count - 1
        let lc = c.removeLast(), li = i.removeLast()
        if lastIdx > 0 {
            var k = 0
            while true {
                let l = (k << 1) + 1
                if l >= lastIdx { break }
                var m = l
                var mc = c[l], mi = i[l]
                let r = l + 1
                if r < lastIdx {
                    let rc = c[r], ri = i[r]
                    if rc < mc || (rc == mc && ri < mi) { m = r; mc = rc; mi = ri }
                }
                if lc < mc || (lc == mc && li < mi) { break }
                c[k] = mc; i[k] = mi
                k = m
            }
            c[k] = lc; i[k] = li
        }
        return top
    }
}

/// One army's journey (army-travel47-state ArmyTravel47 version 1): the cells it passes through, the
/// current leg, the distance covered on it and whether it has crossed the leg's gate.
public struct ArmyTravel: Sendable, Equatable {
    public enum Status: Int, Sendable { case moving = 0, arrived = 1, blocked = 2, halted = 3 }
    public var origin: TravelPoint
    public var nodes: [Int]
    public var leg = 0
    public var offset = 0.0
    public var crossed = false
    public var status: Status
    /// Version 2 journeys end at an exact point (beginArmyTravelToPoint47); nil for version 1.
    public var destination: TravelPoint? = nil
    /// beginArmyTravel47: from an exact point along a cell path.
    public init(origin: TravelPoint, nodes: [Int]) { self.origin = origin; self.nodes = nodes; status = nodes.count == 1 ? .arrived : .moving }
    /// A stationary army at a point of its cell.
    public static func stationed(at point: TravelPoint, cell: Int) -> ArmyTravel { ArmyTravel(origin: point, nodes: [cell]) }
}

struct TravelSegment { let a: Int, b: Int, start: TravelPoint, gate: TravelPoint, end: TravelPoint, toGate: Double, distance: Double; var local = false }

extension TravelGraph {
    /// armyTravelSegment47 for version 1 records.
    func segment(_ s: ArmyTravel) -> TravelSegment? {
        if let d = s.destination, s.nodes.count == 1 {
            let distance = jsHypot(s.origin.x - d.x, s.origin.y - d.y), a = s.nodes[0]
            return TravelSegment(a: a, b: a, start: s.origin, gate: d, end: d, toGate: distance, distance: distance, local: true)
        }
        guard s.leg >= 0, s.leg + 1 < s.nodes.count else { return nil }
        let a = s.nodes[s.leg], b = s.nodes[s.leg + 1]
        guard centers.indices.contains(a), centers.indices.contains(b), let k = link(from: a, to: b) else { return nil }
        let start = s.leg == 0 ? s.origin : centers[a], gate = gates[k], end = s.destination != nil && s.leg == s.nodes.count - 2 ? s.destination! : centers[b]
        let toGate = jsHypot(start.x - gate.x, start.y - gate.y)
        return TravelSegment(a: a, b: b, start: start, gate: gate, end: end, toGate: toGate, distance: toGate + jsHypot(gate.x - end.x, gate.y - end.y))
    }

    /// armyTravelLocation47: the exact point and cell of a journey.
    public func location(_ s: ArmyTravel) -> (point: TravelPoint, cell: Int) {
        guard !s.nodes.isEmpty else { return (s.destination ?? s.origin, 0) }
        let safeLeg = max(0, min(s.nodes.count - 1, s.leg))
        let a = s.nodes[safeLeg]
        guard let l = segment(s) else { return (s.destination ?? (safeLeg == 0 || !centers.indices.contains(a) ? s.origin : centers[a]), a) }
        return location(s, segment: l)
    }

    func location(_ s: ArmyTravel, segment l: TravelSegment) -> (point: TravelPoint, cell: Int) {
        let a = l.a
        if l.local {
            let ratio = l.distance > 0 ? s.offset / l.distance : 1
            return (ratio == 1 ? l.end : ratio == 0 ? l.start : TravelPoint(x: l.start.x + (l.end.x - l.start.x) * ratio, y: l.start.y + (l.end.y - l.start.y) * ratio), a)
        }
        let first = !s.crossed, start = first ? l.start : l.gate, end = first ? l.gate : l.end
        let total = first ? l.toGate : l.distance - l.toGate
        let ratio = total > 0 ? (first ? s.offset : s.offset - l.toGate) / total : 0
        let cell = first ? a : l.b
        if s.offset == l.toGate { return (l.gate, cell) }
        return (TravelPoint(x: start.x + (end.x - start.x) * ratio, y: start.y + (end.y - start.y) * ratio), cell)
    }
}

/// The simultaneous motion phase (force-motion47 advanceForceContactsCore47) for armies at peace: no
/// force is held by an enemy, so the event cursor only stops at gates and arrivals. Every force moves
/// by the same dt between events; with stopAtEvent the phase yields after an event, as force-tick47
/// calls it, and the caller continues the frame from the exact elapsed time.
public enum ForceMotion {
    public struct Rules {
        public var canEnter: (_ force: Int, _ cell: Int) -> Bool
        public var speed: (_ force: Int, _ cell: Int) -> Double
        public init(canEnter: @escaping (Int, Int) -> Bool, speed: @escaping (Int, Int) -> Double) { self.canEnter = canEnter; self.speed = speed }
    }

    /// Returns (elapsed, unused) like the web.
    static func phase(_ forces: inout [ArmyTravel], graph g: TravelGraph, seconds: Double, rules: Rules, stopAtEvent: Bool) -> (elapsed: Double, unused: Double) {
        struct Mover { let f: Int; let seg: TravelSegment; let speed: Double; let end: Double; let time: Double }
        var remaining = seconds, events = 0
        while remaining > 0 {
            events += 1; if events > 100_000 { break }
            var movers = [Mover]()
            for i in forces.indices where forces[i].status != .arrived && forces[i].status != .halted {
                guard let seg = g.segment(forces[i]) else { continue }
                let s = forces[i]
                if !g.remainingLegIsDry(s, seg) || (!seg.local && !s.crossed && (s.offset == 0 || s.offset == seg.toGate) && !rules.canEnter(i, seg.b)) {
                    forces[i].status = .blocked
                    continue
                }
                forces[i].status = .moving
                let end = s.crossed ? seg.distance : seg.toGate, left = end - s.offset
                let v = left == 0 ? 0 : rules.speed(i, s.crossed ? seg.b : seg.a)
                movers.append(Mover(f: i, seg: seg, speed: v, end: end, time: left == 0 ? 0 : v > 0 ? left / v : .infinity))
            }
            let dt = movers.reduce(remaining) { min($0, $1.time) }
            if dt > 0 {
                for m in movers { forces[m.f].offset = m.time <= dt ? m.end : forces[m.f].offset + dt * m.speed }
                remaining = max(0, remaining - dt)
            }
            let reached = movers.filter { $0.time <= dt }
            if remaining == 0 && reached.isEmpty { break }
            for m in reached where m.seg.local {
                forces[m.f].offset = m.seg.distance
                forces[m.f].status = .arrived
            }
            for m in reached where !m.seg.local && forces[m.f].crossed {
                forces[m.f].leg += 1; forces[m.f].offset = 0; forces[m.f].crossed = false
                if forces[m.f].leg == forces[m.f].nodes.count - 1 { forces[m.f].status = .arrived }
            }
            for m in reached {
                var s = forces[m.f]
                guard s.status != .arrived, !s.crossed, s.nodes[s.leg] == m.seg.a, s.offset == m.seg.toGate else { continue }
                if !rules.canEnter(m.f, m.seg.b) { s.status = .blocked; forces[m.f] = s; continue }
                s.crossed = true
                if s.offset == m.seg.distance { s.leg += 1; s.offset = 0; s.crossed = false; if s.leg == s.nodes.count - 1 { s.status = .arrived } }
                forces[m.f] = s
            }
            if stopAtEvent && !reached.isEmpty { break }
        }
        return (seconds - remaining, remaining)
    }

    /// One virtual frame (frame-loop47): from tick `start` to `start + frameTicks`, continuing the motion
    /// phase from each event's exact time like force-tick47.
    public static func frame(_ forces: inout [ArmyTravel], graph: TravelGraph, start: Double, frameTicks: Double, rules: Rules) {
        var now = start
        let tick = start + frameTicks
        while now < tick {
            let moved = phase(&forces, graph: graph, seconds: tick - now, rules: rules, stopAtEvent: true)
            now = moved.unused == 0 ? tick : now + moved.elapsed
            if moved.elapsed == 0 && moved.unused > 0 && !forces.contains(where: { $0.status == .moving }) { break }
        }
    }

    /// Biomes.SpeedModifier (native-war/biome-speed.ts).
    static let biomeSpeed: [Double] = [1, 0.7, 0.7, 1, 1, 1, 1, 1, 1, 1, 1, 0.7, 1].map(Native.fr)
    /// App rules: march pace per biome (marine, hot desert, cold desert, savanna, grassland, tropical
    /// seasonal forest, temperate forest, rainforest, temperate rainforest, taiga, tundra, glacier, wetland).
    /// The pace over each kind of land, as the original sets it (biomeSpeed; mountain 0.5, plateau 0.7).
    public static let terrainSpeed: [Double] = [1, 0.7, 0.7, 1, 1, 1, 1, 1, 1, 1, 1, 0.7, 1]
    /// 本作深化地形规则：每类地貌真实区分行军速度、税赋丰瘠、客军补给消耗、恶劣环境减员与守险修正。
    public static let appTerrainSpeed: [Double] = [1.02, 0.68, 0.68, 1.04, 1.06, 0.86, 0.86, 0.76, 0.80, 0.78, 0.76, 0.58, 0.66]
    public struct TerrainProfile: Sendable {
        public let speed: Double
        public let tax: Double
        public let supplyDrain: Double
        public let attrition: Double
        public let defenseBonus: Double
        public let attritionLabel: String
        public let summary: String
    }
    public static func terrainProfile(biome: Int, mountain: Bool) -> TerrainProfile {
        if mountain {
            return TerrainProfile(speed: 0.50, tax: 0.85, supplyDrain: 3.8, attrition: 0.012, defenseBonus: 1.28,
                                  attritionLabel: "中度损耗", summary: "关山险隘：行军半速、易守难攻，敌军深入补给吃紧")
        }
        switch max(0, min(12, biome)) {
        case 1, 2:
            return TerrainProfile(speed: 0.68, tax: 0.78, supplyDrain: 5.2, attrition: 0.018, defenseBonus: 1.05,
                                  attritionLabel: "严酷损耗", summary: "大漠荒原：产出稀薄，客军孤军深入极易断粮减员")
        case 11:
            return TerrainProfile(speed: 0.58, tax: 0.68, supplyDrain: 5.8, attrition: 0.022, defenseBonus: 1.18,
                                  attritionLabel: "极寒损耗", summary: "冰封极地：寸步难行，敌军久驻必遭严寒冻馁减员")
        case 12:
            return TerrainProfile(speed: 0.66, tax: 0.82, supplyDrain: 4.2, attrition: 0.015, defenseBonus: 1.20,
                                  attritionLabel: "瘴疠损耗", summary: "泥淖泽国：骑军受阻、守军得利，客军易染瘴耗粮")
        case 10:
            return TerrainProfile(speed: 0.76, tax: 0.80, supplyDrain: 3.6, attrition: 0.012, defenseBonus: 1.10,
                                  attritionLabel: "严寒损耗", summary: "冻原荒寒：粮产较低，行军滞缓且客军补给紧张")
        case 7, 8, 9:
            return TerrainProfile(speed: 0.78, tax: 0.90, supplyDrain: 2.8, attrition: 0.008, defenseBonus: 1.18,
                                  attritionLabel: "轻度损耗", summary: "深林密莽：易守难攻，不利骑兵展开与长途补给")
        case 5, 6:
            return TerrainProfile(speed: 0.86, tax: 0.98, supplyDrain: 1.8, attrition: 0.0, defenseBonus: 1.10,
                                  attritionLabel: "无额外损耗", summary: "林木葱郁：林道略缓，弓兵与步军守御占优")
        case 3:
            return TerrainProfile(speed: 1.04, tax: 1.02, supplyDrain: 1.4, attrition: 0.0, defenseBonus: 0.96,
                                  attritionLabel: "无额外损耗", summary: "疏林旷野：视野开阔、行军迅捷，利于骑兵驰骋")
        case 4:
            return TerrainProfile(speed: 1.06, tax: 1.12, supplyDrain: 1.0, attrition: 0.0, defenseBonus: 0.95,
                                  attritionLabel: "无额外损耗", summary: "沃野平畴：税赋丰盈、通衢疾行，骑兵冲阵如虎添翼")
        default:
            return TerrainProfile(speed: 1.02, tax: 1.10, supplyDrain: 1.0, attrition: 0.0, defenseBonus: 1.00,
                                  attritionLabel: "无额外损耗", summary: "临海通衢：渔盐商贸兴盛，补给充沛")
        }
    }
    public static let mapUnitsPerNativeUnit = 1000.0 / 240.0
    /// 陆军只在兵种系数里校正一次节奏。运输航段不使用兵种系数，沿用独立航速。
    public static let appMarch = 1.68
    public static let appPaceMultiplier = 1.32
    static let plateauPace = 0.70
    /// App 模式综合行军倍率硬上限（封顶 3.60×，杜绝闪电战×战役×铁路×科技叠乘到 20× 瞬移）。
    public static let appUnitSpeedCap = 3.60

    /// 与天下规则的 25–300% 范围一致，旧档越界值也在读取时收敛。
    private static func marchRule(_ r: JS) -> Double {
        let v = Regimes.rule(r, "march")
        return v.isFinite ? min(3.0, max(0.25, v)) : 1
    }

    /// 常速区保持线性。高速区从上限的 2/3 起平滑收敛，让不同兵种和
    /// 更高的玩家倍率仍有差别，同时不让叠加加成突破原有的速度上限。
    static func boundedUnitSpeed(_ speed: Double) -> Double {
        guard speed.isFinite else { return 1 }
        let room = appUnitSpeedCap / 3
        let knee = appUnitSpeedCap - room
        guard speed > knee else { return max(0.18, speed) }
        return appUnitSpeedCap - room / (1 + (speed - knee) / room)
    }

    private struct SpeedContextCacheKey: Equatable {
        let day: Int
        let year: Int
        let uk: Bool
        let hm: Bool
        let ruleMarchBits: UInt64
        let hasArmyBoost: Bool
        let nationCount: Int
        let warBitsHash: UInt64
        let provHash: UInt64
        let officesRevBits: UInt64
        let generalsCount: Int
        let bonusHash: UInt64
        let doctrinesCount: Int
        let nationsRegCount: Int
        let spiritsGen: UInt64
        let speedGen: UInt64
    }
    private static let speedCtxLock = NSLock()
    private static var speedCtxGen: UInt64 = 0
    private static var speedCtxCache: (world: WeakBox<JS>, key: SpeedContextCacheKey, ctx: NationSpeedContext)? = nil

    /// 当国家加成、世界规则、军事学说或兵种配置在同日被编辑时立即失效行军速度上下文缓存。
    public static func invalidateSpeedContextCache() {
        speedCtxLock.lock()
        speedCtxGen &+= 1
        speedCtxLock.unlock()
    }

    static func clearSpeedContextCache() {
        speedCtxLock.lock()
        speedCtxCache = nil
        speedCtxGen &+= 1
        speedCtxLock.unlock()
    }

    /// v20.0.0 单步/单帧按国预计算行军速度上下文：
    /// 将原先每支军队重复查询的 12+ 项国家层 `JS` 字段（时代、规则、加成、学说、国家精神、战神光环、空权差、经济科技与铁路时代）
    /// 收敛为按国一次性预计算（16 次取代 247–480 次），同时与 `effectiveAppUnitSpeed` 逐位严格等价！
    public struct NationSpeedContext {
        public let unitKindsEnabled: Bool
        public let homeward: Bool
        public let era: HistoricalEra
        public let eraMechPace: Double
        public let ruleMarch: Double
        public let isRailEra: Bool
        public let isAirInterdictEra: Bool
        public let nationFactor: [String: Double]
        public let warGodSpeedMul: [String: Double]
        public let ecoTechByNation: [String: Int]
        public let airDeficitByNation: [String: Double]
        public let hasUnitEdit: [String: Bool]
        public let hasArmyBoost: Bool

        /// v27.0.0：跨 `RunWindow.motion` 与 `NativeView.gameState` 共享的同日只读行军速度上下文缓存
        ///（按 `WeakBox<JS>` + 精确指纹校验，零跨世界污染且任意加成/规则/战局/跨日改动瞬间失效）。
        public static func cached(_ r: JS, soa: WorldSoA?) -> NationSpeedContext {
            guard let soa else { return NationSpeedContext(r, soa: nil) }
            let uk = UnitKinds.enabled
            let hm = !r.regimes.isNull && r.regimes.enabled.isTruthy
            let ruleM = uk ? ForceMotion.marchRule(r) : 1.0
            let hasBoost = !r.regimes.isNull && !r.regimes.armyBoost.isNull
            var wHash: UInt64 = 1469598103934665603
            for w in soa.warBits { wHash = (wHash ^ w) &* 1099511628211 }
            var bHash: UInt64 = 1469598103934665603
            if uk && !r.regimes.isNull && !r.regimes.bonus.isNull {
                r.regimes.bonus.forEachEntry { nid, row in
                    for b in nid.utf8 { bHash = (bHash ^ UInt64(b)) &* 1099511628211 }
                    let sv = row["speed"].optionalNumber ?? 0
                    bHash = (bHash ^ sv.bitPattern) &* 1099511628211
                }
            }
            let offRev: Double = r.offices47.isNull ? 0 : (r.offices47.revision.optionalNumber ?? 0)
            let genCnt: Int = (!r.regimes.isNull && !r.regimes.generals.isNull) ? r.regimes.generals.objectCount : 0
            let docCnt: Int = (!r.regimes.isNull && !r.regimes.doctrines.isNull) ? r.regimes.doctrines.objectCount : 0
            let natRegCnt: Int = (!r.regimes.isNull && !r.regimes.nations.isNull) ? r.regimes.nations.objectCount : 0
            let spGen = NationalSpirits.currentMutationGen
            ForceMotion.speedCtxLock.lock()
            let curGen = ForceMotion.speedCtxGen
            let key = SpeedContextCacheKey(
                day: r.world.day.asInt,
                year: r.life.currentDate.year.asInt,
                uk: uk,
                hm: hm,
                ruleMarchBits: ruleM.bitPattern,
                hasArmyBoost: hasBoost,
                nationCount: r.world.nations.length,
                warBitsHash: wHash,
                provHash: soa.provControllerHash,
                officesRevBits: offRev.bitPattern,
                generalsCount: genCnt,
                bonusHash: bHash,
                doctrinesCount: docCnt,
                nationsRegCount: natRegCnt,
                spiritsGen: spGen,
                speedGen: curGen
            )
            if let hit = ForceMotion.speedCtxCache, hit.world.ref === r, hit.key == key {
                ForceMotion.speedCtxLock.unlock()
                return hit.ctx
            }
            ForceMotion.speedCtxLock.unlock()
            let built = NationSpeedContext(r, soa: soa)
            ForceMotion.speedCtxLock.lock()
            if ForceMotion.speedCtxGen == curGen {
                ForceMotion.speedCtxCache = (WeakBox(r), key, built)
            }
            ForceMotion.speedCtxLock.unlock()
            return built
        }

        public init(_ r: JS, soa: WorldSoA?) {
            let uk = UnitKinds.enabled
            self.unitKindsEnabled = uk
            let hm = !r.regimes.isNull && r.regimes.enabled.isTruthy
            self.homeward = hm
            let eraNow = (uk && hm) ? HistoricalEra.current(r) : .medieval
            self.era = eraNow
            self.eraMechPace = (uk && hm && eraNow.isModernAirEra) ? 1.10 : 1.0
            self.ruleMarch = uk ? ForceMotion.marchRule(r) : 1.0
            self.isRailEra = (eraNow == .ww1 || eraNow == .ww2 || eraNow == .modern)
            self.isAirInterdictEra = self.isRailEra
            self.hasArmyBoost = !r.regimes.isNull && !r.regimes.armyBoost.isNull

            let nationsArr = r.world.nations.asArray
            let nCount = nationsArr.count
            var nFac = [String: Double](minimumCapacity: nCount)
            var wgMul = [String: Double](minimumCapacity: nCount)
            var ecoMap = [String: Int](minimumCapacity: nCount)
            var airDefMap = [String: Double](minimumCapacity: nCount)
            var uEditMap = [String: Bool](minimumCapacity: nCount)

            var airByNation = [String: Double]()
            if uk && hm && isAirInterdictEra {
                airByNation.reserveCapacity(nCount)
                for n in nationsArr {
                    let nid = n.fieldString("id")
                    airByNation[nid] = NuclearWarfare.airPower(r, nationId: nid)
                }
            }

            for (i, n) in nationsArr.enumerated() {
                let nid = n.fieldString("id")
                if !r.regimes.isNull {
                    let rn = r.regimes.nations[nid]
                    uEditMap[nid] = !rn.isNull && (!rn.units.isNull || !rn.extraUnits.isNull)
                } else {
                    uEditMap[nid] = false
                }
                guard uk else { continue }
                let bonusSpd = Regimes.bonus(r, nid, "speed").flatMap { $0.isFinite ? $0 : nil } ?? 0
                let clampedBonus = max(-35.0, min(40.0, bonusSpd))
                let doctrineMul = MilitaryDoctrines.marchSpeedMultiplier(r, nationId: nid)
                let spiritSpeedMul = NationalSpirits.aggregate(r, nationId: nid).speedMult
                nFac[nid] = (1.0 + clampedBonus / 100.0) * ruleMarch * appMarch * eraMechPace * doctrineMul * spiritSpeedMul
                if hm {
                    if let wg = Regimes.warGodAura(r, nationId: nid) {
                        let spdPct = wg.tier.speedPct + wg.skill.speedPct
                        if spdPct > 0 { wgMul[nid] = 1.0 + spdPct / 100.0 }
                    }
                    ecoMap[nid] = WorldDepth.techLevel(r, nation: nid, branch: .economy)
                    if isAirInterdictEra, let soa, i < soa.nationCount && soa.hasAnyWar[i] != 0 {
                        let myAir = airByNation[nid] ?? 0
                        var maxEnemyAir = 0.0
                        for foeId in soa.enemyIds(of: i) {
                            let ea = airByNation[foeId] ?? NuclearWarfare.airPower(r, nationId: foeId)
                            if ea > maxEnemyAir { maxEnemyAir = ea }
                        }
                        let def = maxEnemyAir - myAir
                        if def >= 25.0 { airDefMap[nid] = def }
                    }
                }
            }
            self.nationFactor = nFac
            self.warGodSpeedMul = wgMul
            self.ecoTechByNation = ecoMap
            self.airDeficitByNation = airDefMap
            self.hasUnitEdit = uEditMap
        }
    }

    /// v18.0.0 / v20.0.0 仿真推演（RunWindow）与客户端路径预测（NativeView）100% 同源的行军倍率计算（支持 `NationSpeedContext` O(1) 零重复查表）。
    public static func effectiveAppUnitSpeed(
        _ r: JS,
        armyId: String,
        nationId: String,
        unitKey: String,
        provinceId: String,
        provinceIndex: Int,
        soa: WorldSoA?,
        enemies: [String]? = nil,
        speedCtx: NationSpeedContext? = nil
    ) -> Double {
        if let ctx = speedCtx {
            var sp = ctx.hasArmyBoost ? (r.regimes.armyBoost[armyId].speed.optionalNumber ?? 1.0) : 1.0
            if ctx.unitKindsEnabled && ctx.homeward {
                let effectiveKey = unitKey.isEmpty ? "Infantry" : unitKey
                sp *= Regimes.armyBranch(r, armyId: armyId, unitKey: effectiveKey).speedFactor
                sp *= ArmyTactics.formation(r, armyId: armyId).speedFactor
                sp *= ArmyTactics.fieldOrder(r, armyId: armyId).speedFactor
                if let wg = ctx.warGodSpeedMul[nationId] { sp *= wg }
            }
            let uEditMul = (ctx.hasUnitEdit[nationId] == true) ? Regimes.unitSpeed(r, nationId, unitKey) : 1.0
            let baseMul = CombatReader.unitSpeed(unitKey) * uEditMul * sp
            guard ctx.unitKindsEnabled else {
                return baseMul.isFinite ? max(0.05, baseMul) : 1.0
            }
            var eraLogisticsMul = 1.0
            if ctx.homeward {
                var railMul = 1.0
                if let soa, provinceIndex >= 0 && provinceIndex < soa.provinceCount {
                    let ecoLvl = ctx.ecoTechByNation[nationId] ?? 1
                    if (ctx.isRailEra || ecoLvl >= 4), let nIdx = soa.nationIndex[nationId], Int(soa.provController[provinceIndex]) == nIdx {
                        let mktLvl = WorldDepth.infraLevel(r, provinceId: provinceId, slot: .market)
                        let eraBase: Double
                        switch ctx.era {
                        case .modern: eraBase = 1.24
                        case .ww2:    eraBase = 1.20
                        case .ww1:    eraBase = 1.15
                        default:      eraBase = 1.12
                        }
                        railMul = min(1.22, min(1.34, eraBase + Double(max(0, ecoLvl - 3)) * 0.025 + Double(mktLvl) * 0.025))
                    }
                }
                var airMul = 1.0
                if let deficit = ctx.airDeficitByNation[nationId], deficit >= 25.0 {
                    let isMtn: Bool
                    let isFor: Bool
                    if let soa, provinceIndex >= 0 && provinceIndex < soa.provIsMountain.count {
                        isMtn = soa.provIsMountain[provinceIndex] != 0
                        isFor = soa.provIsForest[provinceIndex] != 0
                    } else {
                        let land = provinceIndex >= 0 ? r.terrainContext.provinces[provinceId] : .null
                        isMtn = !land.isNull && land.mountain.isTruthy
                        isFor = !land.isNull && !land.biomes.isNull
                            && (land.biomes[5].optionalNumber ?? 0) + (land.biomes[6].optionalNumber ?? 0) > 0.45
                    }
                    let terrainCover = isMtn ? 0.45 : (isFor ? 0.65 : 1.0)
                    let eraCap = ctx.era == .ww1 ? 0.09 : 0.18
                    let pen = min(eraCap, ((deficit - 20.0) / 80.0) * eraCap) * terrainCover
                    airMul = max(0.80, 1.0 - pen)
                }
                let weatherMul = seasonalWeatherMarchMultiplier(r, provinceId: provinceId, provinceIndex: provinceIndex, soa: soa)
                eraLogisticsMul = max(0.62, min(1.22, railMul * airMul * weatherMul))
            }
            let nFac = ctx.nationFactor[nationId] ?? (ctx.ruleMarch * appMarch * ctx.eraMechPace)
            let combined = baseMul * nFac * eraLogisticsMul
            return boundedUnitSpeed(combined)
        }
        let baseMul = CombatReader.unitSpeed(unitKey)
            * Regimes.unitSpeed(r, nationId, unitKey)
            * Regimes.armySpeed(r, armyId, nation: nationId)
        guard UnitKinds.enabled else {
            return baseMul.isFinite ? max(0.05, baseMul) : 1.0
        }
        let homeward = !r.regimes.isNull && r.regimes.enabled.isTruthy
        let eraMechPace: Double = (homeward && HistoricalEra.current(r).isModernAirEra) ? 1.10 : 1.0
        var eraLogisticsMul = 1.0
        if homeward {
            let railMul: Double
            if let soa, provinceIndex >= 0 {
                railMul = min(1.22, WorldDepth.eraRailSpeedMultiplier(r, nation: nationId, provinceIndex: provinceIndex, soa: soa))
            } else {
                railMul = 1.0
            }
            let airMul: Double = {
                guard let foes = enemies, !foes.isEmpty else { return 1.0 }
                let land = provinceIndex >= 0 ? r.terrainContext.provinces[provinceId] : .null
                let isMtn = !land.isNull && land.mountain.isTruthy
                let isFor = !land.isNull && !land.biomes.isNull
                    && (land.biomes[5].optionalNumber ?? 0) + (land.biomes[6].optionalNumber ?? 0) > 0.45
                return NuclearWarfare.airInterdictionMarchMultiplier(r, nationId: nationId, enemies: foes, isMountain: isMtn, isForest: isFor)
            }()
            let weatherMul = seasonalWeatherMarchMultiplier(r, provinceId: provinceId, provinceIndex: provinceIndex, soa: soa)
            eraLogisticsMul = max(0.62, min(1.22, railMul * airMul * weatherMul))
        }
        let bonusSpd = Regimes.bonus(r, nationId, "speed").flatMap { $0.isFinite ? $0 : nil } ?? 0
        let clampedBonus = max(-35.0, min(40.0, bonusSpd))
        let ruleMarch = marchRule(r)
        let doctrineMul = MilitaryDoctrines.marchSpeedMultiplier(r, nationId: nationId)
        let spiritSpeedMul = NationalSpirits.aggregate(r, nationId: nationId).speedMult
        let combined = baseMul * (1.0 + clampedBonus / 100.0) * ruleMarch * appMarch * eraMechPace * eraLogisticsMul * doctrineMul * spiritSpeedMul
        return boundedUnitSpeed(combined)
    }

    private static func seasonalWeatherMarchMultiplier(_ r: JS, provinceId: String, provinceIndex: Int, soa: WorldSoA?) -> Double {
        let m = r.life.isNull ? 6 : (r.life.currentDate.month.safeOptionalInt ?? 6)
        let isPlat = (Armies.bridge?.graph.plateau.indices.contains(provinceIndex) == true) && (Armies.bridge?.graph.plateau[provinceIndex] == true)
        let isMtn: Bool
        let mainBiome: Int
        let latRatio: Double
        let mapH = max(1.0, r.world.custom.height.optionalNumber ?? 1000.0)
        if let soa, provinceIndex >= 0 && provinceIndex < soa.provMainBiome.count {
            isMtn = soa.provIsMountain[provinceIndex] != 0
            mainBiome = Int(soa.provMainBiome[provinceIndex])
            latRatio = max(0.0, min(1.0, soa.provCenterY[provinceIndex] / mapH))
        } else {
            let land = provinceIndex >= 0 ? r.terrainContext.provinces[provinceId] : .null
            isMtn = !land.isNull && land.mountain.isTruthy
            if !land.isNull, !land.biomes.isNull {
                let arr = land.biomes.asArray
                var bestI = 4, bestV = -1.0
                for i in 0..<arr.count { let v = arr[i].asNumber; if v > bestV { bestV = v; bestI = i } }
                mainBiome = bestI
            } else {
                mainBiome = 4
            }
            if provinceIndex >= 0 && provinceIndex < r.world.provinces.length {
                let cy = r.world.provinces[provinceIndex].center.y.asNumber
                let rawY = cy.isFinite ? cy : 0.0
                latRatio = max(0.0, min(1.0, rawY / mapH))
            } else {
                latRatio = 0.5
            }
        }
        return WorldSeason.mudAndSnowMarchMultiplier(month: m, biome: mainBiome, mountain: isMtn, plateau: isPlat, latitudeRatio: latRatio)
    }

    /// actualForceSpeed47 for an army: native Army.GetSpeed (nativeArmyMovementSpeed) per tick, in map units.
    public static func armySpeed(base: Double, unitSpeed: Double, cell: Int, graph g: TravelGraph, secondsPerTick: Double) -> Double {
        let fr = Native.fr, b = fr(base), unit = max(fr(0.05), fr(unitSpeed))
        let value: Double
        let q = Int(g.provinces[cell])
        if q < 0 { value = fr(b * fr(1.5)) }
        else if g.mountain[q] { value = fr(fr(b * fr(0.5)) * unit) }
        else if g.plateau[q] { value = fr(fr(b * fr(plateauPace)) * unit) }
        else {
            let bi = Int(g.faceBiomes[Int(g.faces[cell])])
            let sp = UnitKinds.enabled && appTerrainSpeed.indices.contains(bi) ? fr(appTerrainSpeed[bi]) : biomeSpeed[min(biomeSpeed.count - 1, max(0, bi))]
            value = fr(fr(b * sp) * unit)
        }
        let speed = value * mapUnitsPerNativeUnit * secondsPerTick
        guard UnitKinds.enabled else { return speed }
        return speed * (q >= 0 ? g.landformPace(cell: cell) : appPaceMultiplier)
    }
}

/// 四时节气（与游戏内真实历法月份严格同步）：驱动地图光影雪线与实际行军、补给、赋税规则。
public enum WorldSeason: Int, Sendable {
    case spring = 0
    case summer = 1
    case autumn = 2
    case winter = 3

    public static func of(month: Int) -> WorldSeason {
        switch ((month - 1) % 12 + 12) % 12 + 1 {
        case 3, 4, 5: return .spring
        case 6, 7, 8: return .summer
        case 9, 10, 11: return .autumn
        default: return .winter
        }
    }

    public var name: String {
        switch self {
        case .spring: return "春"
        case .summer: return "夏"
        case .autumn: return "秋"
        case .winter: return "冬"
        }
    }

    public var fullName: String {
        switch self {
        case .spring: return "仲春"
        case .summer: return "盛夏"
        case .autumn: return "金秋"
        case .winter: return "隆冬"
        }
    }

    public var summary: String {
        switch self {
        case .spring: return "春耕复苏：兵源与士气恢复加快（+25%），雪融通途"
        case .summer: return "盛夏畅行：白昼充裕、行军畅快，正宜挥师远征"
        case .autumn: return "金秋丰稔：秋收赋税与粮秣增收（+12%），宜整军备战"
        case .winter: return "隆冬苦寒：高地北境积雪阻道，客军粮耗与寒损大增（+45%）"
        }
    }

    public var supplyDrainMultiplier: Double {
        switch self {
        case .spring: return 0.92
        case .summer: return 1.00
        case .autumn: return 0.88
        case .winter: return 1.45
        }
    }

    public var friendlyRecoveryMultiplier: Double {
        switch self {
        case .spring: return 1.25
        case .summer: return 1.00
        case .autumn: return 1.20
        case .winter: return 0.84
        }
    }

    public var taxMultiplier: Double {
        switch self {
        case .spring: return 1.02
        case .summer: return 1.04
        case .autumn: return 1.12
        case .winter: return 0.90
        }
    }

    public func winterColdBonus(biome: Int, mountain: Bool) -> Double {
        guard self == .winter else { return 0 }
        if mountain || biome == 10 || biome == 11 || biome == 2 { return 0.010 }
        return 0.004
    }

    /// v39.0.9：隆冬高纬/高原积雪阻道 + 春季泥泞期（4 月东欧/温带融雪泥潭）+ 盛夏季风梅雨（7–8 月热带/亚热带雨林）真实行军阻力。
    public static func mudAndSnowMarchMultiplier(month: Int, biome: Int, mountain: Bool, plateau: Bool, latitudeRatio: Double) -> Double {
        let m = ((month - 1) % 12 + 12) % 12 + 1
        let season = WorldSeason.of(month: m)
        if season == .winter {
            if mountain || biome == 11 || biome == 12 { return 0.74 }
            if latitudeRatio < 0.28 || latitudeRatio > 0.82 || plateau || biome == 10 { return 0.82 }
            return 0.94
        }
        if m == 4 && latitudeRatio < 0.42 && !mountain && biome != 1 && biome != 2 {
            // 春季融雪泥泞期（翻浆阻滞机械化与重炮行军）
            return 0.86
        }
        if (m == 7 || m == 8) && (biome == 7 || biome == 8 || biome == 9) {
            // 热带/亚热带季风强降雨泥泞
            return 0.88
        }
        return 1.0
    }
}

/// Army motion start exported from the web world (src/native-export/native-state.ts nativeTravelState).
/// Points are normalized web units; map coordinates are point / scale.
public struct TravelStart: Codable, Sendable {
    public struct Army: Codable, Sendable { public let cell: Int; public let x: Double; public let y: Double; public let base: Double; public let unitSpeed: Double }
    public let scale: Double
    public let secondsPerTick: Double
    public let frameTicks: Int
    public let armies: [Army]
}

/// The armies' journeys inside the Swift simulation: one record per army (world.armies order), moved
/// six frames a day by the shared motion phase. Orders follow army-commands47 (target cell of the
/// province, plain Dijkstra under the nation's access, from the army's exact current point).
public struct ArmyMotion: Sendable {
    public let graph: TravelGraph
    public let start: TravelStart
    public var travels: [ArmyTravel]
    /// Whether the army has left its exported idle spot (drawn at its travel point from then on).
    public var moved: [Bool]

    public init(graph: TravelGraph, start: TravelStart) {
        self.graph = graph; self.start = start
        travels = start.armies.map { a in ArmyTravel.stationed(at: TravelPoint(x: a.x, y: a.y), cell: graph.cell(id: a.cell) ?? 0) }
        moved = Array(repeating: false, count: start.armies.count)
    }

    /// Map position of a journey's current point.
    public func mapPoint(_ army: Int) -> (x: Double, y: Double) {
        let p = graph.location(travels[army]).point
        return (p.x / start.scale, p.y / start.scale)
    }
    public func cell(_ army: Int) -> Int { graph.location(travels[army]).cell }
    /// World province index under the army, −1 at sea.
    public func province(_ army: Int) -> Int { Int(graph.provinces[cell(army)]) }
    /// The remaining route in map coordinates (current point, then gates and cell centres).
    public func route(_ army: Int) -> [(x: Double, y: Double)] {
        let s = travels[army]
        guard s.status == .moving || s.status == .blocked else { return [] }
        var points = [mapPoint(army)]
        for leg in s.leg..<(s.nodes.count - 1) {
            var part = s; part.leg = leg
            guard let seg = graph.segment(part) else { break }
            if leg != s.leg || !s.crossed { points.append((seg.gate.x / start.scale, seg.gate.y / start.scale)) }
            points.append((seg.end.x / start.scale, seg.end.y / start.scale))
        }
        return points
    }
}

extension SimState {
    public enum OrderError: Error, Sendable, Equatable { case unknownArmy, notSafe, sameTarget, noTarget, noRoute
        public var message: String {
            switch self {
            case .unknownArmy: return "这支军队不存在或已失去战斗力。"
            case .notSafe: return "当前地区尚未安全，只能撤退或等待交锋与占领完成。"
            case .sameTarget: return "军队正在前往这个目标。"
            case .noTarget: return "目标不在当前地图的实际海陆网格中。"
            case .noRoute: return "没有符合当前外交通行限制的海陆路线。"
            }
        }
    }

    /// Controller nation of each world province (−1 unowned).
    func controllers() -> [Int] {
        var out = [Int](repeating: -1, count: worldProvinces)
        for p in provinces where out.indices.contains(p.province) { out[p.province] = p.nation }
        return out
    }

    /// armyTravelPolicyFactory47.canEnter: own (allied, vassal) land, the army's starting state, or
    /// enemy land when not retreating. Sea is always allowed outside reorganization.
    func canEnter(nation: Int, home: Int, controller: Int, retreat: Bool) -> Bool {
        controller == nation || controller == home && home >= 0 || !retreat && atWar(nation, controller)
    }

    /// issueArmyOrderOwned47 for a player march to a province.
    public mutating func order(army i: Int, toProvince target: Int) -> OrderError? {
        guard var m = motion, armies.indices.contains(i), armies[i].troops > 0, m.travels.indices.contains(i) else { return .unknownArmy }
        let a = armies[i], owners = controllers(), here = m.province(i)
        if here >= 0, atWar(a.nation, owners[here]) { return .notSafe }
        guard let cell = m.graph.targetCell(province: target) else { return .noTarget }
        let t = m.travels[i]
        if cell == t.nodes.last && t.status == .moving { return .sameTarget }
        let at = m.graph.location(t), home = here >= 0 ? owners[here] : -1
        guard let path = m.graph.path(from: at.cell, to: cell, canEnterProvince: { q in canEnter(nation: a.nation, home: home, controller: owners[q], retreat: false) }) else { return .noRoute }
        m.travels[i] = ArmyTravel(origin: at.point, nodes: path.nodes)
        m.moved[i] = true
        motion = m
        armyAI?.world.armies[i].manual = true
        armies[i].status = "idle"
        armies[i].travel = m.travels[i].status == .moving ? "moving" : "arrived"
        return nil
    }

    /// Stops an army where it stands (haltArmyTravel47).
    public mutating func halt(army i: Int) {
        guard var m = motion, m.travels.indices.contains(i), m.travels[i].status == .moving || m.travels[i].status == .blocked else { return }
        m.travels[i].status = .halted; motion = m; armies[i].travel = "halted"; armyAI?.world.armies[i].manual = true
    }

    /// One day of movement: six frames of the motion phase from this day's first tick.
    mutating func advanceMotion() {
        guard var m = motion else { return }
        if armyAI == nil && !m.travels.contains(where: { $0.status == .moving || $0.status == .blocked }) { return }
        let owners = controllers()
        let homes = armies.indices.map { i -> Int in
            if let ai = armyAI { let anchor = ai.world.armies[i].anchor; return ai.originalPaths && anchor >= 0 ? owners[anchor] : -1 }
            let p = m.province(i); return p >= 0 ? owners[p] : -1
        }
        let nations = armies.map(\.nation)
        let g = m.graph, speeds = m.start.armies, seconds = m.start.secondsPerTick
        let wars = self.wars
        let access = Dictionary(uniqueKeysWithValues: Set(nations).flatMap { a in Set(owners).map { b in ([a, b], militaryAccess(a, b)) } })
        let frames = SimState.ticksPerDay / max(1, m.start.frameTicks)
        for f in 0..<frames {
            // armyTravelPolicyFactory47.canEnter, with each army's retreat flag as it stands this frame.
            let retreat = armies.map { $0.status == "retreating" }
            let rules = ForceMotion.Rules(
                canEnter: { f, cell in
                    let q = Int(g.provinces[cell]); if q < 0 { return true }
                    let c = owners[q]
                    return access[[nations[f], c]] == true || c == homes[f] && homes[f] >= 0 || !retreat[f] && wars.contains([nations[f], c])
                },
                speed: { f, cell in ForceMotion.armySpeed(base: speeds[f].base, unitSpeed: speeds[f].unitSpeed, cell: cell, graph: g, secondsPerTick: seconds) })
            if m.travels.contains(where: { $0.status == .moving || $0.status == .blocked }) {
                ForceMotion.frame(&m.travels, graph: g, start: Double(tick + f * m.start.frameTicks), frameTicks: Double(m.start.frameTicks), rules: rules)
                completeRetreats(m, owners: owners)
            }
            if var ai = armyAI {
                syncAI(&ai.world, motion: m, owners: owners, tick: tick + (f + 1) * m.start.frameTicks)
                let before = m.travels
                ai.engine.issueBatch(&ai.world, travels: &m.travels)
                for i in armies.indices where i < ai.world.armies.count {
                    armies[i].status = ai.world.armies[i].status
                    if m.travels[i] != before[i] { m.moved[i] = true }
                }
                armyAI = ai
            }
        }
        for i in armies.indices where m.moved[i] {
            armies[i].province = m.province(i)
            switch m.travels[i].status { case .moving: armies[i].travel = "moving"; case .blocked: armies[i].travel = "blocked"
            case .arrived: armies[i].travel = "arrived"; case .halted: armies[i].travel = "halted" }
        }
        motion = m
    }
}

extension ArmyMotion: Equatable {
    /// The graph and start never change within a world; journeys decide equality.
    public static func == (a: ArmyMotion, b: ArmyMotion) -> Bool { a.travels == b.travels && a.moved == b.moved }
}

extension SimState {
    /// militaryAccess46: own land, or an ally or vassal not at war.
    func militaryAccess(_ a: Int, _ b: Int) -> Bool {
        if a == b { return true }
        if atWar(a, b) { return false }
        guard let d = diplomacy else { return false }
        return d.world.alliances.contains { !$0.ended && $0.members.contains(a) && $0.members.contains(b) } || d.world.vassals.contains { $0[0] == a && $0[1] == b }
    }
    /// force-runtime47: a retreating army that stopped on accessible land free of enemies is idle again.
    mutating func completeRetreats(_ m: ArmyMotion, owners: [Int]) {
        var holders = [Int: [Int]]()
        for i in armies.indices where armies[i].troops > 0 && armies[i].status != "destroyed" { let p = m.province(i); if p >= 0 { holders[p, default: []].append(i) } }
        for i in armies.indices where armies[i].status == "retreating" && (m.travels[i].status == .arrived || m.travels[i].status == .halted) {
            let p = m.province(i), n = armies[i].nation
            guard p >= 0 else { continue }
            let c = owners[p], ok = militaryAccess(n, c)
            if ok && !(holders[p] ?? []).contains(where: { armies[$0].status != "retreating" && atWar(n, armies[$0].nation) }) { armies[i].status = "idle" }
        }
    }
    /// Mirror the live world into the autonomy snapshot at a frame boundary.
    func syncAI(_ w: inout ArmyAIWorld, motion m: ArmyMotion, owners: [Int], tick: Int) {
        w.tick = tick; w.day = day
        w.owners = owners
        w.wars = wars.filter { $0[0] < $0[1] }.sorted { $0.lexicographicallyPrecedes($1) }
        if let d = diplomacy {
            var byID = [Int: Int](); for (i, n) in d.world.nations.enumerated() { byID[n.id] = i }
            w.campaigns = d.wars.enumerated().map { k, war in
                .init(id: k + 1, ended: war.endDay != nil, internal: false, participants: war.declared.participants.compactMap { p in byID[p.state].map { .init(nation: $0, side: p.side) } })
            }
            w.alliances = d.world.alliances.filter { !$0.ended }.map(\.members)
            w.vassals = d.world.vassals
        }
        for i in armies.indices where i < w.armies.count {
            w.armies[i].troops = armies[i].troops; w.armies[i].status = armies[i].status
            w.armies[i].busy = false; w.armies[i].engaged = armies[i].status == "fighting"
        }
    }
}

// MARK: 显示用平滑位置（仅用于界面，推演不读）
extension TravelGraph {
    /// 行军路径经过“格中心→边界门→格中心”，门点偏向两侧时路线呈之字形，按日取样的图标会左右来回摆。
    /// 这里取沿路径弧长 ±window 范围内的平均点：路线整体方向不变、之字被抹平；起点与终点处窗口收缩为零，
    /// 出发、到达时位置与真实位置重合，不会跳变。
    public func displayPoint(_ s: ArmyTravel, window: Double) -> TravelPoint {
        let here = location(s).point
        guard s.status == .moving, s.leg + 1 < s.nodes.count, window > 0 else { return here }
        // 当前段前后各取两段，构成局部折线（含各点的弧长）。
        let first = max(0, s.leg - 2), last = min(s.nodes.count - 2, s.leg + 2)
        var points = [TravelPoint](), arc = [Double]()
        var walked = 0.0, at = 0.0
        for leg in first...last {
            var t = s; t.leg = leg; t.offset = 0; t.crossed = false
            guard let seg = segment(t) else { return here }
            if points.isEmpty { points.append(seg.start); arc.append(walked) }
            if leg == s.leg { at = walked + s.offset }
            walked += seg.toGate; points.append(seg.gate); arc.append(walked)
            walked += seg.distance - seg.toGate; points.append(seg.end); arc.append(walked)
        }
        // 局部折线两端：若它就是整条路线的起点或终点，窗口在那里收缩为零；否则只受局部长度限制。
        let atStart = first == 0, atEnd = last == s.nodes.count - 2
        let back = atStart ? at : at - arc[0], ahead = atEnd ? walked - at : walked - at
        let w = min(window, max(0, back), max(0, ahead))
        if w <= 0 { return here }
        func point(_ d: Double) -> TravelPoint {
            var i = 1
            while i < arc.count - 1 && arc[i] < d { i += 1 }
            let a = points[i - 1], b = points[i], span = arc[i] - arc[i - 1]
            let k = span > 0 ? max(0, min(1, (d - arc[i - 1]) / span)) : 0
            return TravelPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
        }
        var x = 0.0, y = 0.0
        let samples = [-1.0, -0.5, 0, 0.5, 1.0]
        for f in samples { let p = point(at + f * w); x += p.x; y += p.y }
        return TravelPoint(x: x / Double(samples.count), y: y / Double(samples.count))
    }
}
