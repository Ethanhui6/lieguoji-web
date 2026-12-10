import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 27：近现代立体空降垂直包抄规划引擎（Airborne Vertical Envelopment AI）。
///
/// 严格仅在二战/现代（`era == .ww2 || era == .modern` 且 `ctx.airEnabled`）激活！
/// 核心职责：
/// 1. **立体垂直包抄目标筛选**：在敌前沿背后 1–2 跳处搜索高价值弱防咽喉——敌大河渡口、敌割点桥梁、敌空虚机场/港口与合围封口颈部；
/// 2. **防“市场花园式送死”严格三重门禁**：
///    - 制空门禁：我方在该空域具备局部制空优势或空军战备率 ≥ 55%；
///    - 地面会师门禁：必须存在己方地面突破锋矢在 6 天内可与空降区打通地面补给联系（绝不孤军空投到敌腹地送全灭！）；
///    - 着陆安全门禁：目标州当前敌野战重兵 ≤ 1,200 且非高防重兵集群；
/// 3. **地面会师联动指令**：选定垂直包抄空降点后，同步指派地面先遣机械化/步兵纵队向空降点打通走廊！
public enum AirborneParatroopVerticalEnvelopmentAI {

    public struct AirborneDropPlan: Equatable, Sendable {
        public let dropProvinceIdx: Int
        public let dropProvinceId: String
        public let groundLinkupArmyId: String
        public let estimatedLinkupDays: Double
        public let airReadiness: Double
        public let strategicPayoff: Double
        public let dropPurpose: String
        public let approved: Bool
    }

    public struct AirborneReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let active: Bool
        public let candidatePlans: [AirborneDropPlan]
        public let approvedPlan: AirborneDropPlan?
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        airReport: AirCampaignDoctrineAI.AirCampaignReport,
        soa: WorldSoA
    ) -> AirborneReport {
        let modernAirborneEra = (ctx.era == .ww2 || ctx.era == .modern) && ctx.airEnabled && airReport.active
        guard modernAirborneEra && airReport.averageWingReadiness >= 0.55 && airReport.estimatedFriendlyAircraft >= 30 else {
            return AirborneReport(
                nationId: ctx.nationId, day: ctx.day, active: false,
                candidatePlans: [], approvedPlan: nil, directives: []
            )
        }

        let enemySet = Set(ctx.enemyNationIndices)
        var candidates = [AirborneDropPlan]()

        for pi in 0..<ctx.provinces.count {
            let p = ctx.provinces[pi]
            guard enemySet.contains(p.controllerIdx) else { continue }
            let dFront = intel.cellsByProvince[pi]?.distanceFromFront ?? 9
            guard dFront >= 1 && dFront <= 2 else { continue }

            let estEnemy = intel.cellsByProvince[pi]?.estimatedEnemyTroops ?? p.enemyTroops
            // 着陆区严防撞敌重兵集团
            guard estEnemy <= 1_200.0 && p.defenseLevel <= 3.5 else { continue }

            let isArt = topology.enemyArticulationProvinces.contains(pi)
            var payoff = fields.encirclement[pi] * 0.75 + fields.opportunity[pi] * 0.45
            var purpose = "敌后纵深机降夺要点"
            if isArt {
                payoff += 48.0
                purpose = "空降奇袭敌割点桥梁，锁死敌前沿补给退路"
            } else if p.terrain.hasMajorRiver {
                payoff += 34.0
                purpose = "空降先占大江渡口桥头堡，接应地面装甲过江"
            } else if p.isPort {
                payoff += 32.0
                purpose = "空降奇袭敌海运补给良港"
            } else if p.isEmptyCity {
                payoff += 38.0
                purpose = "空降突袭敌后无防枢纽城"
            }
            payoff -= estEnemy * 0.02 + p.garrisonTroops * 0.015
            guard payoff >= 52.0 else { continue }

            // 地面会师门禁：寻找 6 天内可强力打通走廊与空降区汇合的地面主力！
            guard let linkArmy = ctx.myArmies.filter({ a in
                !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0
                    && a.healthRatio >= 0.58 && a.troops >= 1_800.0
            }).min(by: { a, b in
                let ta = MultiCorpsSynchronizationAI.estimateMultiHopTravelDays(from: a.provinceIdx, to: pi, army: a, ctx: ctx, soa: soa)
                let tb = MultiCorpsSynchronizationAI.estimateMultiHopTravelDays(from: b.provinceIdx, to: pi, army: b, ctx: ctx, soa: soa)
                return abs(ta - tb) > 0.2 ? ta < tb : Collate.less(a.id, b.id)
            }) else { continue }

            let eta = MultiCorpsSynchronizationAI.estimateMultiHopTravelDays(from: linkArmy.provinceIdx, to: pi, army: linkArmy, ctx: ctx, soa: soa)
            let approved = (eta <= 6.2) && (ctx.powerRatio >= 0.90)

            candidates.append(AirborneDropPlan(
                dropProvinceIdx: pi,
                dropProvinceId: p.id,
                groundLinkupArmyId: linkArmy.id,
                estimatedLinkupDays: eta,
                airReadiness: airReport.averageWingReadiness,
                strategicPayoff: payoff,
                dropPurpose: purpose,
                approved: approved
            ))
        }

        candidates.sort { a, b in
            if a.approved != b.approved { return a.approved }
            if abs(a.strategicPayoff - b.strategicPayoff) > 1e-4 { return a.strategicPayoff > b.strategicPayoff }
            return a.dropProvinceIdx < b.dropProvinceIdx
        }

        let best = candidates.first(where: \.approved)
        var directives = [MilitaryV2.TacticalDirective]()
        if let best {
            // 通知地面会师先锋加速沿走廊突进接应空降区！
            directives.append(MilitaryV2.TacticalDirective(
                armyId: best.groundLinkupArmyId,
                targetProvinceIdx: best.dropProvinceIdx,
                role: .mainSpearhead,
                priority: 82.0,
                isRetreat: false,
                formationHint: "wedge",
                fieldOrderHint: "forcedMarch",
                sourceModule: "AirborneParatroopVerticalEnvelopmentAI",
                rationale: "空地立体协同：地面快速矛头疾进\(ctx.provinces[best.dropProvinceIdx].name)，\(String(format: "%.1f", best.estimatedLinkupDays))日内与空降纵队会师！"
            ))
            if r.regimes.airborneV2.isNull { r.regimes.airborneV2 = .object() }
            let ao = JS.object()
            ao.day = JS(ctx.day)
            ao.dropProvinceId = JS(best.dropProvinceId)
            ao.linkupArmyId = JS(best.groundLinkupArmyId)
            ao.purpose = JS(best.dropPurpose)
            r.regimes.airborneV2[ctx.nationId] = ao
        }

        return AirborneReport(
            nationId: ctx.nationId,
            day: ctx.day,
            active: true,
            candidatePlans: Array(candidates.prefix(5)),
            approvedPlan: best,
            directives: directives
        )
    }
}
