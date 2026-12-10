import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 40：战役补给干线拓扑、粮仓转运节点与断粮破袭网络引擎（Operational Supply Convoy & Rail AI）。
///
/// 核心职责：
/// 在纯战术微操与宏观国家财政之间建立真正的「战役后勤网络层」，用图论最短补给树精确刻画大军补给动脉：
/// 1. **己方多源补给干线生成树与流量汇聚分析（Friendly Supply Backbone Tree）**：
///    - 从本国都城、所有未封锁良港与高产粮腹地出发，在己方实控 CSR 图上构建最短补给树；
///    - 反向回溯每个一线驻兵州对上游各转运州的「补给吞吐承载量（Supply Flow Load）」；
///    - 精准揪出承载 ≥ 25% 前线大军补给命脉的**单点补给咽喉枢纽（Critical Supply Trunk Nodes）**，
///      派驻卫戍部队或预备队重点护线，防止敌方一支轻骑断我全军粮道！
/// 2. **前线饥荒超载预警与主动分流（Frontline Starvation De-Stacking）**：
///    - 实时检测已出现低补给（`< 42%`）或超载拥堵（`friendlyTroops > localSupplyCap`）的前线州，
///      提前令最疲惫/缺粮部队后撤一跳至高粮转运站就食补给，彻底消除 AI 大军「站着饿死半数」的愚蠢表现；
/// 3. **敌方后勤动脉流量反演与精准截粮（Enemy Logistics Artery Interdiction）**：
///    - 对敌方前沿大军同样反向构建敌方补给骨干树，找出承载敌军最多补给流量的「敌方前沿兵站枢纽」；
///    - 一旦发现敌兵站枢纽守备薄弱且距我方高速骑兵/机步仅 1–2 跳，立即签发高优先级「直捣敌兵站断粮」奇袭军令！
public enum OperationalSupplyConvoyRailAI {

    // MARK: - 1. 战役后勤动脉网络强类型数据结构

    public struct SupplyHubNode: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let provinceName: String
        public let isFriendly: Bool
        /// 经由此节点转发至下游前线军团的累计承载兵力。
        public let downstreamTroopLoad: Double
        /// 经由此节点供养的下游前线州数量。
        public let downstreamFrontCount: Int
        /// 该节点一旦失守是否会造成大规模断供（单点脆弱性 0.0–1.0）。
        public let bottleneckFragility: Double
        /// 当前驻兵与补给承压比（> 1.0 表示本州已超载）。
        public let congestionRatio: Double
        public let isUnderDirectThreat: Bool
    }

    public struct StarvingArmyAlert: Equatable, Sendable {
        public let armyId: String
        public let currentProvinceIdx: Int
        public let supplies: Double
        public let nearestDepotProvinceIdx: Int
        public let distanceHops: Int
    }

    public struct SupplyNetworkReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        /// 己方最关键的前 5 处补给动脉咽喉枢纽。
        public let criticalFriendlyHubs: [SupplyHubNode]
        /// 识别出的敌方最肥沃/最致命的补给兵站奇袭目标（前 5 处）。
        public let vulnerableEnemyDepots: [SupplyHubNode]
        /// 面临断粮风险需紧急轮换就食的己方军团警报。
        public let starvingAlerts: [StarvingArmyAlert]
        /// 全军整体后勤健康评分（0.0–1.0）。
        public let networkHealthScore: Double
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 补给动脉图论建模与后勤护线/破袭总入口

    public static func analyzeAndDirect(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> SupplyNetworkReport {
        let pCount = ctx.provinces.count
        guard pCount > 0, !ctx.myArmies.isEmpty else {
            return SupplyNetworkReport(
                nationId: ctx.nationId,
                day: ctx.day,
                criticalFriendlyHubs: [],
                vulnerableEnemyDepots: [],
                starvingAlerts: [],
                networkHealthScore: 1.0,
                directives: []
            )
        }

        let allySet = Set(ctx.alliedNationIndices)
        let enemySet = Set(ctx.enemyNationIndices)

        // 1. 构建己方补给干线树（从都城、未封锁海港、高粮大城多源 BFS 出发）
        var friendlyAllowed = ContiguousArray<UInt8>(repeating: 0, count: pCount)
        var friendlySources = [Int]()
        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            if p.controllerIdx == ctx.nationIdx || allySet.contains(p.controllerIdx) {
                friendlyAllowed[pi] = 1
                if p.isCapital || (p.isPort && !p.isBlockaded) || p.grain >= 6500.0 {
                    friendlySources.append(pi)
                }
            }
        }
        if friendlySources.isEmpty, let cap = ctx.capitalProvinceIdx {
            friendlySources.append(cap)
        }

        let friendlyTree = buildSupplySpanningTree(
            sources: friendlySources,
            allowedMask: friendlyAllowed,
            pCount: pCount,
            soa: soa
        )

        // 沿补给树反向累加每个上游节点的「前线兵力补给承载量」
        var friendlyLoad = [Double](repeating: 0.0, count: pCount)
        var friendlyDownstreamProvs = [Int](repeating: 0, count: pCount)
        for pi in 0..<pCount where ctx.provinces[pi].friendlyTroops > 100.0 && friendlyTree.dist[pi] < Int.max {
            let troopsHere = ctx.provinces[pi].friendlyTroops
            var cur = pi
            var guardSteps = 0
            while cur >= 0 && cur < pCount && guardSteps < 24 {
                friendlyLoad[cur] += troopsHere
                if cur != pi { friendlyDownstreamProvs[cur] += 1 }
                let par = friendlyTree.parent[cur]
                if par == cur || par < 0 { break }
                cur = par
                guardSteps += 1
            }
        }

        // 识别最关键的己方补给干线咽喉枢纽（承载高 + 接近战线或属于割点）
        var friendlyHubs = [SupplyHubNode]()
        let totalTroopsSafe = max(1000.0, ctx.myTotalTroops)
        for pi in 0..<pCount where friendlyAllowed[pi] != 0 && friendlyLoad[pi] >= totalTroopsSafe * 0.14 {
            let p = ctx.provinces[pi]
            guard p.controllerIdx == ctx.nationIdx else { continue }
            let isArtic = topology.friendlyArticulationProvinces.contains(pi)
            let loadFrac = MilitaryV2.clamp(friendlyLoad[pi] / totalTroopsSafe, 0.0, 1.0)
            let threat = fields.threat[pi]
            let fragility = MilitaryV2.clamp(
                loadFrac * 0.55 + (isArtic ? 0.30 : 0.0) + threat * 0.25 + (friendlyDownstreamProvs[pi] >= 2 ? 0.12 : 0.0),
                0.0,
                1.0
            )
            let localCap = max(4500.0, 28_000.0 * p.terrain.supplyThroughput * (0.65 + min(0.85, p.grain / 8000.0)))
            let congestion = p.friendlyTroops / localCap
            let directThreat = threat >= 0.32 || p.enemyTroops > 0.0 || p.isUnderSiege || topology.frontNodes[pi] != nil

            if fragility >= 0.35 || directThreat || congestion >= 1.05 {
                friendlyHubs.append(SupplyHubNode(
                    provinceIdx: pi,
                    provinceId: p.id,
                    provinceName: p.name,
                    isFriendly: true,
                    downstreamTroopLoad: friendlyLoad[pi],
                    downstreamFrontCount: friendlyDownstreamProvs[pi],
                    bottleneckFragility: fragility,
                    congestionRatio: congestion,
                    isUnderDirectThreat: directThreat
                ))
            }
        }
        friendlyHubs.sort { a, b in
            let sa = a.bottleneckFragility * 100.0 + (a.isUnderDirectThreat ? 25.0 : 0.0)
            let sb = b.bottleneckFragility * 100.0 + (b.isUnderDirectThreat ? 25.0 : 0.0)
            if abs(sa - sb) > 1e-3 { return sa > sb }
            return a.provinceIdx < b.provinceIdx
        }
        let topFriendlyHubs = Array(friendlyHubs.prefix(5))

        // 2. 反演敌方补给骨干树，找出最脆弱的高流量敌军前沿兵站枢纽！
        var enemyAllowed = ContiguousArray<UInt8>(repeating: 0, count: pCount)
        var enemySources = [Int]()
        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            if enemySet.contains(p.controllerIdx) {
                enemyAllowed[pi] = 1
                if p.isCapital || (p.isPort && !p.isBlockaded) || p.grain >= 7000.0 {
                    enemySources.append(pi)
                }
            }
        }
        var enemyDepots = [SupplyHubNode]()
        if !enemySources.isEmpty {
            let enemyTree = buildSupplySpanningTree(
                sources: enemySources,
                allowedMask: enemyAllowed,
                pCount: pCount,
                soa: soa
            )
            var enemyLoad = [Double](repeating: 0.0, count: pCount)
            var enemyDownCnt = [Int](repeating: 0, count: pCount)
            for pi in 0..<pCount where enemyAllowed[pi] != 0 {
                let cell = intel.cellsByProvince[pi]
                let et = max(ctx.provinces[pi].enemyTroops, cell?.estimatedEnemyTroops ?? 0.0)
                guard et > 200.0 && enemyTree.dist[pi] < Int.max else { continue }
                var cur = pi
                var guardSteps = 0
                while cur >= 0 && cur < pCount && guardSteps < 24 {
                    enemyLoad[cur] += et
                    if cur != pi { enemyDownCnt[cur] += 1 }
                    let par = enemyTree.parent[cur]
                    if par == cur || par < 0 { break }
                    cur = par
                    guardSteps += 1
                }
            }

            let foeTotalSafe = max(1000.0, ctx.enemyTotalTroops)
            for pi in 0..<pCount where enemyAllowed[pi] != 0 && enemyLoad[pi] >= foeTotalSafe * 0.12 {
                let p = ctx.provinces[pi]
                let cell = intel.cellsByProvince[pi]
                // 优先瞄准距离我方战线 1–2 跳内、守军不强却供养大批敌军的兵站枢纽
                let frontHops = cell?.distanceFromFront ?? 9
                guard frontHops <= 2 else { continue }
                let localDef = max(p.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0) + p.garrisonTroops
                let loadFrac = MilitaryV2.clamp(enemyLoad[pi] / foeTotalSafe, 0.0, 1.0)
                let isArtic = topology.enemyArticulationProvinces.contains(pi)
                let vuln = MilitaryV2.clamp(
                    loadFrac * 0.50 + (isArtic ? 0.35 : 0.0) + (localDef < 2400.0 ? 0.25 : 0.0) - p.defenseLevel * 0.05,
                    0.05,
                    1.0
                )
                enemyDepots.append(SupplyHubNode(
                    provinceIdx: pi,
                    provinceId: p.id,
                    provinceName: p.name,
                    isFriendly: false,
                    downstreamTroopLoad: enemyLoad[pi],
                    downstreamFrontCount: enemyDownCnt[pi],
                    bottleneckFragility: vuln,
                    congestionRatio: localDef / 6000.0,
                    isUnderDirectThreat: frontHops <= 1
                ))
            }
            enemyDepots.sort { a, b in
                if abs(a.bottleneckFragility - b.bottleneckFragility) > 1e-3 { return a.bottleneckFragility > b.bottleneckFragility }
                return a.provinceIdx < b.provinceIdx
            }
        }
        let topEnemyDepots = Array(enemyDepots.prefix(5))

        // 3. 签发三大类后勤网络战术军令：
        //    (A) 饥荒危军就近退往粮仓转运站补给
        //    (B) 护卫面临直接威胁的己方单点补给干线咽喉
        //    (C) 派遣高速游骑直捣敌方高流量前沿兵站
        var directives = [MilitaryV2.TacticalDirective]()
        var starvingAlerts = [StarvingArmyAlert]()
        var usedArmies = Set<String>()

        // (A) 检测低补给军团并指派最近的高粮安全转运站
        var totalSupplySum = 0.0
        for a in ctx.myArmies {
            totalSupplySum += a.supplies
            guard !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0 && a.provinceIdx < pCount else { continue }
            if a.supplies < 38.0 {
                if let depot = findNearestSafeSupplyDepot(from: a.provinceIdx, ctx: ctx, fields: fields, soa: soa) {
                    starvingAlerts.append(StarvingArmyAlert(
                        armyId: a.id,
                        currentProvinceIdx: a.provinceIdx,
                        supplies: a.supplies,
                        nearestDepotProvinceIdx: depot.idx,
                        distanceHops: depot.hops
                    ))
                    if a.supplies < 28.0 && depot.idx != a.provinceIdx {
                        usedArmies.insert(a.id)
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: depot.idx,
                            role: .recoveryRotation,
                            priority: 81.5,
                            isRetreat: true,
                            formationHint: "standard",
                            fieldOrderHint: "normal",
                            sourceModule: "OperationalSupplyConvoyRailAI",
                            rationale: "粮道急警：补给跌破 \(Int(a.supplies))%，暂退至粮站\(ctx.provinces[depot.idx].name)就食休整防溃散"
                        ))
                    }
                }
            }
        }

        // (B) 护卫最致命的己方受威胁补给干线节点
        if let topHub = topFriendlyHubs.first(where: { $0.isUnderDirectThreat && $0.bottleneckFragility >= 0.45 && ctx.provinces[$0.provinceIdx].friendlyTroops < 1500.0 }) {
            let hx = ctx.provinces[topHub.provinceIdx].x
            let hy = ctx.provinces[topHub.provinceIdx].y
            if let escort = ctx.myArmies.filter({ a in
                !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating
                    && a.troops >= 900.0 && a.provinceIdx != topHub.provinceIdx
            }).min(by: { a, b in
                let da = hypot(a.x - hx, a.y - hy)
                let db = hypot(b.x - hx, b.y - hy)
                return abs(da - db) > 1e-3 ? da < db : Collate.less(a.id, b.id)
            }), hypot(escort.x - hx, escort.y - hy) <= 150.0 {
                usedArmies.insert(escort.id)
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: escort.id,
                    targetProvinceIdx: topHub.provinceIdx,
                    role: .consolidationGuard,
                    priority: 74.5,
                    isRetreat: false,
                    formationHint: "phalanx",
                    fieldOrderHint: "entrench",
                    sourceModule: "OperationalSupplyConvoyRailAI",
                    rationale: "护线稳粮：重兵扼守全军补给总枢纽\(topHub.provinceName)（承载前线 \(Int(topHub.downstreamTroopLoad)) 兵力）"
                ))
            }
        }

        // (C) 对敌方最脆弱的高流量兵站枢纽发动高速奇袭断粮
        if let enemyDepot = topEnemyDepots.first(where: { $0.isUnderDirectThreat && $0.bottleneckFragility >= 0.46 }) {
            let ep = ctx.provinces[enemyDepot.provinceIdx]
            let localDef = ep.enemyTroops + ep.garrisonTroops
            let dx = ep.x, dy = ep.y
            if let raider = ctx.myArmies.filter({ a in
                !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating
                    && (a.tacticalClass == .fastMobile || a.speed >= 1.10)
                    && a.troops >= max(1100.0, localDef * 1.24)
                    && a.supplies >= 55.0
            }).min(by: { a, b in
                let da = hypot(a.x - dx, a.y - dy)
                let db = hypot(b.x - dx, b.y - dy)
                return abs(da - db) > 1e-3 ? da < db : Collate.less(a.id, b.id)
            }), hypot(raider.x - dx, raider.y - dy) <= 165.0 {
                usedArmies.insert(raider.id)
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: raider.id,
                    targetProvinceIdx: enemyDepot.provinceIdx,
                    role: .logisticsRaider,
                    priority: 72.0,
                    isRetreat: false,
                    formationHint: "skirmish",
                    fieldOrderHint: "forcedMarch",
                    sourceModule: "OperationalSupplyConvoyRailAI",
                    rationale: "绝敌粮道：高速奇袭敌前沿补给枢纽\(ep.name)（牵动敌 \(Int(enemyDepot.downstreamTroopLoad)) 兵力命脉）"
                ))
            }
        }

        let avgArmySupply = totalSupplySum / max(1.0, Double(ctx.myArmies.count))
        let starvePenalty = Double(starvingAlerts.count) / max(1.0, Double(ctx.myArmies.count)) * 0.45
        let hubThreatPenalty = topFriendlyHubs.filter(\.isUnderDirectThreat).count >= 2 ? 0.14 : 0.0
        let health = MilitaryV2.clamp((avgArmySupply / 100.0) * 0.85 + 0.15 - starvePenalty - hubThreatPenalty, 0.05, 1.0)

        if r.regimes.supplyNetV2.isNull { r.regimes.supplyNetV2 = .object() }
        let rec = JS.object()
        rec.healthPct = JS(Int((health * 100.0).rounded()))
        rec.starvingCount = JS(starvingAlerts.count)
        rec.criticalHubCount = JS(topFriendlyHubs.count)
        r.regimes.supplyNetV2[ctx.nationId] = rec

        return SupplyNetworkReport(
            nationId: ctx.nationId,
            day: ctx.day,
            criticalFriendlyHubs: topFriendlyHubs,
            vulnerableEnemyDepots: topEnemyDepots,
            starvingAlerts: starvingAlerts,
            networkHealthScore: health,
            directives: directives
        )
    }

    // MARK: - 3. 多源补给生成树与最近安全粮站求解器

    private struct SupplyTree {
        let dist: [Int]
        let parent: [Int]
    }

    private static func buildSupplySpanningTree(
        sources: [Int],
        allowedMask: ContiguousArray<UInt8>,
        pCount: Int,
        soa: WorldSoA
    ) -> SupplyTree {
        var dist = [Int](repeating: Int.max, count: pCount)
        var parent = [Int](repeating: -1, count: pCount)
        var queue = [Int]()
        queue.reserveCapacity(pCount / 2)

        for src in sources.sorted() where src >= 0 && src < pCount && allowedMask[src] != 0 {
            if dist[src] == Int.max {
                dist[src] = 0
                parent[src] = src
                queue.append(src)
            }
        }

        var head = 0
        while head < queue.count {
            let u = queue[head]; head += 1
            let nextD = dist[u] + 1
            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let v = Int(soa.adjList[edge])
                guard v >= 0 && v < pCount && allowedMask[v] != 0 else { continue }
                if nextD < dist[v] {
                    dist[v] = nextD
                    parent[v] = u
                    queue.append(v)
                }
            }
        }
        return SupplyTree(dist: dist, parent: parent)
    }

    private static func findNearestSafeSupplyDepot(
        from startIdx: Int,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> (idx: Int, hops: Int)? {
        let allySet = Set(ctx.alliedNationIndices)
        var visited = Set<Int>([startIdx])
        var queue: [(Int, Int)] = [(startIdx, 0)]
        var head = 0
        var best: (idx: Int, hops: Int, score: Double)? = nil

        while head < queue.count {
            let (u, d) = queue[head]; head += 1
            if d > 0 {
                let p = ctx.provinces[u]
                if p.enemyTroops <= 0.0 && !p.isUnderSiege {
                    let sc = (p.grain / 120.0) + (p.isPort && !p.isBlockaded ? 35.0 : 0.0)
                        + (p.isCapital ? 40.0 : 0.0) + fields.supplySecurity[u] * 38.0
                        - fields.threat[u] * 30.0 - Double(d) * 14.0
                    if best == nil || sc > best!.score + 1e-4 {
                        best = (u, d, sc)
                    }
                }
            }
            if d >= 3 { continue }
            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                let ctrl = ctx.provinces[nb].controllerIdx
                if (ctrl == ctx.nationIdx || allySet.contains(ctrl)) && visited.insert(nb).inserted {
                    queue.append((nb, d + 1))
                }
            }
        }
        return best.map { ($0.idx, $0.hops) }
    }
}
