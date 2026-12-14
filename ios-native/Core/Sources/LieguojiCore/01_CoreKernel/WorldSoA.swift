import Foundation

/// v16.5.0 高速扁平化 Structure-of-Arrays (SoA) 世界核心快照与多跳后勤补给网：
/// - 将热点推演中反复出现的 `JS` 字符串字典查表、`"a|b"` 字符串拼接和线性遍历同盟/附庸表，
///   统一降维为连续内存 `ContiguousArray` + 稠密整数编号 + `UInt64` 位图交战/通行矩阵（O(1) 单条位运算 ~1.5ns）；
/// - 预建 CSR 压缩邻接表（`adjOffsets` / `adjList`），以纯整型多源 BFS 在 < 0.02ms 内为各国解算全图 835 州真实多跳陆海补给线（`SupplyField`），
///   精准区分「本土通畅」「1–2 跳稳固补给线」「3–5 跳拉长粮道」「海上港口接济」与「彻底断粮孤悬包围圈」。
public final class WorldSoA {
    public private(set) var nationCount: Int
    public let provinceCount: Int
    public private(set) var wordStride: Int

    public private(set) var nationIds: ContiguousArray<String>
    public private(set) var nationIndex: [String: Int]
    /// v39.0.8：按国家整型下标 O(1) 实时实控州数（与 provController 单遍同步，供 Vassals.alive / Government / PeaceBridge 零遍历直读）。
    public private(set) var nationProvCount: ContiguousArray<Int32>

    public let provIds: ContiguousArray<String>
    public let provNames: ContiguousArray<String>
    public let provIndex: [String: Int]
    public private(set) var provController: ContiguousArray<Int32>
    public private(set) var provLegalOwner: ContiguousArray<Int32>
    public let provIsPort: ContiguousArray<UInt8>
    /// v26.0.0：与 Daily.frame 同源的 FNV-1a 全图实控归属哈希（单遍省循环顺手算出，零额外开销！）
    public private(set) var provControllerHash: UInt64

    /// CSR 压缩州邻接表（零 JS 访问、L1 缓存连续遍历）
    public let adjOffsets: ContiguousArray<Int32>
    public let adjList: ContiguousArray<Int32>

    /// 交战与军事通行位图矩阵（行宽 = wordStride × 64 bit）
    public private(set) var warBits: ContiguousArray<UInt64>
    public private(set) var accessBits: ContiguousArray<UInt64>
    /// 处于交战状态的国家位掩码（快速判定一国是否涉战）
    public private(set) var hasAnyWar: ContiguousArray<UInt8>
    /// v30.0.0：当前处于交战状态的外交关系条数（与 Daily.frame 计数口径一致，零额外遍历复用）
    public private(set) var warCount: Int
    /// v36.0.0 阶段 B2：交战对集合 FNV-1a 签名（用于 `Daily.frame` 无碰撞缓存键）
    public private(set) var warSig: UInt64 = 1469598103934665603

    /// v35.0.0/v36.0.0 阶段 B1/B2：持久化零分配原位同步元数据与惰性省对象引用缓存（单局内跨 tick / 跨阶段复用同一份 ContiguousArray 缓冲区）。
    private var lastAccessAlliancesCnt: Int = -1
    private var lastAccessVassalsCnt: Int = -1
    private var lastPortCount: Int = 0
    struct ForceSummary {
        var alive = 0, back = 0, ships = 0, away = 0
        var hash: UInt64 = 1469598103934665603

        mutating func include(_ force: JS) {
            includeIdentity(UInt64(bitPattern: Int64(ObjectIdentifier(force).hashValue)))
        }

        mutating func includeIdentity(_ identity: UInt64) {
            hash = (hash ^ identity) &* 1099511628211
        }

        mutating func includeFleets(_ run: JS, stampOnly: Bool = false) {
            let fleets = run.navy.fleets
            guard !fleets.isNull, fleets.length > 0 else { return }
            let tick = stampOnly ? 0 : run.clock.tick.asNumber
            let hulls = stampOnly ? JS.null : run.maritime.hulls
            let retreats = stampOnly ? JS.null : run.maritime.retreating
            for fleet in fleets.asArray where fleet.fieldString("status") != "lost" {
                include(fleet)
                if stampOnly { continue }
                let id = fleet.fieldString("id")
                guard hulls.fieldNumber(id) > 0 else { continue }
                ships += 1
                if (retreats.optFieldNumber(id) ?? 0) > tick { away += 1 }
            }
        }
    }

    static func forceSummary(from run: JS, epoch: UInt64? = nil) -> ForceSummary {
        var result = ForceSummary()
        result.hash ^= epoch ?? 0
        for army in run.world.armies.asArray where army.fieldNumber("troops") > 0 {
            let status = army.fieldString("status")
            if status == "destroyed" { continue }
            result.alive += 1
            if status == "retreating" { result.back += 1 }
            result.include(army)
        }
        result.includeFleets(run, stampOnly: epoch != nil)
        return result
    }

    final class OccupationScratch {
        var heads = [Int]()
        var tails = [Int]()
        var links = [Int]()
        var firstSiege = [JS?]()
        var candidates = [Int]()

        func prepare(provinces: Int, armies: Int) {
            if heads.count < provinces {
                heads = Array(repeating: -1, count: provinces)
                tails = Array(repeating: -1, count: provinces)
                firstSiege = Array(repeating: nil, count: provinces)
            }
            if links.count < armies { links = Array(repeating: -1, count: armies) }
        }

        func mark(_ index: Int) {
            if heads[index] == -1 {
                heads[index] = -2
                candidates.append(index)
            }
        }

        func clear() {
            for index in candidates {
                firstSiege[index] = nil
                heads[index] = -1
            }
            candidates.removeAll(keepingCapacity: true)
        }
    }

    var occupationScratch: OccupationScratch? = OccupationScratch()

    private var controllerNames: [String] = []
    private var allianceScratch: [Int] = []
    private var finProvsOwner: WeakBox<JS>? = nil
    private var finProvRefs: ContiguousArray<JS> = []
    private var provTerrainMult: ContiguousArray<Double> = []
    private var dipSovOwner: WeakBox<JS>? = nil
    private var dipUpperOwner: WeakBox<JS>? = nil
    private var sovProvRefs: ContiguousArray<JS> = []
    private var upperProvRefs: ContiguousArray<JS> = []
    private var cityProvMapOwner: WeakBox<JS>? = nil
    private var cityProvMapCount: Int = -1
    private var cityProvMap: [String: Int] = [:]
    private let syncLock = NSLock()
    private static let sharedLock = NSLock()
    private static var sharedPool: [(id: ObjectIdentifier, run: WeakBox<JS>, soa: WorldSoA)] = []

    /// 清空持久化共享 `WorldSoA` 池（供单测 `Session.uninstall()` 调用）。
    public static func clearSharedCache() {
        sharedLock.lock()
        sharedPool.removeAll(keepingCapacity: false)
        sharedLock.unlock()
    }

    public static func clearTopologyCache() {
        topoLock.lock()
        cachedTopo = nil
        cachedTopoFast = nil
        topoLock.unlock()
    }

    /// v35.0.0 阶段 B1：获取当前 `run` 的持久化共享 `WorldSoA` 并执行零堆分配原位同步：
    /// - 同局跨 `RunWindow` / `ArmyOrders` / `Daily` / `Naval` / `NativeView` 复用同一份连续内存缓冲区；
    /// - 国家表、同盟通行矩阵与 `protrudingCache` 在无对应变更时整日零重算保留；
    /// - 同一 `tick` 内无领土/战态变更时直接复用 `supplyFields`、`unblockedPortsCache` 与 `blockadedPortCache`！
    public static func shared(for r: JS) -> WorldSoA {
        let rid = ObjectIdentifier(r)
        let pCount = r.world.provinces.length
        let portCount = Naval.sea?.ports.count ?? 0
        sharedLock.lock()
        var hit: WorldSoA? = nil
        var i = 0
        while i < sharedPool.count {
            let entry = sharedPool[i]
            guard let ref = entry.run.ref else {
                sharedPool.remove(at: i)
                continue
            }
            if entry.id == rid && ref === r {
                if entry.soa.provinceCount == pCount && entry.soa.lastPortCount == portCount {
                    hit = entry.soa
                } else {
                    sharedPool.remove(at: i)
                }
                break
            }
            i += 1
        }
        sharedLock.unlock()

        if let existing = hit {
            existing.sync(from: r)
            return existing
        }
        let fresh = WorldSoA(r)
        sharedLock.lock()
        sharedPool.removeAll { $0.run.ref == nil || $0.id == rid }
        if sharedPool.count >= 4 { sharedPool.removeFirst() }
        sharedPool.append((rid, WeakBox(r), fresh))
        sharedLock.unlock()
        return fresh
    }

    /// 按国惰性缓存的全图多跳补给距离与补给源州索引（单次 BFS < 0.02ms）
    public struct SupplyField {
        /// 距最近补给源的跳数：0 = 本土/友邦，1...5 = 经占领/友军走廊接续，Int16.max = 彻底断绝
        public let hops: ContiguousArray<Int16>
        /// 最近补给来源州索引（-1 表示无连通补给源）
        public let origin: ContiguousArray<Int32>
        /// 0 = 陆路，1 = 海港转运，2 = 断绝
        public let viaSea: ContiguousArray<UInt8>
    }

    // 同一轮同步内，战术、战区与界面可能传入不同的驻军分布。每国仅保留最近一份，
    // 同一缓冲的 ContiguousArray 比较直接命中，其他缓冲按内容核对，不能只看国家。
    private struct SupplyEntry {
        let relays: ContiguousArray<UInt8>?
        let field: SupplyField
    }
    private var supplyFields: [Int: SupplyEntry] = [:]
    private var unblockedPortsCache: [Int: Set<Int>] = [:]
    private var blockadedPortCache: [Int: Bool] = [:]
    /// v20.0.0 惰性突出部标志缓存（0 = 未算, 1 = 否, 2 = 是；纯 Int32 数组比对，取代每格 5 次 JS 字典查表！）
    private var protrudingCache: ContiguousArray<UInt8>? = nil

    /// v18.0.0 / v20.0.0 跨 tick 静态州拓扑 CSR 与几何缓存：同一世界内州编号、坐标、邻接关系与战略要城集恒定不变。
    private struct StaticTopology {
        let key: String
        let provIds: ContiguousArray<String>
        let provNames: ContiguousArray<String>
        let provIndex: [String: Int]
        let provIsPort: ContiguousArray<UInt8>
        let adjOffsets: ContiguousArray<Int32>
        let adjList: ContiguousArray<Int32>
        let provCenterX: ContiguousArray<Double>
        let provCenterY: ContiguousArray<Double>
        let provMainBiome: ContiguousArray<UInt8>
        let provIsMountain: ContiguousArray<UInt8>
        let provIsForest: ContiguousArray<UInt8>
        let strategicMustHold: Set<Int>
    }
    public let provCenterX: ContiguousArray<Double>
    public let provCenterY: ContiguousArray<Double>
    public let provMainBiome: ContiguousArray<UInt8>
    public let provIsMountain: ContiguousArray<UInt8>
    public let provIsForest: ContiguousArray<UInt8>
    public let strategicMustHold: Set<Int>
    private static let topoLock = NSLock()
    private static var cachedTopo: StaticTopology? = nil
    /// v25.0.0：按 `r.world.provinces` 对象指针 + 州数 + 港数 O(1) 快速命中，免除每次构造 WorldSoA 的字符串拼接分配。
    private static var cachedTopoFast: (provinces: WeakBox<JS>, count: Int, portCount: Int, topo: StaticTopology)? = nil

    public init(_ r: JS) {
        let world = r.world
        let nationsArr = world.nations.asArray
        let nCount = nationsArr.count
        self.nationCount = nCount
        let stride = max(1, (nCount + 63) >> 6)
        self.wordStride = stride

        var nIds = ContiguousArray<String>()
        nIds.reserveCapacity(nCount)
        var nIdx = [String: Int](minimumCapacity: nCount)
        for (i, n) in nationsArr.enumerated() {
            let id = n.fieldString("id")
            nIds.append(id)
            if nIdx[id] == nil { nIdx[id] = i }
        }
        self.nationIds = nIds
        self.nationIndex = nIdx

        var wBits = ContiguousArray<UInt64>(repeating: 0, count: max(1, nCount * stride))
        var anyWar = ContiguousArray<UInt8>(repeating: 0, count: nCount)
        var wCount = 0
        var wSig: UInt64 = 1469598103934665603
        for rel in world.statecraft.relations.asArray where rel.fieldString("status") == "war" {
            wCount += 1
            if let a = nIdx[rel.fieldString("a")], let b = nIdx[rel.fieldString("b")], a != b {
                wBits[a * stride + (b >> 6)] |= (1 &<< (b & 63))
                wBits[b * stride + (a >> 6)] |= (1 &<< (a & 63))
                anyWar[a] = 1
                anyWar[b] = 1
                let pairCode = UInt64(a &* 65537 &+ b)
                wSig = (wSig ^ pairCode) &* 1099511628211
            }
        }
        self.warBits = wBits
        self.hasAnyWar = anyWar
        self.warCount = wCount
        self.warSig = wSig

        // 通行位图：同国 + 未结束同盟互享 + 未结束宗主对附庸通行（且双方未交战）
        var aBits = ContiguousArray<UInt64>(repeating: 0, count: max(1, nCount * stride))
        for i in 0..<nCount {
            aBits[i * stride + (i >> 6)] |= (1 &<< (i & 63))
        }
        let alliancesObj = r.alliances
        let aCnt = (!alliancesObj.isNull && !alliancesObj.records.isNull) ? alliancesObj.records.length : 0
        if aCnt > 0 {
            for rec in alliancesObj.records.asArray where rec.endedTick.isNull {
                let members = rec.members.asArray
                var mIdx = [Int]()
                mIdx.reserveCapacity(members.count)
                for m in members {
                    if let idx = nIdx[m.asString] { mIdx.append(idx) }
                }
                if mIdx.count >= 2 {
                    for i in 0..<mIdx.count {
                        let a = mIdx[i]
                        for j in 0..<mIdx.count where i != j {
                            let b = mIdx[j]
                            if (wBits[a * stride + (b >> 6)] & (1 &<< (b & 63))) == 0 {
                                aBits[a * stride + (b >> 6)] |= (1 &<< (b & 63))
                            }
                        }
                    }
                }
            }
        }
        let vassalsObj = r.vassals
        let vCnt = (!vassalsObj.isNull && !vassalsObj.records.isNull) ? vassalsObj.records.length : 0
        if vCnt > 0 {
            for rec in vassalsObj.records.asArray where rec.endedTick.isNull {
                if let over = nIdx[rec.fieldString("overlordId")], let vas = nIdx[rec.fieldString("vassalId")], over != vas {
                    if (wBits[over * stride + (vas >> 6)] & (1 &<< (vas & 63))) == 0 {
                        aBits[over * stride + (vas >> 6)] |= (1 &<< (vas & 63))
                    }
                }
            }
        }
        self.accessBits = aBits
        self.lastAccessAlliancesCnt = aCnt
        self.lastAccessVassalsCnt = vCnt
        self.lastPortCount = Naval.sea?.ports.count ?? 0

        let provsJS = world.provinces
        let provsArr = provsJS.asArray
        let pCount = provsArr.count
        self.provinceCount = pCount
        let portCount = Naval.sea?.ports.count ?? 0

        var pCtrl = ContiguousArray<Int32>()
        var pLegal = ContiguousArray<Int32>()
        pCtrl.reserveCapacity(pCount)
        pLegal.reserveCapacity(pCount)

        Self.topoLock.lock()
        var hitTopo: StaticTopology? = nil
        if let fast = Self.cachedTopoFast, fast.provinces.ref === provsJS, fast.count == pCount, fast.portCount == portCount {
            hitTopo = fast.topo
        }
        Self.topoLock.unlock()

        var topoKey = ""
        if hitTopo == nil {
            let worldKey = world.custom.id.optionalString ?? r.id.optionalString ?? ""
            let firstPid = pCount > 0 ? provsArr[0].fieldString("id") : ""
            let lastPid = pCount > 0 ? provsArr[pCount - 1].fieldString("id") : ""
            topoKey = "\(worldKey)|\(pCount)|\(firstPid)|\(lastPid)|\(portCount)"
            Self.topoLock.lock()
            if let c = Self.cachedTopo, c.key == topoKey {
                hitTopo = c
                Self.cachedTopoFast = (WeakBox(provsJS), pCount, portCount, c)
            }
            Self.topoLock.unlock()
        }

        var ctrlHash: UInt64 = 1469598103934665603
        var nProvCnt = ContiguousArray<Int32>(repeating: 0, count: nCount)
        if let hit = hitTopo {
            for p in provsArr {
                let ctrlStr = p.fieldString("controller")
                for u in ctrlStr.utf8 { ctrlHash = (ctrlHash ^ UInt64(u)) &* 1099511628211 }
                ctrlHash = (ctrlHash ^ 0x2c) &* 1099511628211
                let ci = nIdx[ctrlStr] ?? -1
                if ci >= 0 && ci < nCount { nProvCnt[ci] &+= 1 }
                pCtrl.append(Int32(ci))
                pLegal.append(Int32(nIdx[p.fieldString("legalOwner")] ?? -1))
            }
            self.nationProvCount = nProvCnt
            self.provIds = hit.provIds
            self.provNames = hit.provNames
            self.provIndex = hit.provIndex
            self.provController = pCtrl
            self.provLegalOwner = pLegal
            self.provIsPort = hit.provIsPort
            self.provControllerHash = ctrlHash
            self.adjOffsets = hit.adjOffsets
            self.adjList = hit.adjList
            self.provCenterX = hit.provCenterX
            self.provCenterY = hit.provCenterY
            self.provMainBiome = hit.provMainBiome
            self.provIsMountain = hit.provIsMountain
            self.provIsForest = hit.provIsForest
            self.strategicMustHold = hit.strategicMustHold
        } else {
            var pIds = ContiguousArray<String>()
            var pNames = ContiguousArray<String>()
            var pCx = ContiguousArray<Double>()
            var pCy = ContiguousArray<Double>()
            var pMainBiome = ContiguousArray<UInt8>()
            var pIsMtn = ContiguousArray<UInt8>()
            var pIsFor = ContiguousArray<UInt8>()
            pIds.reserveCapacity(pCount)
            pNames.reserveCapacity(pCount)
            pCx.reserveCapacity(pCount)
            pCy.reserveCapacity(pCount)
            pMainBiome.reserveCapacity(pCount)
            pIsMtn.reserveCapacity(pCount)
            pIsFor.reserveCapacity(pCount)
            let terrProvsTopo = r.terrainContext.isNull ? JS.null : r.terrainContext.provinces
            var pIdx = [String: Int](minimumCapacity: pCount)
            let keyCityKeywords = [
                "上海", "南京", "北平", "武汉", "重庆", "沈阳", "长春", "哈尔滨", "广州",
                "莫斯科", "列宁格勒", "斯大林格勒", "基辅", "巴黎", "伦敦", "柏林", "华沙",
                "东京", "京都", "大阪", "洛阳", "长安", "建康", "建业", "襄阳", "江陵", "罗马", "君士坦丁堡"
            ]
            var mustHold = Set<Int>()
            for (i, p) in provsArr.enumerated() {
                let pid = p.fieldString("id")
                let pname = p.fieldString("name")
                let ctrlStr = p.fieldString("controller")
                for u in ctrlStr.utf8 { ctrlHash = (ctrlHash ^ UInt64(u)) &* 1099511628211 }
                ctrlHash = (ctrlHash ^ 0x2c) &* 1099511628211
                pIds.append(pid)
                pNames.append(pname)
                pIdx[pid] = i
                let ci = nIdx[ctrlStr] ?? -1
                if ci >= 0 && ci < nCount { nProvCnt[ci] &+= 1 }
                pCtrl.append(Int32(ci))
                pLegal.append(Int32(nIdx[p.fieldString("legalOwner")] ?? -1))
                let cx = p.center.x.asNumber, cy = p.center.y.asNumber
                pCx.append(cx.isFinite ? cx : 0)
                pCy.append(cy.isFinite ? cy : 0)
                let land = terrProvsTopo.isNull ? JS.null : terrProvsTopo[pid]
                if !land.isNull {
                    pIsMtn.append(land.mountain.isTruthy ? 1 : 0)
                    if !land.biomes.isNull {
                        let arr = land.biomes.asArray
                        var bestI = 4, bestV = -1.0
                        for bi in 0..<arr.count {
                            let v = arr[bi].asNumber
                            if v > bestV { bestV = v; bestI = bi }
                        }
                        pMainBiome.append(UInt8(clamping: bestI))
                        let f5 = arr.count > 5 ? arr[5].asNumber : 0.0
                        let f6 = arr.count > 6 ? arr[6].asNumber : 0.0
                        pIsFor.append((f5 + f6) > 0.45 ? 1 : 0)
                    } else {
                        pMainBiome.append(4)
                        pIsFor.append(0)
                    }
                } else {
                    pIsMtn.append(0)
                    pMainBiome.append(4)
                    pIsFor.append(0)
                }
                if !pname.isEmpty && keyCityKeywords.contains(where: { pname.contains($0) }) {
                    mustHold.insert(i)
                }
            }
            for city in r.world.cities.asArray {
                if let pid = city.provinceId.optionalString, let idx = pIdx[pid],
                   let cname = city.name.optionalString, keyCityKeywords.contains(where: { cname.contains($0) }) {
                    mustHold.insert(idx)
                }
            }
            self.provIds = pIds
            self.provNames = pNames
            self.provIndex = pIdx
            self.nationProvCount = nProvCnt
            self.provController = pCtrl
            self.provLegalOwner = pLegal
            self.provCenterX = pCx
            self.provCenterY = pCy
            self.provMainBiome = pMainBiome
            self.provIsMountain = pIsMtn
            self.provIsForest = pIsFor
            self.strategicMustHold = mustHold
            self.provControllerHash = ctrlHash

            // 港口标记
            var portFlags = ContiguousArray<UInt8>(repeating: 0, count: pCount)
            if let sea = Naval.sea {
                for pt in sea.ports {
                    if let idx = pIdx[pt.provinceId], idx >= 0 && idx < pCount {
                        portFlags[idx] = 1
                    }
                }
            }
            self.provIsPort = portFlags

            // 构建 CSR 压缩州邻接表
            var offsets = ContiguousArray<Int32>()
            offsets.reserveCapacity(pCount + 1)
            var adj = ContiguousArray<Int32>()
            adj.reserveCapacity(pCount * 5)
            for p in provsArr {
                offsets.append(Int32(adj.count))
                for nb in p.neighbors.asArray {
                    if let ni = pIdx[nb.asString] {
                        adj.append(Int32(ni))
                    }
                }
            }
            offsets.append(Int32(adj.count))
            self.adjOffsets = offsets
            self.adjList = adj

            let built = StaticTopology(
                key: topoKey,
                provIds: pIds,
                provNames: pNames,
                provIndex: pIdx,
                provIsPort: portFlags,
                adjOffsets: offsets,
                adjList: adj,
                provCenterX: pCx,
                provCenterY: pCy,
                provMainBiome: pMainBiome,
                provIsMountain: pIsMtn,
                provIsForest: pIsFor,
                strategicMustHold: mustHold
            )
            Self.topoLock.lock()
            Self.cachedTopo = built
            Self.cachedTopoFast = (WeakBox(provsJS), pCount, portCount, built)
            Self.topoLock.unlock()
        }
    }

    /// v35.0.0/v36.2.0 阶段 B1：原位零堆分配同步动态数据（国家/交战/通行/州归属），精准保留未失效缓存，并加实例级同步锁与越界兜底。
    public func sync(from r: JS) {
        syncLock.lock()
        defer { syncLock.unlock() }
        let world = r.world
        let nationsArr = world.nations.asArray
        let nCount = nationsArr.count
        var nationsChanged = (nCount != nationCount)
        if !nationsChanged {
            for i in 0..<nCount {
                if nationsArr[i].fieldString("id") != nationIds[i] {
                    nationsChanged = true
                    break
                }
            }
        }
        if nationsChanged {
            nationCount = nCount
            let nextStride = max(1, (nCount + 63) >> 6)
            wordStride = nextStride
            nationIds.removeAll(keepingCapacity: true)
            nationIds.reserveCapacity(nCount)
            nationIndex.removeAll(keepingCapacity: true)
            nationIndex.reserveCapacity(nCount)
            for (i, n) in nationsArr.enumerated() {
                let id = n.fieldString("id")
                nationIds.append(id)
                if nationIndex[id] == nil { nationIndex[id] = i }
            }
            let totalWords = max(1, nCount * nextStride)
            warBits = ContiguousArray<UInt64>(repeating: 0, count: totalWords)
            accessBits = ContiguousArray<UInt64>(repeating: 0, count: totalWords)
            hasAnyWar = ContiguousArray<UInt8>(repeating: 0, count: nCount)
            nationProvCount = ContiguousArray<Int32>(repeating: 0, count: nCount)
        }

        // 1. 原位更新交战位图（零分配）
        let stride = wordStride
        if !nationsChanged {
            for i in 0..<warBits.count { warBits[i] = 0 }
            for i in 0..<hasAnyWar.count { hasAnyWar[i] = 0 }
        }
        var wCount = 0
        var wSig: UInt64 = 1469598103934665603
        for rel in world.statecraft.relations.asArray where rel.fieldString("status") == "war" {
            wCount += 1
            if let a = nationIndex[rel.fieldString("a")], let b = nationIndex[rel.fieldString("b")], a != b,
               a >= 0, b >= 0, a < nCount, b < nCount {
                let ia = a * stride + (b >> 6)
                let ib = b * stride + (a >> 6)
                if ia < warBits.count { warBits[ia] |= (1 &<< (b & 63)) }
                if ib < warBits.count { warBits[ib] |= (1 &<< (a & 63)) }
                hasAnyWar[a] = 1
                hasAnyWar[b] = 1
                let pairCode = UInt64(a &* 65537 &+ b)
                wSig = (wSig ^ pairCode) &* 1099511628211
            }
        }
        warCount = wCount
        warSig = wSig

        // 2. 原位刷新通行位图（无盟无附庸且国家表未变时直接复用对角单位阵，零开销；有盟/附庸时原位零堆分配重算，杜绝任何未 bump version 导致的脏数据）
        let alliancesObj = r.alliances
        let aCnt = (!alliancesObj.isNull && !alliancesObj.records.isNull) ? alliancesObj.records.length : 0
        let vassalsObj = r.vassals
        let vCnt = (!vassalsObj.isNull && !vassalsObj.records.isNull) ? vassalsObj.records.length : 0
        if nationsChanged || aCnt > 0 || vCnt > 0 || lastAccessAlliancesCnt > 0 || lastAccessVassalsCnt > 0 {
            for i in 0..<accessBits.count { accessBits[i] = 0 }
            for i in 0..<nCount {
                accessBits[i * stride + (i >> 6)] |= (1 &<< (i & 63))
            }
            if aCnt > 0 {
                for rec in alliancesObj.records.asArray where rec.endedTick.isNull {
                    allianceScratch.removeAll(keepingCapacity: true)
                    for m in rec.members.asArray {
                        if let idx = nationIndex[m.asString] { allianceScratch.append(idx) }
                    }
                    if allianceScratch.count >= 2 {
                        for i in 0..<allianceScratch.count {
                            let a = allianceScratch[i]
                            for j in 0..<allianceScratch.count where i != j {
                                let b = allianceScratch[j]
                                if (warBits[a * stride + (b >> 6)] & (1 &<< (b & 63))) == 0 {
                                    accessBits[a * stride + (b >> 6)] |= (1 &<< (b & 63))
                                }
                            }
                        }
                    }
                }
            }
            if vCnt > 0 {
                for rec in vassalsObj.records.asArray where rec.endedTick.isNull {
                    if let over = nationIndex[rec.fieldString("overlordId")], let vas = nationIndex[rec.fieldString("vassalId")], over != vas {
                        if (warBits[over * stride + (vas >> 6)] & (1 &<< (vas & 63))) == 0 {
                            accessBits[over * stride + (vas >> 6)] |= (1 &<< (vas & 63))
                        }
                    }
                }
            }
            lastAccessAlliancesCnt = aCnt
            lastAccessVassalsCnt = vCnt
        }

        // 3. 原位刷新州实控/法理归属、各国实控州数与 FNV-1a 哈希（零数组分配）
        let provsArr = world.provinces.asArray
        let limit = min(provinceCount, provsArr.count, provController.count, provLegalOwner.count)
        let rebuild = nationsChanged || controllerNames.count != limit
        if rebuild {
            controllerNames = Array(repeating: "", count: limit)
            for index in nationProvCount.indices { nationProvCount[index] = 0 }
        }
        var changed = rebuild
        for index in 0..<limit {
            let province = provsArr[index]
            let controller = province.fieldString("controller")
            if rebuild || !controllerNames[index].utf8.elementsEqual(controller.utf8) {
                changed = true
                controllerNames[index] = controller
                let previous = Int(provController[index])
                if !rebuild && previous >= 0 { nationProvCount[previous] &-= 1 }
                let owner = nationIndex[controller] ?? -1
                if owner >= 0 { nationProvCount[owner] &+= 1 }
                provController[index] = Int32(owner)
            }
            let legal = province.fieldString("legalOwner")
            let prior = Int(provLegalOwner[index])
            if rebuild || prior < 0 || nationIds[prior] != legal {
                let owner = nationIndex[legal] ?? -1
                if prior != owner { provLegalOwner[index] = Int32(owner) }
            }
        }
        let previousHash = provControllerHash
        if changed {
            var hash: UInt64 = 1469598103934665603
            for name in controllerNames {
                for byte in name.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
                hash = (hash ^ 0x2c) &* 1099511628211
            }
            provControllerHash = hash
        }
        let ctrlChanged = nationsChanged || previousHash != provControllerHash

        // 4. 精准失效衍生缓存：无疆域变动跨日保留突出部缓存；补给与港口封锁缓存每次同步原位清空（保留容量，避免跨调用方 friendlyOccupiedMask / 海战封锁差异）
        if ctrlChanged {
            protrudingCache = nil
        }
        invalidateSeaSupply()
    }

    func invalidateSeaSupply() {
        if !supplyFields.isEmpty { supplyFields.removeAll(keepingCapacity: true) }
        if !unblockedPortsCache.isEmpty { unblockedPortsCache.removeAll(keepingCapacity: true) }
        if !blockadedPortCache.isEmpty { blockadedPortCache.removeAll(keepingCapacity: true) }
    }

    @inline(__always)
    public func isNationAliveIndex(_ idx: Int) -> Bool {
        idx >= 0 && idx < nationProvCount.count && nationProvCount[idx] > 0
    }
    @inline(__always)
    public func isNationAlive(_ id: String) -> Bool {
        guard let idx = nationIndex[id] else { return false }
        return idx >= 0 && idx < nationProvCount.count && nationProvCount[idx] > 0
    }
    /// v39.0.8：缓存 `cityId -> provinceIndex` 映射（消除 `Government.relocateLostCapitals` 与 `recordReigns` 每日多轮 O(N×C) 扫城）。
    public func cityToProvinceIndex(_ r: JS) -> [String: Int] {
        let citiesJS = r.world.cities
        let count = citiesJS.isNull ? 0 : citiesJS.length
        if let owner = cityProvMapOwner?.ref, owner === citiesJS, cityProvMapCount == count {
            return cityProvMap
        }
        var map = [String: Int](minimumCapacity: count)
        if !citiesJS.isNull {
            for c in citiesJS.asArray {
                if let cid = c.optFieldString("id"), let pid = c.optFieldString("provinceId"), let pi = provIndex[pid] {
                    map[cid] = pi
                }
            }
        }
        cityProvMapOwner = WeakBox(citiesJS)
        cityProvMapCount = count
        cityProvMap = map
        return map
    }

    /// v36.0.0 阶段 B2：惰性按省索引缓存 `r.finance.provinces[pid]` 引用与不可变地形粮产倍率（消除每日 560 次字符串字典查表）。
    public func ensureFinanceRefs(_ r: JS) -> (finProvs: ContiguousArray<JS>, terrainMult: ContiguousArray<Double>) {
        let fp = r.finance.provinces
        if let owner = finProvsOwner?.ref, owner === fp, finProvRefs.count == provinceCount, provTerrainMult.count == provinceCount {
            return (finProvRefs, provTerrainMult)
        }
        let provsArr = r.world.provinces.asArray
        var refs = ContiguousArray<JS>()
        var mults = ContiguousArray<Double>()
        refs.reserveCapacity(provinceCount)
        mults.reserveCapacity(provinceCount)
        for i in 0..<provinceCount {
            let pid = provIds[i]
            refs.append(fp[pid])
            let terrain = i < provsArr.count ? provsArr[i].fieldString("terrain") : ""
            mults.append(terrain == "plain" ? 1.12 : terrain == "forest" ? 1.04 : 0.82)
        }
        finProvsOwner = WeakBox(fp)
        finProvRefs = refs
        provTerrainMult = mults
        return (refs, mults)
    }

    /// v36.0.0 阶段 B2：惰性按省索引缓存 `r.sovereignty.provinces[pid]` 与 `r.upperCombat.provinces[pid]` 引用（供 `DiplomacyBridge.world` 零字典查表直读）。
    public func ensureDiplomacyProvRefs(_ r: JS) -> (sovProvs: ContiguousArray<JS>, upperProvs: ContiguousArray<JS>) {
        let sp = r.sovereignty.provinces
        let up = r.upperCombat.provinces
        if let so = dipSovOwner?.ref, so === sp, let uo = dipUpperOwner?.ref, uo === up,
           sovProvRefs.count == provinceCount, upperProvRefs.count == provinceCount {
            return (sovProvRefs, upperProvRefs)
        }
        var sRefs = ContiguousArray<JS>()
        var uRefs = ContiguousArray<JS>()
        sRefs.reserveCapacity(provinceCount)
        uRefs.reserveCapacity(provinceCount)
        for i in 0..<provinceCount {
            let pid = provIds[i]
            sRefs.append(sp[pid])
            uRefs.append(up[pid])
        }
        dipSovOwner = WeakBox(sp)
        dipUpperOwner = WeakBox(up)
        sovProvRefs = sRefs
        upperProvRefs = uRefs
        return (sRefs, uRefs)
    }

    public func isAtWar(_ a: Int, _ b: Int) -> Bool {
        guard a >= 0, b >= 0, a < nationCount, b < nationCount, a != b else { return false }
        return (warBits[a * wordStride + (b >> 6)] & (1 &<< (b & 63))) != 0
    }

    public func isAtWar(_ aId: String, _ bId: String) -> Bool {
        guard aId != bId, let a = nationIndex[aId], let b = nationIndex[bId] else { return false }
        return (warBits[a * wordStride + (b >> 6)] & (1 &<< (b & 63))) != 0
    }

    public func isNationAtWar(_ aId: String) -> Bool {
        guard let a = nationIndex[aId] else { return false }
        return hasAnyWar[a] != 0
    }

    public func hasAccess(_ a: Int, _ b: Int) -> Bool {
        guard a >= 0, b >= 0, a < nationCount, b < nationCount else { return false }
        if a == b { return true }
        return (accessBits[a * wordStride + (b >> 6)] & (1 &<< (b & 63))) != 0
    }

    public func hasAccess(_ aId: String, _ bId: String) -> Bool {
        if aId == bId { return true }
        guard let a = nationIndex[aId], let b = nationIndex[bId] else { return false }
        return (accessBits[a * wordStride + (b >> 6)] & (1 &<< (b & 63))) != 0
    }

    /// v20.0.0 O(deg) 纯 Int32 突出部判定 + 惰性缓存（100% 等价于 `CombatReader.protruding`，零 JS 查表与 String 比较，提速 >100×！）。
    public func isProtruding(_ index: Int) -> Bool {
        guard index >= 0 && index < provinceCount, CombatReader.borders.indices.contains(index) else { return false }
        if let cache = protrudingCache {
            let v = cache[index]
            if v != 0 { return v == 2 }
        } else {
            protrudingCache = ContiguousArray<UInt8>(repeating: 0, count: provinceCount)
        }
        let row = CombatReader.borders[index]
        guard !row.isEmpty else {
            protrudingCache?[index] = 1
            return false
        }
        let owner = provController[index]
        var foreign = 0
        for nb in row where nb >= 0 && nb < provinceCount && provController[nb] != owner {
            foreign += 1
        }
        let res = Native.fr(Native.fr(Double(foreign)) / Native.fr(Double(row.count))) > 0.5
        protrudingCache?[index] = res ? 2 : 1
        return res
    }

    /// v20.0.0 O(words) 位图提取指定国家的全部交战敌国 ID（无需扫描 relations 数组）。
    public func enemyIds(of nationIdx: Int) -> [String] {
        guard nationIdx >= 0 && nationIdx < nationCount && hasAnyWar[nationIdx] != 0 else { return [] }
        var out = [String]()
        let base = nationIdx * wordStride
        for w in 0..<wordStride {
            var bits = warBits[base + w]
            while bits != 0 {
                let tz = bits.trailingZeroBitCount
                let j = (w << 6) + tz
                if j < nationCount && j != nationIdx {
                    out.append(nationIds[j])
                }
                bits &= bits &- 1
            }
        }
        return out
    }

    public func unblockedPorts(_ r: JS, nationIdx: Int) -> Set<Int> {
        if let hit = unblockedPortsCache[nationIdx] { return hit }
        guard nationIdx >= 0 && nationIdx < nationIds.count else { return [] }
        let res = MaritimeWarfare.unblockedFriendlyPortIndices(r, nation: nationIds[nationIdx])
        unblockedPortsCache[nationIdx] = res
        return res
    }

    public func isPortBlockaded(_ r: JS, provIdx: Int) -> Bool {
        if let hit = blockadedPortCache[provIdx] { return hit }
        guard provIdx >= 0 && provIdx < provIds.count else { return false }
        let res = MaritimeWarfare.isPortBlockaded(r, provinceId: provIds[provIdx])
        blockadedPortCache[provIdx] = res
        return res
    }

    /// The army needs a usable pier on both coasts. A held port need not
    /// belong to the army's country on land. Retreat never creates rations.
    func retreatHub(_ r: JS, nationIdx ni: Int, province pi: Int) -> Int? {
        guard nationIds.indices.contains(ni), provIds.indices.contains(pi), provIsPort[pi] != 0 else { return nil }
        if !UnitKinds.enabled || !r.regimes.enabled.isTruthy {
            return isPortBlockaded(r, provIdx: pi) ? nil : unblockedPorts(r, nationIdx: ni).min()
        }
        guard !r.portControl.ports.isNull,
              let sea = Naval.sea, let bridge = Armies.bridge else { return nil }
        let nation = nationIds[ni], pid = provIds[pi]
        let ci = Int(provController[pi])
        guard ci >= 0 && isAtWar(ni, ci) else { return nil }
        let pc = r.portControl.ports[pid]
        guard nationIds.indices.contains(ci),
              let occupier = pc.occupierId.optionalString, hasAccess(nation, occupier),
              pc.landOwnerId.optionalString == nationIds[ci],
              OperationalAI.heldHarbour(r, pid, by: occupier, soa: self),
              !r.regimes.blockadedPorts[pid].isTruthy else { return nil }
        let hubs = unblockedPorts(r, nationIdx: ni)
        guard !hubs.isEmpty else { return nil }
        for front in sea.ports where front.provinceId == pid {
            let comp = sea.component(front.node)
            guard comp >= 0 else { continue }
            let starts = CarrierTransit.piers(front, bridge, sea, self)
            guard !starts.isEmpty else { continue }
            for home in sea.ports where home.provinceId != pid && sea.component(home.node) == comp {
                guard let j = provIndex[home.provinceId], hubs.contains(j),
                      OperationalAI.canEmbark(r, from: home.provinceId, by: nation, component: comp,
                                              soa: self, sea: sea, bridge: bridge) else { continue }
                let ends = CarrierTransit.piers(home, bridge, sea, self)
                for a in starts {
                    for b in ends where Naval.cachedSeaPath(bridge, from: a.wet, to: b.wet) != nil
                        && Naval.cachedSeaPath(bridge, from: b.wet, to: a.wet) != nil {
                        return j
                    }
                }
            }
        }
        return nil
    }


    /// 惰性多源 CSR BFS 计算指定国家的全图真实多跳陆海补给场：
    /// - 0 跳：己方或通行友邦实控州；
    /// - 1...5 跳：经由非敌对过渡走廊或己军压境走廊（深度递减，最大 5 跳）延伸的陆路粮道；
    /// - 海路中继：若本国有未封锁海港，已控制且与友方港口双向连通的前进港可经海路获得 2 跳等效海上补给（并向内陆再辐射 1 跳滩头）；
    /// - 其余：`hops == Int16.max`，判定为深入敌后且彻底切断陆海粮道的孤悬包围圈！
    public func supplyField(_ r: JS, nationIdx: Int, friendlyOccupiedMask: ContiguousArray<UInt8>? = nil) -> SupplyField {
        if let cached = supplyFields[nationIdx], cached.relays == friendlyOccupiedMask { return cached.field }
        var hops = ContiguousArray<Int16>(repeating: Int16.max, count: provinceCount)
        var origin = ContiguousArray<Int32>(repeating: -1, count: provinceCount)
        var viaSea = ContiguousArray<UInt8>(repeating: 2, count: provinceCount)

        guard nationIdx >= 0 && nationIdx < nationCount && provinceCount > 0 else {
            let empty = SupplyField(hops: hops, origin: origin, viaSea: viaSea)
            return empty
        }

        var queue = ContiguousArray<Int32>()
        queue.reserveCapacity(provinceCount)

        // 1. 种子：全部己方或具备军事通行权的友邦实控州（0 跳）
        for p in 0..<provinceCount {
            let ctrl = Int(provController[p])
            if ctrl >= 0 && hasAccess(nationIdx, ctrl) {
                hops[p] = 0
                origin[p] = Int32(p)
                viaSea[p] = 0
                queue.append(Int32(p))
            }
        }

        // 2. 海路中继种子：若本国拥有至少 1 座未遭封锁的己方母港，沿海且未被封锁的前线港口获得 2 跳海路补给
        if !unblockedPorts(r, nationIdx: nationIdx).isEmpty {
            for p in 0..<provinceCount where hops[p] == Int16.max && provIsPort[p] != 0 {
                if let seaHub = retreatHub(r, nationIdx: nationIdx, province: p) {
                    hops[p] = 2
                    origin[p] = Int32(seaHub)
                    viaSea[p] = 1
                    queue.append(Int32(p))
                }
            }
        }

        // 3. CSR 广度优先传播（最多延伸 5 跳：前 2 跳无条件越敌境延伸，3..5 跳需有友军驻守中转州维持粮道）
        var head = 0
        while head < queue.count {
            let cur = Int(queue[head])
            head += 1
            let curHops = hops[cur]
            if curHops >= 5 { continue }
            let nextHops = curHops + 1
            // 第 1–2 跳允许直接越入敌控接壤州；超过 2 跳的纵深走廊必须依赖当前中转州驻有己军或非交战通行方维系粮道
            if curHops >= 2 {
                let hasRelay = (friendlyOccupiedMask != nil && cur < friendlyOccupiedMask!.count && friendlyOccupiedMask![cur] != 0)
                    || (viaSea[cur] == 1 && curHops == 2)
                if !hasRelay { continue }
            }
            let lo = Int(adjOffsets[cur])
            let hi = Int(adjOffsets[cur + 1])
            let src = origin[cur]
            let seaFlag = viaSea[cur]
            for e in lo..<hi {
                let nb = Int(adjList[e])
                if nextHops < hops[nb] {
                    hops[nb] = nextHops
                    origin[nb] = src
                    viaSea[nb] = seaFlag
                    queue.append(Int32(nb))
                }
            }
        }

        let field = SupplyField(hops: hops, origin: origin, viaSea: viaSea)
        supplyFields[nationIdx] = SupplyEntry(relays: friendlyOccupiedMask, field: field)
        return field
    }

    /// O(deg) 快速判定指定州对某国是否陷入合围（所有邻州皆非通行区且当地无未封锁海路退路）。
    public func isProvinceEncircled(_ r: JS, nationIdx: Int, provIdx: Int) -> Bool {
        guard provIdx >= 0 && provIdx < provinceCount && nationIdx >= 0 && nationIdx < nationCount else { return false }
        let ctrl = Int(provController[provIdx])
        if ctrl >= 0 && hasAccess(nationIdx, ctrl) { return false }
        let lo = Int(adjOffsets[provIdx])
        let hi = Int(adjOffsets[provIdx + 1])
        for e in lo..<hi {
            let nb = Int(adjList[e])
            let nbCtrl = Int(provController[nb])
            if nbCtrl >= 0 && hasAccess(nationIdx, nbCtrl) { return false }
        }
        return retreatHub(r, nationIdx: nationIdx, province: provIdx) == nil
    }
}
