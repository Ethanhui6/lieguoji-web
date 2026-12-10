import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 15：纵深防线构筑、天然屏障最小割与弹性退守引擎（Defensive Fortification Line AI）。
///
/// 核心职责：
/// 1. **天然屏障最小防御线规划（Min-Cut Barrier Line Solver）**：
///    - 从己方前沿向腹地做 2–3 跳宽度搜索，识别能以**最少兵力**封锁敌军通往己方都城/核心经济区的天然关隘线
///      （大河防线、山地山口、半岛蜂腰、既有 Lv.3+ 要塞链），打造「曼纳海姆 / 库尔斯克 / 长城关隘」级纵深防线；
/// 2. **三道纵深防线分层编组（3-Tier Defense-in-Depth）**：
///    - 第一道（警戒迟滞带 `outpostBelt`）：前沿薄弱平畴，仅放轻兵迟滞预警或焦土；
///    - 第二道（主抗击堡垒带 `mainResistanceBelt`）：大河、山地、要塞、割点与都城门户，集中守军与方阵扎营死守；
///    - 第三道（装甲/骑兵反击带 `counterattackBelt`）：位于主抗击带后方 1 跳的高补给枢纽，随时对突入敌军发动反冲锋；
/// 3. **防线局部溃破时的有序弹性后撤（Elastic Fallback Coordinator）**：
///    - 当第一道防线遭压倒性敌军（≥ 2.2×）击穿时，果断命令相邻突出侧翼按预设路线退入第二道天然主防线重整，绝不死守孤城全军覆没；
/// 4. **向治国 AI 输出精准筑垒建议（Fortification Blueprint）**：
///    - 将得分最高的 3–5 个咽喉州写入 `r.regimes.fortBlueprintV2[nationId]`，指导月度治国 AI 把城防经费花在真正扼守国门的刀刃上！
public enum DefensiveFortificationLineAI {

    // MARK: - 1. 纵深防线强类型模型

    public enum DefenseTier: String, Codable, CaseIterable, Sendable {
        case outpostBelt = "outpost_belt"                 // 一线警戒迟滞带
        case mainResistanceBelt = "main_resistance_belt"  // 二线天然主抗击带（核心死守）
        case counterattackBelt = "counterattack_belt"     // 三线反击预备带

        public var label: String {
            switch self {
            case .outpostBelt:        return "警戒迟滞带"
            case .mainResistanceBelt: return "核心主防带"
            case .counterattackBelt:  return "机动反击带"
            }
        }
    }

    public struct DefenseLineNode: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let tier: DefenseTier
        /// 天然地形与既有城防提供的综合防守倍率评分（0–100）。
        public let naturalDefenseScore: Double
        /// 距敌前沿的拓扑跳数（0 = 接壤一线，1 = 二线，2 = 三线）。
        public let depthFromEnemy: Int
        /// 推荐驻防兵力下限。
        public let recommendedGarrisonFieldTroops: Double
        /// 是否需要向治国 AI 申请升级要塞城防。
        public let recommendFortUpgrade: Bool
        /// 一旦本州失守或遭压倒性突破时预设的安全后撤目标州。
        public let fallbackProvinceIdx: Int?
    }

    public struct DefenseLineBlueprint: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let nodesByProvince: [Int: DefenseLineNode]
        public let outpostProvinces: [Int]
        public let mainResistanceProvinces: [Int]
        public let counterattackProvinces: [Int]
        public let topFortUpgradePriorities: [Int]
        /// 整体防线完整性评估（0.0–1.0；< 0.55 表示防线严重漏风急需抽兵或弹性后撤）。
        public let lineIntegrityRatio: Double
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 纵深防线构筑与弹性退守求解入口

    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> DefenseLineBlueprint {
        let pCount = ctx.provinces.count
        let enemySet = Set(ctx.enemyNationIndices)

        // 1. 多源 BFS 计算每个己方州到最近敌方控制州的拓扑跳数（depth = 0 表示己方接壤一线）
        let depth = computeDepthFromEnemy(ctx: ctx, enemySet: enemySet, soa: soa, maxDepth: 4)

        // 2. 计算从己方都城出发到各己方州的逆向重要度（保卫核心经济带与京畿通道）
        let capitalDist = computeDistanceFromCapital(ctx: ctx, soa: soa)

        var nodesByProv = [Int: DefenseLineNode]()
        var outposts = [Int]()
        var mainBelt = [Int]()
        var counterBelt = [Int]()
        var fortUpgradeScored = [(pi: Int, score: Double)]()

        // 3. 逐州划分三道防线并计算天然防守分与推荐驻兵量
        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            guard p.controllerIdx == ctx.nationIdx else { continue }
            let d = depth[pi]
            guard d <= 2 else { continue }

            let isArticulation = topology.friendlyArticulationProvinces.contains(pi)
            let naturalDef = scoreNaturalDefensibility(
                province: p,
                isArticulation: isArticulation,
                capitalHop: capitalDist[pi]
            )

            // 决定该州所属防线梯次：
            // - d == 0 且具强地形/要塞/都城/割点 → 直接编入「核心主防带」寸土必争；
            // - d == 0 但为无险可守的低防平畴突出部 → 编入「警戒迟滞带」，遇压倒性优势可有序弹性退入二线主防带；
            // - d == 1 且天然防守强或挡在都城前 → 编入「核心主防带」（形成坚固纵深二道防线！）；
            // - 其余 d == 1 或 d == 2 高补给枢纽 → 编入「机动反击带」。
            let tier: DefenseTier
            if d == 0 {
                if p.isCapital || isArticulation || naturalDef >= 54.0 || p.defenseLevel >= 3.0 {
                    tier = .mainResistanceBelt
                } else {
                    tier = .outpostBelt
                }
            } else if d == 1 {
                if p.isCapital || isArticulation || naturalDef >= 52.0 || capitalDist[pi] <= 1 {
                    tier = .mainResistanceBelt
                } else {
                    tier = .counterattackBelt
                }
            } else {
                tier = .counterattackBelt
            }

            // 为每个一线/二线防线州预选安全退守锚点（严格指向更深一层且天然防守更高的己方邻州）
            let fallback = findBestFallbackProvince(
                from: pi,
                myDepth: d,
                depthMap: depth,
                ctx: ctx,
                fields: fields,
                soa: soa
            )

            let threatVal = fields.threat[pi]
            let recTroops: Double
            switch tier {
            case .mainResistanceBelt:
                recTroops = MilitaryV2.clamp(1_400.0 + threatVal * 42.0 - p.garrisonTroops * 0.5, 900.0, 9_000.0)
            case .outpostBelt:
                recTroops = MilitaryV2.clamp(550.0 + threatVal * 15.0, 450.0, 2_400.0)
            case .counterattackBelt:
                recTroops = MilitaryV2.clamp(1_000.0 + threatVal * 22.0, 800.0, 5_000.0)
            }

            let wantFort = (tier == .mainResistanceBelt) && p.defenseLevel < 5.0 && (isArticulation || p.isCapital || p.terrain.isChokepointTerrain || threatVal >= 35.0)
            if wantFort {
                let upgScore = naturalDef + threatVal * 0.6 + (isArticulation ? 32.0 : 0.0) + (p.isCapital ? 40.0 : 0.0) - p.defenseLevel * 8.0
                fortUpgradeScored.append((pi, upgScore))
            }

            let node = DefenseLineNode(
                provinceIdx: pi,
                provinceId: p.id,
                tier: tier,
                naturalDefenseScore: naturalDef,
                depthFromEnemy: d,
                recommendedGarrisonFieldTroops: recTroops,
                recommendFortUpgrade: wantFort,
                fallbackProvinceIdx: fallback
            )
            nodesByProv[pi] = node
            switch tier {
            case .outpostBelt:        outposts.append(pi)
            case .mainResistanceBelt: mainBelt.append(pi)
            case .counterattackBelt:  counterBelt.append(pi)
            }
        }

        // 4. 评估主抗击带完整性，并对一线无险平畴遭压倒性碾压的警戒兵力下达「弹性退守主防带」指令
        var mainCovered = 0
        for pi in mainBelt {
            let p = ctx.provinces[pi]
            let req = nodesByProv[pi]?.recommendedGarrisonFieldTroops ?? 1_500.0
            if (p.friendlyTroops + p.alliedTroops * 0.7 + p.garrisonTroops * 0.85) >= req * 0.72 {
                mainCovered += 1
            }
        }
        let integrity = mainBelt.isEmpty ? 1.0 : (Double(mainCovered) / Double(mainBelt.count))

        var directives = [MilitaryV2.TacticalDirective]()
        let isDefensivePosture = (ctx.strategicPlan.posture == .strategicDefense || ctx.strategicPlan.posture == .recuperate || ctx.powerRatio < 0.92)

        for a in ctx.myArmies where !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0 {
            guard let node = nodesByProv[a.provinceIdx] else { continue }
            let curProv = ctx.provinces[a.provinceIdx]

            // 情况 A：处于无险一线警戒带，面临压倒性敌军压境（估测敌来袭 ≥ 2.1× 己方实力）且存在更坚固二线退守锚点 → 弹性退守！
            if node.tier == .outpostBelt && isDefensivePosture, let fb = node.fallbackProvinceIdx {
                let adjEnemyThreat = estimateAdjacentEnemyMass(around: a.provinceIdx, enemySet: enemySet, ctx: ctx, intel: intel, soa: soa)
                if adjEnemyThreat >= max(2_800.0, (curProv.friendlyTroops + curProv.garrisonTroops) * 2.05) {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: a.id,
                        targetProvinceIdx: fb,
                        role: .pinningFixer,
                        priority: 82.0,
                        isRetreat: true,
                        formationHint: "skirmish",
                        fieldOrderHint: "normal",
                        sourceModule: "DefensiveFortificationLineAI",
                        rationale: "弹性退守：\(curProv.name)无险可守且强敌压境，有序退入主防带\(ctx.provinces[fb].name)凭险据守"
                    ))
                    continue
                }
            }

            // 情况 B：防御态势下发现主防带关键咽喉（高威胁割点/都城门户）彻底无人把守 → 就近抽调三线反击带或冗余兵力填防！
            if isDefensivePosture && node.tier == .counterattackBelt && curProv.friendlyArmyCount >= 1 {
                if let gapPi = findMostUrgentMainBeltGap(near: a.provinceIdx, mainBelt: mainBelt, nodesByProv: nodesByProv, ctx: ctx, fields: fields, soa: soa) {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: a.id,
                        targetProvinceIdx: gapPi,
                        role: .pinningFixer,
                        priority: 76.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "entrench",
                        sourceModule: "DefensiveFortificationLineAI",
                        rationale: "填补主防带缺口：进驻天然咽喉\(ctx.provinces[gapPi].name)扎营筑垒防敌穿插"
                    ))
                }
            }
        }

        // 5. 排序筑垒推荐清单并写入 `r.regimes.fortBlueprintV2[nationId]` 供治国 AI 统筹城建
        fortUpgradeScored.sort { a, b in abs(a.score - b.score) > 1e-4 ? a.score > b.score : a.pi < b.pi }
        let topForts = fortUpgradeScored.prefix(5).map(\.pi)

        if r.regimes.fortBlueprintV2.isNull { r.regimes.fortBlueprintV2 = .object() }
        let bpObj = JS.object()
        bpObj.day = JS(ctx.day)
        bpObj.integrity = JS(integrity)
        bpObj.fortTargets = .array(topForts.map { JS(ctx.provinces[$0].id) })
        bpObj.mainLine = .array(mainBelt.prefix(10).map { JS(ctx.provinces[$0].id) })
        r.regimes.fortBlueprintV2[ctx.nationId] = bpObj

        return DefenseLineBlueprint(
            nationId: ctx.nationId,
            day: ctx.day,
            nodesByProvince: nodesByProv,
            outpostProvinces: outposts.sorted(),
            mainResistanceProvinces: mainBelt.sorted(),
            counterattackProvinces: counterBelt.sorted(),
            topFortUpgradePriorities: topForts,
            lineIntegrityRatio: MilitaryV2.clamp(integrity, 0.0, 1.0),
            directives: directives
        )
    }

    // MARK: - 3. 纵深拓扑辅助函数

    private static func computeDepthFromEnemy(
        ctx: MilitaryV2.NationBattleContext,
        enemySet: Set<Int>,
        soa: WorldSoA,
        maxDepth: Int
    ) -> [Int] {
        let pCount = ctx.provinces.count
        var depth = [Int](repeating: maxDepth + 1, count: pCount)
        var queue = [Int]()
        for pi in 0..<pCount where ctx.provinces[pi].controllerIdx == ctx.nationIdx {
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            var touchesEnemy = ctx.provinces[pi].enemyTroops > 0.0 || ctx.provinces[pi].isUnderSiege
            if !touchesEnemy {
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    if nb >= 0 && nb < pCount && enemySet.contains(ctx.provinces[nb].controllerIdx) {
                        touchesEnemy = true
                        break
                    }
                }
            }
            if touchesEnemy {
                depth[pi] = 0
                queue.append(pi)
            }
        }
        var head = 0
        while head < queue.count {
            let u = queue[head]; head += 1
            let nd = depth[u] + 1
            guard nd <= maxDepth else { continue }
            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let v = Int(soa.adjList[edge])
                if v >= 0 && v < pCount && ctx.provinces[v].controllerIdx == ctx.nationIdx && depth[v] > nd {
                    depth[v] = nd
                    queue.append(v)
                }
            }
        }
        return depth
    }

    private static func computeDistanceFromCapital(ctx: MilitaryV2.NationBattleContext, soa: WorldSoA) -> [Int] {
        let pCount = ctx.provinces.count
        var dist = [Int](repeating: 99, count: pCount)
        guard let cap = ctx.capitalProvinceIdx, cap >= 0 && cap < pCount else { return dist }
        dist[cap] = 0
        var q = [cap]
        var head = 0
        while head < q.count {
            let u = q[head]; head += 1
            let nd = dist[u] + 1
            guard nd <= 6 else { continue }
            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let v = Int(soa.adjList[edge])
                if v >= 0 && v < pCount && ctx.provinces[v].controllerIdx == ctx.nationIdx && dist[v] > nd {
                    dist[v] = nd
                    q.append(v)
                }
            }
        }
        return dist
    }

    private static func scoreNaturalDefensibility(
        province p: MilitaryV2.ProvinceSnap,
        isArticulation: Bool,
        capitalHop: Int
    ) -> Double {
        var sc = 22.0
        sc += max(0.0, p.defenseLevel - 1.0) * 12.0
        if p.terrain.isMountain { sc += 26.0 }
        if p.terrain.hasMajorRiver { sc += 20.0 }
        if p.terrain.biomeId == 12 { sc += 20.0 } // 沼泽
        if p.terrain.biomeId == 6 || p.terrain.biomeId == 9 { sc += 11.0 } // 森林
        if isArticulation { sc += 22.0 }
        if p.isCapital { sc += 32.0 }
        else if capitalHop == 1 { sc += 16.0 }
        return MilitaryV2.clamp(sc, 0.0, 100.0)
    }

    private static func findBestFallbackProvince(
        from originIdx: Int,
        myDepth: Int,
        depthMap: [Int],
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> Int? {
        let s = Int(soa.adjOffsets[originIdx]), e = Int(soa.adjOffsets[originIdx + 1])
        var bestPi = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count else { continue }
            let p = ctx.provinces[nb]
            guard p.controllerIdx == ctx.nationIdx && !p.isUnderSiege && depthMap[nb] > myDepth else { continue }
            let sc = p.defenseLevel * 12.0
                + (p.terrain.isMountain ? 22.0 : 0.0)
                + (p.terrain.hasMajorRiver ? 16.0 : 0.0)
                + fields.supplySecurity[nb] * 0.60
                - fields.threat[nb] * 0.45
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestPi == -1 || nb < bestPi)) {
                bestScore = sc
                bestPi = nb
            }
        }
        return bestPi >= 0 ? bestPi : nil
    }

    private static func estimateAdjacentEnemyMass(
        around pi: Int,
        enemySet: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        soa: WorldSoA
    ) -> Double {
        var total = ctx.provinces[pi].enemyTroops
        let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            if nb >= 0 && nb < ctx.provinces.count && enemySet.contains(ctx.provinces[nb].controllerIdx) {
                total += intel.cellsByProvince[nb]?.estimatedEnemyTroops ?? ctx.provinces[nb].enemyTroops
            }
        }
        return total
    }

    private static func findMostUrgentMainBeltGap(
        near originIdx: Int,
        mainBelt: [Int],
        nodesByProv: [Int: DefenseLineNode],
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> Int? {
        let mainSet = Set(mainBelt)
        let s = Int(soa.adjOffsets[originIdx]), e = Int(soa.adjOffsets[originIdx + 1])
        var bestGap = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count, mainSet.contains(nb) else { continue }
            let p = ctx.provinces[nb]
            let req = nodesByProv[nb]?.recommendedGarrisonFieldTroops ?? 1_500.0
            let deficit = req - (p.friendlyTroops + p.garrisonTroops * 0.7)
            guard deficit >= 700.0 && fields.threat[nb] >= 24.0 else { continue }
            let sc = fields.threat[nb] + deficit * 0.02 + (p.isCapital ? 50.0 : 0.0)
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestGap == -1 || nb < bestGap)) {
                bestScore = sc
                bestGap = nb
            }
        }
        return bestGap >= 0 ? bestGap : nil
    }
}
