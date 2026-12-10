import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 6：钳形合围、饺子圈肃清与被围突围接应引擎（Encirclement & Breakout AI）。
///
/// 核心职责：
/// 1. **敌突出部颈部图论搜索（Salient Neck Detection）**：在敌方前沿子图上查找连通 1–6 州、驻有重兵但退回敌本土的咽喉仅宽 1–2 州的突出部；
/// 2. **双钳封口与正面牵制协同（Pincer Sealing）**：调动高速机动/重装集群直扑突出部颈部两钳，同时令正面步阵钉死敌突出部尖端，防止敌军提前溜走；
/// 3. **已成型包围圈有序肃清（Cauldron Liquidation）**：识别彻底断供孤立的敌军口袋，先保封口不泄，再从最薄弱一角向心压缩全歼；
/// 4. **己方濒危突出部预警与双向突围（Breakout & Relief Corridor）**：当己方军团深陷三面受敌或补给颈部告急时，
///    自动规划「内军突围方向 + 外军打通退路接应点」双向同步突围，杜绝主力成建制被包饺子白给！
public enum EncirclementBreakoutAI {

    // MARK: - 1. 合围与突围强类型结构

    /// 识别到的敌方突出部 / 待封口口袋机会。
    public struct PocketOpportunity: Equatable, Sendable {
        public let pocketId: String
        /// 口袋内部包含的敌方州索引（1–6 州）。
        public let interiorProvinces: [Int]
        /// 连接敌方本土的咽喉颈部州（1–2 州，夺取即可彻底切断补给封口！）。
        public let neckProvinces: [Int]
        /// 我方适合钉死突出部尖端的正面接触州。
        public let fixingFrontProvinces: [Int]
        /// 口袋内敌军总估算兵力。
        public let trappedEnemyTroops: Double
        /// 封口颈部当前敌方守备+野战总兵力（越薄弱越容易一口吞！）。
        public let neckDefenseTroops: Double
        /// 是否已经彻底封口（敌军已与敌本土/未封锁港口完全断联）。
        public let isAlreadySealed: Bool
        /// 综合战略收益评分（越高越值得投入主力钳臂）。
        public let strategicValueScore: Double
    }

    /// 己方濒临被合围军团的突围与外部接应计划。
    public struct FriendlyBreakoutPlan: Equatable, Sendable {
        public let trappedArmyIds: [String]
        public let trappedProvinceIdx: Int
        /// 突围首步目标州（优先选友方退路，若已完全合围则打最薄弱封锁敌州）。
        public let breakoutStepIdx: Int
        /// 外部接应主力应攻打或巩固的接应点。
        public let reliefReceptionIdx: Int
        /// 危机紧迫度（0–100）。
        public let urgency: Double
        /// 是否已经彻底断供（急需立即强行突围）。
        public let isFullyCutoff: Bool
    }

    /// 本模块当日输出的完整合围与突围方案。
    public struct EncirclementReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let pocketOpportunities: [PocketOpportunity]
        public let breakoutPlans: [FriendlyBreakoutPlan]
        public let directives: [MilitaryV2.TacticalDirective]
        /// 供 `BattleSpectacleExplainAI` 渲染地图合围圈与突围箭头的焦点州。
        public let activeCauldronCenters: [Int]
        public let activePinchTargetProvinces: [Int]
    }

    // MARK: - 2. 综合合围与突围解算入口

    /// 单次调用完成「己方濒危突出部预警突围 → 敌已封口袋肃清 → 敌突出部钳形封口」全链路规划。
    public static func evaluate(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> EncirclementReport {
        var directives = [MilitaryV2.TacticalDirective]()
        var assignedArmies = Set<String>()

        // 第一优先级：拯救己方濒临被合围/已断供的主力军团（保命优先于贪吃！）
        let breakouts = detectFriendlyBreakouts(ctx: ctx, topology: topology, fields: fields, soa: soa)
        for plan in breakouts {
            for aid in plan.trappedArmyIds {
                guard !assignedArmies.contains(aid) else { continue }
                assignedArmies.insert(aid)
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: aid,
                    targetProvinceIdx: plan.breakoutStepIdx,
                    role: .recoveryRotation,
                    priority: plan.isFullyCutoff ? 97.0 : 91.0,
                    isRetreat: !ctx.enemyNationIndices.contains(ctx.provinces[plan.breakoutStepIdx].controllerIdx),
                    formationHint: plan.isFullyCutoff ? "wedge" : "skirmish",
                    fieldOrderHint: "forcedMarch",
                    sourceModule: "EncirclementBreakoutAI",
                    rationale: plan.isFullyCutoff ? "已被合围断供，集中锋矢强行向薄弱环突围" : "突出部退路收紧，趁封口未合抢先有序撤出"
                ))
            }
            // 从包围圈外就近抽调 1 支健康主力打通接应通道
            if let rescuer = pickBestExternalRescuer(
                for: plan,
                excluding: assignedArmies,
                ctx: ctx
            ) {
                assignedArmies.insert(rescuer.id)
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: rescuer.id,
                    targetProvinceIdx: plan.reliefReceptionIdx,
                    role: .reliefColumn,
                    priority: 92.0,
                    isRetreat: false,
                    formationHint: "wedge",
                    fieldOrderHint: "forcedMarch",
                    sourceModule: "EncirclementBreakoutAI",
                    rationale: "外围接应部队强攻封锁颈部，打通友军突围走廊"
                ))
            }
        }

        // 第二优先级：扫描并评估敌方突出部与已封口袋
        let pockets = detectEnemyPockets(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)

        var cauldronCenters = [Int]()
        var pinchTargets = [Int]()

        // 仅在国家具备基本作战余力（兵力比 ≥ 0.78）或存在已封口残敌口袋时，分配钳形合围部队
        for pocket in pockets.prefix(3) {
            if pocket.isAlreadySealed {
                cauldronCenters.append(contentsOf: pocket.interiorProvinces.prefix(2))
                issuePocketLiquidationOrders(
                    pocket: pocket,
                    ctx: ctx,
                    assignedArmies: &assignedArmies,
                    directives: &directives
                )
            } else if ctx.powerRatio >= 0.80 || pocket.strategicValueScore >= 85.0 {
                pinchTargets.append(contentsOf: pocket.neckProvinces)
                issuePincerSealingOrders(
                    pocket: pocket,
                    ctx: ctx,
                    intel: intel,
                    fields: fields,
                    assignedArmies: &assignedArmies,
                    directives: &directives
                )
            }
        }

        return EncirclementReport(
            nationId: ctx.nationId,
            day: ctx.day,
            pocketOpportunities: pockets,
            breakoutPlans: breakouts,
            directives: directives,
            activeCauldronCenters: Array(Set(cauldronCenters)).sorted(),
            activePinchTargetProvinces: Array(Set(pinchTargets)).sorted()
        )
    }

    // MARK: - 3. 敌方突出部与包围圈图论探测算法

    public static func detectEnemyPockets(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> [PocketOpportunity] {
        let pCount = ctx.provinces.count
        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)

        // 1. 先标记所有能连通到敌方都城或未封锁敌港的敌州（确定哪些敌军已被彻底孤立封口）
        let enemySupplied = computeEnemyHomelandConnectivity(ctx: ctx, enemySet: enemySet, soa: soa)

        // 2. 收集所有已彻底孤立且有敌军驻守的「已成饺子圈」连通分量
        var visitedSealed = Set<Int>()
        var opportunities = [PocketOpportunity]()

        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            guard enemySet.contains(p.controllerIdx), !enemySupplied[pi], !visitedSealed.contains(pi) else { continue }
            var comp = [Int]()
            var q = [pi]
            visitedSealed.insert(pi)
            var head = 0
            while head < q.count {
                let u = q[head]; head += 1
                comp.append(u)
                let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
                for edge in s..<e {
                    let v = Int(soa.adjList[edge])
                    if v >= 0 && v < pCount && enemySet.contains(ctx.provinces[v].controllerIdx) && !enemySupplied[v] && !visitedSealed.contains(v) {
                        visitedSealed.insert(v)
                        q.append(v)
                    }
                }
            }
            let trapped = comp.reduce(0.0) { $0 + (intel.cellsByProvince[$1]?.estimatedEnemyTroops ?? ctx.provinces[$1].enemyTroops) + ctx.provinces[$1].garrisonTroops * 0.4 }
            guard comp.count <= 8 && (trapped >= 400.0 || comp.contains { ctx.provinces[$0].isCapital }) else { continue }
            let value = 85.0 + min(80.0, trapped / 120.0) + (comp.contains { ctx.provinces[$0].isCapital } ? 45.0 : 0.0)
            opportunities.append(PocketOpportunity(
                pocketId: "sealed_\(comp.sorted().first ?? pi)",
                interiorProvinces: comp.sorted(),
                neckProvinces: [],
                fixingFrontProvinces: findAdjacentFriendly(of: comp, ctx: ctx, allySet: allySet, soa: soa),
                trappedEnemyTroops: trapped,
                neckDefenseTroops: 0.0,
                isAlreadySealed: true,
                strategicValueScore: value
            ))
        }

        // 3. 探测「尚未封口但颈部狭窄（1–2 州）的敌方重兵突出部」
        //    思路：从每个高 pocketVulnerability 的敌前沿州或敌割点出发，尝试向内扩 1–3 州形成候选袋体，
        //    检查袋体外接敌方本土的边界（Neck）宽度是否为 1 或 2！
        var seenPocketSig = Set<String>()
        let seedCandidates = topology.frontNodes.values
            .filter { !$0.isFriendly && ($0.pocketVulnerability >= 0.48 || topology.enemyArticulationProvinces.contains($0.provinceIdx)) }
            .sorted { a, b in
                let sa = a.pocketVulnerability + (topology.enemyArticulationProvinces.contains(a.provinceIdx) ? 0.35 : 0.0)
                let sb = b.pocketVulnerability + (topology.enemyArticulationProvinces.contains(b.provinceIdx) ? 0.35 : 0.0)
                return abs(sa - sb) > 1e-4 ? sa > sb : a.provinceIdx < b.provinceIdx
            }

        for seedNode in seedCandidates.prefix(16) {
            let seed = seedNode.provinceIdx
            guard enemySupplied[seed] else { continue }

            // 构造 1–4 州紧凑突出部袋体（按高暴露度向邻近敌州扩展）
            var interior = Set<Int>([seed])
            let s0 = Int(soa.adjOffsets[seed]), e0 = Int(soa.adjOffsets[seed + 1])
            for edge in s0..<e0 where interior.count < 4 {
                let nb = Int(soa.adjList[edge])
                guard nb >= 0 && nb < pCount, enemySet.contains(ctx.provinces[nb].controllerIdx), enemySupplied[nb] else { continue }
                if let fn = topology.frontNodes[nb], !fn.isFriendly, fn.pocketVulnerability >= 0.50 {
                    interior.insert(nb)
                }
            }

            // 查找袋体外部直接相连的敌方咽喉州（Neck）
            var neckSet = Set<Int>()
            for u in interior {
                let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
                for edge in s..<e {
                    let v = Int(soa.adjList[edge])
                    if v >= 0 && v < pCount && enemySet.contains(ctx.provinces[v].controllerIdx) && !interior.contains(v) {
                        neckSet.insert(v)
                    }
                }
            }
            // 仅当颈部极窄（1–2 州）且至少有一个颈部州紧邻我方控制区（可被直接钳击）时成立！
            guard neckSet.count >= 1 && neckSet.count <= 2 else { continue }
            let reachableNecks = neckSet.filter { nk in
                let s = Int(soa.adjOffsets[nk]), e = Int(soa.adjOffsets[nk + 1])
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    if nb >= 0 && nb < pCount {
                        let c = ctx.provinces[nb].controllerIdx
                        if c == ctx.nationIdx || allySet.contains(c) { return true }
                    }
                }
                return false
            }
            guard !reachableNecks.isEmpty else { continue }

            let sortedInt = interior.sorted()
            let sortedNeck = neckSet.sorted()
            let sig = "\(sortedInt.map(String.init).joined(separator: ","))|\(sortedNeck.map(String.init).joined(separator: ","))"
            guard !seenPocketSig.contains(sig) else { continue }
            seenPocketSig.insert(sig)

            let trapped = sortedInt.reduce(0.0) { $0 + (intel.cellsByProvince[$1]?.estimatedEnemyTroops ?? ctx.provinces[$1].enemyTroops) }
            guard trapped >= 1_100.0 || sortedInt.contains(where: { ctx.provinces[$0].isCapital }) else { continue }

            let neckDef = sortedNeck.reduce(0.0) { sum, nk in
                let p = ctx.provinces[nk]
                let est = intel.cellsByProvince[nk]?.estimatedEnemyTroops ?? p.enemyTroops
                return sum + est + p.garrisonTroops * (p.isConsolidating ? 0.65 : 1.0)
            }
            let neckAvgFort = sortedNeck.reduce(0.0) { $0 + ctx.provinces[$1].defenseLevel } / Double(sortedNeck.count)
            // 只有当「袋内肥肉显著大于颈部硬骨头」或「单割点一剑封喉」时才具备高合围性价比
            let payoffRatio = trapped / max(600.0, neckDef)
            let score = 45.0
                + min(65.0, payoffRatio * 28.0)
                + (sortedNeck.count == 1 ? 24.0 : 8.0)
                + (sortedNeck.contains { topology.enemyArticulationProvinces.contains($0) } ? 22.0 : 0.0)
                - max(0.0, neckAvgFort - 2.0) * 10.0
                * ctx.eraProfile.encirclementAffinity

            if score >= 52.0 {
                opportunities.append(PocketOpportunity(
                    pocketId: "salient_\(sortedInt[0])",
                    interiorProvinces: sortedInt,
                    neckProvinces: sortedNeck,
                    fixingFrontProvinces: findAdjacentFriendly(of: sortedInt, ctx: ctx, allySet: allySet, soa: soa),
                    trappedEnemyTroops: trapped,
                    neckDefenseTroops: neckDef,
                    isAlreadySealed: false,
                    strategicValueScore: score
                ))
            }
        }

        opportunities.sort { a, b in
            if a.isAlreadySealed != b.isAlreadySealed { return a.isAlreadySealed }
            if abs(a.strategicValueScore - b.strategicValueScore) > 1e-4 { return a.strategicValueScore > b.strategicValueScore }
            return a.pocketId < b.pocketId
        }
        return opportunities
    }

    // MARK: - 4. 己方被围预警与双向突围通道求解

    public static func detectFriendlyBreakouts(
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> [FriendlyBreakoutPlan] {
        let pCount = ctx.provinces.count
        let allySet = Set(ctx.alliedNationIndices)
        var byProv = [Int: [MilitaryV2.ArmySnap]]()
        for a in ctx.myArmies where !a.isManual && !a.isEmbarked && a.provinceIdx >= 0 {
            byProv[a.provinceIdx, default: []].append(a)
        }

        var plans = [FriendlyBreakoutPlan]()
        for pi in byProv.keys.sorted() {
            let armies = byProv[pi] ?? []
            guard !armies.isEmpty else { continue }
            let p = ctx.provinces[pi]
            // 都城保卫战不轻易弃城突围（除非全军残血且断粮绝境）
            if p.isCapital && armies.allSatisfy({ $0.supplies > 18.0 && $0.healthRatio > 0.30 }) {
                continue
            }

            let fNode = topology.frontNodes[pi]
            let isCutoff = p.supplyHops >= Int(Int16.max) - 1
            let isStrainedDeepSalient = (p.supplyHops >= 4 && (fNode?.salientExposure ?? 0.0) >= 0.62)
            let isSurrounded = (fNode?.hostileNeighborCount ?? 0) >= 3 && (fNode?.friendlyNeighborCount ?? 1) <= 1 && fields.threat[pi] >= 55.0

            // 检查唯一己方退路邻州是否正遭敌军重兵猛攻/围城（提前 1 步预警逃生！）
            var exitThreatened = false
            var friendlyExits = [Int]()
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                guard nb >= 0 && nb < pCount else { continue }
                let c = ctx.provinces[nb].controllerIdx
                if c == ctx.nationIdx || allySet.contains(c) {
                    friendlyExits.append(nb)
                    if ctx.provinces[nb].isUnderSiege || fields.threat[nb] >= 62.0 {
                        exitThreatened = true
                    }
                }
            }
            let neckClosing = (friendlyExits.count == 1 && exitThreatened && fields.threat[pi] >= 42.0)

            guard isCutoff || isStrainedDeepSalient || isSurrounded || neckClosing else { continue }

            // 计算突围第一步目标州与外围接应点
            let breakoutStep: Int
            let receptionPoint: Int
            if !friendlyExits.isEmpty && !isCutoff {
                // 趁口子还没彻底封死，抢先撤向补给最安全的友方出口！
                let bestExit = friendlyExits.max { a, b in
                    let sa = fields.supplySecurity[a] - fields.threat[a] * 0.65
                    let sb = fields.supplySecurity[b] - fields.threat[b] * 0.65
                    return abs(sa - sb) > 1e-4 ? sa < sb : a > b
                } ?? friendlyExits[0]
                breakoutStep = bestExit
                receptionPoint = bestExit
            } else {
                // 已被完全合围：寻找最薄弱且紧邻我方主力线的敌封锁州作为「强行突围突破口」！
                var bestBreach = -1
                var bestBreachScore = -1e9
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    guard nb >= 0 && nb < pCount else { continue }
                    let pnb = ctx.provinces[nb]
                    // 优先向靠近己方控制区或己方都城的薄弱封锁州突围
                    let s2 = Int(soa.adjOffsets[nb]), e2 = Int(soa.adjOffsets[nb + 1])
                    var touchesSafeFriendly = false
                    for edge2 in s2..<e2 {
                        let nb2 = Int(soa.adjList[edge2])
                        if nb2 >= 0 && nb2 < pCount && nb2 != pi {
                            let c2 = ctx.provinces[nb2].controllerIdx
                            if (c2 == ctx.nationIdx || allySet.contains(c2)) && ctx.provinces[nb2].supplyHops <= 2 {
                                touchesSafeFriendly = true
                                break
                            }
                        }
                    }
                    let defCost = pnb.enemyTroops + pnb.garrisonTroops * 0.75 + pnb.defenseLevel * 450.0
                    var sc = (touchesSafeFriendly ? 85.0 : 10.0) - min(80.0, defCost / 140.0)
                    if let capIdx = ctx.capitalProvinceIdx {
                        let dCap = jsHypot(pnb.x - ctx.provinces[capIdx].x, pnb.y - ctx.provinces[capIdx].y)
                        sc -= min(30.0, dCap * 0.08)
                    }
                    if sc > bestBreachScore + 1e-4 || (abs(sc - bestBreachScore) <= 1e-4 && (bestBreach == -1 || nb < bestBreach)) {
                        bestBreachScore = sc
                        bestBreach = nb
                    }
                }
                guard bestBreach >= 0 else { continue }
                breakoutStep = bestBreach
                receptionPoint = bestBreach
            }

            let totalTrapped = armies.reduce(0.0) { $0 + $1.troops }
            let urgency = MilitaryV2.clamp((isCutoff ? 95.0 : 75.0) + min(20.0, totalTrapped / 800.0), 50.0, 100.0)
            plans.append(FriendlyBreakoutPlan(
                trappedArmyIds: armies.map(\.id),
                trappedProvinceIdx: pi,
                breakoutStepIdx: breakoutStep,
                reliefReceptionIdx: receptionPoint,
                urgency: urgency,
                isFullyCutoff: isCutoff
            ))
        }

        plans.sort { a, b in
            if abs(a.urgency - b.urgency) > 1e-4 { return a.urgency > b.urgency }
            return a.trappedProvinceIdx < b.trappedProvinceIdx
        }
        return plans
    }

    // MARK: - 5. 肃清口袋与钳形封口派兵执行器

    private static func issuePocketLiquidationOrders(
        pocket: PocketOpportunity,
        ctx: MilitaryV2.NationBattleContext,
        assignedArmies: inout Set<String>,
        directives: inout [MilitaryV2.TacticalDirective]
    ) {
        // 挑出口袋内最弱的一角作为首要压缩清剿目标
        let orderedInterior = pocket.interiorProvinces.sorted { a, b in
            let pa = ctx.provinces[a], pb = ctx.provinces[b]
            let ca = pa.enemyTroops + pa.garrisonTroops + pa.defenseLevel * 300.0
            let cb = pb.enemyTroops + pb.garrisonTroops + pb.defenseLevel * 300.0
            return abs(ca - cb) > 1e-4 ? ca < cb : a < b
        }
        guard let crushTarget = orderedInterior.first else { return }
        let tgt = ctx.provinces[crushTarget]

        // 就近征调 1–3 支健康军团向心围歼，同时要求总兵力 ≥ 1.2× 袋内敌军
        let candidates = ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !assignedArmies.contains(a.id) && a.healthRatio >= 0.45 && a.provinceIdx >= 0
        }.sorted { a, b in
            let da = jsHypot(a.x - tgt.x, a.y - tgt.y)
            let db = jsHypot(b.x - tgt.x, b.y - tgt.y)
            return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
        }

        var committedTroops = 0.0
        let wantTroops = max(1_800.0, pocket.trappedEnemyTroops * 1.25)
        var used = 0
        for a in candidates where used < 3 && committedTroops < wantTroops {
            let dist = jsHypot(a.x - tgt.x, a.y - tgt.y)
            if dist > 260.0 && used >= 1 { break }
            assignedArmies.insert(a.id)
            committedTroops += a.troops
            used += 1
            if a.provinceIdx != crushTarget {
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: a.id,
                    targetProvinceIdx: crushTarget,
                    role: .mainSpearhead,
                    priority: 88.0,
                    isRetreat: false,
                    formationHint: "crane",
                    fieldOrderHint: "normal",
                    sourceModule: "EncirclementBreakoutAI",
                    rationale: "合围已成，向心压缩肃清\(tgt.name)孤立敌袋"
                ))
            }
        }
    }

    private static func issuePincerSealingOrders(
        pocket: PocketOpportunity,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        assignedArmies: inout Set<String>,
        directives: inout [MilitaryV2.TacticalDirective]
    ) {
        // 对每个颈部州派遣 1–2 支高速机动/重装锋矢实施封口夹击
        for neckIdx in pocket.neckProvinces {
            let nk = ctx.provinces[neckIdx]
            let candidates = ctx.myArmies.filter { a in
                !a.isManual && !a.isEmbarked && !assignedArmies.contains(a.id)
                    && !a.isFighting && a.healthRatio >= 0.50 && a.provinceIdx >= 0
            }.sorted { a, b in
                let da = jsHypot(a.x - nk.x, a.y - nk.y)
                let db = jsHypot(b.x - nk.x, b.y - nk.y)
                let sa = (a.tacticalClass == .fastMobile ? 32.0 : (a.tacticalClass == .heavyShock ? 20.0 : 0.0)) + a.readiness * 25.0 - da * 0.22
                let sb = (b.tacticalClass == .fastMobile ? 32.0 : (b.tacticalClass == .heavyShock ? 20.0 : 0.0)) + b.readiness * 25.0 - db * 0.22
                return abs(sa - sb) > 1e-4 ? sa > sb : Collate.less(a.id, b.id)
            }

            let estNeckDef = (intel.cellsByProvince[neckIdx]?.estimatedEnemyTroops ?? nk.enemyTroops) + nk.garrisonTroops * 0.85
            let needed = max(1_500.0, estNeckDef * 1.25)
            var gathered = 0.0
            var picked = 0
            for a in candidates where picked < 2 && gathered < needed {
                let d = jsHypot(a.x - nk.x, a.y - nk.y)
                if d > 280.0 { continue }
                assignedArmies.insert(a.id)
                gathered += a.troops
                picked += 1
                if a.provinceIdx != neckIdx {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: a.id,
                        targetProvinceIdx: neckIdx,
                        role: .flankingPincer,
                        priority: 84.0,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "EncirclementBreakoutAI",
                        rationale: "双翼钳形突击敌突出部咽喉\(nk.name)，切断补给封口合围"
                    ))
                }
            }
        }
    }

    private static func pickBestExternalRescuer(
        for plan: FriendlyBreakoutPlan,
        excluding assigned: Set<String>,
        ctx: MilitaryV2.NationBattleContext
    ) -> MilitaryV2.ArmySnap? {
        let tgt = ctx.provinces[plan.reliefReceptionIdx]
        return ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !assigned.contains(a.id)
                && a.provinceIdx != plan.trappedProvinceIdx
                && a.provinceIdx >= 0 && a.healthRatio >= 0.55 && !a.isFighting
        }.min { a, b in
            let da = jsHypot(a.x - tgt.x, a.y - tgt.y)
            let db = jsHypot(b.x - tgt.x, b.y - tgt.y)
            return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
        }
    }

    private static func computeEnemyHomelandConnectivity(
        ctx: MilitaryV2.NationBattleContext,
        enemySet: Set<Int>,
        soa: WorldSoA
    ) -> [Bool] {
        let pCount = ctx.provinces.count
        var connected = [Bool](repeating: false, count: pCount)
        var queue = [Int]()
        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            guard enemySet.contains(p.controllerIdx) else { continue }
            if p.isCapital || (p.isPort && !p.isBlockaded) {
                connected[pi] = true
                queue.append(pi)
            }
        }
        var head = 0
        while head < queue.count {
            let u = queue[head]; head += 1
            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let v = Int(soa.adjList[edge])
                if v >= 0 && v < pCount && !connected[v] && enemySet.contains(ctx.provinces[v].controllerIdx) {
                    connected[v] = true
                    queue.append(v)
                }
            }
        }
        return connected
    }

    private static func findAdjacentFriendly(
        of cluster: [Int],
        ctx: MilitaryV2.NationBattleContext,
        allySet: Set<Int>,
        soa: WorldSoA
    ) -> [Int] {
        var out = Set<Int>()
        for u in cluster {
            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let v = Int(soa.adjList[edge])
                if v >= 0 && v < ctx.provinces.count {
                    let c = ctx.provinces[v].controllerIdx
                    if c == ctx.nationIdx || allySet.contains(c) { out.insert(v) }
                }
            }
        }
        return out.sorted()
    }
}
