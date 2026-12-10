import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 4：八大战役兵法学说与六阶段战役状态机引擎（Campaign Doctrine Planner AI）。
///
/// 核心职责：
/// 让 AI 不再是「所有部队一窝蜂直线撞向最近敌州」，而是真正依据兵力比、时代、地形、名将性格与战区拓扑，
/// 择优选定八大经典战役兵法之一，并按「集结展开 → 佯动塑势 → 主力总攻 → 纵深扩张 → 巩固收口 / 转轴换向」六阶段推进：
/// 1. **双翼钳形合围（Cannae Pincer）**：中路铁砧牵制 + 左右两翼高速锋矢向敌后封口会师；
/// 2. **重点闪击突破（Schwerpunkt Blitz）**：集中重装与突击师撕开最薄弱走廊，第二梯队顺走廊直捣敌都；
/// 3. **诱敌深入反包围（Fabian Lure & Counter-Pocket）**：前沿主动示弱诱敌突入，两侧伏兵合围反杀；
/// 4. **险隘纵深梯次防御（Echelon River/Mountain Defense）**：一线凭江/山关迟滞 + 二线高防堡垒主阵地 + 机动反击队；
/// 5. **声东击西佯攻转主攻（Feint & Main-Axis Surprise）**：偏师在次要翼侧大张旗鼓佯攻吸引敌援，主力突袭另一翼空虚口；
/// 6. **坚壁清野消耗持久战（Scorched-Earth Attrition）**：在敌进军路上焦土断粮迟滞，保存主力拖垮强敌补给；
/// 7. **内线机动各各击破（Interior-Lines Defeat-in-Detail）**：多线作战时次线仅留少部守险，集中 75% 主力速决弱敌一翼再回师转战；
/// 8. **纵深断粮游击破袭（Deep Guerrilla Raiding）**：避敌主力，以轻骑/机步专挑空城、敌后粮仓与补给咽喉破袭。
public enum CampaignDoctrinePlannerAI {

    // MARK: - 1. 强类型战役蓝图

    /// 单条战役主攻或钳形轴线定义。
    public struct CampaignAxis: Equatable, Sendable {
        public let axisId: String
        public let label: String
        public let role: MilitaryV2.ArmyOperationalRole
        public let theaterId: Int
        public let wing: FrontlineTopologyAI.SectorWing
        /// 集结出发州（己方前沿或二线安全集结点）。
        public let stagingProvinceIdx: Int
        /// 轴线依次推进的目标州序列（最多 4 跳）。
        public let objectiveChain: [Int]
        /// 本轴线期望投入的兵力占比（0.05–0.70）。
        public let desiredForceShare: Double
        /// 是否属于佯攻/牵制轴线（吸引敌军注意力，不死磕强攻）。
        public let isFeintAxis: Bool
    }

    /// 持久化跨日战役状态记忆（存于 `r.regimes.campaignV2[nationId]`，实现真正的阶段推进与受阻转轴）。
    public struct PersistedCampaignMemory: Equatable, Sendable {
        public let doctrine: MilitaryV2.OperationalDoctrine
        public let phase: MilitaryV2.CampaignPhase
        public let startedDay: Int
        public let phaseEnteredDay: Int
        public let primaryTheaterId: Int
        public let primaryTargetProvinceId: String
        public let baselineEnemyProvinces: Int
        public let stalledDays: Int
        public let pivotCount: Int
    }

    /// 当日完整的国家战役总方案（由全套下层角色分配、合围、微操与演出模块共享）。
    public struct OperationalCampaignPlan: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let doctrine: MilitaryV2.OperationalDoctrine
        public let phase: MilitaryV2.CampaignPhase
        public let primaryTheaterId: Int
        public let secondaryTheaterIds: [Int]
        public let axes: [CampaignAxis]
        /// 重点固守的防线州集合（梯防一线/二线或佯攻后方锚点）。
        public let anchorDefenseProvinces: [Int]
        /// 焦土清野或迟滞消耗目标州（适用于诱敌深入与焦土持久战）。
        public let delayScorchedProvinces: [Int]
        /// 推荐战略预备队兵力占比（0.14–0.30）。
        public let reserveRatio: Double
        /// 本战役核心目标州（供解围/合围/空海协同对齐）。
        public let primaryObjectiveProvinceIdx: Int?
        /// 战役阶段简述（供 `BattleSpectacleExplainAI` 渲染战局演出标签）。
        public let headline: String
        /// 是否处于本轮刚触发的「主动转轴换向」（攻势受阻后切换打击方向）。
        public let justPivoted: Bool
        /// 连续受阻天数。
        public let stalledDays: Int
    }

    // MARK: - 2. 战役总策划入口

    /// 综合情报、拓扑与势场，选定或延续八大战役兵法，推进六阶段状态机并生成全部作战轴线。
    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> OperationalCampaignPlan {
        let day = ctx.day
        let prevMem = loadMemory(r, nationId: ctx.nationId)
        let currentEnemyOwned = countEnemyOwnedProvinces(ctx: ctx)

        // 1. 评分八大兵法学说，结合历史记忆防频繁朝令夕改（除非持续受阻 ≥ 12 天或态势剧变）
        let doctrineScores = scoreAllDoctrines(ctx: ctx, intel: intel, topology: topology, fields: fields)
        let bestCandidate = doctrineScores.max { a, b in
            if abs(a.value - b.value) > 1e-4 { return a.value < b.value }
            return a.key.rawValue > b.key.rawValue
        }?.key ?? .schwerpunktBreakthrough

        // 2. 评估阶段跃迁与是否需要主动「转轴换向（Pivot）」
        var chosenDoctrine = bestCandidate
        var nextPhase: MilitaryV2.CampaignPhase = .preparation
        var startedDay = day
        var phaseEnteredDay = day
        var stalledDays = 0
        var pivotCount = 0
        var justPivoted = false
        var baseEnemyProvs = currentEnemyOwned

        if let mem = prevMem {
            let age = max(0, day - mem.startedDay)
            let phaseAge = max(0, day - mem.phaseEnteredDay)
            let madeProgress = currentEnemyOwned < mem.baselineEnemyProvinces
            let lostGround = currentEnemyOwned > mem.baselineEnemyProvinces + 1
            stalledDays = madeProgress ? 0 : (mem.stalledDays + max(1, min(3, day - mem.phaseEnteredDay == 0 ? 1 : 2)))
            pivotCount = mem.pivotCount
            baseEnemyProvs = madeProgress ? currentEnemyOwned : mem.baselineEnemyProvinces

            let prevScore = doctrineScores[mem.doctrine] ?? 0.0
            let bestScore = doctrineScores[bestCandidate] ?? 0.0
            let cycleDays = ctx.eraProfile.campaignCycleDays

            // 保持原战役学说的惯性，仅在态势剧变（差值 > 24）、失地过多或受阻满周期时换法
            let shouldSwitchDoctrine = (bestScore > prevScore + 24.0 && age >= 8)
                || (lostGround && mem.doctrine.isOffensive && !bestCandidate.isOffensive)
                || (stalledDays >= max(14, cycleDays / 2) && bestCandidate != mem.doctrine)

            if shouldSwitchDoctrine {
                chosenDoctrine = bestCandidate
                nextPhase = .preparation
                startedDay = day
                phaseEnteredDay = day
                stalledDays = 0
                pivotCount += 1
                justPivoted = true
                baseEnemyProvs = currentEnemyOwned
            } else {
                chosenDoctrine = mem.doctrine
                startedDay = mem.startedDay
                let transition = advancePhase(
                    current: mem.phase,
                    doctrine: chosenDoctrine,
                    phaseAge: phaseAge,
                    stalledDays: stalledDays,
                    madeProgress: madeProgress,
                    lostGround: lostGround,
                    ctx: ctx,
                    topology: topology
                )
                nextPhase = transition.phase
                phaseEnteredDay = (transition.phase == mem.phase) ? mem.phaseEnteredDay : day
                if transition.phase == .pivot {
                    justPivoted = true
                    pivotCount += 1
                    stalledDays = 0
                }
            }
        } else {
            // 全新开战：若我方已具备明显优势且兵力已在前沿，直接进入塑势/总攻；否则先集结展开
            let frontReadiness = frontReadinessScore(ctx: ctx, topology: topology)
            nextPhase = (frontReadiness >= 0.65 && ctx.powerRatio >= 1.15) ? .shaping : .preparation
        }

        // 3. 选定主战区与次要牵制战区（若刚发生转轴，刻意避开上次受阻战区/翼侧！）
        let sortedTheaters = topology.theaters.sorted { a, b in
            if abs(a.theaterImportanceWeight - b.theaterImportanceWeight) > 1e-4 {
                return a.theaterImportanceWeight > b.theaterImportanceWeight
            }
            return a.theaterId < b.theaterId
        }
        let primaryTheater: FrontlineTopologyAI.TheaterRegion? = {
            if justPivoted, let mem = prevMem, sortedTheaters.count >= 2 {
                if let alt = sortedTheaters.first(where: { $0.theaterId != mem.primaryTheaterId }) {
                    return alt
                }
            }
            return sortedTheaters.first
        }()
        let primaryTheaterId = primaryTheater?.theaterId ?? 0
        let secondaryTheaterIds = sortedTheaters.filter { $0.theaterId != primaryTheaterId }.map(\.theaterId)

        // 4. 依选定兵法学说生成精确的战役轴线、防线锚点与焦土迟滞区
        let built = buildDoctrinePlan(
            doctrine: chosenDoctrine,
            phase: nextPhase,
            primaryTheater: primaryTheater,
            allTheaters: sortedTheaters,
            justPivoted: justPivoted,
            pivotCount: pivotCount,
            ctx: ctx,
            intel: intel,
            topology: topology,
            fields: fields,
            soa: soa
        )

        let primaryObjIdx = built.axes.first(where: { !$0.isFeintAxis })?.objectiveChain.first
            ?? built.axes.first?.objectiveChain.first
            ?? primaryTheater?.optimalAdvanceCorridor.first
        let primaryObjPid = primaryObjIdx.flatMap { $0 >= 0 && $0 < ctx.provinces.count ? ctx.provinces[$0].id : nil } ?? ""

        // 5. 持久化跨日战役状态
        let nextMem = PersistedCampaignMemory(
            doctrine: chosenDoctrine,
            phase: nextPhase,
            startedDay: startedDay,
            phaseEnteredDay: phaseEnteredDay,
            primaryTheaterId: primaryTheaterId,
            primaryTargetProvinceId: primaryObjPid,
            baselineEnemyProvinces: baseEnemyProvs,
            stalledDays: stalledDays,
            pivotCount: pivotCount
        )
        saveMemory(r, nationId: ctx.nationId, mem: nextMem)

        let objName = primaryObjIdx.flatMap { $0 >= 0 && $0 < ctx.provinces.count ? ctx.provinces[$0].name : nil } ?? "前沿战区"
        let headline = "\(chosenDoctrine.title) · \(nextPhase.label)（指向\(objName)）"

        return OperationalCampaignPlan(
            nationId: ctx.nationId,
            day: day,
            doctrine: chosenDoctrine,
            phase: nextPhase,
            primaryTheaterId: primaryTheaterId,
            secondaryTheaterIds: secondaryTheaterIds,
            axes: built.axes,
            anchorDefenseProvinces: built.anchors,
            delayScorchedProvinces: built.scorched,
            reserveRatio: built.reserveRatio,
            primaryObjectiveProvinceIdx: primaryObjIdx,
            headline: headline,
            justPivoted: justPivoted,
            stalledDays: stalledDays
        )
    }

    // MARK: - 3. 八大战役学说综合适配评分器

    public static func scoreAllDoctrines(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields
    ) -> [MilitaryV2.OperationalDoctrine: Double] {
        var scores: [MilitaryV2.OperationalDoctrine: Double] = [:]
        let ratio = ctx.powerRatio
        let talent = ctx.aiProfile.militaryTalent
        let traits = ctx.aiProfile.traits
        let posture = ctx.strategicPlan.posture

        // 统计己方高速部队、炮兵与地形特征占比
        let totalMy = max(1.0, ctx.myTotalTroops)
        let fastTroops = ctx.myArmies.filter { $0.tacticalClass == .fastMobile }.reduce(0.0) { $0 + $1.troops }
        let shockTroops = ctx.myArmies.filter { $0.tacticalClass == .heavyShock || $0.tacticalClass == .eliteGuard }.reduce(0.0) { $0 + $1.troops }
        let fastShare = fastTroops / totalMy
        let shockShare = shockTroops / totalMy

        let frontList = topology.theaters.flatMap(\.friendlyFrontProvinces)
        let enemyFrontList = topology.theaters.flatMap(\.enemyFrontProvinces)
        let roughFrontFrac: Double = {
            guard !frontList.isEmpty else { return 0.25 }
            let rough = frontList.filter { ctx.provinces[$0].terrain.isChokepointTerrain }.count
            return Double(rough) / Double(frontList.count)
        }()
        let openEnemyFrac: Double = {
            guard !enemyFrontList.isEmpty else { return 0.5 }
            let open = enemyFrontList.filter { !ctx.provinces[$0].terrain.isMountain && ctx.provinces[$0].defenseLevel < 3.5 }.count
            return Double(open) / Double(enemyFrontList.count)
        }()
        let hasEnemySalient = topology.frontNodes.values.contains { !$0.isFriendly && $0.pocketVulnerability >= 0.55 }
        let hasSuperFortAhead = topology.theaters.flatMap(\.sectors).contains { $0.hasSuperFortress }
        let enemyInvading = intel.dossiers.values.contains { $0.inferredIntent == .imminentInvasion }
        let enemySupplyWeak = intel.dossiers.values.contains { $0.supplyVulnerability >= 0.42 }

        // 1. 双翼钳形合围（Cannae）：优势或均势 + 高才 + 具备两翼或敌突出部 + 机动兵力充足
        var cannae = 40.0
        if ratio >= 0.95 { cannae += 22.0 }
        if ratio >= 1.25 { cannae += 14.0 }
        cannae += fastShare * 38.0
        cannae += (talent >= 65.0 ? 18.0 : (talent >= 50.0 ? 8.0 : -8.0))
        if hasEnemySalient { cannae += 26.0 * ctx.eraProfile.encirclementAffinity }
        if hasSuperFortAhead { cannae += 16.0 } // 面对超级要塞优先绕两翼包抄
        if openEnemyFrac >= 0.50 { cannae += 12.0 }
        if posture == .strategicDefense || posture == .recuperate { cannae -= 28.0 }
        scores[.cannaeDoubleEnvelopment] = cannae

        // 2. 重点闪击突破（Schwerpunkt）：强攻优势 + 突击/闪击学说 + 走廊通畅
        var blitz = 42.0
        if ratio >= 1.05 { blitz += 24.0 }
        if ratio >= 1.45 { blitz += 18.0 }
        blitz += (fastShare + shockShare) * 32.0
        blitz += traits.blitzkrieg * 40.0
        if openEnemyFrac >= 0.45 { blitz += 15.0 }
        if ctx.era == .ww2 || ctx.era == .modern { blitz += 14.0 }
        if posture == .allOutOffensive { blitz += 18.0 }
        if posture == .strategicDefense || posture == .recuperate { blitz -= 32.0 }
        scores[.schwerpunktBreakthrough] = blitz

        // 3. 诱敌深入反包围（Fabian Lure）：略微劣势或均势 + 敌势头凶猛 + 高才统帅
        var fabian = 30.0
        if ratio >= 0.65 && ratio <= 1.15 { fabian += 24.0 }
        if enemyInvading { fabian += 22.0 }
        if talent >= 62.0 { fabian += 18.0 }
        if ctx.provinces.filter({ $0.controllerIdx == ctx.nationIdx }).count >= 8 { fabian += 14.0 } // 需具备战略纵深
        fabian += traits.defensive * 20.0 + traits.guerrilla * 18.0
        if posture == .allOutOffensive && ratio >= 1.45 { fabian -= 25.0 }
        scores[.fabianLureAndCounterPocket] = fabian

        // 4. 险隘纵深梯次防御（Echelon Defense）：劣势防守 + 多山地/大河/要塞 + 防御学说
        var echelon = 34.0
        if ratio < 0.95 { echelon += 28.0 + (0.95 - ratio) * 35.0 }
        echelon += roughFrontFrac * 36.0
        echelon += traits.defensive * 42.0
        if posture == .strategicDefense || posture == .recuperate { echelon += 26.0 }
        if ctx.era == .ww1 { echelon += 16.0 }
        if posture == .allOutOffensive && ratio >= 1.35 { echelon -= 30.0 }
        scores[.echelonRiverMountainDefense] = echelon

        // 5. 声东击西佯攻转主攻（Feint & Surprise）：多区段战线 + 均势僵持 + 中高将领才能
        var feint = 32.0
        let multiSector = topology.theaters.contains { $0.sectors.count >= 2 }
        if multiSector { feint += 20.0 }
        if ratio >= 0.85 && ratio <= 1.35 { feint += 18.0 }
        if hasSuperFortAhead { feint += 22.0 } // 正面坚城难啃，最宜声东击西
        if talent >= 58.0 { feint += 18.0 }
        if posture == .focusedBreakthrough { feint += 15.0 }
        scores[.feintAndMainAxisSurprise] = feint

        // 6. 坚壁清野消耗持久战（Scorched-Earth Attrition）：悬殊劣势 + 严冬或强敌后勤吃紧 + 纵深较大
        var scorched = 22.0
        if ratio < 0.72 { scorched += 34.0 + (0.72 - ratio) * 40.0 }
        if enemySupplyWeak { scorched += 22.0 }
        if WorldSeason.of(month: ctx.month) == .winter { scorched += 18.0 }
        if posture == .recuperate || posture == .strategicDefense { scorched += 20.0 }
        if ratio >= 1.15 { scorched -= 32.0 }
        scores[.scorchedEarthAttrition] = scorched

        // 7. 内线机动各各击破（Interior Lines）：真正多线作战且具内线几何优势（拿破仑式中央位置！）
        var interior = 20.0
        if topology.activeFrontCount >= 2 { interior += 34.0 }
        if topology.hasInteriorLinesAdvantage { interior += 30.0 }
        if talent >= 60.0 { interior += 16.0 }
        if fastShare >= 0.20 { interior += 14.0 }
        if topology.activeFrontCount <= 1 { interior -= 28.0 }
        scores[.interiorLinesDefeatInDetail] = interior

        // 8. 纵深断粮游击破袭（Deep Guerrilla）：游击学说 / 劣势高机动 / 敌后勤脆弱
        var guerrilla = 20.0
        guerrilla += traits.guerrilla * 48.0
        guerrilla += fastShare * 30.0
        if enemySupplyWeak { guerrilla += 24.0 }
        if ratio < 0.85 { guerrilla += 18.0 }
        if ratio >= 1.40 && traits.guerrilla < 0.30 { guerrilla -= 26.0 }
        scores[.deepGuerrillaRaiding] = guerrilla

        // 加入极温和的确定性个性扰动（高才几乎无噪声，庸才小幅波动）
        for doc in MilitaryV2.OperationalDoctrine.allCases {
            let jitter = MilitaryV2.deterministicSigned("\(ctx.nationId)|doc|\(doc.rawValue)", day: ctx.day / 15, salt: 0x33A1)
            let noiseAmp = MilitaryV2.lerp(9.0, 2.0, MilitaryV2.clamp((talent - 30.0) / 65.0, 0.0, 1.0))
            scores[doc, default: 0.0] += jitter * noiseAmp
        }
        return scores
    }

    // MARK: - 4. 六阶段战役状态机推进

    private static func advancePhase(
        current: MilitaryV2.CampaignPhase,
        doctrine: MilitaryV2.OperationalDoctrine,
        phaseAge: Int,
        stalledDays: Int,
        madeProgress: Bool,
        lostGround: Bool,
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis
    ) -> (phase: MilitaryV2.CampaignPhase, reason: String) {
        let ready = frontReadinessScore(ctx: ctx, topology: topology)
        let cycle = ctx.eraProfile.campaignCycleDays

        switch current {
        case .preparation:
            if ready >= 0.58 || phaseAge >= 5 {
                return (.shaping, "前线集结完毕，转入佯动塑势")
            }
            return (.preparation, "继续前沿兵力展开")

        case .shaping:
            if doctrine == .feintAndMainAxisSurprise {
                if phaseAge >= 4 || madeProgress {
                    return (.mainAssault, "佯攻已吸引敌援，主力突击轴线全线出击")
                }
            } else if phaseAge >= 3 || ready >= 0.72 {
                return (.mainAssault, "塑势完成，主力发起总攻")
            }
            return (.shaping, "持续炮火压制与侧翼塑势")

        case .mainAssault:
            if madeProgress && ctx.powerRatio >= 0.95 {
                return (.exploitation, "撕开敌防线缺口，投入快速二梯队纵深扩张")
            }
            if stalledDays >= max(9, cycle / 3) && !madeProgress {
                return (.pivot, "正面攻势受阻，主动转移主攻翼侧")
            }
            if lostGround && !doctrine.isOffensive {
                return (.consolidation, "前沿承压，转入纵深收口稳线")
            }
            if phaseAge >= max(10, cycle / 2) {
                return (.consolidation, "总攻告一段落，整补巩固战果")
            }
            return (.mainAssault, "主力持续突击")

        case .exploitation:
            if !madeProgress && phaseAge >= 6 {
                return (.consolidation, "扩张势头放缓，巩固新占城防与粮道")
            }
            if ready < 0.44 || phaseAge >= 10 {
                return (.consolidation, "部队疲劳补给拉长，转入巩固收口")
            }
            return (.exploitation, "乘胜追击扩大突破口")

        case .consolidation:
            if phaseAge >= 5 && ready >= 0.56 {
                return (.preparation, "新占区巩固完成，筹备新一轮战役")
            }
            return (.consolidation, "巩固城防、恢复士气与补给")

        case .pivot:
            if phaseAge >= 3 {
                return (.shaping, "已完成转轴兵力调动，在新方向塑势")
            }
            return (.pivot, "重整攻击方向")
        }
    }

    // MARK: - 5. 八大兵法专属轴线与防线构造器

    private struct BuiltDoctrineGeometry {
        let axes: [CampaignAxis]
        let anchors: [Int]
        let scorched: [Int]
        let reserveRatio: Double
    }

    private static func buildDoctrinePlan(
        doctrine: MilitaryV2.OperationalDoctrine,
        phase: MilitaryV2.CampaignPhase,
        primaryTheater: FrontlineTopologyAI.TheaterRegion?,
        allTheaters: [FrontlineTopologyAI.TheaterRegion],
        justPivoted: Bool,
        pivotCount: Int,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> BuiltDoctrineGeometry {
        guard let th = primaryTheater else {
            return BuiltDoctrineGeometry(axes: [], anchors: [], scorched: [], reserveRatio: ctx.eraProfile.recommendedReserveShare)
        }

        let enemyList = th.enemyFrontProvinces
        let friendlyList = th.friendlyFrontProvinces
        let sectors = th.sectors

        // 按进攻适宜度排好区段（若发生转轴，轮换选择第二顺位区段避免反复撞墙）
        let offSectors = sectors.sorted { a, b in
            if abs(a.offensiveSuitability - b.offensiveSuitability) > 1e-4 { return a.offensiveSuitability > b.offensiveSuitability }
            return a.sectorId < b.sectorId
        }
        let primaryOffSector: FrontlineTopologyAI.FrontSector? = {
            guard !offSectors.isEmpty else { return nil }
            if (justPivoted || phase == .pivot) && offSectors.count >= 2 {
                return offSectors[pivotCount % min(2, offSectors.count)]
            }
            return offSectors[0]
        }()

        // 通用己方关键防御锚点（都城门户、割点、高防要塞、山地津渡）
        let defaultAnchors = selectDefenseAnchors(theater: th, topology: topology, ctx: ctx, limit: 6)

        switch doctrine {
        case .cannaeDoubleEnvelopment:
            // 双翼钳形合围：选左右最弱双翼做钳臂，中路弱兵牵制敌主力，指向敌突出部背后或割点封口
            let leftWing = sectors.first { $0.wing == .leftWing } ?? offSectors.first
            let rightWing = sectors.first { $0.wing == .rightWing } ?? (offSectors.count > 1 ? offSectors[1] : offSectors.first)
            let centerWing = sectors.first { $0.wing == .center }

            var axes = [CampaignAxis]()
            if let lw = leftWing {
                let targets = pickSectorTargets(sector: lw, fields: fields, preferEncirclement: true, limit: 3, ctx: ctx, soa: soa)
                let stage = pickBestStaging(near: targets.first ?? -1, candidates: lw.friendlyProvinces.isEmpty ? friendlyList : lw.friendlyProvinces, fields: fields, ctx: ctx)
                if !targets.isEmpty, stage >= 0 {
                    axes.append(CampaignAxis(
                        axisId: "cannae_left", label: "左翼钳臂", role: .flankingPincer,
                        theaterId: th.theaterId, wing: lw.wing, stagingProvinceIdx: stage,
                        objectiveChain: targets, desiredForceShare: 0.34, isFeintAxis: false
                    ))
                }
            }
            if let rw = rightWing, rw.sectorId != leftWing?.sectorId {
                let targets = pickSectorTargets(sector: rw, fields: fields, preferEncirclement: true, limit: 3, ctx: ctx, soa: soa)
                let stage = pickBestStaging(near: targets.first ?? -1, candidates: rw.friendlyProvinces.isEmpty ? friendlyList : rw.friendlyProvinces, fields: fields, ctx: ctx)
                if !targets.isEmpty, stage >= 0 {
                    axes.append(CampaignAxis(
                        axisId: "cannae_right", label: "右翼钳臂", role: .flankingPincer,
                        theaterId: th.theaterId, wing: rw.wing, stagingProvinceIdx: stage,
                        objectiveChain: targets, desiredForceShare: 0.34, isFeintAxis: false
                    ))
                }
            }
            if let cw = centerWing {
                let targets = pickSectorTargets(sector: cw, fields: fields, preferEncirclement: false, limit: 2, ctx: ctx, soa: soa)
                let stage = pickBestStaging(near: targets.first ?? -1, candidates: cw.friendlyProvinces.isEmpty ? friendlyList : cw.friendlyProvinces, fields: fields, ctx: ctx)
                if !targets.isEmpty, stage >= 0 {
                    axes.append(CampaignAxis(
                        axisId: "cannae_anvil", label: "中路铁砧牵制", role: .pinningFixer,
                        theaterId: th.theaterId, wing: .center, stagingProvinceIdx: stage,
                        objectiveChain: targets, desiredForceShare: 0.16, isFeintAxis: true
                    ))
                }
            }
            return BuiltDoctrineGeometry(axes: axes, anchors: defaultAnchors, scorched: [], reserveRatio: 0.16)

        case .schwerpunktBreakthrough:
            // 中央重点闪击突破：62% 精锐砸开最优直捣都城走廊 + 18% 翼侧护翼防反包抄
            var axes = [CampaignAxis]()
            let corridor = th.optimalAdvanceCorridor.isEmpty
                ? pickSectorTargets(sector: primaryOffSector, fallbackEnemy: enemyList, fields: fields, preferEncirclement: false, limit: 4, ctx: ctx, soa: soa)
                : Array(th.optimalAdvanceCorridor.prefix(4))
            let mainStage = pickBestStaging(near: corridor.first ?? -1, candidates: friendlyList, fields: fields, ctx: ctx)
            if !corridor.isEmpty, mainStage >= 0 {
                axes.append(CampaignAxis(
                    axisId: "schwerpunkt_main", label: "重点突破主锋", role: .mainSpearhead,
                    theaterId: th.theaterId, wing: primaryOffSector?.wing ?? .center,
                    stagingProvinceIdx: mainStage, objectiveChain: corridor,
                    desiredForceShare: 0.58, isFeintAxis: false
                ))
            }
            if let flankSec = offSectors.first(where: { $0.sectorId != primaryOffSector?.sectorId }) {
                let fTargets = pickSectorTargets(sector: flankSec, fields: fields, preferEncirclement: true, limit: 2, ctx: ctx, soa: soa)
                let fStage = pickBestStaging(near: fTargets.first ?? -1, candidates: flankSec.friendlyProvinces.isEmpty ? friendlyList : flankSec.friendlyProvinces, fields: fields, ctx: ctx)
                if !fTargets.isEmpty, fStage >= 0 {
                    axes.append(CampaignAxis(
                        axisId: "schwerpunkt_flank", label: "护翼掩护纵队", role: .flankingPincer,
                        theaterId: th.theaterId, wing: flankSec.wing, stagingProvinceIdx: fStage,
                        objectiveChain: fTargets, desiredForceShare: 0.22, isFeintAxis: false
                    ))
                }
            }
            return BuiltDoctrineGeometry(axes: axes, anchors: defaultAnchors, scorched: [], reserveRatio: 0.20)

        case .fabianLureAndCounterPocket:
            // 诱敌深入反包：识别敌军正突入的高危区段，侧翼反打其身后补给颈部，前沿低防区实施焦土迟滞
            var axes = [CampaignAxis]()
            let scorchedTargets = friendlyList
                .filter { ctx.provinces[$0].defenseLevel <= 2.0 && !ctx.provinces[$0].isCapital && fields.threat[$0] >= 35.0 }
                .prefix(3)
            let counterTargets = enemyList.sorted { a, b in
                let sa = fields.encirclement[a] * 1.3 + fields.opportunity[a] * 0.7 - fields.fortResistance[a] * 0.6
                let sb = fields.encirclement[b] * 1.3 + fields.opportunity[b] * 0.7 - fields.fortResistance[b] * 0.6
                return abs(sa - sb) > 1e-4 ? sa > sb : a < b
            }
            let strikeChain = Array(counterTargets.prefix(3))
            let stage = pickBestStaging(near: strikeChain.first ?? -1, candidates: friendlyList, fields: fields, ctx: ctx)
            if !strikeChain.isEmpty, stage >= 0 {
                axes.append(CampaignAxis(
                    axisId: "fabian_counter", label: "侧翼反包口袋", role: .flankingPincer,
                    theaterId: th.theaterId, wing: primaryOffSector?.wing ?? .leftWing,
                    stagingProvinceIdx: stage, objectiveChain: strikeChain,
                    desiredForceShare: 0.36, isFeintAxis: false
                ))
            }
            return BuiltDoctrineGeometry(
                axes: axes,
                anchors: defaultAnchors,
                scorched: Array(scorchedTargets),
                reserveRatio: 0.28
            )

        case .echelonRiverMountainDefense:
            // 险隘纵深梯次防御：主兵守险、高预备队（28%）随时填补缺口，仅对真正空城或失守巩固期反击
            var axes = [CampaignAxis]()
            let riposteTargets = enemyList.filter { ctx.provinces[$0].isEmptyCity || ctx.provinces[$0].isConsolidating }
                .sorted { fields.opportunity[$0] > fields.opportunity[$1] }
            if let first = riposteTargets.first {
                let stage = pickBestStaging(near: first, candidates: friendlyList, fields: fields, ctx: ctx)
                if stage >= 0 {
                    axes.append(CampaignAxis(
                        axisId: "echelon_riposte", label: "防守反击短突", role: .mainSpearhead,
                        theaterId: th.theaterId, wing: .center, stagingProvinceIdx: stage,
                        objectiveChain: Array(riposteTargets.prefix(2)),
                        desiredForceShare: 0.25, isFeintAxis: false
                    ))
                }
            }
            return BuiltDoctrineGeometry(axes: axes, anchors: defaultAnchors, scorched: [], reserveRatio: 0.28)

        case .feintAndMainAxisSurprise:
            // 声东击西：先在次优/高关注翼侧派 18% 兵力佯攻牵制，真正主力（56%）在另一翼弱点突击！
            var axes = [CampaignAxis]()
            let mainSec = primaryOffSector
            let feintSec = offSectors.last(where: { $0.sectorId != mainSec?.sectorId }) ?? mainSec

            if let fs = feintSec {
                let fTargets = pickSectorTargets(sector: fs, fields: fields, preferEncirclement: false, limit: 2, ctx: ctx, soa: soa)
                let fStage = pickBestStaging(near: fTargets.first ?? -1, candidates: fs.friendlyProvinces.isEmpty ? friendlyList : fs.friendlyProvinces, fields: fields, ctx: ctx)
                if !fTargets.isEmpty, fStage >= 0 {
                    axes.append(CampaignAxis(
                        axisId: "feint_decoy", label: "声东佯攻偏师", role: .pinningFixer,
                        theaterId: th.theaterId, wing: fs.wing, stagingProvinceIdx: fStage,
                        objectiveChain: fTargets, desiredForceShare: 0.20, isFeintAxis: true
                    ))
                }
            }
            if let ms = mainSec {
                let mTargets = pickSectorTargets(sector: ms, fields: fields, preferEncirclement: true, limit: 3, ctx: ctx, soa: soa)
                let mStage = pickBestStaging(near: mTargets.first ?? -1, candidates: ms.friendlyProvinces.isEmpty ? friendlyList : ms.friendlyProvinces, fields: fields, ctx: ctx)
                if !mTargets.isEmpty, mStage >= 0 {
                    // 塑势阶段主力先蓄势，主攻阶段全面爆发
                    let share = (phase == .shaping) ? 0.45 : 0.58
                    axes.append(CampaignAxis(
                        axisId: "feint_true_strike", label: "击西主力破袭", role: .mainSpearhead,
                        theaterId: th.theaterId, wing: ms.wing, stagingProvinceIdx: mStage,
                        objectiveChain: mTargets, desiredForceShare: share, isFeintAxis: false
                    ))
                }
            }
            return BuiltDoctrineGeometry(axes: axes, anchors: defaultAnchors, scorched: [], reserveRatio: 0.22)

        case .scorchedEarthAttrition:
            // 焦土坚壁消耗：前沿全线实施焦土迟滞，保护核心腹地与高预备队，只派轻骑骚扰敌后
            let scorchZones = friendlyList
                .filter { !ctx.provinces[$0].isCapital && fields.threat[$0] >= 25.0 }
                .sorted { fields.threat[$0] > fields.threat[$1] }
            var axes = [CampaignAxis]()
            let raidTargets = enemyList
                .filter { ctx.provinces[$0].enemyTroops < 1_000.0 }
                .sorted { fields.encirclement[$0] + fields.opportunity[$0] > fields.encirclement[$1] + fields.opportunity[$1] }
            if let rt = raidTargets.first {
                let stage = pickBestStaging(near: rt, candidates: friendlyList, fields: fields, ctx: ctx)
                if stage >= 0 {
                    axes.append(CampaignAxis(
                        axisId: "scorched_raid", label: "敌后断粮游击", role: .logisticsRaider,
                        theaterId: th.theaterId, wing: .center, stagingProvinceIdx: stage,
                        objectiveChain: Array(raidTargets.prefix(2)),
                        desiredForceShare: 0.18, isFeintAxis: false
                    ))
                }
            }
            return BuiltDoctrineGeometry(
                axes: axes,
                anchors: defaultAnchors,
                scorched: Array(scorchZones.prefix(5)),
                reserveRatio: 0.30
            )

        case .interiorLinesDefeatInDetail:
            // 内线各各击破：选择敌军最薄弱的战区先集中 68% 主力速决，其余战区各留少部守险锚点
            let knockoutTheater = allTheaters.min { a, b in
                let ra = a.enemyTroopsNearFront / max(500.0, a.friendlyTroopsNearFront + 1_000.0)
                let rb = b.enemyTroopsNearFront / max(500.0, b.friendlyTroopsNearFront + 1_000.0)
                return abs(ra - rb) > 1e-4 ? ra < rb : a.theaterId < b.theaterId
            } ?? th
            var axes = [CampaignAxis]()
            let koChain = knockoutTheater.optimalAdvanceCorridor.isEmpty
                ? Array(knockoutTheater.enemyFrontProvinces.sorted { fields.opportunity[$0] > fields.opportunity[$1] }.prefix(3))
                : Array(knockoutTheater.optimalAdvanceCorridor.prefix(3))
            let koStage = pickBestStaging(near: koChain.first ?? -1, candidates: knockoutTheater.friendlyFrontProvinces, fields: fields, ctx: ctx)
            if !koChain.isEmpty, koStage >= 0 {
                axes.append(CampaignAxis(
                    axisId: "interior_knockout", label: "内线速决主锋", role: .mainSpearhead,
                    theaterId: knockoutTheater.theaterId, wing: knockoutTheater.preferredAttackWing,
                    stagingProvinceIdx: koStage, objectiveChain: koChain,
                    desiredForceShare: 0.64, isFeintAxis: false
                ))
            }
            var anchors = defaultAnchors
            for other in allTheaters where other.theaterId != knockoutTheater.theaterId {
                anchors.append(contentsOf: selectDefenseAnchors(theater: other, topology: topology, ctx: ctx, limit: 3))
            }
            return BuiltDoctrineGeometry(axes: axes, anchors: Array(Set(anchors)).sorted(), scorched: [], reserveRatio: 0.18)

        case .deepGuerrillaRaiding:
            // 敌后纵深破袭：避开敌重兵，兵分多路轻快游击纵队直插空城、敌割点与后勤咽喉
            var axes = [CampaignAxis]()
            let softTargets = enemyList
                .filter { ctx.provinces[$0].defenseLevel <= 3.0 }
                .sorted { a, b in
                    let sa = (ctx.provinces[a].isEmptyCity ? 60.0 : 0.0)
                        + (topology.enemyArticulationProvinces.contains(a) ? 40.0 : 0.0)
                        + fields.encirclement[a] - ctx.provinces[a].enemyTroops * 0.025
                    let sb = (ctx.provinces[b].isEmptyCity ? 60.0 : 0.0)
                        + (topology.enemyArticulationProvinces.contains(b) ? 40.0 : 0.0)
                        + fields.encirclement[b] - ctx.provinces[b].enemyTroops * 0.025
                    return abs(sa - sb) > 1e-4 ? sa > sb : a < b
                }
            for (idx, tgt) in softTargets.prefix(3).enumerated() {
                let stage = pickBestStaging(near: tgt, candidates: friendlyList, fields: fields, ctx: ctx)
                guard stage >= 0 else { continue }
                axes.append(CampaignAxis(
                    axisId: "guerrilla_\(idx)", label: "游击破袭分队\(idx + 1)", role: .logisticsRaider,
                    theaterId: th.theaterId, wing: topology.frontNodes[tgt]?.wing ?? .center,
                    stagingProvinceIdx: stage, objectiveChain: [tgt],
                    desiredForceShare: 0.22, isFeintAxis: false
                ))
            }
            return BuiltDoctrineGeometry(axes: axes, anchors: defaultAnchors, scorched: [], reserveRatio: 0.24)
        }
    }

    // MARK: - 6. 辅助目标与集结地选取工具

    private static func pickSectorTargets(
        sector: FrontlineTopologyAI.FrontSector?,
        fallbackEnemy: [Int] = [],
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        preferEncirclement: Bool,
        limit: Int,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> [Int] {
        let pool = (sector?.enemyProvinces.isEmpty == false) ? sector!.enemyProvinces : fallbackEnemy
        guard !pool.isEmpty else { return [] }
        let sorted = pool.sorted { a, b in
            let sa = fields.opportunity[a] * (preferEncirclement ? 0.85 : 1.25)
                + fields.encirclement[a] * (preferEncirclement ? 1.35 : 0.45)
                - fields.fortResistance[a] * 0.55
            let sb = fields.opportunity[b] * (preferEncirclement ? 0.85 : 1.25)
                + fields.encirclement[b] * (preferEncirclement ? 1.35 : 0.45)
                - fields.fortResistance[b] * 0.55
            return abs(sa - sb) > 1e-4 ? sa > sb : a < b
        }
        guard let first = sorted.first else { return [] }
        var chain = [first]
        // 顺势向前延伸最多 limit-1 跳纵深敌州，形成清晰的战役推进箭头
        var cur = first
        let enemySet = Set(ctx.enemyNationIndices)
        while chain.count < limit {
            let s = Int(soa.adjOffsets[cur]), e = Int(soa.adjOffsets[cur + 1])
            var bestNext = -1
            var bestVal = -1e9
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                guard nb >= 0 && nb < ctx.provinces.count, !chain.contains(nb) else { continue }
                guard enemySet.contains(ctx.provinces[nb].controllerIdx) else { continue }
                let val = fields.opportunity[nb] + (preferEncirclement ? fields.encirclement[nb] * 1.2 : 0.0)
                    + (ctx.provinces[nb].isCapital ? 45.0 : 0.0)
                    - fields.fortResistance[nb] * 0.45
                if val > bestVal + 1e-4 || (abs(val - bestVal) <= 1e-4 && (bestNext == -1 || nb < bestNext)) {
                    bestVal = val
                    bestNext = nb
                }
            }
            if bestNext < 0 { break }
            chain.append(bestNext)
            cur = bestNext
        }
        return chain
    }

    private static func pickBestStaging(
        near targetIdx: Int,
        candidates: [Int],
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        ctx: MilitaryV2.NationBattleContext
    ) -> Int {
        guard !candidates.isEmpty else { return ctx.capitalProvinceIdx ?? -1 }
        let tx = (targetIdx >= 0 && targetIdx < ctx.provinces.count) ? ctx.provinces[targetIdx].x : 0.0
        let ty = (targetIdx >= 0 && targetIdx < ctx.provinces.count) ? ctx.provinces[targetIdx].y : 0.0
        return candidates.max { a, b in
            let pa = ctx.provinces[a], pb = ctx.provinces[b]
            let da = targetIdx >= 0 ? jsHypot(pa.x - tx, pa.y - ty) : 0.0
            let db = targetIdx >= 0 ? jsHypot(pb.x - tx, pb.y - ty) : 0.0
            let sa = fields.stagingRallyScore[a] + fields.supplySecurity[a] * 0.45 - da * 0.22
            let sb = fields.stagingRallyScore[b] + fields.supplySecurity[b] * 0.45 - db * 0.22
            return abs(sa - sb) > 1e-4 ? sa < sb : a > b
        } ?? candidates[0]
    }

    private static func selectDefenseAnchors(
        theater: FrontlineTopologyAI.TheaterRegion,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        ctx: MilitaryV2.NationBattleContext,
        limit: Int
    ) -> [Int] {
        let sorted = theater.friendlyFrontProvinces.sorted { a, b in
            let pa = ctx.provinces[a], pb = ctx.provinces[b]
            let sa = (pa.isCapital ? 80.0 : 0.0)
                + (topology.friendlyArticulationProvinces.contains(a) ? 55.0 : 0.0)
                + pa.defenseLevel * 12.0
                + (pa.terrain.isMountain ? 22.0 : 0.0)
                + (pa.terrain.hasMajorRiver ? 16.0 : 0.0)
                + (pa.isUnderSiege ? 45.0 : 0.0)
            let sb = (pb.isCapital ? 80.0 : 0.0)
                + (topology.friendlyArticulationProvinces.contains(b) ? 55.0 : 0.0)
                + pb.defenseLevel * 12.0
                + (pb.terrain.isMountain ? 22.0 : 0.0)
                + (pb.terrain.hasMajorRiver ? 16.0 : 0.0)
                + (pb.isUnderSiege ? 45.0 : 0.0)
            return abs(sa - sb) > 1e-4 ? sa > sb : a < b
        }
        return Array(sorted.prefix(limit))
    }

    private static func frontReadinessScore(
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis
    ) -> Double {
        let frontSet = Set(topology.theaters.flatMap(\.friendlyFrontProvinces))
        var frontTroops = 0.0
        var readyWeighted = 0.0
        for a in ctx.myArmies {
            if frontSet.contains(a.provinceIdx) {
                frontTroops += a.troops
                readyWeighted += a.troops * a.readiness
            }
        }
        let shareOnFront = frontTroops / max(500.0, ctx.myTotalTroops)
        let avgReady = frontTroops > 1.0 ? (readyWeighted / frontTroops) : 0.5
        return MilitaryV2.clamp(shareOnFront * 0.55 + avgReady * 0.45, 0.0, 1.0)
    }

    private static func countEnemyOwnedProvinces(ctx: MilitaryV2.NationBattleContext) -> Int {
        let enemySet = Set(ctx.enemyNationIndices)
        var cnt = 0
        for p in ctx.provinces where enemySet.contains(p.controllerIdx) {
            cnt += 1
        }
        return cnt
    }

    private static func loadMemory(_ r: JS, nationId: String) -> PersistedCampaignMemory? {
        guard !r.regimes.isNull, !r.regimes.campaignV2.isNull else { return nil }
        let o = r.regimes.campaignV2[nationId]
        guard !o.isNull,
              let rawDoc = o.doctrine.optionalString,
              let doc = MilitaryV2.OperationalDoctrine(rawValue: rawDoc),
              let rawPh = o.phase.optionalString,
              let ph = MilitaryV2.CampaignPhase(rawValue: rawPh) else { return nil }
        return PersistedCampaignMemory(
            doctrine: doc,
            phase: ph,
            startedDay: o.startedDay.safeOptionalInt ?? 0,
            phaseEnteredDay: o.phaseEnteredDay.safeOptionalInt ?? 0,
            primaryTheaterId: o.primaryTheaterId.safeOptionalInt ?? 0,
            primaryTargetProvinceId: o.primaryTargetProvinceId.optionalString ?? "",
            baselineEnemyProvinces: o.baselineEnemyProvinces.safeOptionalInt ?? 0,
            stalledDays: o.stalledDays.safeOptionalInt ?? 0,
            pivotCount: o.pivotCount.safeOptionalInt ?? 0
        )
    }

    private static func saveMemory(_ r: JS, nationId: String, mem: PersistedCampaignMemory) {
        if r.regimes.campaignV2.isNull { r.regimes.campaignV2 = .object() }
        let o = JS.object()
        o.doctrine = JS(mem.doctrine.rawValue)
        o.phase = JS(mem.phase.rawValue)
        o.startedDay = JS(mem.startedDay)
        o.phaseEnteredDay = JS(mem.phaseEnteredDay)
        o.primaryTheaterId = JS(mem.primaryTheaterId)
        o.primaryTargetProvinceId = JS(mem.primaryTargetProvinceId)
        o.baselineEnemyProvinces = JS(mem.baselineEnemyProvinces)
        o.stalledDays = JS(mem.stalledDays)
        o.pivotCount = JS(mem.pivotCount)
        r.regimes.campaignV2[nationId] = o
    }
}
