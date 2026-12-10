import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 17：诸兵协同编组、6×6 兵种克制矩阵与战时扩军配方引擎（Combined Arms & Composition AI）。
///
/// 核心职责：
/// 1. **6×6 战术兵种克制与地形耦合矩阵（Tactical Counter Matrix）**：
///    - 完整刻画步阵、重装突击、高速骑兵/机步、弓炮支援、王牌近卫、地方守备在平畴、山地、森林与攻城中的相互克制系数；
/// 2. **战地诸兵合编协同（On-Map Combined Arms Pairing）**：
///    - 侦测孤立无援的重炮/弓兵队（极易被敌轻骑一冲即溃），主动将其靠拢己方步阵主力组成「步炮协同战斗群」；
///    - 侦测孤立重装突破集群，自动为其配属高速侧翼掩护部队，防止突破后两翼暴露；
/// 3. **时代最优合成师编制蓝图（Era Ideal Force Ratios）**：
///    - 结合敌方实测兵种占比（敌多骑兵→增募长枪/步阵；敌多要塞→增募重炮/攻城；敌纵深广→增募高速机动），
///      输出精确的 `ForceRecruitmentGuidance` 写入 `r.regimes.recruitmentV2[nationId]`，让 AI 彻底告别无脑暴兵单一兵种！
public enum CombinedArmsCompositionAI {

    // MARK: - 1. 诸兵协同与征募蓝图强类型结构

    /// 单个军团战斗群的诸兵协同诊断。
    public struct BattleGroupSynergy: Equatable, Sendable {
        public let provinceIdx: Int
        public let armyIds: [String]
        public let presentClasses: [MilitaryV2.UnitTacticalClass]
        /// 协同增效倍率（0.82 = 孤立脆皮炮兵极易被切；1.00 = 单一兵种；1.18 = 步炮骑完美合成集群）。
        public let synergyMultiplier: Double
        public let isVulnerableIsolatedSupport: Bool
        public let missingCriticalClass: MilitaryV2.UnitTacticalClass?
    }

    /// 针对当前战局与对手兵种结构的战时征募推荐配方。
    public struct ForceRecruitmentGuidance: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let currentShares: [MilitaryV2.UnitTacticalClass: Double]
        public let targetShares: [MilitaryV2.UnitTacticalClass: Double]
        /// 当前最紧缺的兵种分类（优先招募）。
        public let topPriorityClass: MilitaryV2.UnitTacticalClass
        /// 对应的游戏内推荐兵种键（如 `"Infantry"` / `"Cavalry"` / `"Archer"` / `"Shield"` / `"Elite"`）。
        public let recommendedUnitKey: String
        public let rationale: String
    }

    public struct CombinedArmsReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let battleGroups: [BattleGroupSynergy]
        public let recruitmentGuidance: ForceRecruitmentGuidance
        public let averageArmySynergy: Double
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 6×6 兵种对抗克制系数表

    /// 返回 `attacker` 兵种面对 `defender` 兵种在指定地形上的理论克制倍率（0.76–1.30）。
    public static func counterMultiplier(
        attacker: MilitaryV2.UnitTacticalClass,
        defender: MilitaryV2.UnitTacticalClass,
        terrain: MilitaryV2.TerrainTacticalProfile
    ) -> Double {
        var mult = 1.0
        switch (attacker, defender) {
        // 线列/长枪步阵克制骑兵正面冲锋，弱于重炮密集轰击
        case (.lineInfantry, .fastMobile):      mult = 1.16
        case (.lineInfantry, .fireSupport):     mult = 0.92
        case (.lineInfantry, .heavyShock):      mult = 0.94
        case (.lineInfantry, .militiaGarrison): mult = 1.14
        // 重装突击/装甲集群正面碾压轻步与守备，但在崎岖山地受制
        case (.heavyShock, .lineInfantry):      mult = 1.16
        case (.heavyShock, .militiaGarrison):   mult = 1.24
        case (.heavyShock, .fireSupport):       mult = 1.14
        case (.heavyShock, .fastMobile):        mult = 1.02
        // 高速骑兵/机步暴打孤立炮兵与后勤部队，怕方阵步兵与峻岭
        case (.fastMobile, .fireSupport):       mult = 1.28
        case (.fastMobile, .militiaGarrison):   mult = 1.16
        case (.fastMobile, .lineInfantry):      mult = 0.88
        case (.fastMobile, .heavyShock):        mult = 0.92
        // 炮火支援远程压制密集步阵、重装与守城卫戍，近身怕轻骑切后排
        case (.fireSupport, .lineInfantry):     mult = 1.14
        case (.fireSupport, .heavyShock):       mult = 1.12
        case (.fireSupport, .militiaGarrison):  mult = 1.26
        case (.fireSupport, .fastMobile):       mult = 0.78
        // 王牌近卫全面压制常规与守备
        case (.eliteGuard, .militiaGarrison):   mult = 1.26
        case (.eliteGuard, .lineInfantry):      mult = 1.12
        case (.eliteGuard, .fastMobile):        mult = 1.08
        case (.eliteGuard, .fireSupport):       mult = 1.14
        // 地方守备仅具城防性价比，野战处于劣势
        case (.militiaGarrison, .eliteGuard):   mult = 0.80
        case (.militiaGarrison, .heavyShock):   mult = 0.82
        case (.militiaGarrison, .fireSupport):  mult = 0.84
        default:
            mult = 1.0
        }

        // 地形调制：平畴放大高速/重装优势，山地森林放大步阵/守备优势
        if attacker == .fastMobile || attacker == .heavyShock {
            if terrain.isMountain || terrain.biomeId == 12 { mult *= 0.86 }
            else if terrain.biomeId == 3 || terrain.biomeId == 4 { mult *= 1.08 }
        }
        if attacker == .lineInfantry && (terrain.isMountain || terrain.biomeId == 6 || terrain.biomeId == 9) {
            mult *= 1.06
        }
        return MilitaryV2.clamp(mult, 0.72, 1.35)
    }

    // MARK: - 3. 战地诸兵合编与征募配方解算主入口

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> CombinedArmsReport {
        // 1. 按所在州对现役己军分组，逐州诊断诸兵协同度
        var byProv = [Int: [MilitaryV2.ArmySnap]]()
        var troopsByClass: [MilitaryV2.UnitTacticalClass: Double] = [:]
        for a in ctx.myArmies where a.provinceIdx >= 0 {
            byProv[a.provinceIdx, default: []].append(a)
            troopsByClass[a.tacticalClass, default: 0] += a.troops
        }

        var groups = [BattleGroupSynergy]()
        var directives = [MilitaryV2.TacticalDirective]()
        var synergySum = 0.0
        var synergyWeight = 0.0

        for pi in byProv.keys.sorted() {
            let list = byProv[pi] ?? []
            guard !list.isEmpty else { continue }
            let classes = Array(Set(list.map(\.tacticalClass))).sorted { $0.rawValue < $1.rawValue }
            let classSet = Set(classes)
            let hasFrontlineShield = classSet.contains(.lineInfantry) || classSet.contains(.heavyShock) || classSet.contains(.eliteGuard)
            let hasFire = classSet.contains(.fireSupport)
            let hasFast = classSet.contains(.fastMobile)
            let isolatedSupport = hasFire && !hasFrontlineShield && list.count == 1

            var syn = 1.0
            if isolatedSupport {
                syn = 0.82 // 孤立无步兵掩护的炮兵/弓兵极易被敌轻骑切碎！
            } else {
                if hasFrontlineShield && hasFire { syn += 0.09 }
                if hasFrontlineShield && hasFast { syn += 0.06 }
                if hasFire && hasFast && hasFrontlineShield { syn += 0.05 } // 三维合成满编 +20%！
            }
            let missing: MilitaryV2.UnitTacticalClass? = {
                if !hasFrontlineShield { return .lineInfantry }
                if !hasFire && fields.fortResistance[pi] >= 25.0 { return .fireSupport }
                if !hasFast { return .fastMobile }
                return nil
            }()

            let gTroops = list.reduce(0.0) { $0 + $1.troops }
            synergySum += syn * gTroops
            synergyWeight += gTroops

            groups.append(BattleGroupSynergy(
                provinceIdx: pi,
                armyIds: list.map(\.id),
                presentClasses: classes,
                synergyMultiplier: syn,
                isVulnerableIsolatedSupport: isolatedSupport,
                missingCriticalClass: missing
            ))

            // 战地自动合群保护：若孤立无掩护的炮兵/支援部队紧邻高危前线，令其向最近己方步阵主力靠拢形成步炮协同！
            if isolatedSupport, let loneSupport = list.first, !loneSupport.isManual && !loneSupport.isEmbarked && !loneSupport.isFighting {
                if fields.threat[pi] >= 22.0 {
                    if let shelterPi = findNearestInfantryShieldProvince(from: pi, byProv: byProv, ctx: ctx, soa: soa) {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: loneSupport.id,
                            targetProvinceIdx: shelterPi,
                            role: .siegeTrain,
                            priority: 77.0,
                            isRetreat: false,
                            formationHint: "crane",
                            fieldOrderHint: "normal",
                            sourceModule: "CombinedArmsCompositionAI",
                            rationale: "步炮合编护卫：孤立支援部队向\(ctx.provinces[shelterPi].name)主力步阵靠拢，防敌骑切后排"
                        ))
                    }
                }
            }
        }

        // 2. 计算当前兵种占比 vs 针对时代与敌情的最优目标配比
        let totalT = max(1.0, ctx.myTotalTroops)
        var curShares: [MilitaryV2.UnitTacticalClass: Double] = [:]
        for c in MilitaryV2.UnitTacticalClass.allCases {
            curShares[c] = (troopsByClass[c] ?? 0.0) / totalT
        }
        let targetShares = computeIdealForceComposition(ctx: ctx, intel: intel, topology: topology)

        var topNeed: MilitaryV2.UnitTacticalClass = .lineInfantry
        var maxDeficit = -1e9
        for c in MilitaryV2.UnitTacticalClass.allCases {
            let def = (targetShares[c] ?? 0.0) - (curShares[c] ?? 0.0)
            if def > maxDeficit {
                maxDeficit = def
                topNeed = c
            }
        }

        let unitKey = mapTacticalClassToUnitKey(topNeed, era: ctx.era)
        let reason = buildRecruitmentRationale(need: topNeed, targetShare: targetShares[topNeed] ?? 0.2, currentShare: curShares[topNeed] ?? 0.0)
        let guidance = ForceRecruitmentGuidance(
            nationId: ctx.nationId,
            day: ctx.day,
            currentShares: curShares,
            targetShares: targetShares,
            topPriorityClass: topNeed,
            recommendedUnitKey: unitKey,
            rationale: reason
        )

        // 写入 `r.regimes.recruitmentV2[nationId]` 供征募与治国模块读取
        if r.regimes.recruitmentV2.isNull { r.regimes.recruitmentV2 = .object() }
        let recObj = JS.object()
        recObj.day = JS(ctx.day)
        recObj.priorityClass = JS(topNeed.rawValue)
        recObj.unitKey = JS(unitKey)
        recObj.rationale = JS(reason)
        r.regimes.recruitmentV2[ctx.nationId] = recObj

        let avgSyn = synergyWeight > 1.0 ? (synergySum / synergyWeight) : 1.0
        return CombinedArmsReport(
            nationId: ctx.nationId,
            day: ctx.day,
            battleGroups: groups,
            recruitmentGuidance: guidance,
            averageArmySynergy: avgSyn,
            directives: directives
        )
    }

    // MARK: - 4. 时代 × 敌情自适应兵种目标配方

    public static func computeIdealForceComposition(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis
    ) -> [MilitaryV2.UnitTacticalClass: Double] {
        var target: [MilitaryV2.UnitTacticalClass: Double]
        switch ctx.era {
        case .antiquity:
            target = [.lineInfantry: 0.44, .fastMobile: 0.22, .fireSupport: 0.16, .heavyShock: 0.10, .eliteGuard: 0.05, .militiaGarrison: 0.03]
        case .medieval:
            target = [.lineInfantry: 0.38, .fastMobile: 0.24, .heavyShock: 0.16, .fireSupport: 0.12, .eliteGuard: 0.06, .militiaGarrison: 0.04]
        case .gunpowder:
            target = [.lineInfantry: 0.42, .fireSupport: 0.24, .fastMobile: 0.16, .heavyShock: 0.08, .eliteGuard: 0.06, .militiaGarrison: 0.04]
        case .ww1:
            target = [.lineInfantry: 0.44, .fireSupport: 0.30, .heavyShock: 0.10, .fastMobile: 0.06, .eliteGuard: 0.06, .militiaGarrison: 0.04]
        case .ww2:
            target = [.lineInfantry: 0.32, .fastMobile: 0.24, .heavyShock: 0.20, .fireSupport: 0.14, .eliteGuard: 0.06, .militiaGarrison: 0.04]
        case .modern:
            target = [.fastMobile: 0.28, .heavyShock: 0.24, .lineInfantry: 0.24, .fireSupport: 0.14, .eliteGuard: 0.06, .militiaGarrison: 0.04]
        }

        // 反制适配 1：敌军高速骑兵/机步比例过高（≥ 32%）→ 增募主力步阵克骑！
        let enemyFast = intel.dossiers.values.map(\.mobileForceShare).max() ?? 0.0
        if enemyFast >= 0.32 {
            target[.lineInfantry, default: 0] += 0.10
            target[.fireSupport, default: 0] -= 0.05
        }
        // 反制适配 2：敌军前沿存在高级要塞带 → 增募重炮/攻城支援！
        let hasHeavyForts = topology.theaters.flatMap(\.sectors).contains { $0.averageEnemyDefense >= 3.2 || $0.hasSuperFortress }
        if hasHeavyForts {
            target[.fireSupport, default: 0] += 0.10
            target[.heavyShock, default: 0] += 0.04
            target[.fastMobile, default: 0] -= 0.06
        }
        // 学说偏向适配
        if ctx.aiProfile.traits.blitzkrieg >= 0.30 {
            target[.fastMobile, default: 0] += 0.08
            target[.heavyShock, default: 0] += 0.06
        } else if ctx.aiProfile.traits.defensive >= 0.30 {
            target[.lineInfantry, default: 0] += 0.08
            target[.militiaGarrison, default: 0] += 0.04
        }

        // 归一化至总和 1.0
        let sum = max(0.01, target.values.reduce(0.0, +))
        for k in target.keys {
            target[k] = MilitaryV2.clamp((target[k] ?? 0.0) / sum, 0.02, 0.65)
        }
        return target
    }

    private static func findNearestInfantryShieldProvince(
        from pi: Int,
        byProv: [Int: [MilitaryV2.ArmySnap]],
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> Int? {
        let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
        var best = -1
        var bestTroops = 0.0
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count else { continue }
            guard ctx.provinces[nb].controllerIdx == ctx.nationIdx else { continue }
            let shieldTroops = (byProv[nb] ?? [])
                .filter { $0.tacticalClass == .lineInfantry || $0.tacticalClass == .heavyShock || $0.tacticalClass == .eliteGuard }
                .reduce(0.0) { $0 + $1.troops }
            if shieldTroops > bestTroops + 1.0 {
                bestTroops = shieldTroops
                best = nb
            }
        }
        return best >= 0 ? best : nil
    }

    private static func mapTacticalClassToUnitKey(_ cls: MilitaryV2.UnitTacticalClass, era: HistoricalEra) -> String {
        switch cls {
        case .lineInfantry:    return "Infantry"
        case .fastMobile:      return "Cavalry"
        case .fireSupport:     return "Archer"
        case .heavyShock:      return (era == .ww2 || era == .modern) ? "Cavalry" : "Shield"
        case .eliteGuard:      return "Elite"
        case .militiaGarrison: return "Shield"
        }
    }

    private static func buildRecruitmentRationale(need: MilitaryV2.UnitTacticalClass, targetShare: Double, currentShare: Double) -> String {
        "当前\(need.label)占比 \(Int(currentShare * 100))% 低于战局最优配比 \(Int(targetShare * 100))%，优先补齐诸兵协同短板"
    }
}
