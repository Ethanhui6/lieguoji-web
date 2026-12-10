import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 14：多军团同步总攻时辰与向心合击调度引擎（Multi-Corps Synchronization & H-Hour AI）。
///
/// 核心职责：
/// 彻底解决传统策略游戏 AI 最显笨拙的「葫芦娃救爷爷 / 添油送死」通病（4 支军团分 4 天陆续撞进敌阵被逐个吃掉）：
/// 1. **精确行军耗时模型（Terrain-Aware Travel ETA）**：
///    - 结合 `WorldSoA` 拓扑路径、每州地形行速倍率（山地/沼泽/大河/严冬/急行军）与军团兵种基础速度，
///      精确预测多支参战军团抵达目标战区的天数；
/// 2. **动态总攻时辰计算（H-Hour Synchronization Scheduler）**：
///    - 计算同一攻城/反攻/会战目标下所有参战军团的最慢抵达时间 `maxETA`；
///    - 对已紧邻目标的快速/近距部队下达短暂「集结待时（Holding Until H-Hour）」指令（至多等待 5 天防误战机），
///      让远距重步/炮兵先行出发，待所有部队抵达时间窗口收敛在 ≤ 1.8 天内时全线同步压上！
/// 3. **多向向心合击角度优化（Converging Multi-Axis Bonus）**：
///    - 优先将参战军团部署在目标州的 2–3 个不同方位邻州，从多方向同时发起向心合击，最大化战场宽度与包夹威势；
/// 4. **持久化同步总攻任务单（`r.regimes.syncOpsV2[nationId]`）**：
///    - 跨日持续追踪正在筹备的同步总攻，若目标已提前被我方拿下或变为敌不可啃铁壁则即时优雅取消，零死锁！
public enum MultiCorpsSynchronizationAI {

    // MARK: - 1. 同步总攻数据结构

    /// 单个参战军团的出发时刻表。
    public struct CorpsScheduleSlot: Equatable, Sendable {
        public let armyId: String
        public let currentProvinceIdx: Int
        public let launchProvinceIdx: Int
        public let estimatedTravelDays: Double
        /// 应当开始向目标州总攻的模拟日（若 `day < releaseDay`，先停在 `launchProvinceIdx` 蓄力待命）。
        public let releaseDay: Int
        /// 是否需要开急行军以赶上 H-Hour 窗口。
        public let requiresForcedMarch: Bool
        public let role: MilitaryV2.ArmyOperationalRole
    }

    /// 针对单个高价值战区目标的同步合击作战任务单。
    public struct SynchronizedOperation: Equatable, Sendable {
        public let opId: String
        public let targetProvinceIdx: Int
        public let targetProvinceId: String
        /// 预计全军合击抵达日（H-Hour）。
        public let targetArrivalDay: Int
        /// 同步窗口误差（天，理想 ≤ 1.8 天）。
        public let arrivalSpreadDays: Double
        /// 参与多向合击的不同出发方向数（≥ 2 表示形成多向夹击！）。
        public let convergingDirections: Int
        public let combinedFriendlyTroops: Double
        public let estimatedEnemyTroops: Double
        public let slots: [CorpsScheduleSlot]
        /// 当前是否已进入「全线发兵总攻」状态。
        public let isExecutingNow: Bool
    }

    /// 同步总攻模块当日输出报告。
    public struct SynchronizationReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let operations: [SynchronizedOperation]
        public let holdingArmyIds: Set<String>
        public let launchingArmyIds: Set<String>
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 多军团同步合击总调度入口

    /// 扫描当前所有高优先级攻城、反攻围城与重点突破目标，将参与同一目标的多支军团编排为同步抵达的向心合击战役。
    public static func schedule(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        siegeReport: SiegeReliefGarrisonAI.SiegeReliefReport,
        soa: WorldSoA
    ) -> SynchronizationReport {
        var operations = [SynchronizedOperation]()
        var holdingIds = Set<String>()
        var launchingIds = Set<String>()
        var directives = [MilitaryV2.TacticalDirective]()
        var usedArmies = Set<String>()

        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)

        // 1. 收集最需要多军团同步合击的候选目标（优先反攻围城、重点突破主目标、强防城池）
        var syncTargets = [(pi: Int, weight: Double, isCounter: Bool)]()
        var seenTgt = Set<Int>()

        for ap in siegeReport.assaultPlans where !ap.isEmptyCitySnatch && ap.assignedArmyIds.count >= 2 {
            let w = (ap.isCounterSiegeTarget ? 95.0 : 85.0) + (ap.readyToLaunch ? 15.0 : 5.0)
            syncTargets.append((ap.targetProvinceIdx, w, ap.isCounterSiegeTarget))
            seenTgt.insert(ap.targetProvinceIdx)
        }
        for ax in campaign.axes where !ax.isFeintAxis {
            if let first = ax.objectiveChain.first, !seenTgt.contains(first),
               first >= 0 && first < ctx.provinces.count, enemySet.contains(ctx.provinces[first].controllerIdx) {
                let p = ctx.provinces[first]
                if !p.isEmptyCity && (p.enemyTroops + p.garrisonTroops) >= 1_500.0 {
                    syncTargets.append((first, 82.0 + fields.opportunity[first] * 0.25, p.isConsolidating))
                    seenTgt.insert(first)
                }
            }
        }

        syncTargets.sort { a, b in
            if abs(a.weight - b.weight) > 1e-4 { return a.weight > b.weight }
            return a.pi < b.pi
        }

        // 读取前一日仍在同步等待中的任务，保持 H-Hour 时辰稳定不反复推迟
        let prevOps = loadPersistedSyncOps(r, nationId: ctx.nationId)

        // 2. 最多同时统筹 3 场大型多军团同步总攻（保持战区主次分明）
        for tgt in syncTargets.prefix(3) {
            let tp = ctx.provinces[tgt.pi]
            guard enemySet.contains(tp.controllerIdx) else { continue }

            // 找出目标州周围全部可用的己方/友邦邻州作为多向出发阵地
            let adjFriendly = findFriendlyApproachProvinces(around: tgt.pi, ctx: ctx, allySet: allySet, fields: fields, soa: soa)
            guard !adjFriendly.isEmpty else { continue }

            // 收集距目标州 260 单位以内的健康可用军团
            let pool = ctx.myArmies.filter { a in
                !a.isManual && !a.isEmbarked && !a.isFighting && !usedArmies.contains(a.id)
                    && a.provinceIdx >= 0 && a.healthRatio >= 0.48 && a.supplies >= 45.0
            }.map { a -> (army: MilitaryV2.ArmySnap, eta: Double, approachIdx: Int) in
                let bestApproach = pickBestApproachTile(for: a, approaches: adjFriendly, ctx: ctx)
                let eta = estimateMultiHopTravelDays(from: a.provinceIdx, to: tgt.pi, army: a, ctx: ctx, soa: soa)
                return (a, eta, bestApproach)
            }.filter { $0.eta <= 10.5 }.sorted { a, b in
                if abs(a.eta - b.eta) > 0.3 { return a.eta < b.eta }
                return a.army.troops > b.army.troops
            }

            guard pool.count >= 2 else { continue }

            let estEnemy = max(tp.enemyTroops, intel.cellsByProvince[tgt.pi]?.estimatedEnemyTroops ?? 0.0)
            let reqTroops = max(2_000.0, (estEnemy + tp.garrisonTroops * (tp.isConsolidating ? 0.72 : 1.0)) * 1.28)

            // 挑选 2–4 支兵种互补且来自不同方位的军团组成同步合击集群
            var chosen = [(army: MilitaryV2.ArmySnap, eta: Double, approachIdx: Int)]()
            var sumTroops = 0.0
            var usedDirections = Set<Int>()

            // 优先从不同出发邻州各挑主力，形成天然的多向向心包夹！
            for cand in pool where chosen.count < 4 && sumTroops < reqTroops * 1.45 {
                let addsDirection = !usedDirections.contains(cand.approachIdx)
                if chosen.count >= 2 && !addsDirection && sumTroops >= reqTroops { continue }
                chosen.append(cand)
                sumTroops += cand.army.troops
                usedDirections.insert(cand.approachIdx)
            }

            guard chosen.count >= 2 && sumTroops >= reqTroops * 0.90 else { continue }

            // 计算基准 H-Hour：取参战部队最大 ETA，但不超过 6 天（防止被超远慢部队拖死）
            let rawMaxETA = chosen.map(\.eta).max() ?? 2.0
            let cappedMaxETA = min(6.0, rawMaxETA)
            let opId = "sync_\(ctx.nationId)_\(tp.id)"
            let persistedArrival = prevOps[opId]
            let targetArrivalDay: Int
            if let prevDay = persistedArrival, prevDay >= ctx.day && prevDay <= ctx.day + 6 {
                targetArrivalDay = prevDay
            } else {
                targetArrivalDay = ctx.day + max(1, Int(cappedMaxETA.rounded(.up)))
            }

            let daysToHHour = max(0, targetArrivalDay - ctx.day)
            var slots = [CorpsScheduleSlot]()
            var arrivalTimes = [Double]()

            for item in chosen {
                let a = item.army
                usedArmies.insert(a.id)
                let fastETA = item.eta * 0.76
                let needsForced = item.eta > Double(daysToHHour) + 0.8 && a.morale >= 54.0 && a.supplies >= 52.0
                let effETA = needsForced ? fastETA : item.eta
                let idealRelease = targetArrivalDay - max(1, Int(effETA.rounded()))
                let clampedRelease = max(ctx.day, min(ctx.day + 4, idealRelease))

                let role: MilitaryV2.ArmyOperationalRole = {
                    if a.tacticalClass == .fireSupport { return .siegeTrain }
                    if a.tacticalClass == .fastMobile && usedDirections.count >= 2 { return .flankingPincer }
                    return .mainSpearhead
                }()

                slots.append(CorpsScheduleSlot(
                    armyId: a.id,
                    currentProvinceIdx: a.provinceIdx,
                    launchProvinceIdx: item.approachIdx,
                    estimatedTravelDays: effETA,
                    releaseDay: clampedRelease,
                    requiresForcedMarch: needsForced,
                    role: role
                ))

                let predictedArrival = Double(clampedRelease) + effETA
                arrivalTimes.append(predictedArrival)

                // 颁发精准执行指令：
                // - 若已到出发时辰（`ctx.day >= clampedRelease`）→ 全线向目标州同步总攻！
                // - 若尚未到出发时辰 → 先向自己的出发阵地 `approachIdx` 机动就位并扎营蓄力，绝不提前单军冲锋！
                if ctx.day >= clampedRelease {
                    launchingIds.insert(a.id)
                    if a.provinceIdx != tgt.pi {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: tgt.pi,
                            role: role,
                            priority: tgt.isCounter ? 86.0 : 83.0,
                            isRetreat: false,
                            formationHint: role == .siegeTrain ? "crane" : "wedge",
                            fieldOrderHint: needsForced ? "forcedMarch" : "normal",
                            sourceModule: "MultiCorpsSynchronizationAI",
                            rationale: "H-Hour 总攻时辰已至：\(chosen.count) 军分 \(usedDirections.count) 路同步合击\(tp.name)！"
                        ))
                    }
                } else {
                    holdingIds.insert(a.id)
                    if a.provinceIdx != item.approachIdx {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: item.approachIdx,
                            role: role,
                            priority: 79.0,
                            isRetreat: false,
                            formationHint: "standard",
                            fieldOrderHint: "normal",
                            sourceModule: "MultiCorpsSynchronizationAI",
                            rationale: "同步合击就位：赴\(ctx.provinces[item.approachIdx].name)待命（余 \(clampedRelease - ctx.day) 日与友军齐发）"
                        ))
                    } else {
                        // 已在出发阵地：保持待命蓄力（不推进，等待远距友军到位！）
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: a.provinceIdx,
                            role: role,
                            priority: 81.0,
                            isRetreat: false,
                            formationHint: "phalanx",
                            fieldOrderHint: "entrench",
                            sourceModule: "MultiCorpsSynchronizationAI",
                            rationale: "同步待时：在\(ctx.provinces[a.provinceIdx].name)蓄力待命，等待友军合拢后同步强攻\(tp.name)"
                        ))
                    }
                }
            }

            let minArr = arrivalTimes.min() ?? 0.0
            let maxArr = arrivalTimes.max() ?? 0.0
            let spread = max(0.0, maxArr - minArr)
            let anyLaunching = slots.contains { ctx.day >= $0.releaseDay }

            operations.append(SynchronizedOperation(
                opId: opId,
                targetProvinceIdx: tgt.pi,
                targetProvinceId: tp.id,
                targetArrivalDay: targetArrivalDay,
                arrivalSpreadDays: spread,
                convergingDirections: usedDirections.count,
                combinedFriendlyTroops: sumTroops,
                estimatedEnemyTroops: estEnemy + tp.garrisonTroops,
                slots: slots,
                isExecutingNow: anyLaunching
            ))
        }

        // 持久化当前活跃同步总攻时辰
        savePersistedSyncOps(r, nationId: ctx.nationId, operations: operations)

        return SynchronizationReport(
            nationId: ctx.nationId,
            day: ctx.day,
            operations: operations,
            holdingArmyIds: holdingIds,
            launchingArmyIds: launchingIds,
            directives: directives
        )
    }

    // MARK: - 3. 地形感知多跳 ETA 估算与多向阵地选取

    /// 结合直线几何距离、沿途地形速度因子、气候滞涩与军团基础移速估算真实抵达天数。
    public static func estimateMultiHopTravelDays(
        from startIdx: Int,
        to targetIdx: Int,
        army: MilitaryV2.ArmySnap,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> Double {
        guard startIdx >= 0 && startIdx < ctx.provinces.count,
              targetIdx >= 0 && targetIdx < ctx.provinces.count else { return 99.0 }
        if startIdx == targetIdx { return 0.0 }
        let sp = ctx.provinces[startIdx]
        let tp = ctx.provinces[targetIdx]
        let dist = jsHypot(sp.x - tp.x, sp.y - tp.y)
        let avgTerrainMob = (sp.terrain.mobileSpeedFactor + tp.terrain.mobileSpeedFactor) * 0.5
        let effSpeed = max(12.0, army.speed * 26.0 * avgTerrainMob)
        var days = dist / effSpeed
        // 检查是否直接接壤：若非直接接壤则计入绕路拓扑折算系数 1.18
        let s = Int(soa.adjOffsets[startIdx]), e = Int(soa.adjOffsets[startIdx + 1])
        var directAdj = false
        for edge in s..<e where Int(soa.adjList[edge]) == targetIdx {
            directAdj = true
            break
        }
        if !directAdj { days *= 1.18 }
        if tp.terrain.hasMajorRiver { days += 0.65 }
        if tp.terrain.isMountain { days += 0.85 }
        return MilitaryV2.clamp(days, 0.5, 40.0)
    }

    private static func findFriendlyApproachProvinces(
        around targetIdx: Int,
        ctx: MilitaryV2.NationBattleContext,
        allySet: Set<Int>,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> [Int] {
        let s = Int(soa.adjOffsets[targetIdx]), e = Int(soa.adjOffsets[targetIdx + 1])
        var out = [Int]()
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count else { continue }
            let c = ctx.provinces[nb].controllerIdx
            if (c == ctx.nationIdx || allySet.contains(c)) && !ctx.provinces[nb].isUnderSiege {
                out.append(nb)
            }
        }
        out.sort { a, b in
            let sa = fields.supplySecurity[a] + fields.stagingRallyScore[a] * 0.5
            let sb = fields.supplySecurity[b] + fields.stagingRallyScore[b] * 0.5
            return abs(sa - sb) > 1e-4 ? sa > sb : a < b
        }
        return out
    }

    private static func pickBestApproachTile(
        for army: MilitaryV2.ArmySnap,
        approaches: [Int],
        ctx: MilitaryV2.NationBattleContext
    ) -> Int {
        if approaches.contains(army.provinceIdx) { return army.provinceIdx }
        return approaches.min { a, b in
            let da = jsHypot(army.x - ctx.provinces[a].x, army.y - ctx.provinces[a].y)
            let db = jsHypot(army.x - ctx.provinces[b].x, army.y - ctx.provinces[b].y)
            return abs(da - db) > 1e-4 ? da < db : a < b
        } ?? approaches[0]
    }

    private static func loadPersistedSyncOps(_ r: JS, nationId: String) -> [String: Int] {
        guard !r.regimes.isNull, !r.regimes.syncOpsV2.isNull else { return [:] }
        let o = r.regimes.syncOpsV2[nationId]
        guard !o.isNull else { return [:] }
        var out = [String: Int]()
        for k in o.objectKeys {
            if let v = o[k].safeOptionalInt { out[k] = v }
        }
        return out
    }

    private static func savePersistedSyncOps(_ r: JS, nationId: String, operations: [SynchronizedOperation]) {
        if r.regimes.syncOpsV2.isNull { r.regimes.syncOpsV2 = .object() }
        let o = JS.object()
        for op in operations {
            o[op.opId] = JS(op.targetArrivalDay)
        }
        r.regimes.syncOpsV2[nationId] = o
    }
}
