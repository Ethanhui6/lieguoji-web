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
    /// 静态整数邻接表与城市→州缓存（每世界仅构建一次，彻底消灭运行期 `String` 邻省与 560 城重复查表）。
    private var adjStart: ContiguousArray<Int32> = []
    private var adjTo: ContiguousArray<Int32> = []
    private var cachedCityToProvIdx: [String: Int] = [:]
    private var cachedCityCount: Int = -1
    private var topologyProvCount: Int = -1
    /// v38.3.3：阶段一（州级补给图 + 多源 BFS）与阶段二（军团纯值表 + 合围判定）彻底解耦：
    /// 州级补给网仅在领土归属/交战/同盟通行/海港控制发生真实变更时才重算，常规无战事或疆界未动日 0 次全图 BFS！
    private var lastSupplyProvHash: UInt64 = 0
    private var lastSupplyWarSig: UInt64 = 0
    private var lastSupplyAccessSig: UInt64 = 0
    private var lastSupplyPortRev: Double = -1
    private var lastSupplyPortCount: Int = -1
    private var lastSupplyBlockadedCount: Int = -1
    private var lastSupplyNationCount: Int = -1
    private var cachedSuppliedMask: [Bool] = []
    private var cachedEncircledIds: Set<String> = []
    private var lastSyncedDay: Int = -1
    private var lastSyncedArmyRev: Double = -1
    private var lastSyncedTravelEpoch: UInt64 = UInt64.max
    private var lastArmyCount: Int = -1
    private var supplyRebuildCount: Int = 0
    private var armyRebuildCount: Int = 0
    private var cachedSupplyReport: SupplyReport?
    private let lock = NSLock()

    private static let poolLock = NSLock()
    private static var pool: [(id: ObjectIdentifier, run: WeakBox<JS>, kernel: AuthoritativeWorldKernel)] = []

    public static func clearSharedCache() {
        poolLock.lock()
        pool.removeAll(keepingCapacity: false)
        poolLock.unlock()
    }

    public static func shared(for r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) -> AuthoritativeWorldKernel {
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
        kernel.syncIfNeeded(from: r, soa: existingSoA, space: existingSpace)
        return kernel
    }

    /// v38.3.3：诊断统计（核验拆分同步：州级补给 BFS 重建次数 vs 军团扫描次数）。
    public func stats() -> (provinces: Int, armies: Int, supplyRebuilds: Int, armyRebuilds: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (provinces.count, armies.count, supplyRebuildCount, armyRebuildCount)
    }

    /// 增量原位同步纯值结构体表：
    /// - 阶段一（州级补给网与多源 BFS）仅随真实领土/战争/通行/港口指纹失效，绝不因普通跨日空跑全图扫描；
    /// - 阶段二（军团纯值表与合围判定）仅随行军位置版本/兵籍变更/补给网更新而刷新，支持零开销复用 `Armies.Located`！
    public func syncIfNeeded(from r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) {
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let day = r.world.day.asInt
        let pHash = soa.provControllerHash
        let wSig = soa.warSig
        let nCount = soa.nationCount
        let pCount = soa.provinceCount
        let aLen = r.world.armies.length
        let aRev = r.armyPositions.isNull ? 0 : r.armyPositions.revision.asNumber
        let tEpoch = RunWindow.travelRecordEpoch
        let portRev = r.portControl.isNull ? 0 : r.portControl.revision.asNumber
        let portCnt = (!r.portControl.isNull && !r.portControl.ports.isNull) ? r.portControl.ports.objectCount : (Naval.sea?.ports.count ?? 0)
        let blkCnt = (!r.regimes.isNull && !r.regimes.blockadedPorts.isNull) ? r.regimes.blockadedPorts.objectCount : 0
        var accessSig: UInt64 = 1469598103934665603
        for w in soa.accessBits { accessSig = (accessSig ^ w) &* 1099511628211 }

        lock.lock()
        defer { lock.unlock() }

        let supplyDirty = (topologyProvCount != pCount
            || lastSupplyProvHash != pHash
            || lastSupplyWarSig != wSig
            || lastSupplyAccessSig != accessSig
            || lastSupplyPortRev != portRev
            || lastSupplyPortCount != portCnt
            || lastSupplyBlockadedCount != blkCnt
            || lastSupplyNationCount != nCount)

        let bridge = Armies.bridge
        // 有路网桥接的正常推演中，军队位置变动必推进 aRev / tEpoch / aLen；仅在无 bridge 的合成单元测试里按 day 复检
        let positionsMoved = (lastSyncedArmyRev != aRev || lastSyncedTravelEpoch != tEpoch || lastArmyCount != aLen || (bridge == nil && lastSyncedDay != day))
        if !supplyDirty && !positionsMoved {
            if lastSyncedDay != day {
                lastSyncedDay = day
                cachedSupplyReport = SupplyReport(day: day, encircledArmyIds: cachedEncircledIds, suppliedProvinceMask: cachedSuppliedMask)
            }
            return
        }

        let provIndex = soa.provIndex
        let nationIndex = soa.nationIndex

        if supplyDirty {
            let provArr = r.world.provinces.asArray
            let actualPCount = provArr.count
            // 1. 静态邻接 CSR 图（全生命周期只建一次）
            if topologyProvCount != actualPCount {
                adjStart.removeAll(keepingCapacity: true)
                adjTo.removeAll(keepingCapacity: true)
                adjStart.reserveCapacity(actualPCount + 1)
                adjTo.reserveCapacity(actualPCount * 6)
                for p in provArr {
                    adjStart.append(Int32(adjTo.count))
                    for nb in p.neighbors.asArray {
                        if let ni = provIndex[nb.asString] {
                            adjTo.append(Int32(ni))
                        }
                    }
                }
                adjStart.append(Int32(adjTo.count))
                topologyProvCount = actualPCount
                cachedCityCount = -1
            }

            // 2. 城市→州索引缓存（仅当城市数变动时重建，通常全生命周期仅建一次）
            let citiesArr = r.world.cities.asArray
            if cachedCityCount != citiesArr.count {
                cachedCityToProvIdx.removeAll(keepingCapacity: true)
                cachedCityToProvIdx.reserveCapacity(citiesArr.count)
                for c in citiesArr {
                    if let cid = c.id.optionalString, let pid = c.provinceId.optionalString, let pi = provIndex[pid] {
                        cachedCityToProvIdx[cid] = pi
                    }
                }
                cachedCityCount = citiesArr.count
            }

            // 收集各国首都与未封锁海港
            var capitalProvs = Set<Int>()
            var nationsWithCapital = Set<Int>()
            let nationsArr = r.world.nations.asArray
            for (nIdx, n) in nationsArr.enumerated() {
                if let capCid = n.capitalId.optionalString, let ci = cachedCityToProvIdx[capCid] {
                    capitalProvs.insert(ci)
                    nationsWithCapital.insert(nIdx)
                } else if let capPid = n.capitalProvinceId.optionalString, let ci = provIndex[capPid] {
                    capitalProvs.insert(ci)
                    nationsWithCapital.insert(nIdx)
                }
            }
            var openPortProvs = Set<Int>()
            let blockadedObj = (!r.regimes.isNull && !r.regimes.blockadedPorts.isNull) ? r.regimes.blockadedPorts : JS.null
            if !r.portControl.isNull && !r.portControl.ports.isNull {
                for (pid, pc) in r.portControl.ports.objectEntries {
                    guard let pi = provIndex[pid] else { continue }
                    if !blockadedObj.isNull && blockadedObj[pid].isTruthy { continue }
                    let land = pc.landOwnerId.optionalString ?? ""
                    let occ = pc.occupierId.optionalString ?? land
                    if !land.isEmpty && (occ == land || !soa.isAtWar(land, occ)) {
                        openPortProvs.insert(pi)
                    }
                }
            } else if let sea = Naval.sea {
                for pt in sea.ports {
                    if let pi = provIndex[pt.provinceId] { openPortProvs.insert(pi) }
                }
            }

            // 3. 同步州郡纯值连续表（仅在存在无都城标记国时才按需读取人口）
            let needPopFallback = nationsWithCapital.count < nationsArr.count
            var popByIdx = ContiguousArray<Int32>()
            if needPopFallback {
                popByIdx = ContiguousArray<Int32>(repeating: 0, count: actualPCount)
                for s in r.world.statecraft.provinces.asArray {
                    if let pi = provIndex[s.fieldString("provinceId")], pi >= 0 && pi < actualPCount {
                        let pop = s.population.optionalNumber ?? 0
                        popByIdx[pi] = Int32(clamping: Int(max(0, pop)))
                    }
                }
            }
            let soaCtrl = soa.provController
            if provinces.count != actualPCount {
                provinces.removeAll(keepingCapacity: true)
                provinces.reserveCapacity(actualPCount)
                for (idx, p) in provArr.enumerated() {
                    let ownIdx: Int32 = idx < soaCtrl.count ? soaCtrl[idx] : Int32(nationIndex[p.controller.optionalString ?? ""] ?? -1)
                    let cx = Float(p.center.x.optionalNumber ?? 0)
                    let cy = Float(p.center.y.optionalNumber ?? 0)
                    provinces.append(ProvinceRow(
                        index: Int32(idx),
                        ownerNation: ownIdx,
                        population: needPopFallback ? popByIdx[idx] : 0,
                        x: cx,
                        y: cy,
                        hasOpenPort: openPortProvs.contains(idx),
                        isCapital: capitalProvs.contains(idx),
                        supplied: false
                    ))
                }
            } else {
                for idx in 0..<actualPCount {
                    provinces[idx].ownerNation = idx < soaCtrl.count ? soaCtrl[idx] : -1
                    if needPopFallback { provinces[idx].population = popByIdx[idx] }
                    provinces[idx].hasOpenPort = openPortProvs.contains(idx)
                    provinces[idx].isCapital = capitalProvs.contains(idx)
                    provinces[idx].supplied = false
                }
            }

            // 若存在尚未设都城记录的存活国家，兜底以其人口最高实控州作为补给中枢，防止无都城标记国误判孤军
            if needPopFallback {
                var bestProvByNation = [Int: (prov: Int, pop: Int32)]()
                for idx in 0..<actualPCount {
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

            // 4. 多源整数 BFS 计算每个州郡是否连通本国或同盟军通走廊的首都/未封锁港口补给源（O(P + E) 亚毫秒）
            var queue = [Int]()
            queue.reserveCapacity(actualPCount)
            for idx in 0..<actualPCount {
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
                let own = Int(provinces[cur].ownerNation)
                let start = Int(adjStart[cur])
                let end = Int(adjStart[cur + 1])
                if start < end {
                    for ei in start..<end {
                        let nb = Int(adjTo[ei])
                        guard !provinces[nb].supplied else { continue }
                        let nbOwn = Int(provinces[nb].ownerNation)
                        if nbOwn == own || (own >= 0 && nbOwn >= 0 && soa.hasAccess(nbOwn, own) && !soa.isAtWar(nbOwn, own)) {
                            provinces[nb].supplied = true
                            queue.append(nb)
                        }
                    }
                }
            }

            cachedSuppliedMask = provinces.map(\.supplied)
            lastSupplyProvHash = pHash
            lastSupplyWarSig = wSig
            lastSupplyAccessSig = accessSig
            lastSupplyPortRev = portRev
            lastSupplyPortCount = portCnt
            lastSupplyBlockadedCount = blkCnt
            lastSupplyNationCount = nCount
            supplyRebuildCount += 1
        }

        // 5. 同步军团纯值连续表并标记真正被合围断补给的孤军（若调用方传入已缓存 `space`，跳过重复 travel 解析！）
        let actualPCount = provinces.count
        armies.removeAll(keepingCapacity: true)
        armies.reserveCapacity(aLen)
        let graphProvs = bridge?.graph.provinces
        let recs = r.armyPositions.records
        var encircledSet = Set<String>()

        @inline(__always)
        func checkEncircled(nIdx: Int32, pIdx: Int32, embarked: Bool) -> Bool {
            guard !embarked && nIdx >= 0 && pIdx >= 0 && Int(pIdx) < actualPCount else { return false }
            let ni = Int(nIdx)
            @inline(__always) func friendlySupplied(_ row: ProvinceRow) -> Bool {
                guard row.supplied && row.ownerNation >= 0 else { return false }
                let own = Int(row.ownerNation)
                return own == ni || soa.hasAccess(ni, own)
            }
            let curProv = provinces[Int(pIdx)]
            if friendlySupplied(curProv) { return false }
            let s = Int(adjStart[Int(pIdx)])
            let e = Int(adjStart[Int(pIdx) + 1])
            if s < e {
                for ei in s..<e {
                    if friendlySupplied(provinces[Int(adjTo[ei])]) { return false }
                }
            }
            guard UnitKinds.enabled, r.regimes.enabled.isTruthy else { return true }
            return soa.retreatHub(r, nationIdx: ni, province: Int(pIdx)) == nil
        }

        if let space = existingSpace, let gp = graphProvs {
            for v in space {
                let a = v.army
                let troopsD = a.fieldNumber("troops")
                if troopsD <= 0 { continue }
                let st = a.fieldString("status")
                if st == "destroyed" { continue }
                let aid = a.fieldString("id")
                let nid = a.fieldString("nationId")
                let nIdx = Int32(nationIndex[nid] ?? -1)
                var pIdx: Int32 = -1
                var embarked = false
                if v.cell >= 0 && v.cell < gp.count {
                    pIdx = Int32(gp[v.cell])
                    if pIdx < 0 { embarked = true }
                }
                if pIdx < 0 && !embarked, let pid = v.province?.fieldString("id") ?? a.provinceId.optionalString, let q = provIndex[pid] {
                    pIdx = Int32(q)
                }
                let ax: Float
                let ay: Float
                if pIdx >= 0 && Int(pIdx) < actualPCount {
                    ax = provinces[Int(pIdx)].x
                    ay = provinces[Int(pIdx)].y
                } else {
                    ax = 0; ay = 0
                }
                let isEncircled = checkEncircled(nIdx: nIdx, pIdx: pIdx, embarked: embarked)
                if isEncircled { encircledSet.insert(aid) }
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
        } else {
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
                if pIdx < 0 && !embarked, let pid = a.provinceId.optionalString, let q = provIndex[pid] {
                    pIdx = Int32(q)
                    if ax == 0 && ay == 0 && q < actualPCount {
                        ax = provinces[q].x; ay = provinces[q].y
                    }
                }
                let isEncircled = checkEncircled(nIdx: nIdx, pIdx: pIdx, embarked: embarked)
                if isEncircled { encircledSet.insert(aid) }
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
        }

        cachedEncircledIds = encircledSet
        cachedSupplyReport = SupplyReport(day: day, encircledArmyIds: encircledSet, suppliedProvinceMask: cachedSuppliedMask)
        lastSyncedDay = day
        lastSyncedArmyRev = aRev
        lastSyncedTravelEpoch = tEpoch
        lastArmyCount = aLen
        armyRebuildCount += 1
    }

    public func supplyReport() -> SupplyReport {
        lock.lock()
        defer { lock.unlock() }
        return cachedSupplyReport ?? SupplyReport(day: 0, encircledArmyIds: [], suppliedProvinceMask: [])
    }

    /// v38.5.8 App 模式四阶段真实断供合围结算（严格隔离在 App 模式，零触碰网页 Golden 测试）：
    /// - 追踪每支被围军团的连续断供天数 `r.regimes.encircledDays[aid]`，恢复补给后立即清零；
    /// - 接通现代空军「运输机空投补给桥」：若己方航程内机场具备 ≥12 架飞机且制空权 ≥55%，衰减减缓 55%；
    /// - 四阶段递进结算：
    ///   Stage 1（1–3 日）：消耗随身口粮（补给 −3.5 / 士气 −2.2，无非战逃散）；
    ///   Stage 2（4–7 日）：组织度骤降（补给 −5.0 / 士气 −3.8 / 日逃散 1.2%）；
    ///   Stage 3（8–12 日）：弹尽粮绝（补给 −7.5 / 士气 −6.2 / 日减员 3.2%）；
    ///   Stage 4（≥13 日且士气 <22 / 补给 <8）：孤军缴械溃散（日解体 12%，残部 <250 人或士气 ≤6 彻底投降清围）。
    public static func applyDailyEncirclementAttrition(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let hasTracked = !r.regimes.encircledDays.isNull && r.regimes.encircledDays.objectCount > 0
        if soa.warCount == 0 && !hasTracked { return }
        let kernel = shared(for: r, soa: soa, space: existingSpace)
        kernel.lock.lock()
        let encircled = kernel.cachedSupplyReport?.encircledArmyIds ?? []
        let positions = kernel.armies
        kernel.lock.unlock()
        if r.regimes.encircledDays.isNull { r.regimes.encircledDays = .object() }
        let encDays = r.regimes.encircledDays

        // 清理已突围/解围/阵亡军团的断供计数
        for key in encDays.objectKeys where !encircled.contains(key) {
            encDays.delete(key)
        }
        guard !encircled.isEmpty else { return }

        // 现代航空时代预收集具备空投补给桥能力的友好机场（航程覆盖 + ≥12 架飞机 + ≥55% 制空权）
        let era = HistoricalEra.current(r)
        var airliftBases = [(nationId: String, x: Double, y: Double, range: Double)]()
        var provCenterById = [String: (Double, Double)]()
        if AirForceKernel.isAirWarfareEnabled(era: era), !r.regimes.airBases.isNull, r.regimes.airBases.objectCount > 0 {
            for p in r.world.provinces.asArray {
                provCenterById[p.fieldString("id")] = (p.center.x.asNumber, p.center.y.asNumber)
            }
            for pid in r.regimes.airBases.objectKeys {
                let b = r.regimes.airBases[pid]
                // Bases refresh periodically. A stale entry in a lost province
                // cannot support yesterday's owner until the next refresh.
                guard let nid = b.nationId.optionalString, let pi = soa.provIndex[pid],
                      let ni = soa.nationIndex[nid], soa.provController.indices.contains(pi),
                      Int(soa.provController[pi]) == ni,
                      (b.aircraft.optionalNumber ?? 0) >= 12,
                      (b.superiority.optionalNumber ?? 0) >= 0.55,
                      let ctr = provCenterById[pid] else { continue }
                let rng = max(40.0, b.range.optionalNumber ?? 140.0)
                airliftBases.append((nid, ctr.0, ctr.1, rng))
            }
        }

        // The persisted province can lag behind a landing. Use the same
        // province snapshot that determined encirclement, including on reload.
        var affectedCenters: [String: (Double, Double)] = [:]
        if !airliftBases.isEmpty {
            affectedCenters.reserveCapacity(encircled.count)
            for row in positions where row.encircled {
                let idx = Int(row.provinceIndex)
                guard soa.provIds.indices.contains(idx) else { continue }
                affectedCenters[row.id] = provCenterById[soa.provIds[idx]]
            }
        }
        let day = r.world.day.asInt
        for a in r.world.armies.asArray {
            let aid = a.fieldString("id")
            guard encircled.contains(aid) else { continue }
            let troops = a.fieldNumber("troops")
            guard troops > 0, a.fieldString("status") != "destroyed" else {
                encDays.delete(aid)
                continue
            }
            let nid = a.fieldString("nationId")
            var hasAirlift = false
            if let ctr = affectedCenters[aid] {
                for ab in airliftBases where ab.nationId == nid {
                    let dx = ctr.0 - ab.x, dy = ctr.1 - ab.y
                    let dist = (dx * dx + dy * dy).squareRoot()
                    if dist <= ab.range * 1.05 { hasAirlift = true; break }
                }
            }
            let prevDays = encDays[aid].safeOptionalInt ?? 0
            // 拥有空投补给桥时，每隔一日才递增断供阶段天数且损耗减缓 55%
            let nextDays = hasAirlift ? (day % 2 == 0 ? prevDays + 1 : max(1, prevDays)) : (prevDays + 1)
            encDays[aid] = JS(nextDays)

            let cushion = hasAirlift ? 0.45 : 1.0
            let stage = CombatWidth.encirclementStage(days: nextDays)
            let supDrop: Double
            let morDrop: Double
            let desertRate: Double
            switch stage {
            case 1:
                supDrop = 3.5 * cushion; morDrop = 2.2 * cushion; desertRate = 0.0
            case 2:
                supDrop = 6.5 * cushion; morDrop = 4.2 * cushion; desertRate = 0.015 * cushion
            case 3:
                supDrop = 9.0 * cushion; morDrop = 6.8 * cushion; desertRate = 0.040 * cushion
            default:
                supDrop = 12.0 * cushion; morDrop = 9.0 * cushion; desertRate = 0.14 * cushion
            }

            let nextSup = max(0.0, a.fieldNumber("supplies") - supDrop)
            let nextMor = max(4.0, a.fieldNumber("morale") - morDrop)
            a.supplies = JS.num(nextSup)
            a.morale = JS.num(nextMor)

            if desertRate > 0 {
                let loss = max(1, Int((troops * desertRate).rounded()))
                let rem = max(0, Int(troops) - loss)
                if stage >= 4 && nextSup < 8.0 && nextMor < 22.0 && (rem < 250 || nextMor <= 6.0) {
                    // 第四阶段彻底断粮溃散缴械，避免死血孤军在口袋里卡死半年（v39.0.9 记入合围歼灭离场原因与编年史大事件）
                    Daily.recordArmyRemoval(r, army: a, reason: "encircled")
                    let aName = a.fieldString("name")
                    if !aName.isEmpty {
                        Daily.event(r, "war", "【合围歼灭】\(aName)断粮弹尽全军溃散缴械", "孤军被彻底切断陆海补给线且无空投接济，陷入死地后士气崩塌全军覆没。")
                    }
                    a.troops = JS(0)
                    a.status = JS("destroyed")
                    encDays.delete(aid)
                } else {
                    a.troops = JS(rem)
                }
            }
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
        arcs.reserveCapacity(min(64, tradeSnap.routes.count + 16))
        var seenPairs = Set<String>()
        for rt in tradeSnap.routes.prefix(48) {
            guard let a = hubXY[rt.fromNationId], let b = hubXY[rt.toNationId] else { continue }
            let key = rt.fromNationId < rt.toNationId ? "\(rt.fromNationId)|\(rt.toNationId)" : "\(rt.toNationId)|\(rt.fromNationId)"
            seenPairs.insert(key)
            let disrupted = (rt.statusLabel == "破交袭扰" || rt.statusLabel == "封锁断航")
            arcs.append(StrategicFlowExport.RouteArc(
                ax: a.x, ay: a.y, bx: b.x, by: b.y,
                isSea: rt.kind == .sea,
                disrupted: disrupted
            ))
        }
        // v38.5.8 同步并入实时实体商队（九大战略商品 + 潜艇/轻舰破交状态）流光航迹
        if !r.regimes.isNull && !r.regimes.caravans.isNull && r.regimes.caravans.isArray {
            for cv in r.regimes.caravans.asArray.prefix(24) {
                guard let fromId = cv.from.optionalString, let toId = cv.to.optionalString,
                      let a = hubXY[fromId], let b = hubXY[toId] else { continue }
                let key = fromId < toId ? "\(fromId)|\(toId)" : "\(toId)|\(fromId)"
                if seenPairs.contains(key) { continue }
                seenPairs.insert(key)
                arcs.append(StrategicFlowExport.RouteArc(
                    ax: a.x, ay: a.y, bx: b.x, by: b.y,
                    isSea: cv.isSea.isTruthy,
                    disrupted: cv.raided.isTruthy
                ))
                if arcs.count >= 64 { break }
            }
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
