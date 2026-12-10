import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 12：联军协同分进、名将将格兵法与自适应战史学习引擎（Coalition & Generalship AI）。
///
/// 核心职责：
/// 1. **联军目标去重与分进合击（Allied Target Deconfliction）**：
///    - 扫描所有盟友/附庸/统一战线友军的当前集结与进攻方向，避免三四个盟国把 15 支军团挤死在同一座城下，
///      自动让本国军团转向友军侧翼形成真正的「分进合击」；
/// 2. **盟邦危城跨国救援（Coalition Rescue Expedition）**：
///    - 当自身本土稳固、而重要盟邦都城或战区枢纽遭敌围城告急时，主动派出 1 支联军远征解围队星夜驰援；
/// 3. **六大名将将格体系（Generalship Archetypes）**：
///    - 依据本国最高统帅/元帅/军团名将的军事值、性格特质与时代学说，归纳为六大鲜明将格：
///      「雷霆闪击」「费边老谋」「攻坚巨匠」「铁骑奔袭」「铁壁磐石」「后勤宗师」，动态调制战术风险偏好与撤退阈值；
/// 4. **受阻轴线自适应拉黑学习（Adaptive Stalled-Axis Memory）**：
///    - 在 `r.regimes.generalshipV2[nationId]` 持久化追踪各国对特定硬骨头敌州的久攻不下记录；
///      连续多个周期未能拿下即自动列入临时绕行名单（18 天内不再无脑撞头，改寻翼侧新突破口）。
public enum CoalitionGeneralshipAI {

    // MARK: - 1. 联军与将格强类型结构

    public enum GeneralArchetype: String, Codable, CaseIterable, Sendable {
        case aggressorBlitz = "aggressor_blitz"       // 雷霆闪击：重突击、高容忍风险、疾进直捣黄龙
        case fabianMaster = "fabian_master"           // 费边老谋：善诱敌深入、极重钳形合围与避实击虚
        case siegeEngineer = "siege_engineer"         // 攻坚巨匠：善用重炮、围点打援与系统化拔垒
        case cavalryRaider = "cavalry_raider"         // 铁骑奔袭：善用高速部队穿插断粮与奇袭空城
        case ironDefender = "iron_defender"           // 铁壁磐石：深沟高垒、高预备队、精准反击
        case masterLogistician = "master_logistician" // 后勤宗师：严守补给线与梯队轮换、持久碾压

        public var label: String {
            switch self {
            case .aggressorBlitz:    return "雷霆闪击将格"
            case .fabianMaster:      return "老谋深算将格"
            case .siegeEngineer:     return "攻坚巨匠将格"
            case .cavalryRaider:     return "铁骑奔袭将格"
            case .ironDefender:      return "铁壁磐石将格"
            case .masterLogistician: return "后勤宗师将格"
            }
        }
    }

    public struct GeneralshipProfile: Equatable, Sendable {
        public let archetype: GeneralArchetype
        public let commanderName: String
        public let militarySkill: Int
        /// 相对常规标准的进攻勇气倍率（0.82–1.24）。
        public let boldnessFactor: Double
        /// 翼侧包抄/钳形偏好倍率（0.85–1.35）。
        public let flankPreference: Double
        /// 面对超级要塞时的绕行意愿（0.30–1.0）。
        public let fortBypassTendency: Double
        /// 对盟邦的驰援慷慨度（0.25–0.95）。
        public let coalitionSolidarity: Double
    }

    public struct CoalitionCoordinationReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let generalship: GeneralshipProfile
        /// 盟友已重兵覆盖、本国无需重复扎堆的敌州集合。
        public let allySaturatedEnemyProvinces: Set<Int>
        /// 久攻不下被暂时拉黑绕行的敌州集合。
        public let stalledBlacklistedProvinces: Set<Int>
        /// 盟邦危急请求救援的州索引列表。
        public let alliedRescueTargets: [Int]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 联军协同与将格决策总入口

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> CoalitionCoordinationReport {
        // 1. 解析本国核心统帅将格
        let generalship = resolveGeneralshipProfile(r, ctx: ctx)

        // 2. 识别盟友已重兵覆盖的敌州（避免多国扎堆一格、空出侧翼）
        var allySaturated = Set<Int>()
        for p in ctx.provinces {
            if ctx.enemyNationIndices.contains(p.controllerIdx)
                && p.alliedTroops >= max(3_200.0, (p.enemyTroops + p.garrisonTroops) * 1.45) {
                allySaturated.insert(p.index)
            }
        }

        // 3. 更新并读取「久攻不下轴线自适应记忆」：如果本战役目标已连续受阻 ≥ 10 天，写入临时绕行黑名单
        let blacklisted = updateAndLoadStalledBlacklist(
            r,
            ctx: ctx,
            campaign: campaign,
            soa: soa
        )

        // 4. 扫描盟邦被围危城（尤其是盟邦都城），在本国本土无严重燃眉之急时派 1 支联军远征解围队！
        var rescueTargets = [Int]()
        var directives = [MilitaryV2.TacticalDirective]()
        let myHomeSafe = !ctx.provinces.contains { $0.controllerIdx == ctx.nationIdx && $0.isUnderSiege && ($0.isCapital || fields.threat[$0.index] >= 65.0) }

        if myHomeSafe && !ctx.alliedNationIndices.isEmpty && generalship.coalitionSolidarity >= 0.40 {
            let allySet = Set(ctx.alliedNationIndices)
            let endangeredAllyProvs = ctx.provinces.filter { p in
                allySet.contains(p.controllerIdx) && p.isUnderSiege && (p.isCapital || p.defenseLevel >= 3.0 || p.isPort)
            }.sorted { a, b in
                let sa = (a.isCapital ? 90.0 : 30.0) + (1.0 - a.siegeResistanceRatio) * 45.0
                let sb = (b.isCapital ? 90.0 : 30.0) + (1.0 - b.siegeResistanceRatio) * 45.0
                return abs(sa - sb) > 1e-4 ? sa > sb : a.index < b.index
            }

            if let urgentAlly = endangeredAllyProvs.first {
                rescueTargets.append(urgentAlly.index)
                // 在 240 距离内寻找 1 支健康、非守都城、非交战的机动军团驰援盟友
                if let helper = ctx.myArmies.filter({ a in
                    !a.isManual && !a.isEmbarked && !a.isFighting
                        && a.provinceIdx >= 0 && a.provinceIdx != ctx.capitalProvinceIdx
                        && a.healthRatio >= 0.62 && a.troops >= max(1_200.0, urgentAlly.enemyTroops * 0.55)
                }).min(by: { a, b in
                    let da = jsHypot(a.x - urgentAlly.x, a.y - urgentAlly.y)
                    let db = jsHypot(b.x - urgentAlly.x, b.y - urgentAlly.y)
                    return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
                }) {
                    if jsHypot(helper.x - urgentAlly.x, helper.y - urgentAlly.y) <= 240.0 && helper.provinceIdx != urgentAlly.index {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: helper.id,
                            targetProvinceIdx: urgentAlly.index,
                            role: .reliefColumn,
                            priority: 78.0 * generalship.coalitionSolidarity + 15.0,
                            isRetreat: false,
                            formationHint: "wedge",
                            fieldOrderHint: "forcedMarch",
                            sourceModule: "CoalitionGeneralshipAI",
                            rationale: "联军协同救援：驰援盟邦危城\(urgentAlly.name)，稳固同盟战线"
                        ))
                    }
                }
            }
        }

        // 5. 名将专属个性微调指令：
        //    - 铁骑奔袭将格在存在敌空虚侧翼时，加派 1 支骑兵/机步穿插；
        //    - 攻坚巨匠将格优先确保炮兵紧跟敌主城轴线；
        if generalship.archetype == .cavalryRaider, let weakPi = intel.exposedEnemyWeakPoints.first(where: { !allySaturated.contains($0) && !blacklisted.contains($0) }) {
            let wp = ctx.provinces[weakPi]
            if let fast = ctx.myArmies.first(where: { !$0.isManual && !$0.isEmbarked && !$0.isFighting && $0.tacticalClass == .fastMobile && $0.healthRatio >= 0.60 && $0.provinceIdx >= 0 }) {
                if jsHypot(fast.x - wp.x, fast.y - wp.y) <= 230.0 && fast.provinceIdx != weakPi {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: fast.id,
                        targetProvinceIdx: weakPi,
                        role: .flankingPincer,
                        priority: 74.0,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "CoalitionGeneralshipAI",
                        rationale: "\(generalship.commanderName)（铁骑奔袭）：遣快马奇袭敌弱翼\(wp.name)"
                    ))
                }
            }
        }

        return CoalitionCoordinationReport(
            nationId: ctx.nationId,
            day: ctx.day,
            generalship: generalship,
            allySaturatedEnemyProvinces: allySaturated,
            stalledBlacklistedProvinces: blacklisted,
            alliedRescueTargets: rescueTargets,
            directives: directives
        )
    }

    // MARK: - 3. 名将将格与自适应拉黑记忆工具

    public static func resolveGeneralshipProfile(_ r: JS, ctx: MilitaryV2.NationBattleContext) -> GeneralshipProfile {
        var topCmdName = "中枢统帅"
        var topSkill = Int(ctx.aiProfile.militaryTalent.rounded())
        var tacticTag = ""

        if let cmd = ctx.myArmies.first.flatMap({ MilitaryDoctrines.commander(r, armyId: $0.id) }) {
            topCmdName = cmd.name
            topSkill = max(topSkill, cmd.military)
            tacticTag = cmd.tacticTag
        } else if let nationCmd = Regimes.activeCommander(r, nation: ctx.nationId, enemy: nil) {
            topCmdName = nationCmd.name
            topSkill = max(topSkill, Int(nationCmd.combatBonusPct) + 65)
        }

        let doc = MilitaryDoctrines.doctrine(r, nationId: ctx.nationId)
        let traits = ctx.aiProfile.traits

        let archetype: GeneralArchetype
        if tacticTag.contains("闪电") || tacticTag.contains("突破") || doc.id == .blitzkrieg || doc.id == .deepBattle || traits.blitzkrieg >= 0.42 {
            archetype = .aggressorBlitz
        } else if tacticTag.contains("天炉") || tacticTag.contains("诱敌") || tacticTag.contains("合围") || (topSkill >= 76 && traits.dominant != .defensive) {
            archetype = .fabianMaster
        } else if tacticTag.contains("炮") || tacticTag.contains("攻城") || doc.siegeBonusPct >= 14.0 {
            archetype = .siegeEngineer
        } else if tacticTag.contains("骑") || tacticTag.contains("游击") || traits.guerrilla >= 0.35 {
            archetype = .cavalryRaider
        } else if tacticTag.contains("防") || tacticTag.contains("坚守") || traits.defensive >= 0.38 {
            archetype = .ironDefender
        } else {
            archetype = .masterLogistician
        }

        let skillBonus = MilitaryV2.clamp(Double(topSkill - 55) / 100.0, -0.15, 0.25)
        switch archetype {
        case .aggressorBlitz:
            return GeneralshipProfile(archetype: archetype, commanderName: topCmdName, militarySkill: topSkill, boldnessFactor: 1.18 + skillBonus * 0.25, flankPreference: 1.15, fortBypassTendency: 0.78, coalitionSolidarity: 0.52)
        case .fabianMaster:
            return GeneralshipProfile(archetype: archetype, commanderName: topCmdName, militarySkill: topSkill, boldnessFactor: 0.96 + skillBonus * 0.20, flankPreference: 1.35, fortBypassTendency: 0.92, coalitionSolidarity: 0.65)
        case .siegeEngineer:
            return GeneralshipProfile(archetype: archetype, commanderName: topCmdName, militarySkill: topSkill, boldnessFactor: 1.04 + skillBonus * 0.20, flankPreference: 0.92, fortBypassTendency: 0.35, coalitionSolidarity: 0.60)
        case .cavalryRaider:
            return GeneralshipProfile(archetype: archetype, commanderName: topCmdName, militarySkill: topSkill, boldnessFactor: 1.10 + skillBonus * 0.20, flankPreference: 1.32, fortBypassTendency: 0.95, coalitionSolidarity: 0.48)
        case .ironDefender:
            return GeneralshipProfile(archetype: archetype, commanderName: topCmdName, militarySkill: topSkill, boldnessFactor: 0.86 + skillBonus * 0.15, flankPreference: 0.95, fortBypassTendency: 0.80, coalitionSolidarity: 0.78)
        case .masterLogistician:
            return GeneralshipProfile(archetype: archetype, commanderName: topCmdName, militarySkill: topSkill, boldnessFactor: 0.98 + skillBonus * 0.20, flankPreference: 1.08, fortBypassTendency: 0.74, coalitionSolidarity: 0.72)
        }
    }

    private static func updateAndLoadStalledBlacklist(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> Set<Int> {
        if r.regimes.generalshipV2.isNull { r.regimes.generalshipV2 = .object() }
        if r.regimes.generalshipV2[ctx.nationId].isNull { r.regimes.generalshipV2[ctx.nationId] = .object() }
        let rec = r.regimes.generalshipV2[ctx.nationId]
        if rec.blacklist.isNull { rec.blacklist = .object() }

        // 若主攻方向已连续受阻 ≥ 10 天且当前主目标仍是敌方高防州，将其加入 18 天绕行名单
        if campaign.stalledDays >= 10, let objIdx = campaign.primaryObjectiveProvinceIdx,
           objIdx >= 0 && objIdx < ctx.provinces.count {
            let p = ctx.provinces[objIdx]
            if ctx.enemyNationIndices.contains(p.controllerIdx) && !p.isEmptyCity && p.defenseLevel >= 2.5 {
                rec.blacklist[p.id] = JS(ctx.day + 18)
            }
        }

        // 清理过期条目并返回仍在绕行期内的州索引集合
        var active = Set<Int>()
        for pid in rec.blacklist.objectKeys {
            let untilDay = rec.blacklist[pid].safeOptionalInt ?? 0
            if untilDay <= ctx.day {
                rec.blacklist.delete(pid)
            } else if let pi = soa.provIndex[pid] {
                active.insert(pi)
            }
        }
        return active
    }
}
