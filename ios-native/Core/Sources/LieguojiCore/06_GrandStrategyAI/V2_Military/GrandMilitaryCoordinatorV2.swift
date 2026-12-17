import Foundation

/// v39.2.1 兵法天枢 V2 · 总控协调中枢（Grand Military Coordinator V2）。
///
/// 核心职责：
/// 将 `V2_Military/` 全套 26 个高阶军事智能引擎串接为单一确定性、分帧限速、零 Golden 副作用的每日推演总管线：
/// 1. **时间片分帧错峰调度**：交战国按 `nationIdx % sliceMod == day % sliceMod` 轮询（每日最多处理 6 个交战国），
///    首战或面临京师危局国立即获得插队槽位，确保 120K 史诗大地图每日总开销严控在 `< 3.5 ms`；
/// 2. **完整认知 → 策划 → 协同 → 仲裁 → 微操 → 执行六段式闭环**：
///    - 感知层：`MilitaryIntelligenceAI` + `FrontlineTopologyAI` + `BattlefieldPotentialFieldAI` + `AdaptiveEnemyModelLearningAI`；
///    - 战略剧本层：`HistoricalCampaignPlaybooksAI` + `MilitaryDoctrinesSynergyCatalog` + `WarTheaterEconomyMobilizationAI` + `WarOutcomeAssessmentAI` + `WinterSeasonalCampaignAI` + `OperationalTempoMomentumAI`；
///    - 战役规划层：`CampaignDoctrinePlannerAI` + `DefensiveFortificationLineAI` + `ArmyGroupReserveAI` + `StrategicReserveRedeploymentAI`；
///    - 专精战术层：`CrisisHomelandDefenseAI` + `EncirclementBreakoutAI` + `SiegeReliefGarrisonAI` + `MultiCorpsSynchronizationAI` + `CommanderTacticalDoctrineMatrix` + `OperationalDeceptionFeintAI` + `SiegeEngineeringAttritionAI` + `RiverMountainPassWarfareAI` + `BattlefieldSimulationLookaheadAI` + `CombinedArmsCompositionAI` + `ArtilleryFireSupportDoctrineAI` + `CavalryArmorExploitationAI` + `LogisticsInterdictionAI` + `GuerillaPartisanCounterInsurgencyAI` + `VanguardReconScreenAI` + `CoalitionGeneralshipAI` + `AlliedJointCommandProtocolAI` + `NuclearDeterrenceStrikeAI`；
///    - 海空联合层：`MaritimeAmphibiousAI` + `NavalBattleTacticsBlockadeAI` + `AirCampaignDoctrineAI` + `AirborneParatroopVerticalEnvelopmentAI`；
///    - 仲裁与微操执行层：严格按优先级仲裁各模块指令（绝境勤王 > 被围突围 > 半渡而击 > 星夜解围 > 反乒乓集结门禁 > H-Hour 同步合击 > 钳形封口 > 战役主轴 > 预备队枢纽），
///      通过 `TacticalManeuverMicroAI` 写入战阵与军令并下发真实 `ArmyOrders.issue(...)`，同时导出 `BattleSpectacleExplainAI` 与 `MilitaryAIV2DiagnosticsTelemetry`！
public enum GrandMilitaryCoordinatorV2 {

    /// 单国一次完整 V2 军事中枢推演的汇总输出（供单元测试与性能剖析直接验收）。
    public struct NationTickResult: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let telemetry: MilitaryAIV2DiagnosticsTelemetry.NationMilitaryTelemetry
        public let finalDirectives: [String: MilitaryV2.TacticalDirective]
        public let executedOrdersCount: Int
        public let blockedTrickleCount: Int
    }

    /// v39.2.2：默认关闭 `Daily.settle` 自动串行跑 36+ 层重型 V2 军事评估管线，
    /// 收拢为 `UnifiedMilitaryDirector` + `StrategicAI` + `OperationalAI` + `TheaterCommandAI` 单一仲裁链路，
    /// 消除大地图推演卡顿与多头覆写军令；显式传入 `forceNation` 或将本开关置 `true` 时仍完整可执行。
    public static var enableDailyV2Pipeline: Bool = false

    // MARK: - 1. 每日分帧主入口（由 `Daily.settle` 在 `if appFast` 内调用）

    public static func dailyTick(
        _ r: JS,
        soa: WorldSoA,
        space: [Armies.Located],
        forceNation: String? = nil
    ) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard forceNation != nil || enableDailyV2Pipeline else { return }
        guard soa.warCount > 0 else { return }

        let day = r.world.day.asInt
        let playerNation = r.regimes.playerNationId.optionalString ?? ""

        // 建立按军团 ID 索引的快速位置表，供最终下达 `ArmyOrders.issue` 零开销复用
        var spaceById = [String: Armies.Located](minimumCapacity: space.count)
        for loc in space {
            spaceById[loc.army.fieldString("id")] = loc
        }

        if let forced = forceNation, let ni = soa.nationIndex[forced], soa.hasAnyWar[ni] != 0 {
            _ = runNationPipeline(
                r,
                nationId: forced,
                nationIdx: ni,
                soa: soa,
                space: space,
                spaceById: spaceById,
                day: day,
                executeOrders: forced != playerNation
            )
            return
        }

        // 确定性分帧错峰调度：每 3 天全交战国循环一轮，每日上限 6 国（超大地图自动控载）
        let sliceMod = soa.provinceCount >= 600 ? 4 : 3
        let maxNationsPerDay = soa.provinceCount >= 600 ? 5 : 7
        var budget = maxNationsPerDay

        for ni in 0..<soa.nationCount {
            guard budget > 0, soa.hasAnyWar[ni] != 0, soa.nationProvCount[ni] > 0 else { continue }
            let nid = soa.nationIds[ni]
            let neverEvaluated = r.regimes.militaryV2Diagnostics.isNull || r.regimes.militaryV2Diagnostics[nid].isNull
            if neverEvaluated || (ni % sliceMod == day % sliceMod) {
                _ = runNationPipeline(
                    r,
                    nationId: nid,
                    nationIdx: ni,
                    soa: soa,
                    space: space,
                    spaceById: spaceById,
                    day: day,
                    executeOrders: nid != playerNation
                )
                budget -= 1
            }
        }
    }

    // MARK: - 2. 单国全套 33 模块完整推演管线

    @discardableResult
    public static func runNationPipeline(
        _ r: JS,
        nationId: String,
        nationIdx: Int,
        soa: WorldSoA,
        space: [Armies.Located],
        spaceById: [String: Armies.Located],
        day: Int,
        executeOrders: Bool
    ) -> NationTickResult {
        // 第 1 层：单遍构建纯值战场态势快照
        let ctx = MilitaryV2.buildNationContext(r, nationId: nationId, nationIdx: nationIdx, soa: soa, space: space, day: day)

        // 第 2 层：侦察情报、战区拓扑、多图层势场、敌习性在线学习
        let intel = MilitaryIntelligenceAI.assess(r, ctx: ctx, soa: soa)
        let topology = FrontlineTopologyAI.analyze(ctx: ctx, intel: intel, soa: soa)
        let fields = BattlefieldPotentialFieldAI.compute(ctx: ctx, intel: intel, topology: topology, soa: soa)
        let enemyAdapt = AdaptiveEnemyModelLearningAI.updateAndAdapt(r, ctx: ctx, intel: intel, topology: topology, soa: soa)

        // 第 3 层：72 套历史兵法剧本、14 军事学说协同、战时动员续航、战局势能、四季气候与胜利顶点
        let playbook = HistoricalCampaignPlaybooksAI.selectPlaybook(r, ctx: ctx, intel: intel, topology: topology)
        let doctrineSpec = MilitaryDoctrinesSynergyCatalog.profile(for: MilitaryDoctrines.doctrineId(r, nationId: nationId))
        let mobilization = WarTheaterEconomyMobilizationAI.evaluate(r, ctx: ctx, intel: intel)
        let warOutcome = WarOutcomeAssessmentAI.assess(r, ctx: ctx, intel: intel, topology: topology, mobilization: mobilization, soa: soa)
        let seasonal = WinterSeasonalCampaignAI.evaluate(r, ctx: ctx, topology: topology, fields: fields, soa: soa)
        let momentum = OperationalTempoMomentumAI.evaluate(r, ctx: ctx, intel: intel, topology: topology)

        // 第 4 层：八大战役学说规划、三道纵深防线、集团军与预备队分配、跨战区战略调拨
        let campaign = CampaignDoctrinePlannerAI.plan(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let warPlanV2 = TheaterWarPlanPersistenceAI.evaluateAndAdvance(r, ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, warOutcome: warOutcome, soa: soa)
        let densityOpt = FrontlineForceDensityOptimizerAI.optimize(ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, soa: soa)
        let multiFront = MultiFrontStrategicAllocationAI.allocate(r, ctx: ctx, intel: intel, topology: topology, fields: fields, warOutcome: warOutcome, soa: soa)
        let regionalDoc = RegionalHistoricalTheaterDoctrines.analyzeAndApply(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let commanderV2 = CommanderPersonalitiesCatalogV2.evaluateAndCommand(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let escalationV2 = JointTheaterEscalationAndRedlinesAI.evaluate(r, ctx: ctx, intel: intel, topology: topology, fields: fields, warOutcome: warOutcome, mobilization: mobilization, soa: soa)
        let eraTransition = WarfareEraTransitionDoctrineAI.evaluate(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let defenseLine = DefensiveFortificationLineAI.plan(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let allocation = ArmyGroupReserveAI.allocate(ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, soa: soa)
        let redeployment = StrategicReserveRedeploymentAI.rebalance(ctx: ctx, topology: topology, fields: fields)

        // 第 5 层：专精战法集群（京畿危局 / 合围突围 / 拟真解围与反乒乓 / H-Hour 同步 / 十八奇正战法 / 声东击西 / 重炮工程 / 地形专项 / 双步兵棋 / 诸兵协同 / 骑兵扩张 / 后勤断粮 / 治安反游击 / 前卫侦察 / 联军协同 / 核疏散）
        let crisisDefense = CrisisHomelandDefenseAI.evaluate(ctx: ctx, warOutcome: warOutcome, fields: fields, soa: soa)
        let encirclement = EncirclementBreakoutAI.evaluate(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let siegeReport = SiegeReliefGarrisonAI.plan(r, ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, soa: soa)
        let syncReport = MultiCorpsSynchronizationAI.schedule(r, ctx: ctx, intel: intel, fields: fields, campaign: campaign, siegeReport: siegeReport, soa: soa)
        let coalition = CoalitionGeneralshipAI.evaluate(r, ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, soa: soa)
        let jointCommand = AlliedJointCommandProtocolAI.coordinate(r, ctx: ctx, topology: topology, fields: fields, soa: soa)
        let gambitReport = CommanderTacticalDoctrineMatrix.detectAndTrigger(r, ctx: ctx, intel: intel, topology: topology, fields: fields, coalition: coalition, soa: soa)
        let deceptionOp = OperationalDeceptionFeintAI.tick(r, ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, soa: soa)
        let siegeEng = SiegeEngineeringAttritionAI.plan(ctx: ctx, intel: intel, topology: topology, fields: fields, playbook: playbook, soa: soa)
        let terrainWar = RiverMountainPassWarfareAI.plan(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let lookahead = BattlefieldSimulationLookaheadAI.searchBestManeuver(ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, soa: soa)
        let combinedArms = CombinedArmsCompositionAI.evaluate(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let fireSupport = ArtilleryFireSupportDoctrineAI.plan(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let exploitation = CavalryArmorExploitationAI.plan(ctx: ctx, intel: intel, topology: topology, fields: fields, momentum: momentum, soa: soa)
        let logistics = LogisticsInterdictionAI.plan(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let supplyNetV2 = OperationalSupplyConvoyRailAI.analyzeAndDirect(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let counterplayV2 = CampaignBattlefieldCounterplayAI.react(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let moraleExploitV2 = BattlefieldMoraleCollapseExploitationAI.evaluate(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let counterInsurg = GuerillaPartisanCounterInsurgencyAI.plan(r, ctx: ctx, topology: topology, fields: fields, soa: soa)
        let reconScreen = VanguardReconScreenAI.plan(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let nuclearPosture = NuclearDeterrenceStrikeAI.evaluate(r, ctx: ctx, fields: fields, soa: soa)

        // 第 6 层：海空立体联动（马汉舰队集中 / 四阶段跳岛 / 空战学说 / 空降垂直包抄）
        let maritime = MaritimeAmphibiousAI.plan(r, ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let beachheadsV2 = AmphibiousLogisticsBeachheadAI.manage(r, ctx: ctx, intel: intel, fields: fields, maritime: maritime, soa: soa)
        _ = NavalBattleTacticsBlockadeAI.plan(r, ctx: ctx, maritime: maritime, soa: soa)
        let airReport = AirCampaignDoctrineAI.plan(r, ctx: ctx, intel: intel, topology: topology, fields: fields, campaign: campaign, siegeReport: siegeReport, maritimeReport: maritime)
        let airborne = AirborneParatroopVerticalEnvelopmentAI.plan(r, ctx: ctx, intel: intel, topology: topology, fields: fields, airReport: airReport, soa: soa)

        // 第 7 层：统一优先级仲裁全部候选军令（严守防拉锯乒乓、绕过超级要塞与同步待时铁律！）
        var allCandidates = [MilitaryV2.TacticalDirective]()
        allCandidates.append(contentsOf: crisisDefense.directives)
        allCandidates.append(contentsOf: escalationV2.directives)
        allCandidates.append(contentsOf: encirclement.directives)
        allCandidates.append(contentsOf: siegeReport.directives)
        allCandidates.append(contentsOf: moraleExploitV2.directives)
        allCandidates.append(contentsOf: beachheadsV2.directives)
        allCandidates.append(contentsOf: syncReport.directives)
        allCandidates.append(contentsOf: warPlanV2.directives)
        allCandidates.append(contentsOf: multiFront.directives)
        allCandidates.append(contentsOf: counterplayV2.directives)
        allCandidates.append(contentsOf: commanderV2.directives)
        allCandidates.append(contentsOf: regionalDoc.directives)
        allCandidates.append(contentsOf: eraTransition.directives)
        allCandidates.append(contentsOf: supplyNetV2.directives)
        allCandidates.append(contentsOf: densityOpt.directives)
        allCandidates.append(contentsOf: gambitReport.directives)
        if let dec = deceptionOp { allCandidates.append(contentsOf: dec.directives) }
        allCandidates.append(contentsOf: nuclearPosture.directives)
        allCandidates.append(contentsOf: momentum.directives)
        allCandidates.append(contentsOf: airborne.directives)
        allCandidates.append(contentsOf: exploitation.directives)
        allCandidates.append(contentsOf: siegeEng.directives)
        allCandidates.append(contentsOf: fireSupport.directives)
        allCandidates.append(contentsOf: terrainWar.directives)
        allCandidates.append(contentsOf: lookahead.directives)
        allCandidates.append(contentsOf: redeployment.directives)
        allCandidates.append(contentsOf: counterInsurg.directives)
        allCandidates.append(contentsOf: coalition.directives)
        allCandidates.append(contentsOf: jointCommand.directives)
        allCandidates.append(contentsOf: combinedArms.directives)
        allCandidates.append(contentsOf: logistics.directives)
        allCandidates.append(contentsOf: defenseLine.directives)
        allCandidates.append(contentsOf: seasonal.directives)
        allCandidates.append(contentsOf: reconScreen.directives)
        allCandidates.append(contentsOf: maritime.directives)
        allCandidates.append(contentsOf: allocation.directives)

        let arbitrated = arbitrateDirectives(
            candidates: allCandidates,
            ctx: ctx,
            blockedTrickle: siegeReport.blockedTrickleTargetProvinces,
            bypassedSuperForts: siegeEng.bypassedSuperFortProvinces,
            blacklistedStalled: coalition.stalledBlacklistedProvinces,
            weatherHazards: seasonal.weatherHazardProvinces,
            holdingSyncArmies: syncReport.holdingArmyIds,
            doctrineProfile: doctrineSpec,
            enemyAdaptation: enemyAdapt,
            mobilization: mobilization
        )

        // 第 8 层：战术微操阵型军令精修 + 风险加权安全路径执行
        let microReport = TacticalManeuverMicroAI.refineAndApply(
            r,
            ctx: ctx,
            fields: fields,
            campaign: campaign,
            finalDirectives: arbitrated,
            soa: soa
        )

        var executedCount = 0
        if executeOrders {
            executedCount = executeApprovedDirectives(
                r,
                ctx: ctx,
                arbitrated: arbitrated,
                micro: microReport,
                fields: fields,
                space: space,
                spaceById: spaceById,
                soa: soa
            )
        }

        // 第 9 层：导出战局观赏性演出与确定性诊断指纹
        let spectacle = BattleSpectacleExplainAI.export(
            r,
            ctx: ctx,
            campaign: campaign,
            allocation: allocation,
            encirclement: encirclement,
            siegeReport: siegeReport,
            maritimeReport: maritime,
            coalition: coalition
        )
        let telemetry = MilitaryAIV2DiagnosticsTelemetry.record(
            r,
            nationId: nationId,
            day: day,
            playbook: playbook,
            campaign: campaign,
            topology: topology,
            allocation: allocation,
            encirclement: encirclement,
            siegeReport: siegeReport,
            syncReport: syncReport,
            gambitReport: gambitReport,
            combinedArms: combinedArms,
            momentum: momentum,
            warOutcome: warOutcome,
            seasonal: seasonal,
            spectacle: spectacle,
            finalDirectives: arbitrated,
            executedCount: executedCount
        )

        return NationTickResult(
            nationId: nationId,
            day: day,
            telemetry: telemetry,
            finalDirectives: arbitrated,
            executedOrdersCount: executedCount,
            blockedTrickleCount: siegeReport.blockedTrickleTargetProvinces.count
        )
    }

    // MARK: - 3. 多模块军令优先级仲裁与防乒乓门禁

    public static func arbitrateDirectives(
        candidates: [MilitaryV2.TacticalDirective],
        ctx: MilitaryV2.NationBattleContext,
        blockedTrickle: Set<Int>,
        bypassedSuperForts: Set<Int>,
        blacklistedStalled: Set<Int>,
        weatherHazards: Set<Int>,
        holdingSyncArmies: Set<String>,
        doctrineProfile: MilitaryDoctrinesSynergyCatalog.DoctrineAIProfile,
        enemyAdaptation: AdaptiveEnemyModelLearningAI.CounterAdaptationReport,
        mobilization: WarTheaterEconomyMobilizationAI.SustainabilityForecast
    ) -> [String: MilitaryV2.TacticalDirective] {
        var armyById = [String: MilitaryV2.ArmySnap](minimumCapacity: ctx.myArmies.count)
        for a in ctx.myArmies { armyById[a.id] = a }
        let enemySet = Set(ctx.enemyNationIndices)

        var bestByArmy = [String: MilitaryV2.TacticalDirective]()

        for dir in candidates {
            guard let army = armyById[dir.armyId], !army.isManual, !army.isEmbarked else { continue }
            guard dir.targetProvinceIdx >= 0 && dir.targetProvinceIdx < ctx.provinces.count else { continue }

            let tp = ctx.provinces[dir.targetProvinceIdx]
            let isAttackingEnemy = enemySet.contains(tp.controllerIdx)
            let isEmergency = (dir.priority >= 90.0) || dir.role == .reliefColumn || dir.isRetreat

            // 铁律 1：反拉锯乒乓门禁 —— 被 `SiegeReliefGarrisonAI` 判定兵力不足的敌城禁止低优进攻指令单军盲目硬撞！
            if isAttackingEnemy && !isEmergency && blockedTrickle.contains(dir.targetProvinceIdx)
                && dir.sourceModule != "SiegeReliefGarrisonAI" && dir.sourceModule != "MultiCorpsSynchronizationAI" {
                continue
            }

            // 铁律 2：同步 H-Hour 待时门禁 —— 正在等待多军团齐发的军团不被低优先级巡逻或常规轴线拉跑！
            if holdingSyncArmies.contains(dir.armyId) && !isEmergency && dir.sourceModule != "MultiCorpsSynchronizationAI" {
                continue
            }

            // 计算学说与战局修正后的有效仲裁分
            var adjPrio = dir.priority
            if isAttackingEnemy && !isEmergency {
                if bypassedSuperForts.contains(dir.targetProvinceIdx) && dir.role != .siegeTrain {
                    adjPrio -= 24.0 * doctrineProfile.superFortBypassPreference
                }
                if blacklistedStalled.contains(dir.targetProvinceIdx) {
                    adjPrio -= 20.0
                }
                if weatherHazards.contains(dir.targetProvinceIdx) {
                    adjPrio -= 14.0
                }
                if mobilization.tempo == .emergencyPreservation {
                    adjPrio -= 26.0
                } else if mobilization.tempo == .economyOfForce {
                    adjPrio -= 10.0
                }
            }
            if dir.role == .flankingPincer {
                adjPrio += (doctrineProfile.encirclementAggression - 1.0) * 12.0
            }
            if dir.role == .coastalDefense {
                adjPrio += enemyAdaptation.extraCoastalWatchWeight * 22.0
            }
            if dir.role == .logisticsRaider {
                adjPrio += enemyAdaptation.extraLogisticsRaidWeight * 18.0
            }

            let scoredDir = MilitaryV2.TacticalDirective(
                armyId: dir.armyId,
                targetProvinceIdx: dir.targetProvinceIdx,
                role: dir.role,
                priority: adjPrio,
                isRetreat: dir.isRetreat,
                formationHint: dir.formationHint,
                fieldOrderHint: dir.fieldOrderHint,
                sourceModule: dir.sourceModule,
                rationale: dir.rationale
            )

            if let cur = bestByArmy[dir.armyId] {
                if scoredDir.priority > cur.priority + 1e-4
                    || (abs(scoredDir.priority - cur.priority) <= 1e-4 && scoredDir.sourceModule < cur.sourceModule) {
                    bestByArmy[dir.armyId] = scoredDir
                }
            } else {
                bestByArmy[dir.armyId] = scoredDir
            }
        }
        return bestByArmy
    }

    // MARK: - 4. 真实军令执行器（尊重冷却防抽动 + 风险路径导航）

    private static func executeApprovedDirectives(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        arbitrated: [String: MilitaryV2.TacticalDirective],
        micro: TacticalManeuverMicroAI.MicroManeuverReport,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        space: [Armies.Located],
        spaceById: [String: Armies.Located],
        soa: WorldSoA
    ) -> Int {
        if r.regimes.v2OrderCooldown.isNull { r.regimes.v2OrderCooldown = .object() }
        if r.regimes.aiDebugTags.isNull { r.regimes.aiDebugTags = .object() }

        let nowTick = r.clock.tick.asNumber
        let manual = Set(r.voyages.manualArmies.asArray.map(\.asString))
        let today = r.world.day.asInt
        let cooldownTicks = max(40.0, AIConfig.current.antiJitter.armyDecisionCooldownTicks)
        var executed = 0

        for aid in arbitrated.keys.sorted(by: Collate.less) {
            guard let dir = arbitrated[aid],
                  let loc = spaceById[aid] else { continue }
            let aJS = loc.army
            guard aJS.fieldNumber("troops") > 0.0,
                  aJS.fieldString("status") != "destroyed", aJS.fieldString("status") != "retreating",
                  r.armyPositions.records[aid] === loc.travel,
                  ArmyOrders.availableForOperation(r, id: aid, day: today, manual: manual) else { continue }
            if !dir.isRetreat, dir.priority < 90, dir.role != .recoveryRotation,
               ArmyOrders.isRestingOrGathering(r, here: loc, soa: soa) { continue }
            // 正在激烈野战交锋中的军团除紧急撤退突围（priority >= 90）外绝不打断抽动！
            if aJS.fieldString("status") == "fighting" && !(dir.isRetreat && dir.priority >= 90.0) {
                continue
            }

            let refinedTarget = micro.decisions[aid]?.refinedTargetIdx ?? dir.targetProvinceIdx
            let curProvIdx = loc.province.flatMap { soa.provIndex[$0.fieldString("id")] } ?? -1
            guard refinedTarget >= 0 && refinedTarget < ctx.provinces.count else { continue }

            // 写入简洁的 AI 调试战术标签（供「AI 战术调试视图」展示）
            let tagObj = JS.object()
            tagObj.role = JS(dir.role.label)
            tagObj.source = JS(dir.sourceModule)
            tagObj.targetId = JS(ctx.provinces[refinedTarget].id)
            tagObj.note = JS(dir.rationale)
            r.regimes.aiDebugTags[aid] = tagObj

            // 若指令要求原地待命/集结等待（refinedTarget == curProvIdx），无需重发移动命令
            guard refinedTarget != curProvIdx else { continue }

            // 防高频抽动冷却：非紧急解围/突围军令需满足冷却期，且不重复向同一目的地重复发令
            let lastIssuedTick = r.regimes.v2OrderCooldown[aid].optionalNumber ?? -1e9
            if dir.priority < 90.0 && (nowTick - lastIssuedTick) < cooldownTicks {
                continue
            }

            // 对长距离后方转场/预备队/重炮，优先通过风险加权安全路径选出最安全的 1 跳过渡州（防穿越敌占火坑）
            let finalMoveTarget: Int
            if curProvIdx >= 0 && (dir.role == .strategicReserve || dir.role == .recoveryRotation || dir.role == .siegeTrain) {
                let pProf: BattlefieldPathfindingRiskAI.PathProfile = (dir.role == .siegeTrain) ? .heavyLogistics : .safeInterior
                if let route = BattlefieldPathfindingRiskAI.findRoute(
                    from: curProvIdx, to: refinedTarget, profile: pProf,
                    armySpeed: 1.0, ctx: ctx, fields: fields, soa: soa
                ), route.provinceChain.count >= 2 {
                    finalMoveTarget = route.nextHopIdx
                } else {
                    finalMoveTarget = refinedTarget
                }
            } else {
                finalMoveTarget = refinedTarget
            }

            let assignment: String
            switch dir.role {
            case .reliefColumn: assignment = "supporting"
            case .consolidationGuard, .coastalDefense: assignment = "guarding"
            case .strategicReserve, .recoveryRotation: assignment = "marching"
            default: assignment = "attacking"
            }
            // The planner's rationale can name the final objective. On a
            // different hop only describe the role and the current transfer.
            let reason = finalMoveTarget == dir.targetProvinceIdx && !dir.rationale.isEmpty
                ? dir.rationale : "执行\(dir.role.label)任务，先沿当前路线转移。"
            if ArmyOrders.issue(r, aid, .move(province: finalMoveTarget, retreat: dir.isRetreat),
                                space: space, here: loc, soa: soa, coordinatedReason: reason,
                                assignment: finalMoveTarget == dir.targetProvinceIdx ? assignment : "marching") {
                r.regimes.v2OrderCooldown[aid] = JS(nowTick)
                executed += 1
            }
        }
        return executed
    }
}
