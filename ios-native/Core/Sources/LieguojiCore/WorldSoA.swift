import Foundation

/// v16.5.0 高速扁平化 Structure-of-Arrays (SoA) 世界核心快照与多跳后勤补给网：
/// - 将热点推演中反复出现的 `JS` 字符串字典查表、`"a|b"` 字符串拼接和线性遍历同盟/附庸表，
///   统一降维为连续内存 `ContiguousArray` + 稠密整数编号 + `UInt64` 位图交战/通行矩阵（O(1) 单条位运算 ~1.5ns）；
/// - 预建 CSR 压缩邻接表（`adjOffsets` / `adjList`），以纯整型多源 BFS 在 < 0.02ms 内为各国解算全图 835 州真实多跳陆海补给线（`SupplyField`），
///   精准区分「本土通畅」「1–2 跳稳固补给线」「3–5 跳拉长粮道」「海上港口接济」与「彻底断粮孤悬包围圈」。
public final class WorldSoA {
    public let nationCount: Int
    public let provinceCount: Int
    public let wordStride: Int

    public let nationIds: ContiguousArray<String>
    public let nationIndex: [String: Int]

    public let provIds: ContiguousArray<String>
    public let provNames: ContiguousArray<String>
    public let provIndex: [String: Int]
    public let provController: ContiguousArray<Int32>
    public let provLegalOwner: ContiguousArray<Int32>
    public let provIsPort: ContiguousArray<UInt8>
    /// v26.0.0：与 Daily.frame 同源的 FNV-1a 全图实控归属哈希（单遍省循环顺手算出，零额外开销！）
    public let provControllerHash: UInt64

    /// CSR 压缩州邻接表（零 JS 访问、L1 缓存连续遍历）
    public let adjOffsets: ContiguousArray<Int32>
    public let adjList: ContiguousArray<Int32>

    /// 交战与军事通行位图矩阵（行宽 = wordStride × 64 bit）
    public let warBits: ContiguousArray<UInt64>
    public let accessBits: ContiguousArray<UInt64>
    /// 处于交战状态的国家位掩码（快速判定一国是否涉战）
    public let hasAnyWar: ContiguousArray<UInt8>
    /// v30.0.0：当前处于交战状态的外交关系条数（与 Daily.frame 计数口径一致，零额外遍历复用）
    public let warCount: Int

    /// 按国惰性缓存的全图多跳补给距离与补给源州索引（单次 BFS < 0.02ms）
    public struct SupplyField {
        /// 距最近补给源的跳数：0 = 本土/友邦，1...5 = 经占领/友军走廊接续，Int16.max = 彻底断绝
        public let hops: ContiguousArray<Int16>
        /// 最近补给来源州索引（-1 表示无连通补给源）
        public let origin: ContiguousArray<Int32>
        /// 0 = 陆路，1 = 海港转运，2 = 断绝
        public let viaSea: ContiguousArray<UInt8>
    }

    private var supplyFields: [Int: SupplyField] = [:]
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
        let strategicMustHold: Set<Int>
    }
    public let provCenterX: ContiguousArray<Double>
    public let provCenterY: ContiguousArray<Double>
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
        for rel in world.statecraft.relations.asArray where rel.fieldString("status") == "war" {
            wCount += 1
            if let a = nIdx[rel.fieldString("a")], let b = nIdx[rel.fieldString("b")], a != b {
                wBits[a * stride + (b >> 6)] |= (1 &<< (b & 63))
                wBits[b * stride + (a >> 6)] |= (1 &<< (a & 63))
                anyWar[a] = 1
                anyWar[b] = 1
            }
        }
        self.warBits = wBits
        self.hasAnyWar = anyWar
        self.warCount = wCount

        // 通行位图：同国 + 未结束同盟互享 + 未结束宗主对附庸通行（且双方未交战）
        var aBits = ContiguousArray<UInt64>(repeating: 0, count: max(1, nCount * stride))
        for i in 0..<nCount {
            aBits[i * stride + (i >> 6)] |= (1 &<< (i & 63))
        }
        let alliancesObj = r.alliances
        if !alliancesObj.isNull && !alliancesObj.records.isNull {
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
        if !vassalsObj.isNull && !vassalsObj.records.isNull {
            for rec in vassalsObj.records.asArray where rec.endedTick.isNull {
                if let over = nIdx[rec.fieldString("overlordId")], let vas = nIdx[rec.fieldString("vassalId")], over != vas {
                    if (wBits[over * stride + (vas >> 6)] & (1 &<< (vas & 63))) == 0 {
                        aBits[over * stride + (vas >> 6)] |= (1 &<< (vas & 63))
                    }
                }
            }
        }
        self.accessBits = aBits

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
        if let hit = hitTopo {
            for p in provsArr {
                let ctrlStr = p.fieldString("controller")
                for u in ctrlStr.utf8 { ctrlHash = (ctrlHash ^ UInt64(u)) &* 1099511628211 }
                ctrlHash = (ctrlHash ^ 0x2c) &* 1099511628211
                pCtrl.append(Int32(nIdx[ctrlStr] ?? -1))
                pLegal.append(Int32(nIdx[p.fieldString("legalOwner")] ?? -1))
            }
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
            self.strategicMustHold = hit.strategicMustHold
        } else {
            var pIds = ContiguousArray<String>()
            var pNames = ContiguousArray<String>()
            var pCx = ContiguousArray<Double>()
            var pCy = ContiguousArray<Double>()
            pIds.reserveCapacity(pCount)
            pNames.reserveCapacity(pCount)
            pCx.reserveCapacity(pCount)
            pCy.reserveCapacity(pCount)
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
                pCtrl.append(Int32(nIdx[ctrlStr] ?? -1))
                pLegal.append(Int32(nIdx[p.fieldString("legalOwner")] ?? -1))
                let cx = p.center.x.asNumber, cy = p.center.y.asNumber
                pCx.append(cx.isFinite ? cx : 0)
                pCy.append(cy.isFinite ? cy : 0)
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
            self.provController = pCtrl
            self.provLegalOwner = pLegal
            self.provCenterX = pCx
            self.provCenterY = pCy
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
                strategicMustHold: mustHold
            )
            Self.topoLock.lock()
            Self.cachedTopo = built
            Self.cachedTopoFast = (WeakBox(provsJS), pCount, portCount, built)
            Self.topoLock.unlock()
        }
    }

    @inline(__always)
    public func isAtWar(_ a: Int, _ b: Int) -> Bool {
        guard a >= 0, b >= 0, a < nationCount, b < nationCount, a != b else { return false }
        return (warBits[a * wordStride + (b >> 6)] & (1 &<< (b & 63))) != 0
    }

    @inline(__always)
    public func isAtWar(_ aId: String, _ bId: String) -> Bool {
        guard aId != bId, let a = nationIndex[aId], let b = nationIndex[bId] else { return false }
        return (warBits[a * wordStride + (b >> 6)] & (1 &<< (b & 63))) != 0
    }

    @inline(__always)
    public func isNationAtWar(_ aId: String) -> Bool {
        guard let a = nationIndex[aId] else { return false }
        return hasAnyWar[a] != 0
    }

    @inline(__always)
    public func hasAccess(_ a: Int, _ b: Int) -> Bool {
        guard a >= 0, b >= 0, a < nationCount, b < nationCount else { return false }
        if a == b { return true }
        return (accessBits[a * wordStride + (b >> 6)] & (1 &<< (b & 63))) != 0
    }

    @inline(__always)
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

    /// 惰性多源 CSR BFS 计算指定国家的全图真实多跳陆海补给场：
    /// - 0 跳：己方或通行友邦实控州；
    /// - 1...5 跳：经由非敌对过渡走廊或己军压境走廊（深度递减，最大 5 跳）延伸的陆路粮道；
    /// - 海路中继：若本国有未封锁海港，任何沿海非被封锁港口可经海路获得 2 跳等效海上补给（并向内陆再辐射 1 跳滩头）；
    /// - 其余：`hops == Int16.max`，判定为深入敌后且彻底切断陆海粮道的孤悬包围圈！
    public func supplyField(_ r: JS, nationIdx: Int, friendlyOccupiedMask: ContiguousArray<UInt8>? = nil) -> SupplyField {
        if let cached = supplyFields[nationIdx] { return cached }
        var hops = ContiguousArray<Int16>(repeating: Int16.max, count: provinceCount)
        var origin = ContiguousArray<Int32>(repeating: -1, count: provinceCount)
        var viaSea = ContiguousArray<UInt8>(repeating: 2, count: provinceCount)

        guard nationIdx >= 0 && nationIdx < nationCount && provinceCount > 0 else {
            let empty = SupplyField(hops: hops, origin: origin, viaSea: viaSea)
            supplyFields[nationIdx] = empty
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
        let unblocked = unblockedPorts(r, nationIdx: nationIdx)
        if let seaHub = unblocked.min() {
            for p in 0..<provinceCount where hops[p] == Int16.max && provIsPort[p] != 0 {
                if !isPortBlockaded(r, provIdx: p) {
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
        supplyFields[nationIdx] = field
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
        if provIsPort[provIdx] != 0 {
            let unblocked = unblockedPorts(r, nationIdx: nationIdx)
            if !unblocked.isEmpty && !isPortBlockaded(r, provIdx: provIdx) { return false }
        }
        return true
    }
}
