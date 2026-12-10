import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 19：兵不厌诈 · 战役级佯动欺骗与转真突击引擎（Operational Deception & Maskirovka AI）。
///
/// 核心职责：
/// 实现真正跨日闭环的「声东击西 / 战略欺骗（Maskirovka）」状态机，而非一次性贴标签：
/// 1. **双翼选点（Decoy Wing vs. True Strike Wing）**：
///    - 在拥有 ≥ 2 个战区翼侧的大中型战线上，选定一处敌重兵关注但非我主攻方向的翼侧作为「佯动诱饵点」，
///      同时悄悄选定远离诱饵、敌防较弱的另一翼作为「真正秘密突破点」；
/// 2. **跨日追踪敌军上当程度（`r.regimes.deceptionV2[nationId]`）**：
///    - 记录诱饵点与真突破点在启动当日的敌军兵力基线；
///    - 随后 3–7 天内持续派遣 1 支偏师在诱饵翼积极压近造势，监测敌军是否将预备队抽调向诱饵翼（或真突破点敌军净减少 ≥ 15%）；
/// 3. **敌一上当即全线引爆真突破（Unleash True Thrust）**：
///    - 一旦侦测到敌军向佯动翼增兵或真突破点守备空虚，立刻将隐蔽蓄力的 2–3 支锋矢主力全线释放，急行突袭真突破点撕开大口子！
/// 4. **超时止损与换计**：若超过 9 天敌军老谋深算纹丝不动，自动和平结案释放兵力避免长期僵持。
public enum OperationalDeceptionFeintAI {

    // MARK: - 1. 欺骗状态机强类型结构

    public enum DeceptionPhase: String, Codable, CaseIterable, Sendable {
        case inactive = "inactive"
        case stagingDecoy = "staging_decoy"          // 偏师赴诱饵翼造势，主力在真翼隐蔽蓄力
        case monitoringShift = "monitoring_shift"    // 监测敌军兵力调动是否上钩
        case unleashingTrue = "unleashing_true"      // 敌已上钩！主力闪电突袭真突破点！
        case completed = "completed"                 // 本轮计策完成，进入冷却期

        public var label: String {
            switch self {
            case .inactive:        return "无佯动"
            case .stagingDecoy:    return "声东造势"
            case .monitoringShift: return "观敌调动"
            case .unleashingTrue:  return "击西爆发"
            case .completed:       return "奇计收官"
            }
        }
    }

    public struct DeceptionOperation: Equatable, Sendable {
        public let nationId: String
        public let phase: DeceptionPhase
        public let startedDay: Int
        public let decoyTargetIdx: Int
        public let decoyStagingIdx: Int
        public let trueTargetIdx: Int
        public let trueStagingIdx: Int
        public let baselineEnemyAtDecoy: Double
        public let baselineEnemyAtTrue: Double
        /// 测算出的敌军上钩转移幅度（正值表示敌军确实抽兵去堵佯攻点了！）。
        public let measuredEnemyShiftRatio: Double
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 战役欺骗闭环调度主入口

    public static func tick(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> DeceptionOperation? {
        // 仅高才统帅（军事才能 ≥ 56）且拥有足够兵团（≥ 4 支）执行声东击西、钳形或闪击学说时激活
        let eligibleDoctrine = (campaign.doctrine == .feintAndMainAxisSurprise
            || campaign.doctrine == .cannaeDoubleEnvelopment
            || campaign.doctrine == .schwerpunktBreakthrough)
        guard ctx.aiProfile.militaryTalent >= 56.0 && ctx.myArmies.count >= 4 && eligibleDoctrine else {
            return nil
        }

        if r.regimes.deceptionV2.isNull { r.regimes.deceptionV2 = .object() }
        let saved = r.regimes.deceptionV2[ctx.nationId]
        let enemySet = Set(ctx.enemyNationIndices)

        // 1. 尝试加载既有进行中的声东击西计策
        if !saved.isNull, let rawPhase = saved.phase.optionalString, let prevPhase = DeceptionPhase(rawValue: rawPhase) {
            let cooldownUntil = saved.cooldownUntilDay.safeOptionalInt ?? 0
            if prevPhase == .completed || prevPhase == .inactive {
                if ctx.day < cooldownUntil { return nil }
            } else if let decoyPid = saved.decoyTargetId.optionalString,
                      let truePid = saved.trueTargetId.optionalString,
                      let decoyStagePid = saved.decoyStageId.optionalString,
                      let trueStagePid = saved.trueStageId.optionalString,
                      let decoyIdx = soa.provIndex[decoyPid],
                      let trueIdx = soa.provIndex[truePid],
                      let decoyStageIdx = soa.provIndex[decoyStagePid],
                      let trueStageIdx = soa.provIndex[trueStagePid] {

                let started = saved.startedDay.safeOptionalInt ?? ctx.day
                let elapsed = max(0, ctx.day - started)
                let baseDecoy = saved.baseDecoyEnemy.optionalNumber ?? 1_500.0
                let baseTrue = saved.baseTrueEnemy.optionalNumber ?? 1_500.0

                // 若真目标已被我方成功拿下或持续超过 11 天，收官进入 16 天冷却期
                if !enemySet.contains(ctx.provinces[trueIdx].controllerIdx) || elapsed >= 11 {
                    saved.phase = JS(DeceptionPhase.completed.rawValue)
                    saved.cooldownUntilDay = JS(ctx.day + 16)
                    return nil
                }

                let curDecoyEnemy = intel.cellsByProvince[decoyIdx]?.estimatedEnemyTroops ?? ctx.provinces[decoyIdx].enemyTroops
                let curTrueEnemy = intel.cellsByProvince[trueIdx]?.estimatedEnemyTroops ?? ctx.provinces[trueIdx].enemyTroops
                let decoyIncrease = (curDecoyEnemy - baseDecoy) / max(800.0, baseDecoy)
                let trueDrop = (baseTrue - curTrueEnemy) / max(800.0, baseTrue)
                let shiftMetric = decoyIncrease * 0.55 + trueDrop * 0.75

                let nextPhase: DeceptionPhase
                switch prevPhase {
                case .stagingDecoy:
                    nextPhase = elapsed >= 2 ? .monitoringShift : .stagingDecoy
                case .monitoringShift:
                    // 敌军上钩（抽兵 ≥ 14% 或等待满 5 天窗口成熟）→ 立即引爆击西主力总攻！
                    nextPhase = (shiftMetric >= 0.14 || elapsed >= 5) ? .unleashingTrue : .monitoringShift
                case .unleashingTrue:
                    nextPhase = elapsed >= 9 ? .completed : .unleashingTrue
                default:
                    nextPhase = .completed
                }

                saved.phase = JS(nextPhase.rawValue)
                if nextPhase == .completed {
                    saved.cooldownUntilDay = JS(ctx.day + 16)
                    return nil
                }

                let dirs = buildDeceptionDirectives(
                    phase: nextPhase,
                    decoyIdx: decoyIdx,
                    decoyStageIdx: decoyStageIdx,
                    trueIdx: trueIdx,
                    trueStageIdx: trueStageIdx,
                    ctx: ctx
                )
                return DeceptionOperation(
                    nationId: ctx.nationId,
                    phase: nextPhase,
                    startedDay: started,
                    decoyTargetIdx: decoyIdx,
                    decoyStagingIdx: decoyStageIdx,
                    trueTargetIdx: trueIdx,
                    trueStagingIdx: trueStageIdx,
                    baselineEnemyAtDecoy: baseDecoy,
                    baselineEnemyAtTrue: baseTrue,
                    measuredEnemyShiftRatio: shiftMetric,
                    directives: dirs
                )
            }
        }

        // 2. 启动全新一轮声东击西计策：需在主战区内找到两个彼此相距足够远的翼侧目标
        guard let th = topology.theaters.first(where: { $0.theaterId == campaign.primaryTheaterId }) ?? topology.theaters.first,
              th.sectors.count >= 2 else { return nil }

        let ranked = th.sectors.filter { !$0.enemyProvinces.isEmpty && !$0.friendlyProvinces.isEmpty }
            .sorted { a, b in
                if abs(a.offensiveSuitability - b.offensiveSuitability) > 1e-4 { return a.offensiveSuitability > b.offensiveSuitability }
                return a.sectorId < b.sectorId
            }
        guard ranked.count >= 2 else { return nil }

        let trueSector = ranked[0]
        let decoySector = ranked[ranked.count - 1]
        guard let trueTarget = trueSector.enemyProvinces.max(by: { fields.opportunity[$0] < fields.opportunity[$1] }),
              let decoyTarget = decoySector.enemyProvinces.max(by: { fields.threat[$0] < fields.threat[$1] }),
              trueTarget != decoyTarget else { return nil }

        let sep = jsHypot(ctx.provinces[trueTarget].x - ctx.provinces[decoyTarget].x, ctx.provinces[trueTarget].y - ctx.provinces[decoyTarget].y)
        guard sep >= 65.0 else { return nil }

        let trueStage = trueSector.friendlyProvinces.max { fields.stagingRallyScore[$0] < fields.stagingRallyScore[$1] } ?? trueSector.friendlyProvinces[0]
        let decoyStage = decoySector.friendlyProvinces.max { fields.stagingRallyScore[$0] < fields.stagingRallyScore[$1] } ?? decoySector.friendlyProvinces[0]

        let baseDecoy = intel.cellsByProvince[decoyTarget]?.estimatedEnemyTroops ?? ctx.provinces[decoyTarget].enemyTroops
        let baseTrue = intel.cellsByProvince[trueTarget]?.estimatedEnemyTroops ?? ctx.provinces[trueTarget].enemyTroops

        let rec = JS.object()
        rec.phase = JS(DeceptionPhase.stagingDecoy.rawValue)
        rec.startedDay = JS(ctx.day)
        rec.decoyTargetId = JS(ctx.provinces[decoyTarget].id)
        rec.decoyStageId = JS(ctx.provinces[decoyStage].id)
        rec.trueTargetId = JS(ctx.provinces[trueTarget].id)
        rec.trueStageId = JS(ctx.provinces[trueStage].id)
        rec.baseDecoyEnemy = JS(baseDecoy)
        rec.baseTrueEnemy = JS(baseTrue)
        rec.cooldownUntilDay = JS(0)
        r.regimes.deceptionV2[ctx.nationId] = rec

        let dirs = buildDeceptionDirectives(
            phase: .stagingDecoy,
            decoyIdx: decoyTarget,
            decoyStageIdx: decoyStage,
            trueIdx: trueTarget,
            trueStageIdx: trueStage,
            ctx: ctx
        )

        return DeceptionOperation(
            nationId: ctx.nationId,
            phase: .stagingDecoy,
            startedDay: ctx.day,
            decoyTargetIdx: decoyTarget,
            decoyStagingIdx: decoyStage,
            trueTargetIdx: trueTarget,
            trueStagingIdx: trueStage,
            baselineEnemyAtDecoy: baseDecoy,
            baselineEnemyAtTrue: baseTrue,
            measuredEnemyShiftRatio: 0.0,
            directives: dirs
        )
    }

    // MARK: - 3. 声东击西指令生成器

    private static func buildDeceptionDirectives(
        phase: DeceptionPhase,
        decoyIdx: Int,
        decoyStageIdx: Int,
        trueIdx: Int,
        trueStageIdx: Int,
        ctx: MilitaryV2.NationBattleContext
    ) -> [MilitaryV2.TacticalDirective] {
        var dirs = [MilitaryV2.TacticalDirective]()
        var used = Set<String>()
        let decoyProv = ctx.provinces[decoyIdx]
        let trueProv = ctx.provinces[trueIdx]

        // 1. 选 1 支轻巧次要部队赴佯攻翼造势（绝不用最强的王牌师做诱饵）
        let decoyPool = ctx.myArmies.filter { !$0.isManual && !$0.isEmbarked && !$0.isFighting && $0.provinceIdx >= 0 }
            .sorted { a, b in
                let da = jsHypot(a.x - decoyProv.x, a.y - decoyProv.y)
                let db = jsHypot(b.x - decoyProv.x, b.y - decoyProv.y)
                return abs(da - db) > 1e-4 ? da < db : a.troops < b.troops
            }
        if let decoyArmy = decoyPool.first, jsHypot(decoyArmy.x - decoyProv.x, decoyArmy.y - decoyProv.y) <= 220.0 {
            used.insert(decoyArmy.id)
            let dTgt = (phase == .stagingDecoy) ? decoyStageIdx : decoyIdx
            if decoyArmy.provinceIdx != dTgt {
                dirs.append(MilitaryV2.TacticalDirective(
                    armyId: decoyArmy.id,
                    targetProvinceIdx: dTgt,
                    role: .pinningFixer,
                    priority: 72.0,
                    isRetreat: false,
                    formationHint: "skirmish",
                    fieldOrderHint: "normal",
                    sourceModule: "OperationalDeceptionFeintAI",
                    rationale: "声东佯动：在\(decoyProv.name)方向大张旗鼓牵制吸引敌预备队"
                ))
            }
        }

        // 2. 选 2 支重兵主力在真突破翼隐蔽集结；一旦进入 `unleashingTrue` 立即雷霆突击！
        let truePool = ctx.myArmies.filter { !$0.isManual && !$0.isEmbarked && !$0.isFighting && !used.contains($0.id) && $0.healthRatio >= 0.55 && $0.provinceIdx >= 0 }
            .sorted { a, b in
                let da = jsHypot(a.x - trueProv.x, a.y - trueProv.y)
                let db = jsHypot(b.x - trueProv.x, b.y - trueProv.y)
                let sa = a.troops * 0.01 - da * 0.18
                let sb = b.troops * 0.01 - db * 0.18
                return abs(sa - sb) > 1e-4 ? sa > sb : Collate.less(a.id, b.id)
            }
        for a in truePool.prefix(2) {
            guard jsHypot(a.x - trueProv.x, a.y - trueProv.y) <= 240.0 else { continue }
            used.insert(a.id)
            if phase == .unleashingTrue {
                if a.provinceIdx != trueIdx {
                    dirs.append(MilitaryV2.TacticalDirective(
                        armyId: a.id,
                        targetProvinceIdx: trueIdx,
                        role: .mainSpearhead,
                        priority: 87.0,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "OperationalDeceptionFeintAI",
                        rationale: "击西爆发：敌已被佯动调走，主力锋矢闪电突袭真正弱点\(trueProv.name)！"
                    ))
                }
            } else {
                if a.provinceIdx != trueStageIdx {
                    dirs.append(MilitaryV2.TacticalDirective(
                        armyId: a.id,
                        targetProvinceIdx: trueStageIdx,
                        role: .mainSpearhead,
                        priority: 73.0,
                        isRetreat: false,
                        formationHint: "standard",
                        fieldOrderHint: "entrench",
                        sourceModule: "OperationalDeceptionFeintAI",
                        rationale: "秘密蓄力：在\(ctx.provinces[trueStageIdx].name)隐蔽集结待机击西"
                    ))
                }
            }
        }
        return dirs
    }
}
