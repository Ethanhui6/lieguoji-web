import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 7：拟真攻城、同步解围、巩固警戒与反拉锯乒乓集结引擎（Siege, Relief & Garrison AI）。
///
/// 核心职责（与 `SiegeGarrisonEngine` 深度咬合）：
/// 1. **城破前同步星夜解围（Synchronized Relief Operation）**：
///    - 逐城估算「城防还可支撑天数」与各友军抵达 ETA；
///    - 优先在城池尚未沦陷前，调集总战力 ≥ 1.05×（叠加里应外合 +15% 与敌 −20% 夹击惩罚）的解围纵队同步赴援；
///    - 若该城已垂危必破、来不及在陷落前赶到，则果断取消送死式分散救援，无缝切换为「城破后集结反攻围城」！
/// 2. **彻底终结「反复夺城拉锯乒乓」（Anti-Ping-Pong Concentration & Staging）**：
///    - 调用 `SiegeGarrisonEngine.recommendedAssaultTroops(...)` + `MilitaryV2.predictCombat(...)` 严算攻克所需总兵力（野战敌军 + 占领守备军 + 城防系数 + 反复易手惩罚）；
///    - 若单一近邻部队不足门槛，**严禁零散添油式单军硬撞**！转而在最安全的相邻集结州下达 `staging` 集结令，汇聚 2–3 支军团形成 ≥ 1.25×–1.48× 压倒性拳头后一次性同步发起反攻围城！
/// 3. **真正空城奇袭（Empty-City Coup-de-Main）**：
///    - 仅当敌州确实为 `isEmptyCity && enemyTroops <= 50`（城防守军耗尽或撤空）时，才派出 1 支轻快机动偏师飞骑接管，不牵动全局主力。
/// 4. **围城外围反解围掩护（Siege Screening Force）**：
///    - 当我方主力正在围攻敌方 Lv.3+ 重镇或都城时，在敌援军最可能来袭的必经通道布置掩护部队阻援打援，防敌军触发里应外合反杀！
public enum SiegeReliefGarrisonAI {

    // MARK: - 1. 攻城、解围与集结强类型数据结构

    /// 单个己方被围城池的解围评估结论。
    public enum ReliefVerdict: String, Codable, Sendable {
        case dispatchImmediateRelief = "dispatch_relief"     // 来得及在城破前赶到，立即星夜解围打里应外合！
        case stageForCounterSiege = "stage_counter_siege"    // 城防危在旦夕来不及解围，改在邻州集结待破城后反攻围城
        case garrisonHoldsAlone = "garrison_holds"           // 守军充沛敌军弱小，无需牵动主力
        case strategicallyAbandoned = "abandoned"            // 孤悬绝地且敌众我寡，保存实力不添油
    }

    /// 单城解围方案。
    public struct ReliefOperationPlan: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let verdict: ReliefVerdict
        public let estimatedDaysUntilFall: Double
        public let besiegingEnemyTroops: Double
        public let availableReliefTroops: Double
        public let stagingProvinceIdx: Int
        public let assignedReliefArmyIds: [String]
        public let urgencyScore: Double
    }

    /// 攻城/反攻集结方案（核心防拉锯乒乓机制）。
    public struct AssaultStagingPlan: Equatable, Sendable {
        public let targetProvinceIdx: Int
        public let targetProvinceId: String
        public let stagingProvinceIdx: Int
        public let requiredTroops: Double
        public let assembledTroops: Double
        /// 兵力是否已达到门槛，可以同步发起总攻/反攻围城！
        public let readyToLaunch: Bool
        public let isEmptyCitySnatch: Bool
        public let isCounterSiegeTarget: Bool
        public let isPingPongHotspot: Bool
        public let winProbability: Double
        public let assignedArmyIds: [String]
        public let screeningProvinceIdx: Int?
    }

    /// 本模块当日输出的完整攻防解围调度报告。
    public struct SiegeReliefReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let reliefPlans: [ReliefOperationPlan]
        public let assaultPlans: [AssaultStagingPlan]
        public let directives: [MilitaryV2.TacticalDirective]
        /// 被防拉锯机制「暂缓单军盲目硬冲、改为邻州集结」的目标州集合（供上游协调器压制旧版盲冲）。
        public let blockedTrickleTargetProvinces: Set<Int>
        /// 已触发星夜解围的高光被围城池列表（供演出系统标注「解围会战」）。
        public let activeReliefTargetProvinces: [Int]
    }

    // MARK: - 2. 攻城、解围与反乒乓总调度入口

    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> SiegeReliefReport {
        var directives = [MilitaryV2.TacticalDirective]()
        var assignedArmies = Set<String>()
        var reliefPlans = [ReliefOperationPlan]()
        var assaultPlans = [AssaultStagingPlan]()
        var blockedTrickle = Set<Int>()
        var activeReliefProvs = [Int]()

        let enemySet = Set(ctx.enemyNationIndices)

        // ============================================================
        // 阶段一：扫描全部正在被围攻的己方城池 → 解围会战决策
        // ============================================================
        let besiegedFriendly = ctx.provinces.filter { p in
            p.controllerIdx == ctx.nationIdx && p.isUnderSiege
        }.sorted { a, b in
            let sa = reliefPriorityScore(province: a, topology: topology)
            let sb = reliefPriorityScore(province: b, topology: topology)
            return abs(sa - sb) > 1e-4 ? sa > sb : a.index < b.index
        }

        for bp in besiegedFriendly.prefix(4) {
            let besiegers = max(bp.enemyTroops, intel.cellsByProvince[bp.index]?.estimatedEnemyTroops ?? 0.0)
            let daysLeft = estimateDaysUntilFall(province: bp, besiegingTroops: besiegers)
            let stagingIdx = pickSafeAdjacentFriendly(to: bp.index, ctx: ctx, fields: fields, soa: soa) ?? bp.index

            // 筛选 260 距离内的健康可解围军团（按抵达时间排序）
            let reliefCandidates = ctx.myArmies.filter { a in
                !a.isManual && !a.isEmbarked && !assignedArmies.contains(a.id)
                    && a.provinceIdx >= 0 && a.healthRatio >= 0.42 && a.morale >= 35.0
            }.map { a -> (army: MilitaryV2.ArmySnap, etaDays: Double) in
                let d = jsHypot(a.x - bp.x, a.y - bp.y)
                let eta = max(0.5, d / max(18.0, a.speed * 28.0))
                return (a, eta)
            }.filter { $0.etaDays <= 14.0 }.sorted { a, b in
                if abs(a.etaDays - b.etaDays) > 0.25 { return a.etaDays < b.etaDays }
                return a.army.troops > b.army.troops
            }

            // 若城内守军充沛（> 敌军 1.6×）且抵抗度 > 0.78，无需牵动野战主力
            if bp.garrisonTroops >= max(1_200.0, besiegers * 1.65) && bp.siegeResistanceRatio >= 0.78 && !bp.isCapital {
                reliefPlans.append(ReliefOperationPlan(
                    provinceIdx: bp.index, provinceId: bp.id, verdict: .garrisonHoldsAlone,
                    estimatedDaysUntilFall: daysLeft, besiegingEnemyTroops: besiegers,
                    availableReliefTroops: 0, stagingProvinceIdx: stagingIdx,
                    assignedReliefArmyIds: [], urgencyScore: 25.0
                ))
                continue
            }

            // 计算在城破前能赶到的援军兵力之和（叠加里应外合优势，只需敌军 0.88× 即可打赢解围战！）
            let timelyCandidates = reliefCandidates.filter { $0.etaDays <= daysLeft + 1.5 }
            let timelyTroops = timelyCandidates.reduce(0.0) { $0 + $1.army.troops }
            let neededForRelief = max(800.0, besiegers * 0.88)

            if timelyTroops >= neededForRelief {
                // 能救！同步派遣解围纵队星夜驰援，在城破前与城内守军形成里应外合！
                var chosenIds = [String]()
                var sumTroops = 0.0
                for item in timelyCandidates where sumTroops < neededForRelief * 1.30 && chosenIds.count < 3 {
                    let a = item.army
                    assignedArmies.insert(a.id)
                    chosenIds.append(a.id)
                    sumTroops += a.troops
                    if a.provinceIdx != bp.index {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: bp.index,
                            role: .reliefColumn,
                            priority: bp.isCapital ? 99.0 : 94.0,
                            isRetreat: false,
                            formationHint: "wedge",
                            fieldOrderHint: "forcedMarch",
                            sourceModule: "SiegeReliefGarrisonAI",
                            rationale: "星夜驰援被围的\(bp.name)，抢在城破前与城内 \(Int(bp.garrisonTroops)) 守备军里应外合解围！"
                        ))
                    }
                }
                activeReliefProvs.append(bp.index)
                reliefPlans.append(ReliefOperationPlan(
                    provinceIdx: bp.index, provinceId: bp.id, verdict: .dispatchImmediateRelief,
                    estimatedDaysUntilFall: daysLeft, besiegingEnemyTroops: besiegers,
                    availableReliefTroops: sumTroops, stagingProvinceIdx: stagingIdx,
                    assignedReliefArmyIds: chosenIds, urgencyScore: reliefPriorityScore(province: bp, topology: topology)
                ))
            } else {
                // 来不及在城破前集齐足够解围兵力！绝不分散添油送人头：
                // 改为在相邻安全集结州集中援军，等敌军破城、主力前出或虚弱后，以压倒性兵力发起反攻围城！
                let allNearbyTroops = reliefCandidates.prefix(3).reduce(0.0) { $0 + $1.army.troops }
                if allNearbyTroops >= max(1_000.0, besiegers * 0.72) && stagingIdx != bp.index {
                    var stagedIds = [String]()
                    for item in reliefCandidates.prefix(2) {
                        let a = item.army
                        assignedArmies.insert(a.id)
                        stagedIds.append(a.id)
                        if a.provinceIdx != stagingIdx {
                            directives.append(MilitaryV2.TacticalDirective(
                                armyId: a.id,
                                targetProvinceIdx: stagingIdx,
                                role: .reliefColumn,
                                priority: 84.0,
                                isRetreat: false,
                                formationHint: "phalanx",
                                fieldOrderHint: "normal",
                                sourceModule: "SiegeReliefGarrisonAI",
                                rationale: "\(bp.name)城防危殆单军难救，先在邻州集结待机反攻围城，避免零散添油"
                            ))
                        }
                    }
                    reliefPlans.append(ReliefOperationPlan(
                        provinceIdx: bp.index, provinceId: bp.id, verdict: .stageForCounterSiege,
                        estimatedDaysUntilFall: daysLeft, besiegingEnemyTroops: besiegers,
                        availableReliefTroops: allNearbyTroops, stagingProvinceIdx: stagingIdx,
                        assignedReliefArmyIds: stagedIds, urgencyScore: 72.0
                    ))
                } else {
                    reliefPlans.append(ReliefOperationPlan(
                        provinceIdx: bp.index, provinceId: bp.id, verdict: .strategicallyAbandoned,
                        estimatedDaysUntilFall: daysLeft, besiegingEnemyTroops: besiegers,
                        availableReliefTroops: allNearbyTroops, stagingProvinceIdx: stagingIdx,
                        assignedReliefArmyIds: [], urgencyScore: 30.0
                    ))
                }
            }
        }

        // ============================================================
        // 阶段二：审视全部前沿敌州与刚失守处于巩固期的敌占城 → 严控反拉锯乒乓！
        // ============================================================
        var candidateTargets = Set<Int>()
        for th in topology.theaters {
            for epi in th.enemyFrontProvinces { candidateTargets.insert(epi) }
        }
        for ax in campaign.axes {
            if let first = ax.objectiveChain.first { candidateTargets.insert(first) }
        }

        let orderedTargets = candidateTargets.filter { pi in
            pi >= 0 && pi < ctx.provinces.count && enemySet.contains(ctx.provinces[pi].controllerIdx)
        }.sorted { a, b in
            let sa = assaultPriorityScore(pi: a, ctx: ctx, fields: fields, campaign: campaign)
            let sb = assaultPriorityScore(pi: b, ctx: ctx, fields: fields, campaign: campaign)
            return abs(sa - sb) > 1e-4 ? sa > sb : a < b
        }

        for tgtIdx in orderedTargets.prefix(8) {
            let tp = ctx.provinces[tgtIdx]
            let estField = max(tp.enemyTroops, intel.cellsByProvince[tgtIdx]?.estimatedEnemyTroops ?? 0.0)
            let reqInfo = SiegeGarrisonEngine.recommendedAssaultTroops(
                r,
                provinceId: tp.id,
                enemyFieldTroops: estField,
                attackerNation: ctx.nationId,
                day: ctx.day
            )

            // 特例 1：真正空城（守备军 ≤ 120 且无野战军且非高防要塞）→ 派 1 支轻快偏师闪电接管！
            if tp.isEmptyCity && estField <= 80.0 {
                if let fastSnatcher = ctx.myArmies.filter({ a in
                    !a.isManual && !a.isEmbarked && !assignedArmies.contains(a.id)
                        && !a.isFighting && a.provinceIdx >= 0 && a.troops >= 400.0
                }).min(by: { a, b in
                    let da = jsHypot(a.x - tp.x, a.y - tp.y) / max(0.8, a.speed)
                    let db = jsHypot(b.x - tp.x, b.y - tp.y) / max(0.8, b.speed)
                    return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
                }) {
                    let dist = jsHypot(fastSnatcher.x - tp.x, fastSnatcher.y - tp.y)
                    if dist <= 220.0 {
                        assignedArmies.insert(fastSnatcher.id)
                        if fastSnatcher.provinceIdx != tgtIdx {
                            directives.append(MilitaryV2.TacticalDirective(
                                armyId: fastSnatcher.id,
                                targetProvinceIdx: tgtIdx,
                                role: .logisticsRaider,
                                priority: 85.0,
                                isRetreat: false,
                                formationHint: "wedge",
                                fieldOrderHint: "forcedMarch",
                                sourceModule: "SiegeReliefGarrisonAI",
                                rationale: "侦察确认\(tp.name)为真正空城，派快速偏师闪电进占并建立守备"
                            ))
                        }
                        assaultPlans.append(AssaultStagingPlan(
                            targetProvinceIdx: tgtIdx, targetProvinceId: tp.id,
                            stagingProvinceIdx: fastSnatcher.provinceIdx,
                            requiredTroops: 350.0, assembledTroops: fastSnatcher.troops,
                            readyToLaunch: true, isEmptyCitySnatch: true,
                            isCounterSiegeTarget: false, isPingPongHotspot: false,
                            winProbability: 0.99, assignedArmyIds: [fastSnatcher.id],
                            screeningProvinceIdx: nil
                        ))
                    }
                }
                continue
            }

            // 常规或巩固期反攻目标：选取最安全紧邻的己方集结出发州
            guard let stageIdx = pickSafeAdjacentFriendly(to: tgtIdx, ctx: ctx, fields: fields, soa: soa) else { continue }
            let stageProv = ctx.provinces[stageIdx]

            // 统计已在集结州或距目标极近（可同步抵达）的己方可用军团
            let nearbyPool = ctx.myArmies.filter { a in
                !a.isManual && !a.isEmbarked && !assignedArmies.contains(a.id)
                    && !a.isFighting && a.provinceIdx >= 0 && a.healthRatio >= 0.45
            }.filter { a in
                jsHypot(a.x - stageProv.x, a.y - stageProv.y) <= 210.0
            }.sorted { a, b in
                let aAtStage = (a.provinceIdx == stageIdx) ? 1 : 0
                let bAtStage = (b.provinceIdx == stageIdx) ? 1 : 0
                if aAtStage != bAtStage { return aAtStage > bAtStage }
                let da = jsHypot(a.x - stageProv.x, a.y - stageProv.y)
                let db = jsHypot(b.x - stageProv.x, b.y - stageProv.y)
                return abs(da - db) > 1e-4 ? da < db : a.troops > b.troops
            }

            guard !nearbyPool.isEmpty else { continue }

            // 严格结合时代防乒乓底线与兰彻斯特胜率预测：杜绝单军添油送死与反复翻旗！
            let oddsFloor = max(ctx.eraProfile.antiPingPongOddsFloor, reqInfo.isRecentlyFlippedHotspot ? 1.38 : 1.22)
            let effectiveRequired = max(reqInfo.requiredTroops, (estField + reqInfo.garrisonTroops) * oddsFloor)

            let stagedRightNow = nearbyPool.filter { $0.provinceIdx == stageIdx || $0.provinceIdx == tgtIdx }
            let stagedTroops = stagedRightNow.reduce(0.0) { $0 + $1.troops }
            let potentialPool = Array(nearbyPool.prefix(4))
            let potentialTroops = potentialPool.reduce(0.0) { $0 + $1.troops }

            let pred = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
                attackerTroops: max(stagedTroops, potentialTroops * 0.75),
                defenderFieldTroops: estField,
                defenderGarrisonTroops: reqInfo.garrisonTroops,
                defenseLevel: tp.defenseLevel,
                terrain: tp.terrain,
                isCounterSiegeConsolidating: reqInfo.isConsolidatingTarget,
                attackerCombinedArmsBonus: hasCombinedArms(armies: potentialPool) ? 0.14 : 0.0
            ))

            let readyToStrike = (stagedTroops >= effectiveRequired * 0.92 && pred.winProbability >= 0.60 && !pred.isMeatGrinder)
                || (tp.friendlyTroops > 0.0 && (tp.friendlyTroops + stagedTroops) >= effectiveRequired * 0.90)

            if readyToStrike {
                // 兵力已经集中完毕：同步发起总攻/反攻围城！
                var strikeIds = [String]()
                var sentTroops = 0.0
                for a in potentialPool where sentTroops < effectiveRequired * 1.35 && strikeIds.count < 3 {
                    assignedArmies.insert(a.id)
                    strikeIds.append(a.id)
                    sentTroops += a.troops
                    if a.provinceIdx != tgtIdx {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: tgtIdx,
                            role: a.tacticalClass == .fireSupport ? .siegeTrain : .mainSpearhead,
                            priority: reqInfo.isConsolidatingTarget ? 83.0 : 80.0,
                            isRetreat: false,
                            formationHint: tp.defenseLevel >= 3.0 ? "crane" : "wedge",
                            fieldOrderHint: "normal",
                            sourceModule: "SiegeReliefGarrisonAI",
                            rationale: reqInfo.isConsolidatingTarget
                                ? "优势兵力集结完毕（\(Int(sentTroops)) vs 需 \(Int(effectiveRequired))），对\(tp.name)发动同步反攻围城！"
                                : "兵力集中达标，同步强攻\(tp.name)城防"
                        ))
                    }
                }

                // 若目标为 Lv.3+ 重镇或都城，尝试抽 1 支掩护部队卡住敌援军来路（围点打援！）
                var screenProv: Int? = nil
                if tp.defenseLevel >= 3.0 || tp.isCapital {
                    screenProv = findEnemyReliefApproachProvince(around: tgtIdx, enemySet: enemySet, ctx: ctx, soa: soa)
                    if let sp = screenProv, let screener = nearbyPool.first(where: { !assignedArmies.contains($0.id) && $0.troops >= 1_200.0 }) {
                        assignedArmies.insert(screener.id)
                        if screener.provinceIdx != sp {
                            directives.append(MilitaryV2.TacticalDirective(
                                armyId: screener.id,
                                targetProvinceIdx: sp,
                                role: .pinningFixer,
                                priority: 75.0,
                                isRetreat: false,
                                formationHint: "phalanx",
                                fieldOrderHint: "entrench",
                                sourceModule: "SiegeReliefGarrisonAI",
                                rationale: "围点打援：在敌援必经之路截阻援军，保护\(tp.name)围城主力"
                            ))
                        }
                    }
                }

                assaultPlans.append(AssaultStagingPlan(
                    targetProvinceIdx: tgtIdx, targetProvinceId: tp.id,
                    stagingProvinceIdx: stageIdx, requiredTroops: effectiveRequired,
                    assembledTroops: sentTroops, readyToLaunch: true,
                    isEmptyCitySnatch: false, isCounterSiegeTarget: reqInfo.isConsolidatingTarget,
                    isPingPongHotspot: reqInfo.isRecentlyFlippedHotspot,
                    winProbability: pred.winProbability, assignedArmyIds: strikeIds,
                    screeningProvinceIdx: screenProv
                ))
            } else if potentialTroops >= effectiveRequired * 0.85 && !pred.isMeatGrinder {
                // 周边总兵力足够，但尚分散在不同州：下达「集结待攻令」，禁止单军先冲！
                blockedTrickle.insert(tgtIdx)
                var gatherIds = [String]()
                for a in potentialPool.prefix(3) {
                    assignedArmies.insert(a.id)
                    gatherIds.append(a.id)
                    if a.provinceIdx != stageIdx {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: stageIdx,
                            role: .mainSpearhead,
                            priority: 77.0,
                            isRetreat: false,
                            formationHint: "standard",
                            fieldOrderHint: "normal",
                            sourceModule: "SiegeReliefGarrisonAI",
                            rationale: "防零散添油：先赴\(stageProv.name)集结至 \(Int(effectiveRequired)) 兵力再同步攻打\(tp.name)"
                        ))
                    }
                }
                assaultPlans.append(AssaultStagingPlan(
                    targetProvinceIdx: tgtIdx, targetProvinceId: tp.id,
                    stagingProvinceIdx: stageIdx, requiredTroops: effectiveRequired,
                    assembledTroops: stagedTroops, readyToLaunch: false,
                    isEmptyCitySnatch: false, isCounterSiegeTarget: reqInfo.isConsolidatingTarget,
                    isPingPongHotspot: reqInfo.isRecentlyFlippedHotspot,
                    winProbability: pred.winProbability, assignedArmyIds: gatherIds,
                    screeningProvinceIdx: nil
                ))
            } else {
                // 兵力远不够或属于高损绞肉要塞：严禁盲目撞墙！
                blockedTrickle.insert(tgtIdx)
            }
        }

        return SiegeReliefReport(
            nationId: ctx.nationId,
            day: ctx.day,
            reliefPlans: reliefPlans,
            assaultPlans: assaultPlans,
            directives: directives,
            blockedTrickleTargetProvinces: blockedTrickle,
            activeReliefTargetProvinces: activeReliefProvs
        )
    }

    // MARK: - 3. 辅助计算工具

    private static func reliefPriorityScore(
        province p: MilitaryV2.ProvinceSnap,
        topology: FrontlineTopologyAI.TopologyAnalysis
    ) -> Double {
        var sc = 40.0 + (1.0 - p.siegeResistanceRatio) * 45.0
        if p.isCapital { sc += 80.0 }
        if topology.friendlyArticulationProvinces.contains(p.index) { sc += 48.0 }
        if p.isPort { sc += 18.0 }
        if p.defenseLevel >= 3.0 { sc += p.defenseLevel * 6.0 }
        sc += min(25.0, p.garrisonTroops / 160.0)
        return sc
    }

    private static func estimateDaysUntilFall(province p: MilitaryV2.ProvinceSnap, besiegingTroops: Double) -> Double {
        let remFrac = max(0.05, p.siegeResistanceRatio)
        let fortResistanceDays = (6.0 + p.defenseLevel * 3.8 + min(12.0, p.garrisonTroops / 350.0)) * remFrac
        let pressure = max(0.45, min(3.2, besiegingTroops / max(900.0, p.garrisonTroops + 600.0)))
        return MilitaryV2.clamp(fortResistanceDays / pressure, 1.0, 45.0)
    }

    private static func assaultPriorityScore(
        pi: Int,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan
    ) -> Double {
        let p = ctx.provinces[pi]
        var sc = fields.opportunity[pi] * 1.15 + fields.encirclement[pi] * 0.45 - fields.fortResistance[pi] * 0.40
        if p.isEmptyCity { sc += 65.0 }
        if p.isConsolidating && p.legalOwnerIdx == ctx.nationIdx { sc += 32.0 } // 优先夺回新失本土，但必须集结达标！
        if p.isCapital { sc += 48.0 }
        if campaign.primaryObjectiveProvinceIdx == pi { sc += 30.0 }
        if p.recentFlipCount >= 2 && !p.isEmptyCity { sc -= Double(p.recentFlipCount) * 8.0 }
        return sc
    }

    private static func pickSafeAdjacentFriendly(
        to targetIdx: Int,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> Int? {
        let pCount = ctx.provinces.count
        guard targetIdx >= 0 && targetIdx < pCount else { return nil }
        let allySet = Set(ctx.alliedNationIndices)
        let s = Int(soa.adjOffsets[targetIdx]), e = Int(soa.adjOffsets[targetIdx + 1])
        var bestIdx = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < pCount else { continue }
            let p = ctx.provinces[nb]
            guard p.controllerIdx == ctx.nationIdx || allySet.contains(p.controllerIdx) else { continue }
            let sc = fields.supplySecurity[nb] * 0.75 + fields.stagingRallyScore[nb] * 0.55 + p.friendlyTroops * 0.008 - (p.isUnderSiege ? 45.0 : 0.0)
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestIdx == -1 || nb < bestIdx)) {
                bestScore = sc
                bestIdx = nb
            }
        }
        return bestIdx >= 0 ? bestIdx : nil
    }

    private static func findEnemyReliefApproachProvince(
        around targetIdx: Int,
        enemySet: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> Int? {
        let pCount = ctx.provinces.count
        let s = Int(soa.adjOffsets[targetIdx]), e = Int(soa.adjOffsets[targetIdx + 1])
        var bestIdx = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < pCount else { continue }
            let p = ctx.provinces[nb]
            guard enemySet.contains(p.controllerIdx) else { continue }
            // 优先选敌方援兵较少但连通敌腹地多的邻州前出卡位阻援
            let s2 = Int(soa.adjOffsets[nb]), e2 = Int(soa.adjOffsets[nb + 1])
            var enemyHinterlandLinks = 0
            for edge2 in s2..<e2 {
                let nb2 = Int(soa.adjList[edge2])
                if nb2 >= 0 && nb2 < pCount && nb2 != targetIdx && enemySet.contains(ctx.provinces[nb2].controllerIdx) {
                    enemyHinterlandLinks += 1
                }
            }
            guard enemyHinterlandLinks >= 1 else { continue }
            let sc = Double(enemyHinterlandLinks) * 18.0 - p.enemyTroops * 0.015 - p.defenseLevel * 6.0
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestIdx == -1 || nb < bestIdx)) {
                bestScore = sc
                bestIdx = nb
            }
        }
        return bestIdx >= 0 ? bestIdx : nil
    }

    private static func hasCombinedArms(armies: [MilitaryV2.ArmySnap]) -> Bool {
        var classes = Set<MilitaryV2.UnitTacticalClass>()
        for a in armies { classes.insert(a.tacticalClass) }
        return classes.count >= 2
    }
}
