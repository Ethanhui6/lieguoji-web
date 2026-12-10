import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 24：要塞工程围城、重炮集群配属与绝粮困城引擎（Siege Engineering & Attrition AI）。
///
/// 核心职责：
/// 1. **三大攻城工程法分类（Storm / Investment / Bypass-Isolate）**：
///    - 低防或残血守军城池（`def <= 2` 或守备军 `< 35%`）：执行 `stormAssault`（快速突击拔城）；
///    - 中高防要塞（`Lv.3–5`）：执行 `artilleryBreach`（集结重炮纵队并集中优势兵力破垒）；
///    - 超级要塞（`Lv.6+` 如马奇诺/坚城名关）：优先执行 `starvationBypass`（合围外圈断粮 + 海港封锁窒息守军，避免步兵血肉填壕！）；
/// 2. **重炮集群单一焦点集中（Artillery Battery Concentration）**：
///    - 把分散在各州的炮兵/攻城纵队集中配属到当前最关键的 1–2 座高防重镇，彻底告别「每城分 1 门小炮打三年打不开」；
/// 3. **城防崩溃拐点识别（Breach Inflection Trigger）**：
///    - 监测正在围攻的敌城守备军与城防抵抗比，一旦跌破 35% 拐点立即召唤周边机动部队压上，一举破城并就地建立稳固占领守备！
public enum SiegeEngineeringAttritionAI {

    // MARK: - 1. 要塞围城工程结构

    public enum SiegeMethod: String, Codable, CaseIterable, Sendable {
        case stormAssault = "storm_assault"             // 快速强攻拔城
        case artilleryBreach = "artillery_breach"       // 重炮集群轰塌城防
        case starvationInvestment = "starvation_invest" // 围而不攻绝粮困城（配海港封锁）
        case bypassAndScreen = "bypass_and_screen"      // 超级要塞绕过监视、先打软肋

        public var label: String {
            switch self {
            case .stormAssault:         return "雷霆强攻"
            case .artilleryBreach:      return "重炮轰垒"
            case .starvationInvestment: return "绝粮困城"
            case .bypassAndScreen:      return "绕堡监视"
            }
        }
    }

    public struct FortressSiegePlan: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let defenseLevel: Double
        public let garrisonTroops: Double
        public let method: SiegeMethod
        public let artilleryBatteriesNeeded: Int
        public let requiresNavalBlockade: Bool
        /// 城防是否已接近崩溃拐点（适合立即增兵夺城并建守备）。
        public let nearCollapseInflection: Bool
        public let assignedSiegeArmyIds: [String]
        public let engineeringScore: Double
    }

    public struct SiegeEngineeringReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let plans: [FortressSiegePlan]
        public let concentratedArtilleryTargetIdx: Int?
        public let bypassedSuperFortProvinces: Set<Int>
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 要塞工程与重炮集中主入口

    public static func plan(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        playbook: HistoricalCampaignPlaybooksAI.ActivePlaybookSelection,
        soa: WorldSoA
    ) -> SiegeEngineeringReport {
        let enemySet = Set(ctx.enemyNationIndices)
        var plans = [FortressSiegePlan]()
        var bypassedForts = Set<Int>()
        var directives = [MilitaryV2.TacticalDirective]()
        var usedArtillery = Set<String>()

        let frontEnemies = Array(Set(topology.theaters.flatMap(\.enemyFrontProvinces))).sorted()
        var scoredForts = [(pi: Int, score: Double, method: SiegeMethod)]()

        for pi in frontEnemies {
            let p = ctx.provinces[pi]
            guard enemySet.contains(p.controllerIdx) else { continue }
            guard p.defenseLevel >= 2.0 || p.isCapital || p.garrisonTroops >= 1_200.0 || p.isUnderSiege else { continue }

            let method = chooseSiegeMethod(
                province: p,
                ctx: ctx,
                playbook: playbook,
                soa: soa
            )
            if method == .bypassAndScreen {
                bypassedForts.insert(pi)
            }
            var sc = fields.opportunity[pi] * 0.65 + p.defenseLevel * 10.0
            if p.isCapital { sc += 55.0 }
            if p.isUnderSiege && p.siegeResistanceRatio <= 0.40 { sc += 48.0 }
            if p.isPort { sc += 16.0 }
            if method == .bypassAndScreen { sc -= 35.0 }
            scoredForts.append((pi, sc, method))
        }

        scoredForts.sort { a, b in abs(a.score - b.score) > 1e-4 ? a.score > b.score : a.pi < b.pi }

        // 收集所有可调度的重炮/攻城支援军团（集中拳头打 1–2 个最硬目标！）
        let artilleryPool = ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0
                && a.tacticalClass == .fireSupport && a.healthRatio >= 0.45
        }

        var mainArtTarget: Int? = nil
        for item in scoredForts.prefix(4) {
            let p = ctx.provinces[item.pi]
            let nearCollapse = (p.isUnderSiege && p.siegeResistanceRatio <= 0.38)
                || (p.garrisonMax > 1.0 && p.garrisonTroops / p.garrisonMax <= 0.32)
            let needArt = item.method == .artilleryBreach ? max(1, Int((p.defenseLevel / 2.5).rounded(.up))) : (item.method == .stormAssault ? 0 : 1)
            let needBlockade = p.isPort && !p.isBlockaded && (item.method == .starvationInvestment || p.defenseLevel >= 3.0)

            var assignedIds = [String]()
            if item.method == .artilleryBreach || (nearCollapse && item.method != .bypassAndScreen) {
                if mainArtTarget == nil { mainArtTarget = item.pi }
                let nearbyArt = artilleryPool.filter { !usedArtillery.contains($0.id) }
                    .sorted { a, b in
                        let da = jsHypot(a.x - p.x, a.y - p.y)
                        let db = jsHypot(b.x - p.x, b.y - p.y)
                        return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
                    }
                for art in nearbyArt.prefix(min(2, max(1, needArt))) {
                    guard jsHypot(art.x - p.x, art.y - p.y) <= 250.0 else { continue }
                    // 仅当目标州或紧邻州有己方步阵掩护时才派重炮前出，严防孤立重炮白给！
                    let hasShield = p.friendlyTroops >= 1_200.0 || hasFriendlyShieldAdjacent(to: item.pi, ctx: ctx, soa: soa)
                    guard hasShield else { continue }
                    usedArtillery.insert(art.id)
                    assignedIds.append(art.id)
                    if art.provinceIdx != item.pi {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: art.id,
                            targetProvinceIdx: item.pi,
                            role: .siegeTrain,
                            priority: nearCollapse ? 86.0 : 81.0,
                            isRetreat: false,
                            formationHint: "crane",
                            fieldOrderHint: "normal",
                            sourceModule: "SiegeEngineeringAttritionAI",
                            rationale: "重炮集中破垒：配属攻城纵队轰击\(p.name)（Lv.\(Int(p.defenseLevel))，\(item.method.label)）"
                        ))
                    }
                }
            }

            plans.append(FortressSiegePlan(
                provinceIdx: item.pi,
                provinceId: p.id,
                defenseLevel: p.defenseLevel,
                garrisonTroops: p.garrisonTroops,
                method: item.method,
                artilleryBatteriesNeeded: needArt,
                requiresNavalBlockade: needBlockade,
                nearCollapseInflection: nearCollapse,
                assignedSiegeArmyIds: assignedIds,
                engineeringScore: item.score
            ))
        }

        return SiegeEngineeringReport(
            nationId: ctx.nationId,
            day: ctx.day,
            plans: plans,
            concentratedArtilleryTargetIdx: mainArtTarget,
            bypassedSuperFortProvinces: bypassedForts,
            directives: directives
        )
    }

    private static func chooseSiegeMethod(
        province p: MilitaryV2.ProvinceSnap,
        ctx: MilitaryV2.NationBattleContext,
        playbook: HistoricalCampaignPlaybooksAI.ActivePlaybookSelection,
        soa: WorldSoA
    ) -> SiegeMethod {
        if p.isEmptyCity || p.isConsolidating || (p.defenseLevel <= 2.2 && p.garrisonTroops <= 900.0) {
            return .stormAssault
        }
        // 面对 Lv.6+ 超级要塞且非首都：若剧本倾向绕堡且存在其他可突破邻州，果断绕过监视不送人头！
        if p.defenseLevel >= 6.0 && !p.isCapital && playbook.effectiveSiegeBias < 0.35 {
            return .bypassAndScreen
        }
        // 若超级要塞地处海港或极度孤立，优先绝粮困城
        if p.defenseLevel >= 5.0 && (p.isPort || p.garrisonTroops >= 3_500.0) && ctx.militaryTech < 5 {
            return .starvationInvestment
        }
        return .artilleryBreach
    }

    private static func hasFriendlyShieldAdjacent(to pi: Int, ctx: MilitaryV2.NationBattleContext, soa: WorldSoA) -> Bool {
        let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            if nb >= 0 && nb < ctx.provinces.count && ctx.provinces[nb].friendlyTroops >= 1_200.0 {
                return true
            }
        }
        return false
    }
}
