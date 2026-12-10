import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 16：双步推演沙盘与极小极大兵棋搜索引擎（Battlefield Simulation Lookahead AI）。
///
/// 核心职责：
/// 让 AI 不再「只看眼前一步贪便宜」，而是像人类大战略棋手一样在脑内推演「我动一步 → 敌应一步 → 我再动一步」的 2-Ply 兵棋树：
/// 1. **轻量级虚拟兵棋盘（TacticalBoardState）**：从 `NationBattleContext` 与 `WorldSoA` 抽出局部前沿 1–2 跳子图，
///    纯值数组零副作用模拟移动、遭遇战损（兰彻斯特模型）、围城留守、敌军最佳反扑与补给线截断风险；
/// 2. **候选战区方案生成器（Candidate Plan Generator）**：基于主锋集中、左翼钳击、右翼钳击、重点防御反击、围魏救赵五类战法，
///    构建多组多军团协同动作组合；
/// 3. **敌方最优应对反演（Adversarial Best-Response / Minimax）**：
///    对每个己方候选方案，模拟敌方将就近未交战主力调往关键缺口反击或截断我方退路的最坏情况；
/// 4. **风险调整后战略期望评分（Risk-Adjusted Payoff）**：
///    将领才能越高，越看重规避敌方反包与保持预备队完整；选出综合净胜值最高的候选行动修正前线指令！
public enum BattlefieldSimulationLookaheadAI {

    // MARK: - 1. 轻量兵棋推演盘面模型

    /// 沙盘局部州状态（值类型，支持高速拷贝回溯）。
    public struct SimProvinceState: Equatable, Sendable {
        public let provinceIdx: Int
        public var controllerSide: Int8 // 1 = 友方, -1 = 敌方, 0 = 中立
        public var friendlyTroops: Double
        public var enemyTroops: Double
        public var garrisonTroops: Double
        public var defenseLevel: Double
        public var isConsolidating: Bool
        public var isCapital: Bool
        public var isArticulation: Bool
        public var isPort: Bool
        public var strategicValue: Double
    }

    /// 单步沙盘移动动作。
    public struct SimMoveAction: Equatable, Sendable {
        public let armyId: String
        public let fromIdx: Int
        public let toIdx: Int
        public let troops: Double
        public let isFast: Bool
        public let isArtillery: Bool
    }

    /// 完整候选多军团行动方案及其 2-Ply 推演评估结果。
    public struct EvaluatedPlanCandidate: Equatable, Sendable {
        public let planLabel: String
        public let moves: [SimMoveAction]
        /// 己方首步推进后的净收益分（夺城 + 歼敌 − 己损）。
        public let ply1Payoff: Double
        /// 计入敌方最优反击/反包后的最坏情况净收益分。
        public let adversarialMinimaxPayoff: Double
        /// 推演后我方暴露断供风险惩罚。
        public let exposurePenalty: Double
        /// 最终风险调整综合分。
        public let finalScore: Double
        /// 推演预计净夺取敌州数。
        public let projectedNetProvinceGain: Int
        /// 推演预计敌我战损交换比（> 1.0 为我方赚）。
        public let projectedExchangeRatio: Double
    }

    /// 兵棋搜索报告。
    public struct LookaheadReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let evaluatedCandidates: [EvaluatedPlanCandidate]
        public let bestPlan: EvaluatedPlanCandidate?
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 2-Ply 兵棋前瞻搜索总入口

    public static func searchBestManeuver(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> LookaheadReport {
        // 筛选参与前沿兵棋推演的最多 6 支核心机动主力（保证总推演开销 < 0.35ms！）
        let frontSet = Set(topology.theaters.flatMap(\.friendlyFrontProvinces))
        let enemyFrontSet = Set(topology.theaters.flatMap(\.enemyFrontProvinces))
        guard !frontSet.isEmpty && !enemyFrontSet.isEmpty else {
            return LookaheadReport(nationId: ctx.nationId, day: ctx.day, evaluatedCandidates: [], bestPlan: nil, directives: [])
        }

        let activeArmies = ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !a.isFighting
                && a.provinceIdx >= 0 && a.healthRatio >= 0.45 && a.supplies >= 40.0
                && (frontSet.contains(a.provinceIdx) || isWithinOneHop(of: frontSet, from: a.provinceIdx, soa: soa))
        }.prefix(6)

        guard !activeArmies.isEmpty else {
            return LookaheadReport(nationId: ctx.nationId, day: ctx.day, evaluatedCandidates: [], bestPlan: nil, directives: [])
        }

        // 1. 构造局部前沿 2 跳虚拟兵棋盘
        let board = buildLocalSimBoard(
            frontSet: frontSet,
            enemyFrontSet: enemyFrontSet,
            ctx: ctx,
            intel: intel,
            topology: topology,
            soa: soa
        )

        // 2. 生成 5 类风格迥异的候选多军团联动方案（集中猛攻 / 钳形绕翼 / 防守固线 / 诱敌侧击 / 反扑要害）
        let rawCandidates = generateCandidatePlans(
            armies: Array(activeArmies),
            board: board,
            ctx: ctx,
            topology: topology,
            fields: fields,
            campaign: campaign,
            soa: soa
        )
        guard !rawCandidates.isEmpty else {
            return LookaheadReport(nationId: ctx.nationId, day: ctx.day, evaluatedCandidates: [], bestPlan: nil, directives: [])
        }

        // 3. 对每个候选方案执行 2-Ply 极小极大推演（己方动作 → 战场结算 → 敌方最优反扑 → 二次校验）
        let talentRiskAversion = MilitaryV2.clamp(0.45 + (ctx.aiProfile.militaryTalent - 40.0) / 110.0, 0.35, 0.92)
        var evaluated = [EvaluatedPlanCandidate]()
        evaluated.reserveCapacity(rawCandidates.count)

        for cand in rawCandidates {
            let res = evaluatePlanTwoPly(
                label: cand.label,
                moves: cand.moves,
                initialBoard: board,
                riskAversion: talentRiskAversion,
                ctx: ctx,
                soa: soa
            )
            evaluated.append(res)
        }

        evaluated.sort { a, b in
            if abs(a.finalScore - b.finalScore) > 1e-4 { return a.finalScore > b.finalScore }
            return a.planLabel < b.planLabel
        }

        let best = evaluated.first
        var directives = [MilitaryV2.TacticalDirective]()
        if let best, best.finalScore > 8.0 {
            for mv in best.moves where mv.toIdx != mv.fromIdx {
                let targetIsEnemy = (board[mv.toIdx]?.controllerSide == -1)
                let role: MilitaryV2.ArmyOperationalRole = targetIsEnemy
                    ? (mv.isArtillery ? .siegeTrain : (mv.isFast ? .flankingPincer : .mainSpearhead))
                    : .pinningFixer
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: mv.armyId,
                    targetProvinceIdx: mv.toIdx,
                    role: role,
                    priority: MilitaryV2.clamp(70.0 + min(14.0, best.finalScore * 0.14), 68.0, 84.0),
                    isRetreat: false,
                    formationHint: targetIsEnemy ? (mv.isFast ? "wedge" : "crane") : "phalanx",
                    fieldOrderHint: targetIsEnemy ? "normal" : "entrench",
                    sourceModule: "BattlefieldSimulationLookaheadAI",
                    rationale: "双步兵棋最优解「\(best.planLabel)」（预估净收益 \(Int(best.finalScore))，交换比 \(String(format: "%.2f", best.projectedExchangeRatio))）"
                ))
            }
        }

        return LookaheadReport(
            nationId: ctx.nationId,
            day: ctx.day,
            evaluatedCandidates: evaluated,
            bestPlan: best,
            directives: directives
        )
    }

    // MARK: - 3. 局部兵棋盘构建与候选生成

    private static func buildLocalSimBoard(
        frontSet: Set<Int>,
        enemyFrontSet: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        soa: WorldSoA
    ) -> [Int: SimProvinceState] {
        var relevant = frontSet.union(enemyFrontSet)
        let pCount = ctx.provinces.count
        for pi in Array(relevant) {
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                if nb >= 0 && nb < pCount { relevant.insert(nb) }
            }
        }

        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)
        var board = [Int: SimProvinceState](minimumCapacity: relevant.count)

        for pi in relevant {
            let p = ctx.provinces[pi]
            let side: Int8
            if p.controllerIdx == ctx.nationIdx || allySet.contains(p.controllerIdx) { side = 1 }
            else if enemySet.contains(p.controllerIdx) { side = -1 }
            else { side = 0 }

            let estEnemy = intel.cellsByProvince[pi]?.estimatedEnemyTroops ?? p.enemyTroops
            let isArt = topology.friendlyArticulationProvinces.contains(pi) || topology.enemyArticulationProvinces.contains(pi)
            var val = 28.0 + min(22.0, p.population / 25_000.0)
            if p.isCapital { val += 85.0 }
            if isArt { val += 38.0 }
            if p.isPort { val += 20.0 }
            if p.defenseLevel >= 3.0 { val += p.defenseLevel * 5.0 }

            board[pi] = SimProvinceState(
                provinceIdx: pi,
                controllerSide: side,
                friendlyTroops: p.friendlyTroops + p.alliedTroops * 0.65,
                enemyTroops: estEnemy,
                garrisonTroops: p.garrisonTroops,
                defenseLevel: p.defenseLevel,
                isConsolidating: p.isConsolidating,
                isCapital: p.isCapital,
                isArticulation: isArt,
                isPort: p.isPort,
                strategicValue: val
            )
        }
        return board
    }

    private struct RawCandidate {
        let label: String
        let moves: [SimMoveAction]
    }

    private static func generateCandidatePlans(
        armies: [MilitaryV2.ArmySnap],
        board: [Int: SimProvinceState],
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> [RawCandidate] {
        var list = [RawCandidate]()

        // 候选 1：全面重点突击（全员向最高战机势场邻敌州集中合击）
        let focusedMoves = armies.compactMap { a -> SimMoveAction? in
            let tgt = pickNeighbor(from: a.provinceIdx, board: board, soa: soa) { nb, st in
                st.controllerSide == -1
                    ? (fields.opportunity[nb] * 1.4 - fields.fortResistance[nb] * 0.55 - st.enemyTroops * 0.01)
                    : (fields.opportunity[nb] * 0.65)
            }
            return tgt.map { makeMove(a, to: $0) }
        }
        if !focusedMoves.isEmpty { list.append(RawCandidate(label: "重点合击突破", moves: focusedMoves)) }

        // 候选 2：双翼钳形迂回（优先打敌高合围势场与割点州）
        let pincerMoves = armies.compactMap { a -> SimMoveAction? in
            let tgt = pickNeighbor(from: a.provinceIdx, board: board, soa: soa) { nb, st in
                let artBonus = st.isArticulation ? 42.0 : 0.0
                return st.controllerSide == -1
                    ? (fields.encirclement[nb] * 1.65 + artBonus - fields.fortResistance[nb] * 0.70)
                    : (fields.encirclement[nb] * 0.75)
            }
            return tgt.map { makeMove(a, to: $0) }
        }
        if !pincerMoves.isEmpty { list.append(RawCandidate(label: "双翼钳形绕侧", moves: pincerMoves)) }

        // 候选 3：稳健固线反击（优先巩固威胁最高的己方要塞/割点，只顺手吃空城）
        let solidDefMoves = armies.compactMap { a -> SimMoveAction? in
            let tgt = pickNeighbor(from: a.provinceIdx, board: board, soa: soa, includeSelf: true) { nb, st in
                if st.controllerSide == -1 && st.enemyTroops <= 50.0 && st.garrisonTroops <= 120.0 {
                    return 140.0
                }
                if st.controllerSide == 1 {
                    return fields.threat[nb] * 1.15 + st.defenseLevel * 12.0 + (st.isCapital ? 45.0 : 0.0) - st.friendlyTroops * 0.008
                }
                return -30.0
            }
            return tgt.map { makeMove(a, to: $0) }
        }
        if !solidDefMoves.isEmpty { list.append(RawCandidate(label: "稳线据险待机", moves: solidDefMoves)) }

        // 候选 4：精准斩首主目标（沿战役规划主攻轴首目标集中突击）
        if let mainObj = campaign.primaryObjectiveProvinceIdx, let mainSt = board[mainObj] {
            let decapMoves = armies.compactMap { a -> SimMoveAction? in
                let d = jsHypot(a.x - ctx.provinces[mainObj].x, a.y - ctx.provinces[mainObj].y)
                if d <= 200.0 && mainSt.controllerSide == -1 {
                    return makeMove(a, to: mainObj)
                }
                return makeMove(a, to: a.provinceIdx)
            }
            if !decapMoves.isEmpty { list.append(RawCandidate(label: "战役主轴集中斩首", moves: decapMoves)) }
        }

        // 候选 5：全军原地休整蓄力（基准对照组，防止在必败局里强行出击产生负期望！）
        let holdMoves = armies.map { makeMove($0, to: $0.provinceIdx) }
        list.append(RawCandidate(label: "原地固守蓄力", moves: holdMoves))

        return list
    }

    // MARK: - 4. 2-Ply 沙盘推演与敌最优反击仿真器

    private static func evaluatePlanTwoPly(
        label: String,
        moves: [SimMoveAction],
        initialBoard: [Int: SimProvinceState],
        riskAversion: Double,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> EvaluatedPlanCandidate {
        var b = initialBoard

        // --- PLY 1：执行我方移动并预测战场胜负与交换比 ---
        var movedTroops = [Int: Double]()
        var arrivedArmies = [Int: [SimMoveAction]]()
        for mv in moves {
            if mv.toIdx != mv.fromIdx {
                if var src = b[mv.fromIdx] {
                    src.friendlyTroops = max(0.0, src.friendlyTroops - mv.troops)
                    b[mv.fromIdx] = src
                }
                movedTroops[mv.toIdx, default: 0] += mv.troops
            }
            arrivedArmies[mv.toIdx, default: []].append(mv)
        }
        for (pi, add) in movedTroops {
            if var dst = b[pi] {
                dst.friendlyTroops += add
                b[pi] = dst
            }
        }

        var ply1Gain = 0.0
        var totalMyLosses = 0.0
        var totalEnemyLosses = 0.0
        var netProvDelta = 0

        for pi in b.keys.sorted() {
            guard var st = b[pi] else { continue }
            guard st.controllerSide == -1 && st.friendlyTroops > 100.0 else { continue }

            let terrain = ctx.provinces[pi].terrain
            let hasCombined = (arrivedArmies[pi]?.contains(where: \.isArtillery) == true)
                || (arrivedArmies[pi]?.contains(where: \.isFast) == true)
            let pred = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
                attackerTroops: st.friendlyTroops,
                defenderFieldTroops: st.enemyTroops,
                defenderGarrisonTroops: st.garrisonTroops,
                defenseLevel: st.defenseLevel,
                terrain: terrain,
                isCounterSiegeConsolidating: st.isConsolidating,
                attackerCombinedArmsBonus: hasCombined ? 0.12 : 0.0
            ))

            let myLoss = st.friendlyTroops * pred.expectedAttackerLossFrac
            let enLoss = (st.enemyTroops + st.garrisonTroops) * pred.expectedDefenderLossFrac
            totalMyLosses += myLoss
            totalEnemyLosses += enLoss

            st.friendlyTroops = max(0.0, st.friendlyTroops - myLoss)
            st.enemyTroops = max(0.0, st.enemyTroops - enLoss * 0.72)

            if pred.winProbability >= 0.56 {
                // 预测拿城成功：留出 12% 占领守备军并进入巩固期！
                let detach = min(st.friendlyTroops * 0.12, 1_600.0)
                st.friendlyTroops = max(0.0, st.friendlyTroops - detach)
                st.garrisonTroops = detach
                st.controllerSide = 1
                st.isConsolidating = true
                netProvDelta += 1
                ply1Gain += st.strategicValue * pred.winProbability + (enLoss - myLoss) * 0.012
            } else {
                // 强攻失利惩罚（特别是绞肉机要塞）
                ply1Gain -= (myLoss - enLoss * 0.5) * 0.018 + (pred.isMeatGrinder ? 35.0 : 12.0)
            }
            b[pi] = st
        }

        // --- PLY 2：模拟敌方最优反扑（敌军专挑我方抽空门户或新占脆弱巩固州反击！） ---
        var worstEnemyCounterDamage = 0.0
        var counterLostProvs = 0
        for pi in b.keys.sorted() {
            guard let st = b[pi], st.controllerSide == 1 else { continue }
            // 聚合相邻敌州可投入反击的最大敌军兵力
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            var adjEnemyAttack = st.enemyTroops
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                if let nbs = b[nb], nbs.controllerSide == -1, nbs.enemyTroops > 350.0 {
                    adjEnemyAttack += nbs.enemyTroops * 0.65
                }
            }
            guard adjEnemyAttack >= 700.0 else { continue }

            let enemyPred = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
                attackerTroops: adjEnemyAttack,
                defenderFieldTroops: st.friendlyTroops,
                defenderGarrisonTroops: st.garrisonTroops,
                defenseLevel: st.defenseLevel,
                terrain: ctx.provinces[pi].terrain,
                isCounterSiegeConsolidating: st.isConsolidating
            ))
            if enemyPred.winProbability >= 0.55 {
                let dmg = st.strategicValue * enemyPred.winProbability + st.friendlyTroops * enemyPred.expectedDefenderLossFrac * 0.014
                worstEnemyCounterDamage += dmg * 0.65
                if enemyPred.winProbability >= 0.68 { counterLostProvs += 1 }
            }
        }

        // --- 暴露断供风险惩罚（防止推进太猛变成三面受敌孤岛） ---
        var exposurePen = 0.0
        for pi in b.keys.sorted() {
            guard let st = b[pi], st.controllerSide == 1, st.friendlyTroops >= 800.0 else { continue }
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            var fNbs = 0, eNbs = 0
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                if let nbs = b[nb] {
                    if nbs.controllerSide == 1 { fNbs += 1 }
                    else if nbs.controllerSide == -1 { eNbs += 1 }
                }
            }
            if fNbs <= 1 && eNbs >= 3 {
                exposurePen += 24.0 + st.friendlyTroops * 0.005
            }
        }

        let minimaxPayoff = ply1Gain - worstEnemyCounterDamage
        let finalScore = ply1Gain * (1.0 - riskAversion * 0.45) + minimaxPayoff * (riskAversion * 0.45) - exposurePen * riskAversion
        let exchangeRatio = (totalEnemyLosses + 200.0) / (totalMyLosses + 200.0)

        return EvaluatedPlanCandidate(
            planLabel: label,
            moves: moves,
            ply1Payoff: ply1Gain,
            adversarialMinimaxPayoff: minimaxPayoff,
            exposurePenalty: exposurePen,
            finalScore: finalScore,
            projectedNetProvinceGain: netProvDelta - counterLostProvs,
            projectedExchangeRatio: MilitaryV2.clamp(exchangeRatio, 0.1, 8.0)
        )
    }

    private static func makeMove(_ a: MilitaryV2.ArmySnap, to targetIdx: Int) -> SimMoveAction {
        SimMoveAction(
            armyId: a.id,
            fromIdx: a.provinceIdx,
            toIdx: targetIdx,
            troops: a.troops,
            isFast: a.tacticalClass == .fastMobile,
            isArtillery: a.tacticalClass == .fireSupport
        )
    }

    private static func pickNeighbor(
        from originIdx: Int,
        board: [Int: SimProvinceState],
        soa: WorldSoA,
        includeSelf: Bool = false,
        scorer: (Int, SimProvinceState) -> Double
    ) -> Int? {
        var bestIdx = -1
        var bestScore = -1e12
        if includeSelf, let selfSt = board[originIdx] {
            bestIdx = originIdx
            bestScore = scorer(originIdx, selfSt)
        }
        let s = Int(soa.adjOffsets[originIdx]), e = Int(soa.adjOffsets[originIdx + 1])
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard let st = board[nb] else { continue }
            let sc = scorer(nb, st)
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestIdx == -1 || nb < bestIdx)) {
                bestScore = sc
                bestIdx = nb
            }
        }
        return bestIdx >= 0 ? bestIdx : nil
    }

    private static func isWithinOneHop(of targetSet: Set<Int>, from pi: Int, soa: WorldSoA) -> Bool {
        guard pi >= 0 && pi + 1 < soa.adjOffsets.count else { return false }
        let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
        for edge in s..<e where targetSet.contains(Int(soa.adjList[edge])) {
            return true
        }
        return false
    }
}
