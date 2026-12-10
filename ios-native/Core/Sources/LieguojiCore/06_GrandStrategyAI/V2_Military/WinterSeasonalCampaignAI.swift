import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 35：四时节令战役日历、冬营整备与泥泞停攻引擎（Winter & Seasonal Campaign AI）。
///
/// 核心职责：
/// 让 AI 真正懂得「顺天时而动兵」（古代春耕秋收、拿破仑/二战东线冬防与春季泥泞期 Rasputitsa）：
/// 1. **四时战役节奏表（Seasonal Campaign Rhythm）**：
///    - 深冬严寒（12–2 月）：寒冷高纬/山地/雪灾战区自动转入「冬营整备（Winter Quarters）」，仅具严寒特化血统/学说的国家（斯拉夫/诺斯/草原）发动「冬季反攻」；
///    - 春融泥泞（3–4 月）：在湿地/黑土森林区放缓重装突击，优先完成春季攻势集结与炮兵前推；
///    - 盛夏黄金战季（5–8 月）：全线机械化/骑兵大纵深攻势黄金窗口（除极热荒漠酷暑慎进）；
///    - 秋收决战季（9–11 月）：粮草满仓，抢在入冬前完成目标封口与占领巩固！
/// 2. **越冬防冻伤安全驻泊**：冬季把处于冰川/苔原/寒漠且无进攻任务的闲置军团收拢至温暖高粮城池越冬，减少无谓冻饿减员！
public enum WinterSeasonalCampaignAI {

    public enum SeasonalPosture: String, Codable, CaseIterable, Sendable {
        case winterQuartersHold = "winter_quarters"         // 冬营休整：高寒地区停止盲目强攻，蓄力待春
        case winterCounterOffensive = "winter_counter"      // 寒冬特化反击：严寒民族趁敌冻馁全力反推
        case springMudPreparation = "spring_mud_prep"       // 春融泥泞整备：集结炮兵与粮秣备战夏季大攻
        case summerGoldenOffensive = "summer_offensive"     // 盛夏黄金战季：全速纵深突破窗口
        case autumnHarvestPush = "autumn_harvest_push"      // 秋收决战冲刺：趁入冬前抢夺战略城池巩固防线

        public var label: String {
            switch self {
            case .winterQuartersHold:     return "冬营整备"
            case .winterCounterOffensive: return "冬季大反攻"
            case .springMudPreparation:   return "春融蓄势"
            case .summerGoldenOffensive:  return "盛夏总攻窗"
            case .autumnHarvestPush:      return "秋收冲刺窗"
            }
        }
    }

    public struct SeasonalCampaignPlan: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let month: Int
        public let season: WorldSeason
        public let posture: SeasonalPosture
        public let hasWinterMastery: Bool
        /// 季节对进攻门槛的倍率修正（> 1.0 表示严冬/泥泞收紧强攻，< 1.0 表示黄金战季鼓励进取）。
        public let seasonalOddsModifier: Double
        /// 被严冬或极端气象封冻、不建议主动强攻的敌州集合。
        public let weatherHazardProvinces: Set<Int>
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> SeasonalCampaignPlan {
        let season = WorldSeason.of(month: ctx.month)
        let culture = (!r.civilization.isNull && !r.civilization.nations.isNull)
            ? (r.civilization.nations[ctx.nationId].cultureId.optionalString ?? "")
            : ""
        let doc = MilitaryDoctrines.doctrine(r, nationId: ctx.nationId)
        let winterMaster = (culture == "slavic" || culture == "norse" || culture == "mongol" || doc.winterAttritionMult <= 0.72)

        // 扫描战区前沿严寒/泥泞/灾荒高危州
        var hazardProvs = Set<Int>()
        var coldFrontCount = 0
        let frontEnemies = Set(topology.theaters.flatMap(\.enemyFrontProvinces))
        for pi in frontEnemies where pi >= 0 && pi < ctx.provinces.count {
            let p = ctx.provinces[pi]
            let isColdBiome = (p.terrain.biomeId == 2 || p.terrain.biomeId == 9 || p.terrain.biomeId == 10 || p.terrain.biomeId == 11 || p.terrain.isMountain)
            if season == .winter && (isColdBiome || p.disaster == "snow") {
                coldFrontCount += 1
                if !winterMaster { hazardProvs.insert(pi) }
            } else if season == .spring && (p.terrain.biomeId == 12 || p.disaster == "flood") {
                hazardProvs.insert(pi)
            } else if season == .summer && p.terrain.biomeId == 1 && p.grain < 1_500.0 {
                hazardProvs.insert(pi)
            }
        }

        let coldFrac = frontEnemies.isEmpty ? 0.0 : (Double(coldFrontCount) / Double(frontEnemies.count))
        let posture: SeasonalPosture
        let oddsMod: Double

        switch season {
        case .winter:
            if winterMaster && ctx.powerRatio >= 0.80 {
                posture = .winterCounterOffensive
                oddsMod = 0.92
            } else if coldFrac >= 0.35 || ctx.eraProfile.seasonalAttritionWeight >= 1.15 {
                posture = .winterQuartersHold
                oddsMod = 1.24
            } else {
                posture = .winterQuartersHold
                oddsMod = 1.12
            }
        case .spring:
            if ctx.month == 3 || ctx.month == 4 {
                posture = .springMudPreparation
                oddsMod = 1.06
            } else {
                posture = .summerGoldenOffensive
                oddsMod = 0.96
            }
        case .summer:
            posture = .summerGoldenOffensive
            oddsMod = 0.94
        case .autumn:
            posture = .autumnHarvestPush
            oddsMod = 0.96
        }

        // 冬营保护：非严寒特化国在寒冬把处于高寒雪灾/冰川且非交战的低补给部队收拢入城扎营越冬
        var directives = [MilitaryV2.TacticalDirective]()
        if posture == .winterQuartersHold {
            for a in ctx.myArmies where !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0 {
                let cp = ctx.provinces[a.provinceIdx]
                let freezingHere = (cp.terrain.biomeId == 10 || cp.terrain.biomeId == 11 || cp.disaster == "snow")
                if freezingHere && a.supplies < 62.0 {
                    if let warmHub = fields.bestSafeRetreatProvince(from: a.provinceIdx, ctx: ctx, soa: soa, maxHops: 2),
                       warmHub != a.provinceIdx {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: warmHub,
                            role: .recoveryRotation,
                            priority: 73.0,
                            isRetreat: false,
                            formationHint: "skirmish",
                            fieldOrderHint: "entrench",
                            sourceModule: "WinterSeasonalCampaignAI",
                            rationale: "冬营避寒整备：撤离冰寒雪区至\(ctx.provinces[warmHub].name)储粮越冬待春攻"
                        ))
                    }
                }
            }
        }

        return SeasonalCampaignPlan(
            nationId: ctx.nationId,
            day: ctx.day,
            month: ctx.month,
            season: season,
            posture: posture,
            hasWinterMastery: winterMaster,
            seasonalOddsModifier: oddsMod,
            weatherHazardProvinces: hazardProvs,
            directives: directives
        )
    }
}
