import Foundation
#if canImport(Dispatch)
import Dispatch
#endif

/// v38.1.7 / v38.1.8：纯值连续内存权威内核（AuthoritativeWorldKernel）与确定性后勤补给/合围断粮求解器。
/// 1. 在 App 模式高频热路径提供 `ContiguousArray` 纯值表（`ProvinceRow` / `ArmyRow` / `FleetRow`），
///    彻底规避 `JS` 堆字典哈希与 ARC 计数风暴；
/// 2. 确定性多源整数 BFS 实时求解各国后勤补给连通网（首都 + 未封锁海港 → 友方陆路），精准判定敌后被截断补给线的
///    「合围断供」军团（`encircled`）并驱动每日额外断粮/士气衰减与地图红色合围光环；
/// 3. 提供确定性多核分片归约器（`deterministicParallelMap`），确保多核并行下跨设备、跨局 100% 逐字节可重放；
/// 4. 导出实体海陆商路弧线与补给断链坐标包，直接喂给 Metal 后台 `RenderPrepPipeline` 零阻塞渲染。
public final class AuthoritativeWorldKernel: @unchecked Sendable {

    public struct ProvinceRow: Sendable, Equatable {
        public var index: Int32
        public var ownerNation: Int32
        public var population: Int32
        public var x: Float
        public var y: Float
        public var hasOpenPort: Bool
        public var isCapital: Bool
        public var supplied: Bool
    }

    public struct ArmyRow: Sendable, Equatable {
        public var id: String
        public var nationIndex: Int32
        public var provinceIndex: Int32
        public var troops: Int32
        public var supplies: Float
        public var morale: Float
        public var x: Float
        public var y: Float
        public var embarked: Bool
        public var encircled: Bool
    }

    public struct StrategicFlowExport: Codable, Sendable, Equatable {
        public struct RouteArc: Codable, Sendable, Equatable {
            public let ax: Float
            public let ay: Float
            public let bx: Float
            public let by: Float
            public let isSea: Bool
            public let disrupted: Bool
        }
        public struct SupplyCut: Codable, Sendable, Equatable {
            public let ax: Float
            public let ay: Float
            public let bx: Float
            public let by: Float
        }
        public let day: Int
        public let routes: [RouteArc]
        public let supplyCuts: [SupplyCut]
        public let encircledArmyIds: Set<String>
    }

    public struct SupplyReport: Sendable, Equatable {
        public let day: Int
        public let encircledArmyIds: Set<String>
        public let suppliedProvinceMask: [Bool]
    }

    public private(set) var provinces: ContiguousArray<ProvinceRow> = []
    public private(set) var armies: ContiguousArray<ArmyRow> = []
    /// 静态整数邻接表（每世界仅构建一次，彻底消灭运行期 `String` 邻省查表）。
    private var adjStart: ContiguousArray<Int32> = []
    private var adjTo: ContiguousArray<Int32> = []
    private var topologyProvCount: Int = -1
    private var lastSyncedDay: Int = -1
    private var lastProvHash: UInt64 = 0
    private var lastWarSig: UInt64 = 0
    private var lastArmyCount: Int = -1
    private var cachedSupplyReport: SupplyReport?
    private let lock = NSLock()

    private static let poolLock = NSLock()
    private static var pool: [(id: ObjectIdentifier, run: WeakBox<JS>, kernel: AuthoritativeWorldKernel)] = []

    public static func clearSharedCache() {
        poolLock.lock()
        pool.removeAll(keepingCapacity: false)
        poolLock.unlock()
    }

    public static func shared(for r: JS, soa existingSoA: WorldSoA? = nil) -> AuthoritativeWorldKernel {
        let rid = ObjectIdentifier(r)
        poolLock.lock()
        var hit: AuthoritativeWorldKernel?
        var i = 0
        while i < pool.count {
            guard let ref = pool[i].run.ref else {
                pool.remove(at: i)
                continue
            }
            if pool[i].id == rid && ref === r {
                hit = pool[i].kernel
                break
            }
            i += 1
        }
        let kernel: AuthoritativeWorldKernel
        if let hit {
            kernel = hit
        } else {
            kernel = AuthoritativeWorldKernel()
            if pool.count >= 4 { pool.removeFirst() }
            pool.append((rid, WeakBox(r), kernel))
        }
        poolLock.unlock()
        kernel.syncIfNeeded(from: r, soa: existingSoA)
        return kernel
    }

    /// 增量原位同步纯值结构体表（仅当模拟日、领土哈希或军团数变化时刷新，零动态堆数组重建）。
    public func syncIfNeeded(from r: JS, soa existingSoA: WorldSoA? = nil) {
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let day = r.world.day.asInt
        let pHash = soa.provControllerHash
        let wSig = soa.warSig
        let aLen = r.world.armies.length

        lock.lock()
        defer { lock.unlock() }
        if lastSyncedDay == day && lastProvHash == pHash && lastWarSig == wSig && lastArmyCount == aLen && topologyProvCount == soa.provinceCount {
            return
        }

        let provArr = r.world.provinces.asArray
        let pCount = provArr.count
        let provIndex = soa.provIndex
        let nationIndex = soa.nationIndex

        // 1. 静态邻接 CSR 图（全生命周期只建一次）
        if topologyProvCount != pCount {
            adjStart.removeAll(keepingCapacity: true)
            adjTo.removeAll(keepingCapacity: true)
            adjStart.reserveCapacity(pCount + 1)
            adjTo.reserveCapacity(pCount * 6)
            for p in provArr {
                adjStart.append(Int32(adjTo.count))
                for nb in p.neighbors.asArray {
                    if let ni = provIndex[nb.asString] {
                        adjTo.append(Int32(ni))
                    }
                }
            }
            adjStart.append(Int32(adjTo.count))
            topologyProvCount = pCount
        }

        // 2. 收集各国首都（经 world.cities.capitalId 解析为州索引）与未封锁海港
        var cityToProv = [String: String]()
        let citiesArr = r.world.cities.asArray
        cityToProv.reserveCapacity(citiesArr.count)
        for c in citiesArr {
            if let cid = c.id.optionalString, let pid = c.provinceId.optionalString {
                cityToProv[cid] = pid
            }
        }
        var capitalProvs = Set<Int>()
        var nationsWithCapital = Set<Int>()
        for (nIdx, n) in r.world.nations.asArray.enumerated() {
            if let capCid = n.capitalId.optionalString,
               let pid = cityToProv[capCid],
               let ci = provIndex[pid] {
                capitalProvs.insert(ci)
                nationsWithCapital.insert(nIdx)
            } else if let capPid = n.capitalProvinceId.optionalString, let ci = provIndex[capPid] {
                capitalProvs.insert(ci)
                nationsWithCapital.insert(nIdx)
            }
        }
        var openPortProvs = Set<Int>()
        if !r.portControl.isNull && !r.portControl.ports.isNull {
            for (pid, pc) in r.portControl.ports.objectEntries {
                guard let pi = provIndex[pid] else { continue }
                let land = pc.landOwnerId.optionalString ?? ""
                let occ = pc.occupierId.optionalString ?? land
                if !land.isEmpty && (occ == land || !RunWindow.atWar(r, land, occ)) {
                    openPortProvs.insert(pi)
                }
            }
        } else if let sea = Naval.sea {
            for pt in sea.ports {
                if let pi = provIndex[pt.provinceId] { openPortProvs.insert(pi) }
            }
        }

        // 3. 同步州郡纯值连续表
        var popByProv = [String: Int32]()
        popByProv.reserveCapacity(pCount)
        for s in r.world.statecraft.provinces.asArray {
            let pop = s.population.optionalNumber ?? 0
            popByProv[s.provinceId.asString] = Int32(clamping: Int(max(0, pop)))
        }
        if provinces.count != pCount {
            provinces.removeAll(keepingCapacity: true)
            provinces.reserveCapacity(pCount)
            for (idx, p) in provArr.enumerated() {
                let pid = p.id.asString
                let ownId = p.controller.optionalString ?? ""
                let ownIdx = Int32(nationIndex[ownId] ?? -1)
                let cx = Float(p.center.x.optionalNumber ?? 0)
                let cy = Float(p.center.y.optionalNumber ?? 0)
                provinces.append(ProvinceRow(
                    index: Int32(idx),
                    ownerNation: ownIdx,
                    population: popByProv[pid] ?? 0,
                    x: cx,
                    y: cy,
                    hasOpenPort: openPortProvs.contains(idx),
                    isCapital: capitalProvs.contains(idx),
                    supplied: false
                ))
            }
        } else {
            for (idx, p) in provArr.enumerated() {
                let pid = p.id.asString
                let ownId = p.controller.optionalString ?? ""
                provinces[idx].ownerNation = Int32(nationIndex[ownId] ?? -1)
                provinces[idx].population = popByProv[pid] ?? 0
                provinces[idx].hasOpenPort = openPortProvs.contains(idx)
                provinces[idx].isCapital = capitalProvs.contains(idx)
                provinces[idx].supplied = false
            }
        }

        // 若存在尚未设都城记录的存活国家，兜底以其人口最高实控州作为补给中枢，防止无都城标记国误判孤军
        if nationsWithCapital.count < r.world.nations.length {
            var bestProvByNation = [Int: (prov: Int, pop: Int32)]()
            for idx in 0..<pCount {
                let own = Int(provinces[idx].ownerNation)
                guard own >= 0, !nationsWithCapital.contains(own) else { continue }
                let pop = provinces[idx].population
                if let prev = bestProvByNation[own] {
                    if pop > prev.pop { bestProvByNation[own] = (idx, pop) }
                } else {
                    bestProvByNation[own] = (idx, pop)
                }
            }
            for (_, best) in bestProvByNation {
                provinces[best.prov].isCapital = true
                capitalProvs.insert(best.prov)
            }
        }

        // 4. 多源整数 BFS 计算每个州郡是否连通本国首都/未封锁港口补给源（O(P + E) 亚毫秒）
        var queue = [Int]()
        queue.reserveCapacity(pCount)
        for idx in 0..<pCount {
            let own = provinces[idx].ownerNation
            guard own >= 0 else { continue }
            if provinces[idx].isCapital || provinces[idx].hasOpenPort {
                provinces[idx].supplied = true
                queue.append(idx)
            }
        }
        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            let own = provinces[cur].ownerNation
            let start = Int(adjStart[cur])
            let end = Int(adjStart[cur + 1])
            if start < end {
                for ei in start..<end {
                    let nb = Int(adjTo[ei])
                    guard !provinces[nb].supplied else { continue }
                    let nbOwn = provinces[nb].ownerNation
                    if nbOwn == own {
                        provinces[nb].supplied = true
                        queue.append(nb)
                    }
                }
            }
        }

        // 5. 同步军团纯值连续表并标记真正被合围断补给的孤军
        armies.removeAll(keepingCapacity: true)
        armies.reserveCapacity(aLen)
        let bridge = Armies.bridge
        let graphProvs = bridge?.graph.provinces
        let recs = r.armyPositions.records
        var encircledSet = Set<String>()

        for a in r.world.armies.asArray {
            let troopsD = a.fieldNumber("troops")
            if troopsD <= 0 { continue }
            let st = a.fieldString("status")
            if st == "destroyed" { continue }
            let aid = a.fieldString("id")
            let nid = a.fieldString("nationId")
            let nIdx = Int32(nationIndex[nid] ?? -1)
            var pIdx: Int32 = -1
            var ax: Float = 0, ay: Float = 0
            var embarked = false
            if let b = bridge, let gp = graphProvs {
                let rec = recs[aid]
                if !rec.isNull {
                    let tr = b.travel(rec)
                    let loc = b.graph.location(tr)
                    ax = Float(loc.point.x)
                    ay = Float(loc.point.y)
                    if loc.cell >= 0 && loc.cell < gp.count {
                        pIdx = Int32(gp[loc.cell])
                        if pIdx < 0 { embarked = true }
                    }
                }
            }
            if pIdx < 0, let pid = a.provinceId.optionalString, let q = provIndex[pid] {
                pIdx = Int32(q)
                if ax == 0 && ay == 0 && q < provinces.count {
                    ax = provinces[q].x; ay = provinces[q].y
                }
            }

            // 判定是否合围断补给：非渡海军团所在州既非本国/盟友已连通补给州，周边也无任一己方/盟友已连通补给州
            var isEncircled = false
            if !embarked && nIdx >= 0 && pIdx >= 0 && Int(pIdx) < pCount {
                let ni = Int(nIdx)
                @inline(__always) func friendlySupplied(_ row: ProvinceRow) -> Bool {
                    guard row.supplied && row.ownerNation >= 0 else { return false }
                    let own = Int(row.ownerNation)
                    return own == ni || soa.hasAccess(ni, own)
                }
                let curProv = provinces[Int(pIdx)]
                if !friendlySupplied(curProv) {
                    var hasAdjacentSupply = false
                    let s = Int(adjStart[Int(pIdx)])
                    let e = Int(adjStart[Int(pIdx) + 1])
                    if s < e {
                        for ei in s..<e {
                            let nb = provinces[Int(adjTo[ei])]
                            if friendlySupplied(nb) {
                                hasAdjacentSupply = true
                                break
                            }
                        }
                    }
                    if !hasAdjacentSupply {
                        isEncircled = true
                        encircledSet.insert(aid)
                    }
                }
            }

            armies.append(ArmyRow(
                id: aid,
                nationIndex: nIdx,
                provinceIndex: pIdx,
                troops: Int32(clamping: Int(max(0, troopsD))),
                supplies: Float(a.fieldNumber("supplies")),
                morale: Float(a.fieldNumber("morale")),
                x: ax,
                y: ay,
                embarked: embarked,
                encircled: isEncircled
            ))
        }

        let mask = provinces.map(\.supplied)
        cachedSupplyReport = SupplyReport(day: day, encircledArmyIds: encircledSet, suppliedProvinceMask: mask)
        lastSyncedDay = day
        lastProvHash = pHash
        lastWarSig = wSig
        lastArmyCount = aLen
    }

    public func supplyReport() -> SupplyReport {
        lock.lock()
        defer { lock.unlock() }
        return cachedSupplyReport ?? SupplyReport(day: 0, encircledArmyIds: [], suppliedProvinceMask: [])
    }

    /// v38.1.7 App 模式每日合围断补给真实衰减（严格隔离在 App 模式，零触碰旧网页 Golden 测试）：
    /// 被敌彻底切断陆海补给线的孤军每日额外损耗补给 −3.5、士气 −2.2，使「口袋阵/钳形合围」真正打得出来！
    public static func applyDailyEncirclementAttrition(_ r: JS) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let kernel = shared(for: r)
        let encircled = kernel.supplyReport().encircledArmyIds
        guard !encircled.isEmpty else { return }
        for a in r.world.armies.asArray {
            let aid = a.fieldString("id")
            guard encircled.contains(aid) else { continue }
            let sup = a.fieldNumber("supplies")
            let mor = a.fieldNumber("morale")
            a.supplies = JS.num(max(0.0, sup - 3.5))
            a.morale = JS.num(max(5.0, mor - 2.2))
        }
    }

    /// 导出实时实体海陆商路弧线与合围断供连线（供后台 `RenderPrepPipeline` 在金属层渲染鎏金商路与朱砂断链）。
    public static func exportStrategicFlows(_ r: JS) -> StrategicFlowExport {
        let day = r.world.day.asInt
        let kernel = shared(for: r)
        let tradeSnap = TradeRoutes.evaluate(r)

        // 构建国家主城/港口地图坐标（地图单位，与 WorldMap 同坐标系）
        let scale = max(0.001, r.scale.optionalNumber ?? 1.0)
        let invScale = Float(1.0 / scale)
        var hubXY = [String: (x: Float, y: Float)]()
        var capitalXY = [Int32: (x: Float, y: Float)]()

        kernel.lock.lock()
        let provCopy = kernel.provinces
        let armyCopy = kernel.armies
        let encircled = kernel.cachedSupplyReport?.encircledArmyIds ?? []
        kernel.lock.unlock()

        let nations = r.world.nations.asArray
        for p in provCopy where p.ownerNation >= 0 {
            let idx = Int(p.ownerNation)
            guard nations.indices.contains(idx) else { continue }
            let nid = nations[idx].id.asString
            let mx = p.x * invScale, my = p.y * invScale
            if p.isCapital {
                capitalXY[p.ownerNation] = (mx, my)
                if hubXY[nid] == nil { hubXY[nid] = (mx, my) }
            } else if p.hasOpenPort {
                hubXY[nid] = (mx, my)
            } else if hubXY[nid] == nil {
                hubXY[nid] = (mx, my)
            }
        }

        var arcs = [StrategicFlowExport.RouteArc]()
        arcs.reserveCapacity(min(48, tradeSnap.routes.count))
        for rt in tradeSnap.routes.prefix(48) {
            guard let a = hubXY[rt.fromNationId], let b = hubXY[rt.toNationId] else { continue }
            let disrupted = (rt.statusLabel == "破交袭扰" || rt.statusLabel == "封锁断航")
            arcs.append(StrategicFlowExport.RouteArc(
                ax: a.x, ay: a.y, bx: b.x, by: b.y,
                isSea: rt.kind == .sea,
                disrupted: disrupted
            ))
        }

        var cuts = [StrategicFlowExport.SupplyCut]()
        for a in armyCopy where a.encircled {
            guard let cap = capitalXY[a.nationIndex] else { continue }
            cuts.append(StrategicFlowExport.SupplyCut(
                ax: a.x * invScale, ay: a.y * invScale,
                bx: cap.x, by: cap.y
            ))
            if cuts.count >= 32 { break }
        }

        return StrategicFlowExport(day: day, routes: arcs, supplyCuts: cuts, encircledArmyIds: encircled)
    }

    /// v38.1.8 确定性多核分片归约器：输入数组元素彼此独立时利用 `ParallelEngine` 多核分块并行求值，按原下标严格有序写回（100% 确定性）。
    public static func deterministicParallelMap<T: Sendable, R: Sendable>(
        _ items: [T],
        parallelThreshold: Int = 24,
        transform: @Sendable (T) -> R
    ) -> [R] {
        ParallelEngine.deterministicMap(items, minItems: parallelThreshold) { _, item in
            transform(item)
        }
    }
}

extension NativeEngine {
    /// v38.1.9：导出实体海陆商路与后勤补给断链 JSON 包，供前端后台 `RenderPrepPipeline` 零阻塞生成 Metal SDF 流光网格。
    public func strategicFlows() -> Data {
        let payload = AuthoritativeWorldKernel.exportStrategicFlows(run)
        return (try? JSONEncoder().encode(payload)) ?? Data("{}".utf8)
    }
}
