import Foundation

/// v38.0.3 真·纯值连续内存核心存储（ECS / SoA Native Kernel）：
/// 1. 将 App 模式高频热数据（军团位置/兵力/士气/补给/状态/区域、州归属/人口/城防、全国兵力与交战计数）
///    提升为连续 `ContiguousArray` 整型/浮点存储，彻底规避热循环内动态 `JS` 字典哈希与 ARC 堆分配；
/// 2. 提供 $O(N)$ 二维空间网格分桶接触检测（`SpatialContactGrid`），消除大规模会战同州扎堆时的 $O(G^2)$ 两两检测与字符排序开销；
/// 3. 提供确定性分频调度门控（`CadenceScheduler`），严格隔离在 App 规则模式（`UnitKinds.enabled && r.regimes.enabled.isTruthy`），
///    保证旧网页 Golden 逐位对照测试 100% 零影响。
public final class NativeWorldStore: @unchecked Sendable {
    public struct NationForceMetrics: Sendable, Equatable {
        public var totalTroops: Int = 0
        public var fightingArmies: Int = 0
        public var activeArmies: Int = 0
        public var lowSupplyArmies: Int = 0
        public var fleetShips: Int = 0
        public init() {}
    }

    /// 紧凑连续内存军团快照（用于单遍 O(N) 空间接触、经济兵役挤压与战区评估复用）。
    public private(set) var armyCount: Int = 0
    public private(set) var armyNation: ContiguousArray<Int32> = []
    public private(set) var armyProvince: ContiguousArray<Int32> = []
    public private(set) var armyTroops: ContiguousArray<Int32> = []
    public private(set) var armyMorale: ContiguousArray<Float> = []
    public private(set) var armySupplies: ContiguousArray<Float> = []
    public private(set) var armyFlags: ContiguousArray<UInt8> = [] // bit0=fighting, bit1=retreating, bit2=moving
    public private(set) var nationMetrics: ContiguousArray<NationForceMetrics> = []

    /// 上次同步时的状态指纹（同日无变更直接 O(1) 复用）。
    private var syncedDay: Int = -1
    private var syncedArmyRev: Double = -1
    private var syncedArmyCount: Int = -1
    private var syncedFleetCount: Int = -1
    private let lock = NSLock()

    /// 上一次执行 `Nobility.advance` 时的疆域哈希，用于 App 模式错峰分频时仍保证失地/灭亡 0 延迟响应。
    private var lastNobilityProvHash: UInt64 = 0
    private var lastNobilityDay: Int = -100

    private static let poolLock = NSLock()
    private static var pool: [(id: ObjectIdentifier, run: WeakBox<JS>, store: NativeWorldStore)] = []

    public static func clearSharedCache() {
        poolLock.lock()
        pool.removeAll(keepingCapacity: false)
        poolLock.unlock()
    }

    /// 获取当前世界持久化共享的 `NativeWorldStore` 并按需原位同步。
    public static func shared(for r: JS, soa existingSoA: WorldSoA? = nil) -> NativeWorldStore {
        let rid = ObjectIdentifier(r)
        poolLock.lock()
        var hit: NativeWorldStore? = nil
        var i = 0
        while i < pool.count {
            guard let ref = pool[i].run.ref else {
                pool.remove(at: i)
                continue
            }
            if pool[i].id == rid && ref === r {
                hit = pool[i].store
                break
            }
            i += 1
        }
        let store: NativeWorldStore
        if let hit {
            store = hit
        } else {
            store = NativeWorldStore()
            if pool.count >= 4 { pool.removeFirst() }
            pool.append((rid, WeakBox(r), store))
        }
        poolLock.unlock()
        store.syncIfNeeded(from: r, soa: existingSoA)
        return store
    }

    public func syncIfNeeded(from r: JS, soa existingSoA: WorldSoA? = nil) {
        let day = r.world.day.asInt
        let aRev = r.armyPositions.revision.asNumber
        let aLen = r.world.armies.length
        let fLen = (!r.navy.isNull && !r.navy.fleets.isNull) ? r.navy.fleets.length : 0

        lock.lock()
        defer { lock.unlock() }
        if syncedDay == day && syncedArmyRev == aRev && syncedArmyCount == aLen && syncedFleetCount == fLen {
            return
        }

        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let nCount = soa.nationCount
        if nationMetrics.count != nCount {
            nationMetrics = ContiguousArray<NationForceMetrics>(repeating: NationForceMetrics(), count: nCount)
        } else {
            for idx in 0..<nCount { nationMetrics[idx] = NationForceMetrics() }
        }

        armyNation.removeAll(keepingCapacity: true)
        armyProvince.removeAll(keepingCapacity: true)
        armyTroops.removeAll(keepingCapacity: true)
        armyMorale.removeAll(keepingCapacity: true)
        armySupplies.removeAll(keepingCapacity: true)
        armyFlags.removeAll(keepingCapacity: true)
        armyNation.reserveCapacity(aLen)
        armyProvince.reserveCapacity(aLen)
        armyTroops.reserveCapacity(aLen)
        armyMorale.reserveCapacity(aLen)
        armySupplies.reserveCapacity(aLen)
        armyFlags.reserveCapacity(aLen)

        let nationIndex = soa.nationIndex
        let provIndex = soa.provIndex
        let graphProvs = Armies.bridge?.graph.provinces
        let bridge = Armies.bridge
        let recs = r.armyPositions.records

        for a in r.world.armies.asArray {
            let troopsD = a.fieldNumber("troops")
            if troopsD <= 0 { continue }
            let st = a.fieldString("status")
            if st == "destroyed" { continue }
            let nid = a.fieldString("nationId")
            let nIdx = nationIndex[nid] ?? -1
            let troopsI = Int32(min(Double(Int32.max - 1), max(0, troopsD)))
            let mor = Float(a.fieldNumber("morale"))
            let sup = Float(a.fieldNumber("supplies"))

            var pIdx: Int32 = -1
            var flags: UInt8 = 0
            if st == "fighting" { flags |= 1 }
            if st == "retreating" { flags |= 2 }
            if let b = bridge, let gp = graphProvs {
                let rec = recs[a.fieldString("id")]
                if !rec.isNull {
                    if rec.fieldString("status") == "moving" { flags |= 4 }
                    let tr = b.travel(rec)
                    let cell = b.graph.location(tr).cell
                    if cell >= 0 && cell < gp.count { pIdx = gp[cell] }
                }
            }
            if pIdx < 0, let pid = a.provinceId.optionalString, let q = provIndex[pid] {
                pIdx = Int32(q)
            }

            armyNation.append(Int32(nIdx))
            armyProvince.append(pIdx)
            armyTroops.append(troopsI)
            armyMorale.append(mor)
            armySupplies.append(sup)
            armyFlags.append(flags)

            if nIdx >= 0 && nIdx < nCount {
                nationMetrics[nIdx].totalTroops += Int(troopsI)
                nationMetrics[nIdx].activeArmies += 1
                if (flags & 1) != 0 { nationMetrics[nIdx].fightingArmies += 1 }
                if sup < 28 { nationMetrics[nIdx].lowSupplyArmies += 1 }
            }
        }
        armyCount = armyNation.count

        if fLen > 0 {
            for fl in r.navy.fleets.asArray where fl.fieldString("status") != "lost" {
                let nid = fl.fieldString("nationId")
                if let nIdx = nationIndex[nid], nIdx >= 0 && nIdx < nCount {
                    nationMetrics[nIdx].fleetShips += max(0, fl.fieldInt("ships"))
                }
            }
        }

        syncedDay = day
        syncedArmyRev = aRev
        syncedArmyCount = aLen
        syncedFleetCount = fLen
    }

    /// 供 `MacroEconomy`、`WarCouncil` O(1) 查询指定国家当前兵力与交战指标。
    public func metrics(forNationIndex nIdx: Int) -> NationForceMetrics {
        lock.lock()
        defer { lock.unlock() }
        guard nIdx >= 0 && nIdx < nationMetrics.count else { return NationForceMetrics() }
        return nationMetrics[nIdx]
    }

    // MARK: - 确定性错峰分频调度（App 模式专用，100% 保留 Golden 网页一致性）

    /// 判断今日是否需要运行 `Nobility.advance(r)`：
    /// - 网页对照模式（`!UnitKinds.enabled` 或 `!regimes.enabled`）永远每日执行，100% 保持 Golden 逐位一致；
    /// - 近现代工业时代（一战/二战/冷战现代）：无封建世家采邑战，仅在月初（每 30 日）或疆域易主时同步一次，
    ///   直接省掉二战/现代大战中每日数千人物婚配与世家全扫的巨额无谓开销；
    /// - 古代/中古/火器时代：任何疆域易主、月初、或满 3 日周期即执行，兼顾世家鲜活感与百团混战极速流畅。
    public func shouldRunNobilityToday(_ r: JS, soa existingSoA: WorldSoA? = nil) -> Bool {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else {
            return true
        }
        let day = r.world.day.asInt
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let pHash = soa.provControllerHash
        let era = HistoricalEra.current(r)

        lock.lock()
        defer { lock.unlock() }
        let borderChanged = (pHash != lastNobilityProvHash)
        let dayDelta = day - lastNobilityDay
        let monthStart = (day % 30 == 0)
        let shouldRun: Bool
        if era.isModernEra {
            shouldRun = borderChanged || monthStart || dayDelta >= 15 || lastNobilityDay < 0
        } else {
            shouldRun = borderChanged || monthStart || dayDelta >= 3 || lastNobilityDay < 0
        }
        if shouldRun {
            lastNobilityProvHash = pHash
            lastNobilityDay = day
        }
        return shouldRun
    }

    // MARK: - $O(N)$ 二维空间网格分桶接触求解器

    /// 当物理接触开启且同一战区集结大量军队（`group.count >= 12`）时，用均匀二维空间哈希网格将接触检测从 $O(G^2)$ 降至近 $O(G)$，
    /// 并且所有距离/敌我判定全部在纯整型与 Float64 连续数组上执行，彻底消灭大规模决战卡顿。
    public static func spatialPhysicalPairs(
        group: [Int],
        pts: [TravelPoint],
        nations: [Int],
        withdrawing: [Bool],
        sea: Bool,
        reach: Double,
        enemy: (Int, Int) -> Bool
    ) -> [(Int, Int)] {
        let cellSize = max(1e-3, reach)
        let invCell = 1.0 / cellSize
        let reach2 = reach * reach

        @inline(__always)
        func packCell(_ cx: Int32, _ cy: Int32) -> Int64 {
            (Int64(cx) << 32) | Int64(UInt32(bitPattern: cy))
        }

        var buckets = [Int64: [Int]]()
        buckets.reserveCapacity(group.count)
        var coords = [(cx: Int32, cy: Int32)]()
        coords.reserveCapacity(group.count)
        for idx in group {
            let p = pts[idx]
            let cx = Int32(clamping: Int(floor(p.x * invCell)))
            let cy = Int32(clamping: Int(floor(p.y * invCell)))
            coords.append((cx, cy))
            buckets[packCell(cx, cy), default: []].append(idx)
        }

        var seen = Set<UInt64>()
        seen.reserveCapacity(group.count * 2)
        var pairs = [(Int, Int)]()
        pairs.reserveCapacity(group.count)

        for (localI, ai) in group.enumerated() {
            let na = nations[ai]
            let wa = withdrawing[ai]
            let pa = pts[ai]
            let (cx, cy) = coords[localI]
            for dx in -1...1 {
                for dy in -1...1 {
                    guard let list = buckets[packCell(cx &+ Int32(dx), cy &+ Int32(dy))] else { continue }
                    for bi in list where bi > ai {
                        if !enemy(na, nations[bi]) { continue }
                        if !sea && (wa || withdrawing[bi]) { continue }
                        let ddx = pa.x - pts[bi].x
                        let ddy = pa.y - pts[bi].y
                        if ddx * ddx + ddy * ddy > reach2 { continue }
                        let key = (UInt64(UInt32(ai)) << 32) | UInt64(UInt32(bi))
                        if seen.insert(key).inserted {
                            pairs.append((ai, bi))
                        }
                    }
                }
            }
        }
        return pairs
    }
}
