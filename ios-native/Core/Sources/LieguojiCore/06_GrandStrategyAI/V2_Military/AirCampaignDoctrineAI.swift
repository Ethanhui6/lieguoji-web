import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 10：近现代空战学说、前线转场与精准空地/空海支援引擎（Air Campaign Doctrine AI）。
///
/// 严格仅在近现代航空时代（一战 / 二战 / 现代，由 `AirForceKernel.isAirWarfareEnabled` 门控）激活，古代与火药时代零介入！
/// 核心职责：
/// 1. **四大空战学说任务配比（Air Doctrine Priorities）**：
///    - `airSuperiorityFirst`（夺取制空优先）：敌机活跃时先集中歼击机清场与防空压制（SEAD）；
///    - `concentratedCAS`（重点近距密接支援）：我方总攻或星夜解围会战时，把全部强击/战术轰炸机集中投向主攻锋矢与解围战区；
///    - `deepInterdiction`（纵深交通线遮断）：轰炸敌突出部咽喉、割点桥梁与补给港，瘫痪敌军后勤；
///    - `maritimeStrike`（对海制空与反舰掩护）：配合两栖跳岛战役压制敌舰队与护航滩头；
/// 2. **机群战备梯队轮换（Squadron Readiness Rotation）**：
///    - 战备率跌破 32% 的航空联队强制休整补油补弹，绝不在低完好率下盲目送掉珍贵机群；
/// 3. **前沿机场转场与建址建议（Forward Airfield Rebasing）**：
///    - 随战线推进，计算距主攻轴线 1–2 跳的最佳安全己方州，指导前线机场布局与机群前推；
/// 4. **向 `r.regimes.airRequests` 写入高优先级联合作战呼叫**：直接驱动 `AirForceKernel` 在地图上飞出真实的制空/CAS/反舰出击航线！
public enum AirCampaignDoctrineAI {

    // MARK: - 1. 空战强类型数据结构

    public enum AirDoctrineMode: String, Codable, CaseIterable, Sendable {
        case airSuperiorityFirst = "air_superiority_first"
        case concentratedCAS = "concentrated_cas"
        case deepInterdiction = "deep_interdiction"
        case maritimeStrike = "maritime_strike"
        case homelandAirDefense = "homeland_air_defense"
        case reserveConservation = "reserve_conservation"

        public var label: String {
            switch self {
            case .airSuperiorityFirst: return "夺取制空优先"
            case .concentratedCAS:     return "锋矢密接支援"
            case .deepInterdiction:    return "纵深遮断粮道"
            case .maritimeStrike:      return "海空反舰护航"
            case .homelandAirDefense:  return "本土防空拦截"
            case .reserveConservation: return "机群休整保存"
            }
        }
    }

    public struct AirTaskOrder: Equatable, Sendable {
        public let targetProvinceIdx: Int
        public let targetProvinceId: String
        /// `"intercept"` / `"cas"` / `"interdiction"` / `"amphibious_cover"` / `"strategic"`
        public let missionKind: String
        public let priorityScore: Double
        public let recommendedSortieShare: Double
        public let rationale: String
    }

    public struct AirCampaignReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let active: Bool
        public let mode: AirDoctrineMode
        public let estimatedFriendlyAircraft: Int
        public let averageWingReadiness: Double
        public let forwardRebaseProvinceIdx: Int?
        public let taskOrders: [AirTaskOrder]
    }

    // MARK: - 2. 空战战役策划主入口

    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        siegeReport: SiegeReliefGarrisonAI.SiegeReliefReport,
        maritimeReport: MaritimeAmphibiousAI.MaritimeReport
    ) -> AirCampaignReport {
        guard ctx.airEnabled else {
            return AirCampaignReport(
                nationId: ctx.nationId, day: ctx.day, active: false,
                mode: .reserveConservation, estimatedFriendlyAircraft: 0,
                averageWingReadiness: 0.0, forwardRebaseProvinceIdx: nil, taskOrders: []
            )
        }

        // 1. 盘点本国当前活跃空军联队、可用战机与平均战备率
        let (totalAircraft, avgReadiness, activeBases) = inspectNationAirAssets(r, nationId: ctx.nationId)
        guard totalAircraft > 0 || activeBases > 0 else {
            return AirCampaignReport(
                nationId: ctx.nationId, day: ctx.day, active: false,
                mode: .reserveConservation, estimatedFriendlyAircraft: 0,
                averageWingReadiness: 0.0, forwardRebaseProvinceIdx: nil, taskOrders: []
            )
        }

        // 2. 结合空军战备率、战略姿态与当前战区热点确定主导空战学说
        let mode = chooseAirDoctrine(
            ctx: ctx,
            avgReadiness: avgReadiness,
            intel: intel,
            campaign: campaign,
            siegeReport: siegeReport,
            maritimeReport: maritimeReport
        )

        // 3. 依据空战学说生成最多 4 项精准空中出击任务包
        var orders = [AirTaskOrder]()
        var usedProvs = Set<Int>()

        if mode != .reserveConservation {
            // 任务优先级 1：己方正在打星夜解围会战的被围核心州 → 紧急空中支援压制围城敌军！
            for reliefPi in siegeReport.activeReliefTargetProvinces.prefix(2) {
                guard !usedProvs.contains(reliefPi), reliefPi >= 0 && reliefPi < ctx.provinces.count else { continue }
                usedProvs.insert(reliefPi)
                let p = ctx.provinces[reliefPi]
                orders.append(AirTaskOrder(
                    targetProvinceIdx: reliefPi,
                    targetProvinceId: p.id,
                    missionKind: "cas",
                    priorityScore: 98.0,
                    recommendedSortieShare: 0.42,
                    rationale: "紧急对地密接支援\(p.name)解围会战，压制围城敌军火炮与集结部队"
                ))
            }

            // 任务优先级 2：若处于本土防空模式或己都面临威胁 → 优先拦截掩护己方重要枢纽
            if mode == .homelandAirDefense || mode == .airSuperiorityFirst {
                for warn in intel.warnings.prefix(2) where !warn.likelyFeint {
                    let pi = warn.threatenedProvinceIdx
                    guard !usedProvs.contains(pi), pi >= 0 && pi < ctx.provinces.count else { continue }
                    usedProvs.insert(pi)
                    let p = ctx.provinces[pi]
                    orders.append(AirTaskOrder(
                        targetProvinceIdx: pi,
                        targetProvinceId: p.id,
                        missionKind: "intercept",
                        priorityScore: 90.0,
                        recommendedSortieShare: 0.35,
                        rationale: "在\(p.name)战区建立高空拦截网，夺取局部制空权"
                    ))
                }
            }

            // 任务优先级 3：主攻重点轴线（Schwerpunkt / Cannae 钳臂 / 反攻围城点）→ 集中 CAS 撕裂防线！
            for ax in campaign.axes where !ax.isFeintAxis {
                guard let tgt = ax.objectiveChain.first, !usedProvs.contains(tgt), tgt >= 0 && tgt < ctx.provinces.count else { continue }
                usedProvs.insert(tgt)
                let p = ctx.provinces[tgt]
                let kind = (mode == .airSuperiorityFirst && p.defenseLevel < 3.0) ? "intercept" : "cas"
                orders.append(AirTaskOrder(
                    targetProvinceIdx: tgt,
                    targetProvinceId: p.id,
                    missionKind: kind,
                    priorityScore: 86.0,
                    recommendedSortieShare: 0.38,
                    rationale: "配合\(ax.label)在\(p.name)集中近距空中支援，加速破防突破"
                ))
                if orders.count >= 4 { break }
            }

            // 任务优先级 4：纵深补给遮断（轰炸敌方割点桥梁与重兵集结地）
            if orders.count < 4 && (mode == .deepInterdiction || mode == .concentratedCAS) {
                for epi in topology.enemyArticulationProvinces.sorted().prefix(2) {
                    guard !usedProvs.contains(epi), epi >= 0 && epi < ctx.provinces.count else { continue }
                    usedProvs.insert(epi)
                    let p = ctx.provinces[epi]
                    orders.append(AirTaskOrder(
                        targetProvinceIdx: epi,
                        targetProvinceId: p.id,
                        missionKind: "interdiction",
                        priorityScore: 78.0,
                        recommendedSortieShare: 0.25,
                        rationale: "遮断敌割点补给桥梁\(p.name)，迟滞敌援并削弱前线粮弹"
                    ))
                    if orders.count >= 4 { break }
                }
            }

            // 任务优先级 5：配合跨海两栖登陆与海空反舰掩护
            if orders.count < 4, let op = maritimeReport.islandOperations.first {
                let tpi = op.targetProvinceIdx
                if !usedProvs.contains(tpi) && tpi >= 0 && tpi < ctx.provinces.count {
                    usedProvs.insert(tpi)
                    let p = ctx.provinces[tpi]
                    orders.append(AirTaskOrder(
                        targetProvinceIdx: tpi,
                        targetProvinceId: p.id,
                        missionKind: "amphibious_cover",
                        priorityScore: 84.0,
                        recommendedSortieShare: 0.30,
                        rationale: "为跨海夺取\(p.name)的舰队与登陆师提供海空掩护及反舰压制"
                    ))
                }
            }
        }

        orders.sort { a, b in
            if abs(a.priorityScore - b.priorityScore) > 1e-4 { return a.priorityScore > b.priorityScore }
            return a.targetProvinceIdx < b.targetProvinceIdx
        }
        let finalOrders = Array(orders.prefix(4))

        // 4. 选定距主攻重心最近的安全二线己方州作为前沿机场推荐转场基地
        let rebaseIdx = selectForwardAirbaseProvince(ctx: ctx, fields: fields, campaign: campaign)

        // 5. 将精准空战任务回写至 `r.regimes.airRequests[nationId]` 与 `r.regimes.airDoctrineV2[nationId]`
        if !finalOrders.isEmpty {
            if r.regimes.airRequests.isNull { r.regimes.airRequests = .object() }
            let arr = JS.array()
            for ord in finalOrders {
                let req = JS.object()
                req.targetProvId = JS(ord.targetProvinceId)
                req.seaComp = JS(-1)
                req.kind = JS(ord.missionKind)
                req.day = JS(ctx.day)
                req.priority = JS(ord.priorityScore)
                arr.push(req)
            }
            r.regimes.airRequests[ctx.nationId] = arr
        }

        if r.regimes.airDoctrineV2.isNull { r.regimes.airDoctrineV2 = .object() }
        let dObj = JS.object()
        dObj.mode = JS(mode.rawValue)
        dObj.readiness = JS(avgReadiness)
        dObj.aircraft = JS(totalAircraft)
        dObj.day = JS(ctx.day)
        if let rb = rebaseIdx, rb >= 0 && rb < ctx.provinces.count {
            dObj.forwardBaseId = JS(ctx.provinces[rb].id)
        }
        r.regimes.airDoctrineV2[ctx.nationId] = dObj

        return AirCampaignReport(
            nationId: ctx.nationId,
            day: ctx.day,
            active: true,
            mode: mode,
            estimatedFriendlyAircraft: totalAircraft,
            averageWingReadiness: avgReadiness,
            forwardRebaseProvinceIdx: rebaseIdx,
            taskOrders: finalOrders
        )
    }

    // MARK: - 3. 辅助评估工具

    private static func inspectNationAirAssets(_ r: JS, nationId: String) -> (aircraft: Int, avgReadiness: Double, baseCount: Int) {
        guard !r.regimes.isNull else { return (0, 0.0, 0) }
        var total = 0
        var readySum = 0.0
        var wingCount = 0
        var bases = 0

        if !r.regimes.airbases.isNull {
            for pid in r.regimes.airbases.objectKeys {
                let ab = r.regimes.airbases[pid]
                guard !ab.isNull else { continue }
                if ab.nationId.optionalString == nationId || ab.owner.optionalString == nationId {
                    bases += 1
                    let ac = ab.aircraft.safeOptionalInt ?? 0
                    total += ac
                    let rd = ab.readiness.optionalNumber ?? 0.78
                    if ac > 0 {
                        readySum += MilitaryV2.clamp(rd, 0.0, 1.0) * Double(ac)
                        wingCount += ac
                    }
                }
            }
        }
        // 兼容按国家存储的 `airWings` 列表
        if total == 0 && !r.regimes.airWings.isNull {
            let arr = r.regimes.airWings[nationId]
            if arr.isArray {
                for w in arr.asArray {
                    let ac = w.count.safeOptionalInt ?? w.aircraft.safeOptionalInt ?? 0
                    total += ac
                    let rd = w.readiness.optionalNumber ?? 0.75
                    if ac > 0 {
                        readySum += MilitaryV2.clamp(rd, 0.0, 1.0) * Double(ac)
                        wingCount += ac
                    }
                }
            }
        }
        let avgR = wingCount > 0 ? (readySum / Double(wingCount)) : (bases > 0 ? 0.75 : 0.0)
        return (total, MilitaryV2.clamp(avgR, 0.0, 1.0), bases)
    }

    private static func chooseAirDoctrine(
        ctx: MilitaryV2.NationBattleContext,
        avgReadiness: Double,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        siegeReport: SiegeReliefGarrisonAI.SiegeReliefReport,
        maritimeReport: MaritimeAmphibiousAI.MaritimeReport
    ) -> AirDoctrineMode {
        // 机群战备率跌破 32% 强制转入休整保存，防强行出击机群全灭！
        if avgReadiness < 0.32 && siegeReport.activeReliefTargetProvinces.isEmpty {
            return .reserveConservation
        }
        if !siegeReport.activeReliefTargetProvinces.isEmpty {
            return .concentratedCAS
        }
        if !maritimeReport.islandOperations.isEmpty && ctx.aiProfile.amphibiousWeight >= 0.95 {
            return .maritimeStrike
        }
        if ctx.strategicPlan.posture == .strategicDefense || intel.perceivedThreatRatio >= 1.35 {
            return .homelandAirDefense
        }
        if campaign.phase == .shaping || ctx.aiProfile.traits.airSuperiority >= 0.35 {
            return .airSuperiorityFirst
        }
        if campaign.doctrine == .deepGuerrillaRaiding || campaign.doctrine == .fabianLureAndCounterPocket {
            return .deepInterdiction
        }
        return .concentratedCAS
    }

    private static func selectForwardAirbaseProvince(
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan
    ) -> Int? {
        guard let objIdx = campaign.primaryObjectiveProvinceIdx, objIdx >= 0 && objIdx < ctx.provinces.count else {
            return ctx.capitalProvinceIdx
        }
        let obj = ctx.provinces[objIdx]
        var bestIdx = -1
        var bestScore = -1e9
        for p in ctx.provinces where p.controllerIdx == ctx.nationIdx && !p.isUnderSiege && p.enemyTroops <= 50.0 {
            let d = jsHypot(p.x - obj.x, p.y - obj.y)
            guard d <= 260.0 else { continue }
            let sc = fields.stagingRallyScore[p.index] * 0.70 + fields.supplySecurity[p.index] * 0.55 - d * 0.25 - fields.threat[p.index] * 0.45
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestIdx == -1 || p.index < bestIdx)) {
                bestScore = sc
                bestIdx = p.index
            }
        }
        return bestIdx >= 0 ? bestIdx : ctx.capitalProvinceIdx
    }
}
