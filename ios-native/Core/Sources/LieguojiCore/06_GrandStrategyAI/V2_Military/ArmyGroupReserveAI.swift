import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 5：集团军编组、战略预备队、梯队轮换与总预备队投入引擎（Army Group & Reserve AI）。
///
/// 核心职责：
/// 1. **伤残兵团自动后撤轮换（Echelon Rotation）**：兵力跌破时代健康阈值（36%–45%）或士气/补给枯竭的军团，
///    主动撤回二线高安全后勤州休整补员，同时由生力预备队顶上缺口，彻底杜绝残兵送死；
/// 2. **战略预备队常备池（Strategic Reserve 15%–28%）**：严守兵法「无预备队不决战」铁律，
///    把精锐或高机动生力军保持在战区中心后方 1–2 跳枢纽州待命，绝不全部铺在前沿一线；
/// 3. **预备队四大触发投入条件（Reserve Commitment Triggers）**：
///    - 危机堵口（Enemy Breakthrough）：前线某核心/割点州危急或遭围城，预备队星夜驰援解围；
///    - 撕口扩张（Exploitation Surge）：`exploitation` 阶段前线撕开缺口，预备队投入纵深狂飙扩大战果；
///    - 封口合围（Pocket Sealing）：敌突出部即将成饺子，预备队急行卡死最后退路；
///    - 换防接班（Relief-in-Place）：前线主力伤残退下时，预备队无缝补位防线不崩；
/// 4. **兵种-任务智能配对**：重炮/攻城部配高防坚城轴，轻骑/装甲配钳形翼侧与游击断粮，近卫配总预备队或主锋，线列步兵配正面牵制与固守锚点。
public enum ArmyGroupReserveAI {

    // MARK: - 1. 集团军与预备队强类型模型

    /// 单个军团的角色与归属轴线指派结果。
    public struct ArmyAssignment: Equatable, Sendable {
        public let armyId: String
        public let role: MilitaryV2.ArmyOperationalRole
        public let assignedAxisId: String?
        public let targetProvinceIdx: Int
        public let isReserveCommitted: Bool
        public let commitmentReason: String
        public let priority: Double
    }

    /// 预备队触发投入事件分类。
    public enum ReserveTrigger: String, Codable, CaseIterable, Sendable {
        case none = "none"
        case plugBreakthrough = "plug_breakthrough"
        case liftCriticalSiege = "lift_critical_siege"
        case exploitBreach = "exploit_breach"
        case sealEncirclement = "seal_encirclement"
        case relieveExhaustedLine = "relieve_exhausted_line"

        public var label: String {
            switch self {
            case .none:                 return "战区待命"
            case .plugBreakthrough:     return "急堵防线缺口"
            case .liftCriticalSiege:    return "驰援解围"
            case .exploitBreach:        return "投入纵深扩张"
            case .sealEncirclement:     return "卡颈封闭口袋"
            case .relieveExhaustedLine: return "接防轮换主力"
            }
        }
    }

    /// 国家当日完整集团军与预备队调度方案。
    public struct ForceAllocationPlan: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let assignments: [String: ArmyAssignment]
        public let reserveArmyIds: [String]
        public let rotatingArmyIds: [String]
        public let reserveShareActual: Double
        public let reserveTrigger: ReserveTrigger
        public let reserveHubProvinceIdx: Int?
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 集团军与预备队统筹分配入口

    /// 按兵种特长、战备健康度、战役轴线与战区危机，为全军分配清晰角色并输出可执行调度指令。
    public static func allocate(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> ForceAllocationPlan {
        // 过滤可由 AI 调度的陆地军团（尊重玩家手操与正在渡海中的远征军）
        let availableArmies = ctx.myArmies.filter { !$0.isManual && !$0.isEmbarked && $0.provinceIdx >= 0 }
        guard !availableArmies.isEmpty else {
            return ForceAllocationPlan(
                nationId: ctx.nationId,
                day: ctx.day,
                assignments: [:],
                reserveArmyIds: [],
                rotatingArmyIds: [],
                reserveShareActual: 0.0,
                reserveTrigger: .none,
                reserveHubProvinceIdx: nil,
                directives: []
            )
        }

        var assignments = [String: ArmyAssignment](minimumCapacity: availableArmies.count)
        var directives = [MilitaryV2.TacticalDirective]()
        var unassigned = [MilitaryV2.ArmySnap]()
        var rotatingIds = [String]()
        var reserveIds = [String]()

        // 第 1 步：伤残与断粮军团强制轮换休整（不让 25% 血量的残兵硬冲要塞送光！）
        let healthFloor = ctx.eraProfile.rotationHealthFloor
        for a in availableArmies {
            let criticallyLow = a.healthRatio < healthFloor || a.morale < 26.0 || a.supplies < 24.0
            let isOnlyDefenderAtCapital = (ctx.capitalProvinceIdx == a.provinceIdx && ctx.provinces[a.provinceIdx].friendlyArmyCount <= 1)
            if criticallyLow && !a.isFighting && !isOnlyDefenderAtCapital {
                if let safePi = fields.bestSafeRetreatProvince(from: a.provinceIdx, ctx: ctx, soa: soa, maxHops: 3) {
                    rotatingIds.append(a.id)
                    let assign = ArmyAssignment(
                        armyId: a.id,
                        role: .recoveryRotation,
                        assignedAxisId: nil,
                        targetProvinceIdx: safePi,
                        isReserveCommitted: false,
                        commitmentReason: "兵力/士气/补给告急，撤回后方休整轮换",
                        priority: 86.0
                    )
                    assignments[a.id] = assign
                    if safePi != a.provinceIdx {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: safePi,
                            role: .recoveryRotation,
                            priority: 86.0,
                            isRetreat: true,
                            formationHint: "skirmish",
                            fieldOrderHint: "entrench",
                            sourceModule: "ArmyGroupReserveAI",
                            rationale: "残军撤回二线高安全后勤州休整补员"
                        ))
                    }
                    continue
                }
            }
            unassigned.append(a)
        }

        // 第 2 步：选定最佳战区战略预备队集结枢纽（二线高补给、高辐射枢纽州）
        let reserveHub = selectReserveHub(ctx: ctx, topology: topology, fields: fields)

        // 第 3 步：评估总预备队是否已满足立即投入条件（堵口 / 急解围 / 纵深扩张 / 封口合围 / 接防）
        let (trigger, commitTargetIdx, commitRole) = evaluateReserveCommitment(
            ctx: ctx,
            intel: intel,
            topology: topology,
            fields: fields,
            campaign: campaign,
            rotatingCount: rotatingIds.count
        )

        // 第 4 步：从健康可调兵力中抽出 15%–28% 编为战区战略预备队（兵力总数 ≥ 3 支军团时生效）
        let desiredReserveTroops = ctx.myTotalTroops * MilitaryV2.clamp(campaign.reserveRatio, 0.14, 0.30)
        var reservedTroops = 0.0
        if unassigned.count >= 3, let hub = reserveHub {
            // 优先挑选中高战备、机动性良好或近卫军担任总预备队
            let reserveRanked = unassigned.sorted { a, b in
                let sa = reserveSuitability(army: a, hubIdx: hub, ctx: ctx)
                let sb = reserveSuitability(army: b, hubIdx: hub, ctx: ctx)
                return abs(sa - sb) > 1e-4 ? sa > sb : Collate.less(a.id, b.id)
            }
            var keptForFront = [MilitaryV2.ArmySnap]()
            let maxReserveArmies = max(1, unassigned.count / 3)
            for a in reserveRanked {
                if reserveIds.count < maxReserveArmies && reservedTroops < desiredReserveTroops && !a.isFighting {
                    reserveIds.append(a.id)
                    reservedTroops += a.troops
                    let committed = (trigger != .none && commitTargetIdx != nil)
                    let targetPi = committed ? (commitTargetIdx ?? hub) : hub
                    let finalRole: MilitaryV2.ArmyOperationalRole = committed ? commitRole : .strategicReserve
                    let prio: Double = committed ? 90.0 : 54.0
                    let assign = ArmyAssignment(
                        armyId: a.id,
                        role: finalRole,
                        assignedAxisId: nil,
                        targetProvinceIdx: targetPi,
                        isReserveCommitted: committed,
                        commitmentReason: committed ? trigger.label : "驻泊战区中枢保持战略预备",
                        priority: prio
                    )
                    assignments[a.id] = assign
                    if targetPi != a.provinceIdx {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: targetPi,
                            role: finalRole,
                            priority: prio,
                            isRetreat: false,
                            formationHint: committed ? (finalRole == .reliefColumn ? "wedge" : "standard") : "phalanx",
                            fieldOrderHint: committed ? "forcedMarch" : "entrench",
                            sourceModule: "ArmyGroupReserveAI",
                            rationale: committed ? "总预备队触发投入：\(trigger.label)" : "总预备队进驻二线机动枢纽待命"
                        ))
                    }
                } else {
                    keptForFront.append(a)
                }
            }
            unassigned = keptForFront
        }

        // 第 5 步：为新近占领处于巩固期的重点前沿州配属巩固警戒军（防敌军反攻翻盘！）
        let consolidatingHotspots = ctx.provinces.filter { p in
            p.controllerIdx == ctx.nationIdx && p.isConsolidating && p.consolidationRemainingDays >= 3 && fields.threat[p.index] >= 22.0
        }.sorted { fields.threat[$0.index] > fields.threat[$1.index] }

        for hot in consolidatingHotspots.prefix(2) where unassigned.count >= 2 {
            // 仅当该州还没有充足野战掩护兵力时派一支警戒军
            guard hot.friendlyTroops < max(1_400.0, hot.garrisonMax * 0.65) else { continue }
            if let bestIdx = pickNearestSuitableArmyIndex(
                from: unassigned,
                targetIdx: hot.index,
                preferredClasses: [.militiaGarrison, .lineInfantry],
                ctx: ctx
            ) {
                let army = unassigned.remove(at: bestIdx)
                let assign = ArmyAssignment(
                    armyId: army.id,
                    role: .consolidationGuard,
                    assignedAxisId: nil,
                    targetProvinceIdx: hot.index,
                    isReserveCommitted: false,
                    commitmentReason: "掩护新占州度过占领巩固期，防敌反扑",
                    priority: 76.0
                )
                assignments[army.id] = assign
                if army.provinceIdx != hot.index {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: army.id,
                        targetProvinceIdx: hot.index,
                        role: .consolidationGuard,
                        priority: 76.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "entrench",
                        sourceModule: "ArmyGroupReserveAI",
                        rationale: "巩固期掩护部队进驻\(hot.name)"
                    ))
                }
            }
        }

        // 第 6 步：将主力野战部队按战役各轴线的兵力份额与兵种特长精准配组！
        let remainingTotalTroops = max(1.0, unassigned.reduce(0.0) { $0 + $1.troops })
        var axisAllocatedTroops = [String: Double]()

        for axis in campaign.axes {
            let wantTroops = remainingTotalTroops * axis.desiredForceShare
            let preferredClasses = preferredClassesForRole(axis.role)
            let axisAnchor = (campaign.phase == .preparation)
                ? axis.stagingProvinceIdx
                : (axis.objectiveChain.first ?? axis.stagingProvinceIdx)
            guard axisAnchor >= 0 && axisAnchor < ctx.provinces.count else { continue }

            // 先检查目标若是高防要塞，优先抽调一支重炮攻城队协同突破
            if let firstObj = axis.objectiveChain.first, ctx.provinces[firstObj].defenseLevel >= 3.0 {
                if let artPos = pickNearestSuitableArmyIndex(
                    from: unassigned,
                    targetIdx: axisAnchor,
                    preferredClasses: [.fireSupport],
                    ctx: ctx
                ) {
                    let artArmy = unassigned.remove(at: artPos)
                    axisAllocatedTroops[axis.axisId, default: 0] += artArmy.troops
                    let assign = ArmyAssignment(
                        armyId: artArmy.id,
                        role: .siegeTrain,
                        assignedAxisId: axis.axisId,
                        targetProvinceIdx: axisAnchor,
                        isReserveCommitted: false,
                        commitmentReason: "配属重炮攻城纵队配合\(axis.label)破垒",
                        priority: 74.0
                    )
                    assignments[artArmy.id] = assign
                    if artArmy.provinceIdx != axisAnchor {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: artArmy.id,
                            targetProvinceIdx: axisAnchor,
                            role: .siegeTrain,
                            priority: 74.0,
                            isRetreat: false,
                            formationHint: "crane",
                            fieldOrderHint: "normal",
                            sourceModule: "ArmyGroupReserveAI",
                            rationale: "攻城纵队配合\(axis.label)前出"
                        ))
                    }
                }
            }

            var corpsAdded = 0
            let maxCorpsForAxis = max(1, ctx.eraProfile.optimalSpearheadCorps)
            while (axisAllocatedTroops[axis.axisId] ?? 0.0) < wantTroops
                && corpsAdded < maxCorpsForAxis
                && !unassigned.isEmpty {
                guard let pickIdx = pickNearestSuitableArmyIndex(
                    from: unassigned,
                    targetIdx: axisAnchor,
                    preferredClasses: preferredClasses,
                    ctx: ctx
                ) else { break }
                let army = unassigned.remove(at: pickIdx)
                axisAllocatedTroops[axis.axisId, default: 0] += army.troops
                corpsAdded += 1

                let moveTarget = resolveAxisMoveTarget(
                    army: army,
                    axis: axis,
                    phase: campaign.phase,
                    ctx: ctx,
                    fields: fields
                )
                let prio: Double = axis.isFeintAxis ? 62.0 : (campaign.phase == .mainAssault || campaign.phase == .exploitation ? 79.0 : 68.0)
                let assign = ArmyAssignment(
                    armyId: army.id,
                    role: axis.role,
                    assignedAxisId: axis.axisId,
                    targetProvinceIdx: moveTarget,
                    isReserveCommitted: false,
                    commitmentReason: "编入\(axis.label)（\(campaign.phase.label)）",
                    priority: prio
                )
                assignments[army.id] = assign
                if moveTarget >= 0 && moveTarget != army.provinceIdx {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: army.id,
                        targetProvinceIdx: moveTarget,
                        role: axis.role,
                        priority: prio,
                        isRetreat: false,
                        formationHint: defaultFormation(for: axis.role),
                        fieldOrderHint: campaign.phase == .exploitation ? "forcedMarch" : "normal",
                        sourceModule: "ArmyGroupReserveAI",
                        rationale: "\(axis.label)按\(campaign.doctrine.title)部署推进"
                    ))
                }
            }
        }

        // 第 7 步：剩余未分配兵力按防御锚点 / 海岸防线 / 焦土迟滞阵地就近布防
        let defensePool = campaign.anchorDefenseProvinces.isEmpty
            ? topology.friendlyChokepoints
            : campaign.anchorDefenseProvinces
        for (idx, army) in unassigned.enumerated() {
            let isCoastalNeed = intel.amphibiousAlertActive && ctx.provinces.contains { $0.controllerIdx == ctx.nationIdx && $0.isPort && $0.friendlyTroops < 1_000.0 }
            let targetPi: Int
            let role: MilitaryV2.ArmyOperationalRole
            if isCoastalNeed, let weakPort = ctx.provinces.first(where: { $0.controllerIdx == ctx.nationIdx && $0.isPort && $0.friendlyTroops < 1_000.0 }) {
                targetPi = weakPort.index
                role = .coastalDefense
            } else if !campaign.delayScorchedProvinces.isEmpty && idx % 2 == 0 {
                targetPi = campaign.delayScorchedProvinces[idx % campaign.delayScorchedProvinces.count]
                role = .pinningFixer
            } else if !defensePool.isEmpty {
                targetPi = defensePool[idx % defensePool.count]
                role = .pinningFixer
            } else {
                targetPi = army.provinceIdx
                role = .pinningFixer
            }

            let assign = ArmyAssignment(
                armyId: army.id,
                role: role,
                assignedAxisId: nil,
                targetProvinceIdx: targetPi,
                isReserveCommitted: false,
                commitmentReason: role == .coastalDefense ? "布防要港防敌渡海登陆" : "据守战区关键防线锚点",
                priority: 58.0
            )
            assignments[army.id] = assign
            if targetPi >= 0 && targetPi != army.provinceIdx {
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: army.id,
                    targetProvinceIdx: targetPi,
                    role: role,
                    priority: 58.0,
                    isRetreat: false,
                    formationHint: "phalanx",
                    fieldOrderHint: campaign.delayScorchedProvinces.contains(targetPi) ? "scorched" : "entrench",
                    sourceModule: "ArmyGroupReserveAI",
                    rationale: "战线守备军填防关键要点"
                ))
            }
        }

        let actualReserveShare = reservedTroops / max(1.0, ctx.myTotalTroops)
        return ForceAllocationPlan(
            nationId: ctx.nationId,
            day: ctx.day,
            assignments: assignments,
            reserveArmyIds: reserveIds,
            rotatingArmyIds: rotatingIds,
            reserveShareActual: MilitaryV2.clamp(actualReserveShare, 0.0, 1.0),
            reserveTrigger: trigger,
            reserveHubProvinceIdx: reserveHub,
            directives: directives
        )
    }

    // MARK: - 3. 预备队集结枢纽与触发判定辅助函数

    private static func selectReserveHub(
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields
    ) -> Int? {
        var bestIdx = -1
        var bestScore = -1e9
        for p in ctx.provinces where p.controllerIdx == ctx.nationIdx && !p.isUnderSiege && p.enemyTroops <= 50.0 {
            let sc = fields.stagingRallyScore[p.index]
                + (p.isCapital ? 10.0 : 0.0)
                - (topology.frontNodes[p.index] != nil ? 12.0 : 0.0) // 优先选二线而非直接挨打的一线
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestIdx == -1 || p.index < bestIdx)) {
                bestScore = sc
                bestIdx = p.index
            }
        }
        return bestIdx >= 0 ? bestIdx : ctx.capitalProvinceIdx
    }

    private static func evaluateReserveCommitment(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        rotatingCount: Int
    ) -> (ReserveTrigger, Int?, MilitaryV2.ArmyOperationalRole) {
        // 触发 1：己方都城或关键割点/要塞正遭围攻，紧急投入解围！
        let besiegedFriendly = ctx.provinces.filter { $0.controllerIdx == ctx.nationIdx && $0.isUnderSiege }
            .sorted { a, b in
                let sa = (a.isCapital ? 100.0 : 0.0) + (1.0 - a.siegeResistanceRatio) * 60.0 + (topology.friendlyArticulationProvinces.contains(a.index) ? 40.0 : 0.0)
                let sb = (b.isCapital ? 100.0 : 0.0) + (1.0 - b.siegeResistanceRatio) * 60.0 + (topology.friendlyArticulationProvinces.contains(b.index) ? 40.0 : 0.0)
                return abs(sa - sb) > 1e-4 ? sa > sb : a.index < b.index
            }
        if let urgentSiege = besiegedFriendly.first {
            return (.liftCriticalSiege, urgentSiege.index, .reliefColumn)
        }

        // 触发 2：侦察预警发现敌军即将撕裂我方重要防线缺口（非佯攻且缺口显著）
        if let worstWarn = intel.warnings.first(where: { !$0.likelyFeint && $0.urgencyScore >= 68.0 && $0.defenseDeficit >= 1_500.0 }) {
            return (.plugBreakthrough, worstWarn.threatenedProvinceIdx, .reliefColumn)
        }

        // 触发 3：存在极佳敌口袋封口点（合围势场峰值 ≥ 78）且我方非溃退态势
        if ctx.powerRatio >= 0.90 {
            var bestPinch = -1
            var bestEnc = 78.0
            for (pi, fn) in topology.frontNodes where !fn.isFriendly {
                if fields.encirclement[pi] > bestEnc {
                    bestEnc = fields.encirclement[pi]
                    bestPinch = pi
                }
            }
            if bestPinch >= 0 {
                return (.sealEncirclement, bestPinch, .flankingPincer)
            }
        }

        // 触发 4：战役进入纵深扩张期，投入预备队沿主攻走廊扩大战果！
        if campaign.phase == .exploitation, let obj = campaign.primaryObjectiveProvinceIdx {
            return (.exploitBreach, obj, .mainSpearhead)
        }

        // 触发 5：前线多支军团轮换撤下，预备队顶上缺口
        if rotatingCount >= 2, let anchor = campaign.anchorDefenseProvinces.first {
            return (.relieveExhaustedLine, anchor, .pinningFixer)
        }

        return (.none, nil, .strategicReserve)
    }

    private static func reserveSuitability(army: MilitaryV2.ArmySnap, hubIdx: Int, ctx: MilitaryV2.NationBattleContext) -> Double {
        let hub = ctx.provinces[hubIdx]
        let d = jsHypot(army.x - hub.x, army.y - hub.y)
        var sc = army.readiness * 50.0 + army.speed * 18.0 - d * 0.14
        if army.tacticalClass == .eliteGuard || army.tacticalClass == .fastMobile { sc += 16.0 }
        if army.tacticalClass == .fireSupport { sc -= 18.0 } // 炮兵优先前线攻坚，不闲置在预备队
        return sc
    }

    private static func preferredClassesForRole(_ role: MilitaryV2.ArmyOperationalRole) -> [MilitaryV2.UnitTacticalClass] {
        switch role {
        case .mainSpearhead:      return [.heavyShock, .eliteGuard, .fastMobile, .lineInfantry]
        case .flankingPincer:     return [.fastMobile, .heavyShock, .eliteGuard]
        case .pinningFixer:       return [.lineInfantry, .militiaGarrison, .heavyShock]
        case .siegeTrain:         return [.fireSupport, .heavyShock]
        case .logisticsRaider:    return [.fastMobile, .eliteGuard]
        case .reliefColumn:       return [.fastMobile, .eliteGuard, .heavyShock]
        case .consolidationGuard: return [.militiaGarrison, .lineInfantry]
        case .coastalDefense:     return [.lineInfantry, .militiaGarrison, .fireSupport]
        default:                  return [.lineInfantry, .heavyShock, .fastMobile]
        }
    }

    private static func pickNearestSuitableArmyIndex(
        from pool: [MilitaryV2.ArmySnap],
        targetIdx: Int,
        preferredClasses: [MilitaryV2.UnitTacticalClass],
        ctx: MilitaryV2.NationBattleContext
    ) -> Int? {
        guard !pool.isEmpty, targetIdx >= 0 && targetIdx < ctx.provinces.count else { return nil }
        let tgt = ctx.provinces[targetIdx]
        var bestPos = -1
        var bestScore = -1e12
        for (i, a) in pool.enumerated() {
            let d = jsHypot(a.x - tgt.x, a.y - tgt.y)
            let classBonus: Double = {
                if let rank = preferredClasses.firstIndex(of: a.tacticalClass) {
                    return 30.0 - Double(rank) * 8.0
                }
                return 0.0
            }()
            let sc = classBonus + a.readiness * 28.0 + min(22.0, a.troops / 450.0) - d * 0.18 - (a.isFighting ? 25.0 : 0.0)
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestPos == -1 || Collate.less(a.id, pool[bestPos].id))) {
                bestScore = sc
                bestPos = i
            }
        }
        return bestPos >= 0 ? bestPos : nil
    }

    private static func resolveAxisMoveTarget(
        army: MilitaryV2.ArmySnap,
        axis: CampaignDoctrinePlannerAI.CampaignAxis,
        phase: MilitaryV2.CampaignPhase,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields
    ) -> Int {
        // 准备期或塑势期（非佯攻）：先在集结出发州集中兵力，形成拳头再一举出击！
        if phase == .preparation || (phase == .shaping && !axis.isFeintAxis && ctx.provinces[axis.stagingProvinceIdx].friendlyTroops < 3_000.0) {
            return axis.stagingProvinceIdx
        }
        // 已有足够兵力或已进入总攻/扩张期：按链条依次拿下目标州
        for obj in axis.objectiveChain {
            if obj >= 0 && obj < ctx.provinces.count && ctx.provinces[obj].controllerIdx != ctx.nationIdx {
                return obj
            }
        }
        return axis.stagingProvinceIdx
    }

    private static func defaultFormation(for role: MilitaryV2.ArmyOperationalRole) -> String {
        switch role {
        case .mainSpearhead, .flankingPincer, .reliefColumn: return "wedge"
        case .siegeTrain:                                    return "crane"
        case .pinningFixer, .consolidationGuard, .coastalDefense: return "phalanx"
        case .logisticsRaider, .recoveryRotation:            return "skirmish"
        default:                                             return "standard"
        }
    }
}
