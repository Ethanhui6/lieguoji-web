import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 34：跨周持久战役作战计划与里程碑状态机（Theater War Plan Persistence AI）。
///
/// 核心职责：
/// 彻底根治传统战略 AI「金鱼记忆、朝令夕改、两日一换主攻方向」的通病，使每个参战国都能制定、记忆、执行、
/// 评估并按阶段推进完整的跨周作战计划（Operation Plan），并跨越存档持久化于 `r.regimes.warPlansV2[nationId]`：
/// 1. **计划立项与文化纪元代号生成（Deterministic Operation Naming）**：
///    - 结合当前战区方向、时代特征（古代/中古/火药/近代/现代）与战役意图，生成极具史诗观赏性的作战代号
///      （如「长虹破关」「白虎钳击」「铁砧一号」「苍狼奔袭」），供战报与战术视图展示；
/// 2. **四级战役里程碑链（Ordered Operation Milestones）**：
///    - 第一里程碑（`gateway`）：敲开前沿门户或桥头堡，确立突破口；
///    - 第二里程碑（`flankAnchor`）：夺取侧翼割点或补给枢纽，封死敌援军通道；
///    - 第三里程碑（`operationalHub`）：拿下敌军区重镇、港口或粮仓腹地；
///    - 第四里程碑（`strategicCrown`）：兵临敌都城或彻底截断敌国领土中枢；
/// 3. **动态战损预算与僵局熔断（Attrition Budget & Stall Breaker）**：
///    - 每日追踪已耗天数、已完成里程碑数、初始投入兵力与当前损耗比；
///    - 若核心门户在预算期限内久攻不下且兵力损耗超出阈值，自动执行「放弃旧案 → 记录失利教训 → 切换备选轴线」；
/// 4. **主攻军团粘性绑定（Corps Commitment Cohesion）**：
///    - 为计划中的现役里程碑锁定主力兵团，防止主攻纵队被无关边缘小摩擦反复抽走，
///      形成真正连贯、步步为营、可观赏的大兵团战役推进！
public enum TheaterWarPlanPersistenceAI {

    // MARK: - 1. 持久作战计划与里程碑数据结构

    public enum OperationKind: String, Codable, CaseIterable, Sendable {
        case deepBreakthrough = "deep_breakthrough"         // 纵深穿插直捣核心
        case pincerEncirclement = "pincer_encirclement"     // 双翼钳击合围歼灭
        case corridorSeizure = "corridor_seizure"           // 割点咽喉夺控行动
        case coastalPortDrive = "coastal_port_drive"        // 沿海破港封海行动
        case capitalLiberation = "capital_liberation"       // 光复故都反攻战役
        case activeDefenseCounter = "active_defense_counter"// 韧性阻击反推战役

        public var title: String {
            switch self {
            case .deepBreakthrough:     return "纵深破阵"
            case .pincerEncirclement:   return "双翼合围"
            case .corridorSeizure:      return "锁喉断脉"
            case .coastalPortDrive:     return "沿海封港"
            case .capitalLiberation:    return "光复旧疆"
            case .activeDefenseCounter: return "韧防反推"
            }
        }
    }

    public enum MilestoneRole: String, Codable, CaseIterable, Sendable {
        case gateway = "gateway"               // 第一阶段：破门户 / 夺桥头堡
        case flankAnchor = "flank_anchor"      // 第二阶段：控翼侧 / 锁割点
        case operationalHub = "operational_hub"// 第三阶段：克重镇 / 断粮仓
        case strategicCrown = "strategic_crown"// 第四阶段：逼敌都 / 定乾坤

        public var label: String {
            switch self {
            case .gateway:        return "破门户"
            case .flankAnchor:    return "锁翼侧"
            case .operationalHub: return "克重镇"
            case .strategicCrown: return "定中枢"
            }
        }
    }

    public enum PlanLifecycleState: String, Codable, CaseIterable, Sendable {
        case marshaling = "marshaling"       // 兵力集结与前沿展开
        case executing = "executing"         // 正在按里程碑推进
        case exploiting = "exploiting"       // 首阶已破，全速扩大战果
        case stalledPivot = "stalled_pivot"  // 受阻转入备选轴线
        case completed = "completed"         // 全数里程碑达成
        case aborted = "aborted"             // 损耗过高或局势剧变终止

        public var label: String {
            switch self {
            case .marshaling:   return "集结展开"
            case .executing:    return "按案推进"
            case .exploiting:   return "乘胜扩果"
            case .stalledPivot: return "受阻转轴"
            case .completed:    return "功成收官"
            case .aborted:      return "止损变阵"
            }
        }
    }

    public struct OperationMilestone: Equatable, Sendable {
        public let stepIndex: Int
        public let role: MilestoneRole
        public let provinceIdx: Int
        public let provinceId: String
        public let provinceName: String
        public let achieved: Bool
        public let achievedDay: Int
        public let estimatedRequiredTroops: Double
        public let strategicValue: Double
    }

    public struct ActiveWarPlan: Equatable, Sendable {
        public let planId: String
        public let codename: String
        public let kind: OperationKind
        public let state: PlanLifecycleState
        public let targetEnemyNationIdx: Int
        public let targetEnemyNationId: String
        public let theaterId: Int
        public let createdDay: Int
        public let deadlineDay: Int
        public let lastProgressDay: Int
        public let initialCommittedTroops: Double
        public let currentCommittedTroops: Double
        public let attritionBudgetFrac: Double
        public let stagingProvinceIdx: Int
        public let stagingProvinceId: String
        public let milestones: [OperationMilestone]
        public let committedArmyIds: [String]
        public let revisionCount: Int
        public let completedPlanCount: Int
        public let abortedPlanCount: Int

        /// 当前正在攻坚的首个未达成里程碑。
        public var currentMilestone: OperationMilestone? {
            milestones.first { !$0.achieved }
        }

        /// 已达成里程碑占比（0.0–1.0）。
        public var completionRatio: Double {
            guard !milestones.isEmpty else { return 0.0 }
            let done = milestones.filter(\.achieved).count
            return Double(done) / Double(milestones.count)
        }

        /// 当前计划已耗损兵力比例（0.0–1.0）。
        public var attritionSpentFrac: Double {
            guard initialCommittedTroops > 500.0 else { return 0.0 }
            return MilitaryV2.clamp(1.0 - (currentCommittedTroops / initialCommittedTroops), 0.0, 1.0)
        }
    }

    public struct PlanDirectiveReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let activePlan: ActiveWarPlan?
        public let justCreatedNewPlan: Bool
        public let justCompletedPlan: Bool
        public let justAbortedPlan: Bool
        public let planHealthScore: Double
        public let directives: [MilitaryV2.TacticalDirective]
        public let summaryNote: String
    }

    // MARK: - 2. 持久作战计划评估与推进总入口

    public static func evaluateAndAdvance(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        warOutcome: WarOutcomeAssessmentAI.WarOutcomeReport,
        soa: WorldSoA
    ) -> PlanDirectiveReport {
        guard !ctx.enemyNationIndices.isEmpty, !ctx.myArmies.isEmpty else {
            return PlanDirectiveReport(
                nationId: ctx.nationId,
                day: ctx.day,
                activePlan: nil,
                justCreatedNewPlan: false,
                justCompletedPlan: false,
                justAbortedPlan: false,
                planHealthScore: 0.0,
                directives: [],
                summaryNote: "无交战目标或无可用野战兵团"
            )
        }

        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)
        let prevRecord = loadPersistedPlan(r, nationId: ctx.nationId, ctx: ctx, soa: soa)

        var completedHistory = prevRecord?.completedPlanCount ?? 0
        var abortedHistory = prevRecord?.abortedPlanCount ?? 0
        var revisionCount = prevRecord?.revisionCount ?? 0
        var justCompleted = false
        var justAborted = false
        var justCreated = false

        var workingPlan: ActiveWarPlan? = nil

        if let existing = prevRecord {
            // 更新已有计划的里程碑达成情况与在编主力兵力
            let updated = refreshExistingPlan(
                existing,
                ctx: ctx,
                enemySet: enemySet,
                allySet: allySet,
                warOutcome: warOutcome
            )

            switch updated.state {
            case .completed:
                completedHistory += 1
                justCompleted = true
                workingPlan = nil
            case .aborted:
                abortedHistory += 1
                justAborted = true
                revisionCount += 1
                workingPlan = nil
            case .stalledPivot:
                // 若已有计划陷入僵局且修订次数小于 2，尝试重构并转轴
                abortedHistory += 1
                justAborted = true
                revisionCount += 1
                workingPlan = nil
            case .marshaling, .executing, .exploiting:
                workingPlan = updated
            }
        }

        // 若当前没有有效计划（新开战、前案完工或止损熔断），立即立项一套全新跨周作战计划
        if workingPlan == nil {
            let avoidProvs: Set<Int> = {
                guard justAborted, let old = prevRecord, let stuck = old.currentMilestone else { return [] }
                return [stuck.provinceIdx]
            }()
            if let fresh = draftNewWarPlan(
                ctx: ctx,
                intel: intel,
                topology: topology,
                fields: fields,
                campaign: campaign,
                warOutcome: warOutcome,
                avoidGateways: avoidProvs,
                revisionCount: revisionCount,
                completedCount: completedHistory,
                abortedCount: abortedHistory,
                soa: soa
            ) {
                workingPlan = fresh
                justCreated = true
            }
        }

        guard let plan = workingPlan else {
            clearPersistedPlan(r, nationId: ctx.nationId, completed: completedHistory, aborted: abortedHistory)
            return PlanDirectiveReport(
                nationId: ctx.nationId,
                day: ctx.day,
                activePlan: nil,
                justCreatedNewPlan: false,
                justCompletedPlan: justCompleted,
                justAbortedPlan: justAborted,
                planHealthScore: 0.25,
                directives: [],
                summaryNote: "当前战线缺乏合适立项走廊，转入常规态势警戒"
            )
        }

        // 持久化保存计划状态
        savePersistedPlan(r, nationId: ctx.nationId, plan: plan)

        // 为计划锁定的兵团签发步步为营的连贯作战军令
        let directives = emitPlanDirectives(
            plan: plan,
            ctx: ctx,
            intel: intel,
            fields: fields,
            campaign: campaign,
            soa: soa
        )

        let health = computePlanHealthScore(plan: plan, ctx: ctx)
        let curLabel = plan.currentMilestone.map { "\($0.role.label)·\($0.provinceName)" } ?? "收官巩固"
        let note = "「\(plan.codename)」[\(plan.kind.title)/\(plan.state.label)] 目标：\(curLabel) · 进度 \(Int((plan.completionRatio * 100.0).rounded()))%"

        return PlanDirectiveReport(
            nationId: ctx.nationId,
            day: ctx.day,
            activePlan: plan,
            justCreatedNewPlan: justCreated,
            justCompletedPlan: justCompleted,
            justAbortedPlan: justAborted,
            planHealthScore: health,
            directives: directives,
            summaryNote: note
        )
    }

    // MARK: - 3. 现役计划状态更新与僵局熔断检测

    private static func refreshExistingPlan(
        _ plan: ActiveWarPlan,
        ctx: MilitaryV2.NationBattleContext,
        enemySet: Set<Int>,
        allySet: Set<Int>,
        warOutcome: WarOutcomeAssessmentAI.WarOutcomeReport
    ) -> ActiveWarPlan {
        // 1. 若目标敌国已停战或灭亡，立即终止旧案
        guard enemySet.contains(plan.targetEnemyNationIdx) else {
            return withState(plan, state: .aborted, milestones: plan.milestones, lastProgress: plan.lastProgressDay, committed: [], troops: 0.0)
        }

        // 2. 若本土陷入灭顶危机（existentialCrisisLevel >= 0.78）且旧案为进攻案，果断中止转守京畿
        if warOutcome.existentialCrisisLevel >= 0.78 && plan.kind != .activeDefenseCounter && plan.kind != .capitalLiberation {
            return withState(plan, state: .aborted, milestones: plan.milestones, lastProgress: plan.lastProgressDay, committed: [], troops: 0.0)
        }

        // 3. 逐项检查里程碑是否已被我方或友军攻占
        var updatedMilestones = [OperationMilestone]()
        updatedMilestones.reserveCapacity(plan.milestones.count)
        var lastProg = plan.lastProgressDay
        var newlyAchievedAny = false
        for ms in plan.milestones {
            guard ms.provinceIdx >= 0 && ms.provinceIdx < ctx.provinces.count else { continue }
            let ctrl = ctx.provinces[ms.provinceIdx].controllerIdx
            let isControlledNow = (ctrl == ctx.nationIdx || allySet.contains(ctrl))
            if isControlledNow && !ms.achieved {
                newlyAchievedAny = true
                lastProg = ctx.day
                updatedMilestones.append(OperationMilestone(
                    stepIndex: ms.stepIndex,
                    role: ms.role,
                    provinceIdx: ms.provinceIdx,
                    provinceId: ms.provinceId,
                    provinceName: ms.provinceName,
                    achieved: true,
                    achievedDay: ctx.day,
                    estimatedRequiredTroops: ms.estimatedRequiredTroops,
                    strategicValue: ms.strategicValue
                ))
            } else {
                updatedMilestones.append(ms)
            }
        }

        // 4. 统计现役承诺军团的存续状态与剩余兵力
        var armyById = [String: MilitaryV2.ArmySnap](minimumCapacity: ctx.myArmies.count)
        for a in ctx.myArmies { armyById[a.id] = a }

        var aliveCommitted = [String]()
        var committedTroops = 0.0
        for aid in plan.committedArmyIds {
            if let a = armyById[aid], !a.isManual, !a.isEmbarked, a.troops > 200.0 {
                aliveCommitted.append(aid)
                committedTroops += a.troops
            }
        }
        // 若兵团减员过多，从临近集结州自动增补空闲主力以维持计划延续性
        if aliveCommitted.count < 2 || committedTroops < plan.initialCommittedTroops * 0.52 {
            let committedSet = Set(aliveCommitted)
            let anchorIdx = plan.stagingProvinceIdx >= 0 && plan.stagingProvinceIdx < ctx.provinces.count
                ? plan.stagingProvinceIdx
                : (updatedMilestones.first?.provinceIdx ?? 0)
            let anchorX = ctx.provinces[anchorIdx].x
            let anchorY = ctx.provinces[anchorIdx].y
            let extras = ctx.myArmies.filter { a in
                !committedSet.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isRetreating && a.readiness >= 0.48 && a.troops >= 800.0
            }.sorted { a, b in
                let da = hypot(a.x - anchorX, a.y - anchorY)
                let db = hypot(b.x - anchorX, b.y - anchorY)
                let sa = a.troops / (1.0 + da * 0.012)
                let sb = b.troops / (1.0 + db * 0.012)
                if abs(sa - sb) > 1e-3 { return sa > sb }
                return Collate.less(a.id, b.id)
            }
            for e in extras.prefix(2) {
                aliveCommitted.append(e.id)
                committedTroops += e.troops
                if committedTroops >= plan.initialCommittedTroops * 0.85 { break }
            }
        }

        // 5. 全部里程碑达成 → 完美收官！
        let allDone = !updatedMilestones.isEmpty && updatedMilestones.allSatisfy(\.achieved)
        if allDone {
            return withState(plan, state: .completed, milestones: updatedMilestones, lastProgress: ctx.day, committed: aliveCommitted, troops: committedTroops)
        }

        // 6. 检查僵局与战损熔断条件
        let daysSinceStart = max(0, ctx.day - plan.createdDay)
        let daysSinceProgress = max(0, ctx.day - lastProg)
        let attritionSpent = plan.initialCommittedTroops > 500.0
            ? MilitaryV2.clamp(1.0 - (committedTroops / plan.initialCommittedTroops), 0.0, 1.0)
            : 0.0

        let stallLimit = max(14, Int(Double(ctx.eraProfile.campaignCycleDays) * 0.72))
        if ctx.day > plan.deadlineDay && updatedMilestones.filter(\.achieved).isEmpty {
            return withState(plan, state: .stalledPivot, milestones: updatedMilestones, lastProgress: lastProg, committed: aliveCommitted, troops: committedTroops)
        }
        if daysSinceProgress >= stallLimit && !newlyAchievedAny {
            return withState(plan, state: .stalledPivot, milestones: updatedMilestones, lastProgress: lastProg, committed: aliveCommitted, troops: committedTroops)
        }
        if attritionSpent >= plan.attritionBudgetFrac && daysSinceStart >= 6 {
            return withState(plan, state: .aborted, milestones: updatedMilestones, lastProgress: lastProg, committed: aliveCommitted, troops: committedTroops)
        }
        if aliveCommitted.isEmpty {
            return withState(plan, state: .aborted, milestones: updatedMilestones, lastProgress: lastProg, committed: aliveCommitted, troops: committedTroops)
        }

        // 7. 正常推进状态转换：集结 → 执行 → 乘胜扩果
        let achievedCount = updatedMilestones.filter(\.achieved).count
        let nextState: PlanLifecycleState
        if achievedCount >= 1 {
            nextState = .exploiting
        } else if daysSinceStart <= 4 {
            // 检查是否已有足额兵力抵近门户周边，若集结完成则提前转入 executing
            let needed = updatedMilestones.first?.estimatedRequiredTroops ?? 2000.0
            nextState = committedTroops >= needed * 0.85 ? .executing : .marshaling
        } else {
            nextState = .executing
        }

        return withState(plan, state: nextState, milestones: updatedMilestones, lastProgress: lastProg, committed: aliveCommitted, troops: committedTroops)
    }

    private static func withState(
        _ p: ActiveWarPlan,
        state: PlanLifecycleState,
        milestones: [OperationMilestone],
        lastProgress: Int,
        committed: [String],
        troops: Double
    ) -> ActiveWarPlan {
        ActiveWarPlan(
            planId: p.planId,
            codename: p.codename,
            kind: p.kind,
            state: state,
            targetEnemyNationIdx: p.targetEnemyNationIdx,
            targetEnemyNationId: p.targetEnemyNationId,
            theaterId: p.theaterId,
            createdDay: p.createdDay,
            deadlineDay: p.deadlineDay,
            lastProgressDay: lastProgress,
            initialCommittedTroops: p.initialCommittedTroops,
            currentCommittedTroops: troops,
            attritionBudgetFrac: p.attritionBudgetFrac,
            stagingProvinceIdx: p.stagingProvinceIdx,
            stagingProvinceId: p.stagingProvinceId,
            milestones: milestones,
            committedArmyIds: committed,
            revisionCount: p.revisionCount,
            completedPlanCount: p.completedPlanCount,
            abortedPlanCount: p.abortedPlanCount
        )
    }

    // MARK: - 4. 新作战计划起草引擎（选敌 → 选廊 → 排里程碑 → 定预算 → 编主力）

    private static func draftNewWarPlan(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        warOutcome: WarOutcomeAssessmentAI.WarOutcomeReport,
        avoidGateways: Set<Int>,
        revisionCount: Int,
        completedCount: Int,
        abortedCount: Int,
        soa: WorldSoA
    ) -> ActiveWarPlan? {
        guard !topology.theaters.isEmpty else { return nil }

        // 1. 选择主攻战区：优先对齐 `warOutcome.priorityKnockoutEnemyId` 与 `campaign.primaryTheaterId`
        let chosenTheater: FrontlineTopologyAI.TheaterRegion = {
            if let koId = warOutcome.priorityKnockoutEnemyId,
               let koIdx = soa.nationIndex[koId],
               let th = topology.theaters.first(where: { $0.primaryEnemyNationIdx == koIdx && !$0.enemyFrontProvinces.isEmpty }) {
                return th
            }
            if let primary = topology.theaters.first(where: { $0.theaterId == campaign.primaryTheaterId && !$0.enemyFrontProvinces.isEmpty }) {
                return primary
            }
            return topology.theaters.max { a, b in
                if abs(a.theaterImportanceWeight - b.theaterImportanceWeight) > 1e-3 {
                    return a.theaterImportanceWeight < b.theaterImportanceWeight
                }
                return a.theaterId > b.theaterId
            }!
        }()

        let targetEnemyIdx = chosenTheater.primaryEnemyNationIdx
        guard targetEnemyIdx >= 0 && targetEnemyIdx < soa.nationCount else { return nil }
        let targetEnemyId = soa.nationIds[targetEnemyIdx]

        // 2. 判定最适宜的战役行动类别
        let hasLostHomeland = ctx.provinces.contains { p in
            p.legalOwnerIdx == ctx.nationIdx && p.controllerIdx == targetEnemyIdx
        }
        let enemyPortsOnFront = chosenTheater.enemyFrontProvinces.filter { ctx.provinces[$0].isPort }
        let kind: OperationKind
        if warOutcome.existentialCrisisLevel >= 0.58 || ctx.powerRatio < 0.78 {
            kind = hasLostHomeland ? .capitalLiberation : .activeDefenseCounter
        } else if campaign.doctrine == .cannaeDoubleEnvelopment {
            kind = .pincerEncirclement
        } else if !topology.enemyArticulationProvinces.isEmpty
                    && chosenTheater.enemyFrontProvinces.contains(where: { topology.enemyArticulationProvinces.contains($0) }) {
            kind = .corridorSeizure
        } else if !enemyPortsOnFront.isEmpty && ctx.eraProfile.amphibiousAffinity >= 1.05 {
            kind = .coastalPortDrive
        } else if hasLostHomeland {
            kind = .capitalLiberation
        } else {
            kind = .deepBreakthrough
        }

        // 3. 构建最多 4 个有序里程碑链（优先采纳战区最优推进走廊，其次结合势场与割点评分构造）
        let rawChain = buildMilestoneChain(
            theater: chosenTheater,
            kind: kind,
            ctx: ctx,
            intel: intel,
            topology: topology,
            fields: fields,
            avoidGateways: avoidGateways,
            soa: soa
        )
        guard !rawChain.isEmpty else { return nil }

        let roles: [MilestoneRole] = [.gateway, .flankAnchor, .operationalHub, .strategicCrown]
        var milestones = [OperationMilestone]()
        for (idx, pi) in rawChain.prefix(4).enumerated() {
            let p = ctx.provinces[pi]
            let cell = intel.cellsByProvince[pi]
            let estDef = max(p.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0) + max(p.garrisonTroops, cell?.estimatedGarrison ?? 0.0)
            let reqTroops = max(1600.0, estDef * max(1.30, ctx.eraProfile.antiPingPongOddsFloor) * (1.0 + max(0.0, p.defenseLevel - 1.0) * 0.14))
            let val = (p.isCapital ? 100.0 : 0.0)
                + (topology.enemyArticulationProvinces.contains(pi) ? 45.0 : 0.0)
                + (p.isPort ? 24.0 : 0.0)
                + fields.opportunity[pi] * 35.0
                + fields.encirclement[pi] * 28.0
            let role = idx < roles.count ? roles[idx] : .strategicCrown
            milestones.append(OperationMilestone(
                stepIndex: idx,
                role: role,
                provinceIdx: pi,
                provinceId: p.id,
                provinceName: p.name,
                achieved: false,
                achievedDay: 0,
                estimatedRequiredTroops: reqTroops,
                strategicValue: val
            ))
        }

        // 4. 选定紧邻首阶门户的最佳己方集结出发州（Staging Province）
        let gatewayIdx = milestones[0].provinceIdx
        let stagingIdx = pickStagingProvince(for: gatewayIdx, theater: chosenTheater, ctx: ctx, fields: fields, soa: soa)
        let stagingId = (stagingIdx >= 0 && stagingIdx < ctx.provinces.count) ? ctx.provinces[stagingIdx].id : ""

        // 5. 为本计划精选 2–5 支主力军团（确保具备破城与穿插协同能力，同时预留国内守备）
        let desiredTroops = milestones[0].estimatedRequiredTroops * 1.18
        let maxCommitCount = max(1, min(ctx.eraProfile.optimalSpearheadCorps + 1, max(1, Int(Double(ctx.myArmies.count) * 0.65))))
        let stX = stagingIdx >= 0 ? ctx.provinces[stagingIdx].x : ctx.provinces[gatewayIdx].x
        let stY = stagingIdx >= 0 ? ctx.provinces[stagingIdx].y : ctx.provinces[gatewayIdx].y

        let eligibleArmies = ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !a.isRetreating && a.troops >= 500.0 && a.readiness >= 0.38
        }.sorted { a, b in
            let da = hypot(a.x - stX, a.y - stY)
            let db = hypot(b.x - stX, b.y - stY)
            let roleWeightA: Double = (a.tacticalClass == .heavyShock || a.tacticalClass == .eliteGuard || a.tacticalClass == .fireSupport) ? 1.22 : 1.0
            let roleWeightB: Double = (b.tacticalClass == .heavyShock || b.tacticalClass == .eliteGuard || b.tacticalClass == .fireSupport) ? 1.22 : 1.0
            let sa = (a.troops * a.readiness * roleWeightA) / (1.0 + da * 0.015)
            let sb = (b.troops * b.readiness * roleWeightB) / (1.0 + db * 0.015)
            if abs(sa - sb) > 1e-3 { return sa > sb }
            return Collate.less(a.id, b.id)
        }

        var chosenIds = [String]()
        var committedTroops = 0.0
        for a in eligibleArmies {
            chosenIds.append(a.id)
            committedTroops += a.troops
            if chosenIds.count >= maxCommitCount || (chosenIds.count >= 2 && committedTroops >= desiredTroops) {
                break
            }
        }
        guard !chosenIds.isEmpty else { return nil }

        // 6. 确定计划期限与战损预算上限
        let baseCycle = ctx.eraProfile.campaignCycleDays
        let deadline = ctx.day + max(18, Int(Double(baseCycle) * (1.15 + Double(milestones.count) * 0.22)))
        let aggNorm = MilitaryV2.clamp(ctx.aiProfile.aiAggressionScale * 0.5, 0.15, 0.95)
        let attritionBudget = MilitaryV2.clamp(
            0.34 + (aggNorm - 0.5) * 0.16 - (warOutcome.existentialCrisisLevel * 0.12),
            0.22,
            0.48
        )

        let codename = generateOperationCodename(
            nationId: ctx.nationId,
            day: ctx.day,
            kind: kind,
            era: ctx.era,
            targetName: milestones[0].provinceName,
            revision: revisionCount
        )
        let planId = "op_\(ctx.nationId)_\(ctx.day)_\(revisionCount)"

        return ActiveWarPlan(
            planId: planId,
            codename: codename,
            kind: kind,
            state: committedTroops >= milestones[0].estimatedRequiredTroops * 0.90 ? .executing : .marshaling,
            targetEnemyNationIdx: targetEnemyIdx,
            targetEnemyNationId: targetEnemyId,
            theaterId: chosenTheater.theaterId,
            createdDay: ctx.day,
            deadlineDay: deadline,
            lastProgressDay: ctx.day,
            initialCommittedTroops: committedTroops,
            currentCommittedTroops: committedTroops,
            attritionBudgetFrac: attritionBudget,
            stagingProvinceIdx: stagingIdx,
            stagingProvinceId: stagingId,
            milestones: milestones,
            committedArmyIds: chosenIds,
            revisionCount: revisionCount,
            completedPlanCount: completedCount,
            abortedPlanCount: abortedCount
        )
    }

    /// 构造由浅入深、连通可达的 1–4 步敌州里程碑序列。
    private static func buildMilestoneChain(
        theater: FrontlineTopologyAI.TheaterRegion,
        kind: OperationKind,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        avoidGateways: Set<Int>,
        soa: WorldSoA
    ) -> [Int] {
        let enemySet = Set(ctx.enemyNationIndices)
        var chain = [Int]()
        var used = Set<Int>()

        // 先尝试复用拓扑计算出的直捣核心最优推进走廊
        if !theater.optimalAdvanceCorridor.isEmpty {
            let first = theater.optimalAdvanceCorridor[0]
            if !avoidGateways.contains(first) && enemySet.contains(ctx.provinces[first].controllerIdx) {
                for pi in theater.optimalAdvanceCorridor where enemySet.contains(ctx.provinces[pi].controllerIdx) {
                    if used.insert(pi).inserted { chain.append(pi) }
                    if chain.count >= 4 { break }
                }
            }
        }

        // 若走廊首站被熔断避开或走廊为空，则按战役类别自主精选最优门户并做多跳广度延伸
        if chain.isEmpty {
            let frontCandidates = theater.enemyFrontProvinces.filter { pi in
                enemySet.contains(ctx.provinces[pi].controllerIdx) && !avoidGateways.contains(pi)
            }
            let fallbackFront = frontCandidates.isEmpty
                ? theater.enemyFrontProvinces.filter { enemySet.contains(ctx.provinces[$0].controllerIdx) }
                : frontCandidates

            if let bestGate = fallbackFront.max(by: { a, b in
                let sa = scoreGatewayProvince(a, kind: kind, ctx: ctx, intel: intel, topology: topology, fields: fields)
                let sb = scoreGatewayProvince(b, kind: kind, ctx: ctx, intel: intel, topology: topology, fields: fields)
                if abs(sa - sb) > 1e-4 { return sa < sb }
                return a > b
            }) {
                chain.append(bestGate)
                used.insert(bestGate)
            }
        }

        guard !chain.isEmpty else { return [] }

        // 若长度不足 4，从当前末端逐跳向敌腹地高价值节点（割点/大城/港口/敌都）延伸
        while chain.count < 4 {
            let tail = chain.last!
            let s = Int(soa.adjOffsets[tail]), e = Int(soa.adjOffsets[tail + 1])
            var bestNext = -1
            var bestScore = -1e9
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                guard !used.contains(nb), enemySet.contains(ctx.provinces[nb].controllerIdx) else { continue }
                let p = ctx.provinces[nb]
                var sc = fields.opportunity[nb] * 40.0 + fields.encirclement[nb] * 30.0 - fields.fortResistance[nb] * 22.0
                if p.isCapital { sc += 120.0 }
                if topology.enemyArticulationProvinces.contains(nb) { sc += 52.0 }
                if p.isPort && kind == .coastalPortDrive { sc += 48.0 }
                if p.legalOwnerIdx == ctx.nationIdx && kind == .capitalLiberation { sc += 65.0 }
                if p.isEmptyCity { sc += 32.0 }
                if sc > bestScore || (abs(sc - bestScore) <= 1e-4 && nb < bestNext) {
                    bestScore = sc
                    bestNext = nb
                }
            }
            if bestNext < 0 { break }
            chain.append(bestNext)
            used.insert(bestNext)
        }

        return chain
    }

    private static func scoreGatewayProvince(
        _ pi: Int,
        kind: OperationKind,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields
    ) -> Double {
        let p = ctx.provinces[pi]
        let cell = intel.cellsByProvince[pi]
        let estEnemy = max(p.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0) + max(p.garrisonTroops, cell?.estimatedGarrison ?? 0.0)
        var score = fields.opportunity[pi] * 42.0
            + fields.terrainOffenseEase[pi] * 28.0
            - fields.fortResistance[pi] * 26.0 * ctx.eraProfile.fortFrontalPenalty
            - min(40.0, estEnemy / 450.0)

        if p.isEmptyCity { score += 45.0 }
        if p.isConsolidating { score += 18.0 }
        if p.recentFlipCount >= 2 { score -= 18.0 } // 抑制低效反复拉锯点作为新案门户

        switch kind {
        case .deepBreakthrough:
            score += p.terrain.mobileSpeedFactor * 22.0
        case .pincerEncirclement:
            score += fields.encirclement[pi] * 46.0
            if let fn = topology.frontNodes[pi], fn.salientExposure > 0.45 { score += 24.0 }
        case .corridorSeizure:
            if topology.enemyArticulationProvinces.contains(pi) { score += 55.0 }
        case .coastalPortDrive:
            if p.isPort { score += 52.0 }
        case .capitalLiberation:
            if p.legalOwnerIdx == ctx.nationIdx { score += 62.0 }
            if p.isCapital { score += 40.0 }
        case .activeDefenseCounter:
            score += (1.0 - p.defenseLevel * 0.12) * 20.0
            if p.enemyTroops > 0.0 && p.enemyTroops < ctx.myTotalTroops * 0.25 { score += 16.0 }
        }
        return score
    }

    private static func pickStagingProvince(
        for gatewayIdx: Int,
        theater: FrontlineTopologyAI.TheaterRegion,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> Int {
        let allySet = Set(ctx.alliedNationIndices)
        let s = Int(soa.adjOffsets[gatewayIdx]), e = Int(soa.adjOffsets[gatewayIdx + 1])
        var best = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            let ctrl = ctx.provinces[nb].controllerIdx
            guard ctrl == ctx.nationIdx || allySet.contains(ctrl) else { continue }
            let sc = fields.stagingRallyScore[nb] * 40.0 + fields.supplySecurity[nb] * 30.0
                + ctx.provinces[nb].friendlyTroops * 0.004 - fields.threat[nb] * 12.0
            if sc > bestScore || (abs(sc - bestScore) <= 1e-4 && nb < best) {
                bestScore = sc
                best = nb
            }
        }
        if best >= 0 { return best }
        return theater.friendlyFrontProvinces.first ?? (ctx.capitalProvinceIdx ?? 0)
    }

    // MARK: - 5. 计划导向军令签发器（集结门禁 + 主攻推进 + 翼侧掩护）

    private static func emitPlanDirectives(
        plan: ActiveWarPlan,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> [MilitaryV2.TacticalDirective] {
        guard let activeMs = plan.currentMilestone else { return [] }
        let targetIdx = activeMs.provinceIdx
        guard targetIdx >= 0 && targetIdx < ctx.provinces.count else { return [] }

        var armyById = [String: MilitaryV2.ArmySnap](minimumCapacity: ctx.myArmies.count)
        for a in ctx.myArmies { armyById[a.id] = a }

        let targetProv = ctx.provinces[targetIdx]
        let cell = intel.cellsByProvince[targetIdx]
        let estDefField = max(targetProv.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0)
        let estDefGar = max(targetProv.garrisonTroops, cell?.estimatedGarrison ?? 0.0)

        // 统计计划在编部队中，已抵达出发集结州或目标周边一跳内的可用实兵
        let stagingSet = neighborsOf(targetIdx, soa: soa)
        var assembledNearTarget = 0.0
        for aid in plan.committedArmyIds {
            if let a = armyById[aid], stagingSet.contains(a.provinceIdx) || a.provinceIdx == targetIdx || a.provinceIdx == plan.stagingProvinceIdx {
                assembledNearTarget += a.troops
            }
        }

        // 用兰彻斯特模型校验当前已集结兵力是否已具备破关胜率（防单军零敲碎打）
        let pred = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
            attackerTroops: max(assembledNearTarget, plan.currentCommittedTroops * 0.72),
            defenderFieldTroops: estDefField,
            defenderGarrisonTroops: estDefGar,
            attackerQuality: 1.0 + Double(max(0, ctx.militaryTech - 1)) * 0.03,
            defenderQuality: intel.dossiers[plan.targetEnemyNationIdx]?.bayesianQualityFactor ?? 1.0,
            defenseLevel: targetProv.defenseLevel,
            terrain: targetProv.terrain,
            isCounterSiegeConsolidating: targetProv.isConsolidating
        ))

        let readyToStrike = targetProv.isEmptyCity
            || (plan.state != .marshaling && assembledNearTarget >= activeMs.estimatedRequiredTroops * 0.84 && pred.winProbability >= 0.56)
            || (plan.state == .exploiting && pred.winProbability >= 0.52)

        var out = [MilitaryV2.TacticalDirective]()
        out.reserveCapacity(plan.committedArmyIds.count)

        let nextMilestoneIdx: Int? = plan.milestones.first(where: { !$0.achieved && $0.stepIndex > activeMs.stepIndex })?.provinceIdx

        for (i, aid) in plan.committedArmyIds.enumerated() {
            guard let army = armyById[aid], !army.isManual, !army.isEmbarked else { continue }

            // 若主力仍处于低战备或弹粮枯竭状态，暂不硬推，交由后勤/休整模块接管
            if army.readiness < 0.34 || army.supplies < 24.0 { continue }

            let destIdx: Int
            let role: MilitaryV2.ArmyOperationalRole
            let prio: Double
            let formHint: String?
            let orderHint: String?
            let reason: String

            if readyToStrike {
                // 若是双翼合围/乘胜扩果阶段，安排第 3 支及以后的高速兵团提前穿插下一里程碑，切断敌援！
                if i >= 2, let exploitTarget = nextMilestoneIdx,
                   army.tacticalClass == .fastMobile,
                   (plan.kind == .pincerEncirclement || plan.state == .exploiting) {
                    destIdx = exploitTarget
                    role = .flankingPincer
                    prio = 71.5
                    formHint = "crane"
                    orderHint = army.supplies >= 62.0 ? "forcedMarch" : "normal"
                    reason = "「\(plan.codename)」高速侧翼先遣，穿插锁死下一里程碑"
                } else {
                    destIdx = targetIdx
                    role = (army.tacticalClass == .fireSupport) ? .siegeTrain : .mainSpearhead
                    prio = plan.state == .exploiting ? 76.0 : 72.5
                    formHint = (army.tacticalClass == .fireSupport) ? "phalanx" : "wedge"
                    orderHint = (plan.state == .exploiting && army.supplies >= 58.0) ? "forcedMarch" : "normal"
                    reason = "「\(plan.codename)」[\(activeMs.role.label)] 集结完毕，总攻\(activeMs.provinceName)"
                }
            } else {
                // 兵力尚未齐备：严守集结门禁，全部向出发集结州靠拢会师，杜绝单军盲撞！
                destIdx = plan.stagingProvinceIdx >= 0 ? plan.stagingProvinceIdx : army.provinceIdx
                role = (i == 0) ? .mainSpearhead : .strategicReserve
                prio = 68.5
                formHint = "standard"
                orderHint = "normal"
                reason = "「\(plan.codename)」集结待发，于前沿枢纽汇聚破城主力"
            }

            // 若已在目标周边且目标受阻，避免重复低效移动
            if destIdx == targetIdx && !targetProv.isEmptyCity && pred.isMeatGrinder && campaign.phase != .exploitation {
                continue
            }

            out.append(MilitaryV2.TacticalDirective(
                armyId: aid,
                targetProvinceIdx: destIdx,
                role: role,
                priority: prio,
                isRetreat: false,
                formationHint: formHint,
                fieldOrderHint: orderHint,
                sourceModule: "TheaterWarPlanPersistenceAI",
                rationale: reason
            ))
        }
        return out
    }

    // MARK: - 6. 计划健康度评分、代号生成与存档持久化

    private static func computePlanHealthScore(plan: ActiveWarPlan, ctx: MilitaryV2.NationBattleContext) -> Double {
        let elapsed = Double(max(1, ctx.day - plan.createdDay))
        let totalWindow = Double(max(10, plan.deadlineDay - plan.createdDay))
        let timeRatio = MilitaryV2.clamp(elapsed / totalWindow, 0.0, 1.5)
        let progress = plan.completionRatio
        let attritionPenalty = plan.attritionSpentFrac / max(0.15, plan.attritionBudgetFrac)
        let raw = 0.55 + progress * 0.45 - max(0.0, timeRatio - progress) * 0.30 - attritionPenalty * 0.25
        return MilitaryV2.clamp(raw, 0.05, 1.0)
    }

    private static func generateOperationCodename(
        nationId: String,
        day: Int,
        kind: OperationKind,
        era: HistoricalEra,
        targetName: String,
        revision: Int
    ) -> String {
        let prefixes: [String]
        switch era {
        case .antiquity, .medieval:
            prefixes = ["长虹", "白虎", "玄甲", "破虏", "飞龙", "定远", "靖边", "天策", "凌烟", "镇岳"]
        case .gunpowder:
            prefixes = ["烈焰", "惊雷", "铁骑", "震朔", "破浪", "金戈", "风云", "赤旗"]
        case .ww1, .ww2, .modern:
            prefixes = ["破晓", "铁砧", "雷霆", "飓风", "利剑", "曙光", "冰雹", "穹顶", "猎鹰", "苍狼"]
        }
        let suffixes: [String]
        switch kind {
        case .deepBreakthrough:     suffixes = ["破阵", "突进", "穿心", "行动"]
        case .pincerEncirclement:   suffixes = ["钳击", "合围", "铁钳", "口袋"]
        case .corridorSeizure:      suffixes = ["锁喉", "截脉", "扼关", "断脊"]
        case .coastalPortDrive:     suffixes = ["封海", "破港", "踏浪", "靖海"]
        case .capitalLiberation:    suffixes = ["光复", "反攻", "克复", "归汉"]
        case .activeDefenseCounter: suffixes = ["磐石", "反击", "固垒", "止戈"]
        }
        let h = MilitaryV2.fnv1a64("\(nationId)|\(targetName)|\(revision)", seed: UInt64(bitPattern: Int64(day &+ 73)))
        let p = prefixes[Int(h % UInt64(prefixes.count))]
        let s = suffixes[Int((h >> 8) % UInt64(suffixes.count))]
        let serial = revision > 0 ? "·\(revision + 1)号" : ""
        return "\(p)\(s)\(serial)"
    }

    private static func neighborsOf(_ pi: Int, soa: WorldSoA) -> Set<Int> {
        var res = Set<Int>()
        guard pi >= 0 && pi + 1 < soa.adjOffsets.count else { return res }
        let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
        for edge in s..<e { res.insert(Int(soa.adjList[edge])) }
        return res
    }

    private static func loadPersistedPlan(
        _ r: JS,
        nationId: String,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> ActiveWarPlan? {
        guard !r.regimes.warPlansV2.isNull else { return nil }
        let rec = r.regimes.warPlansV2[nationId]
        guard !rec.isNull, let planId = rec.planId.optionalString, !planId.isEmpty else { return nil }
        guard let kind = OperationKind(rawValue: rec.kind.optionalString ?? ""),
              let state = PlanLifecycleState(rawValue: rec.state.optionalString ?? ""),
              let enemyId = rec.targetEnemyNationId.optionalString,
              let enemyIdx = soa.nationIndex[enemyId] else {
            return nil
        }

        var milestones = [OperationMilestone]()
        if rec.milestones.isArray {
            for (idx, m) in rec.milestones.asArray.enumerated() {
                guard let pid = m.provinceId.optionalString,
                      let pi = soa.provIndex[pid],
                      pi >= 0 && pi < ctx.provinces.count else { continue }
                let role = MilestoneRole(rawValue: m.role.optionalString ?? "") ?? .gateway
                milestones.append(OperationMilestone(
                    stepIndex: idx,
                    role: role,
                    provinceIdx: pi,
                    provinceId: pid,
                    provinceName: ctx.provinces[pi].name,
                    achieved: m.achieved.isTruthy,
                    achievedDay: m.achievedDay.asInt,
                    estimatedRequiredTroops: max(1000.0, m.estimatedRequiredTroops.optionalNumber ?? 2000.0),
                    strategicValue: m.strategicValue.optionalNumber ?? 25.0
                ))
            }
        }
        guard !milestones.isEmpty else { return nil }

        let stagingId = rec.stagingProvinceId.optionalString ?? ""
        let stagingIdx = soa.provIndex[stagingId] ?? -1
        let armyIds = rec.committedArmyIds.isArray ? rec.committedArmyIds.asArray.compactMap(\.optionalString) : []

        return ActiveWarPlan(
            planId: planId,
            codename: rec.codename.optionalString ?? "长虹行动",
            kind: kind,
            state: state,
            targetEnemyNationIdx: enemyIdx,
            targetEnemyNationId: enemyId,
            theaterId: rec.theaterId.asInt,
            createdDay: rec.createdDay.asInt,
            deadlineDay: rec.deadlineDay.asInt,
            lastProgressDay: rec.lastProgressDay.asInt,
            initialCommittedTroops: max(500.0, rec.initialCommittedTroops.optionalNumber ?? 2000.0),
            currentCommittedTroops: max(0.0, rec.currentCommittedTroops.optionalNumber ?? 2000.0),
            attritionBudgetFrac: MilitaryV2.clamp(rec.attritionBudgetFrac.optionalNumber ?? 0.35, 0.18, 0.55),
            stagingProvinceIdx: stagingIdx,
            stagingProvinceId: stagingId,
            milestones: milestones,
            committedArmyIds: armyIds,
            revisionCount: rec.revisionCount.asInt,
            completedPlanCount: rec.completedPlanCount.asInt,
            abortedPlanCount: rec.abortedPlanCount.asInt
        )
    }

    private static func savePersistedPlan(_ r: JS, nationId: String, plan: ActiveWarPlan) {
        if r.regimes.warPlansV2.isNull { r.regimes.warPlansV2 = .object() }
        let rec = JS.object()
        rec.planId = JS(plan.planId)
        rec.codename = JS(plan.codename)
        rec.kind = JS(plan.kind.rawValue)
        rec.state = JS(plan.state.rawValue)
        rec.targetEnemyNationId = JS(plan.targetEnemyNationId)
        rec.theaterId = JS(plan.theaterId)
        rec.createdDay = JS(plan.createdDay)
        rec.deadlineDay = JS(plan.deadlineDay)
        rec.lastProgressDay = JS(plan.lastProgressDay)
        rec.initialCommittedTroops = JS(plan.initialCommittedTroops)
        rec.currentCommittedTroops = JS(plan.currentCommittedTroops)
        rec.attritionBudgetFrac = JS(plan.attritionBudgetFrac)
        rec.stagingProvinceId = JS(plan.stagingProvinceId)
        rec.revisionCount = JS(plan.revisionCount)
        rec.completedPlanCount = JS(plan.completedPlanCount)
        rec.abortedPlanCount = JS(plan.abortedPlanCount)

        var msArr = [JS]()
        msArr.reserveCapacity(plan.milestones.count)
        for ms in plan.milestones {
            let mObj = JS.object()
            mObj.role = JS(ms.role.rawValue)
            mObj.provinceId = JS(ms.provinceId)
            mObj.achieved = JS(ms.achieved)
            mObj.achievedDay = JS(ms.achievedDay)
            mObj.estimatedRequiredTroops = JS(ms.estimatedRequiredTroops)
            mObj.strategicValue = JS(ms.strategicValue)
            msArr.append(mObj)
        }
        rec.milestones = .array(msArr)
        rec.committedArmyIds = .array(plan.committedArmyIds.map { JS($0) })
        r.regimes.warPlansV2[nationId] = rec
    }

    private static func clearPersistedPlan(_ r: JS, nationId: String, completed: Int, aborted: Int) {
        if r.regimes.warPlansV2.isNull { r.regimes.warPlansV2 = .object() }
        let rec = JS.object()
        rec.planId = JS("")
        rec.completedPlanCount = JS(completed)
        rec.abortedPlanCount = JS(aborted)
        r.regimes.warPlansV2[nationId] = rec
    }
}
