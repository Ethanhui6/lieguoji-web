import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 38：多线作战重点速决与内线穿梭调兵中枢（Multi-Front Strategic Allocation AI）。
///
/// 核心职责：
/// 专门攻克大战略游戏里「两面/三面受敌时兵力平均摊派、结果处处挨打处处打不穿」的经典难题，
/// 完整复现历史上腓特烈大帝、拿破仑与古代中原内线名将的**「重点速决（Schwerpunkt Knockout）+ 其余方向节约兵力依险固守 + 破一翼后内线急转兵锋」**战略体系：
/// 1. **逐敌战区四维评估（4-Axis Multi-Front Triage）**：
///    - **速灭可行度（Knockout Feasibility）**：敌总兵力弱、敌都城贴近前线、领土纵深浅、已处溃败边缘的弱敌得分最高；
///    - **本土致命威胁（Homeland Threat）**：兵临我京师或大军压境的强敌迫切度最高；
///    - **地形守备弹性（Terrain Holdability）**：若某战线横亘大河、高山或高城防，仅需 18–25% 兵力即可长期钉死；
///    - **盟友分担度（Allied Relief Cover）**：若盟邦主力正牵制该敌，我方可进一步节约该面兵力投入主攻；
/// 2. **四大战区战略姿态精确分配（Theater Posture Assignment）**：
///    - `.schwerpunktKnockout`：全军唯一「速决重拳方向」，倾注 **55%–72%** 野战主力先斩一臂；
///    - `.activeHolding`：依托河山要塞实施节约兵力型顽强阻击（**18%–28%** 兵力）；
///    - `.elasticDelay`：极度弱势次要战线主动以空间换时间、诱敌深入拖慢推进（**8%–15%** 兵力）；
///    - `.opportunisticSweep`：敌军空虚/濒临崩盘的顺手清剿方向；
/// 3. **内线穿梭转场流水线（Interior-Lines Shuttle Pipeline）**：
///    - 一旦重点战区兵力过剩（超过所需配额 1.25×）或敌已被打垮，自动将胜出军团经安全内线高速调往次要告急战区，
///      真正呈现出史诗级的「东线大捷、回师西征」宏大观感！
public enum MultiFrontStrategicAllocationAI {

    // MARK: - 1. 多线战略分配强类型模型

    public enum TheaterStrategicPosture: String, Codable, CaseIterable, Sendable {
        case schwerpunktKnockout = "schwerpunkt_knockout" // 重点速决方向（倾注主攻重拳）
        case activeHolding = "active_holding"             // 依险固守方向（节约兵力钉死）
        case elasticDelay = "elastic_delay"               // 弹性迟滞方向（以空间换时间）
        case opportunisticSweep = "opportunistic_sweep"   // 顺势清剿方向（收割残敌空城）

        public var label: String {
            switch self {
            case .schwerpunktKnockout: return "重点速决"
            case .activeHolding:       return "依险固守"
            case .elasticDelay:        return "弹性迟滞"
            case .opportunisticSweep:  return "乘虚清剿"
            }
        }
    }

    public struct TheaterAllocationQuota: Equatable, Sendable {
        public let theaterId: Int
        public let enemyNationIdx: Int
        public let enemyNationId: String
        public let posture: TheaterStrategicPosture
        public let knockoutFeasibility: Double
        public let homelandThreat: Double
        public let terrainHoldability: Double
        public let alliedCoverage: Double
        public let targetTroopShare: Double
        public let targetTroops: Double
        public let actualAssignedTroops: Double
        /// 正值 = 需从其他战区内线增援；负值 = 可抽调富余军团驰援主战区。
        public let troopBalanceDelta: Double
        public let anchorProvinceIdx: Int
    }

    public struct InteriorShuttleOrder: Equatable, Sendable {
        public let armyId: String
        public let fromTheaterId: Int
        public let toTheaterId: Int
        public let destinationProvinceIdx: Int
        public let troops: Double
        public let rationale: String
    }

    public struct MultiFrontAllocationReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let activeTheaterCount: Int
        public let isMultiFrontWar: Bool
        public let primaryKnockoutTheaterId: Int?
        public let quotas: [TheaterAllocationQuota]
        public let shuttleOrders: [InteriorShuttleOrder]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 多线权重求解与内线穿梭调度总入口

    public static func allocate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        warOutcome: WarOutcomeAssessmentAI.WarOutcomeReport,
        soa: WorldSoA
    ) -> MultiFrontAllocationReport {
        let theaters = topology.theaters
        guard theaters.count >= 2, !ctx.myArmies.isEmpty else {
            return MultiFrontAllocationReport(
                nationId: ctx.nationId,
                day: ctx.day,
                activeTheaterCount: theaters.count,
                isMultiFrontWar: false,
                primaryKnockoutTheaterId: theaters.first?.theaterId,
                quotas: [],
                shuttleOrders: [],
                directives: []
            )
        }

        // 建立每个战区的四维战略评估得分
        let balanceByEnemy = Dictionary(uniqueKeysWithValues: warOutcome.perEnemyBalances.map { ($0.enemyNationIdx, $0) })

        struct RawTheaterMetric {
            let th: FrontlineTopologyAI.TheaterRegion
            let enemyId: String
            let knockout: Double
            let threat: Double
            let holdability: Double
            let alliedCover: Double
            let anchorIdx: Int
            let currentTroops: Double
        }

        // 将我方每支军团归属至几何距离最近的战区，准确计算各战区现驻实兵
        var troopsByTheater = [Int: Double]()
        var armiesByTheater = [Int: [MilitaryV2.ArmySnap]]()
        for a in ctx.myArmies {
            let bestTh = theaters.min { lhs, rhs in
                let dl = hypot(a.x - lhs.centerX, a.y - lhs.centerY)
                let dr = hypot(a.x - rhs.centerX, a.y - rhs.centerY)
                if abs(dl - dr) > 1e-3 { return dl < dr }
                return lhs.theaterId < rhs.theaterId
            }
            if let th = bestTh {
                troopsByTheater[th.theaterId, default: 0.0] += a.troops
                armiesByTheater[th.theaterId, default: []].append(a)
            }
        }

        var metrics = [RawTheaterMetric]()
        metrics.reserveCapacity(theaters.count)

        for th in theaters {
            let ei = th.primaryEnemyNationIdx
            let eid = (ei >= 0 && ei < soa.nationCount) ? soa.nationIds[ei] : ""
            let bal = balanceByEnemy[ei]
            let dossier = intel.dossiers[ei]

            // 1) 速灭可行度（Knockout Feasibility, 0.0–1.0）：敌越弱、已陷落领土越多、敌都越近越容易速战速决
            let enemyEstTotal = max(800.0, dossier?.estimatedTotalTroops ?? max(th.enemyTroopsNearFront, 2000.0))
            let ratioScore = MilitaryV2.clamp((ctx.myTotalTroops / enemyEstTotal - 0.5) / 1.8, 0.0, 1.0)
            let occBonus = (bal?.enemyHomelandOccupiedFrac ?? 0.0) * 0.45 + ((bal?.enemyCapitalEndangered == true) ? 0.28 : 0.0)
            let overseasPenalty = th.isOverseasTheater ? 0.25 : 0.0
            let knockout = MilitaryV2.clamp(ratioScore * 0.65 + occBonus - overseasPenalty, 0.05, 1.0)

            // 2) 本土威胁度（Homeland Threat, 0.0–1.0）：敌兵越重、越逼近京师、已占我领土越多威胁越高
            var minCapDist = 999.0
            if let capIdx = ctx.capitalProvinceIdx {
                let cx = ctx.provinces[capIdx].x
                let cy = ctx.provinces[capIdx].y
                for epi in th.enemyFrontProvinces {
                    let d = hypot(ctx.provinces[epi].x - cx, ctx.provinces[epi].y - cy)
                    if d < minCapDist { minCapDist = d }
                }
            }
            let capProx = MilitaryV2.clamp(1.0 - minCapDist / 260.0, 0.0, 1.0)
            let enemyMass = MilitaryV2.clamp(th.enemyTroopsNearFront / max(2000.0, ctx.myTotalTroops * 0.70), 0.0, 1.0)
            let capDanger = (bal?.myCapitalEndangered == true) ? 0.45 : 0.0
            let lostFrac = (bal?.myHomelandLostFrac ?? 0.0) * 0.50
            let threat = MilitaryV2.clamp(enemyMass * 0.42 + capProx * 0.28 + capDanger + lostFrac, 0.05, 1.0)

            // 3) 地形可守性（Terrain Holdability, 0.0–1.0）：我方前沿山地/大河/高城防占比越高越容易少兵拖住强敌
            var defSum = 0.0
            for fpi in th.friendlyFrontProvinces {
                let fp = ctx.provinces[fpi]
                defSum += fp.terrain.defenseMultiplier * (1.0 + max(0.0, fp.defenseLevel - 1.0) * 0.14)
            }
            let avgDef = th.friendlyFrontProvinces.isEmpty ? 1.0 : (defSum / Double(th.friendlyFrontProvinces.count))
            let holdability = MilitaryV2.clamp((avgDef - 0.90) / 1.15, 0.05, 1.0)

            // 4) 盟友分担度（Allied Coverage, 0.0–1.0）
            var allyNear = 0.0
            for fpi in th.friendlyFrontProvinces { allyNear += ctx.provinces[fpi].alliedTroops }
            let alliedCover = MilitaryV2.clamp(allyNear / max(1500.0, th.enemyTroopsNearFront + 500.0), 0.0, 0.85)

            // 战区锚点州：优先选我方前沿中威胁与集结分综合最高之州
            let anchorIdx = th.friendlyFrontProvinces.max { a, b in
                let sa = fields.stagingRallyScore[a] * 0.55 + fields.threat[a] * 0.45
                let sb = fields.stagingRallyScore[b] * 0.55 + fields.threat[b] * 0.45
                if abs(sa - sb) > 1e-4 { return sa < sb }
                return a > b
            } ?? (ctx.capitalProvinceIdx ?? 0)

            metrics.append(RawTheaterMetric(
                th: th,
                enemyId: eid,
                knockout: knockout,
                threat: threat,
                holdability: holdability,
                alliedCover: alliedCover,
                anchorIdx: anchorIdx,
                currentTroops: troopsByTheater[th.theaterId] ?? 0.0
            ))
        }

        // 2. 确定全军唯一「重点速决战区（Schwerpunkt）」：
        //    综合速灭可行度 + 战局优势 + （若某面威胁京师且可反杀）加权，避免陷入死磕铁板方向
        let primaryChoice = metrics.max { a, b in
            let sa = a.knockout * 1.15 + a.threat * 0.55 - a.holdability * 0.15 + (a.th.isOverseasTheater ? -0.30 : 0.10)
            let sb = b.knockout * 1.15 + b.threat * 0.55 - b.holdability * 0.15 + (b.th.isOverseasTheater ? -0.30 : 0.10)
            if abs(sa - sb) > 1e-4 { return sa < sb }
            return a.th.theaterId > b.th.theaterId
        }
        let primaryId = primaryChoice?.th.theaterId ?? theaters[0].theaterId

        // 3. 为各战区分配战略姿态与精准目标兵力配额（确保总和严格归一化为 1.0）
        var rawWeights = [Int: Double]()
        var postures = [Int: TheaterStrategicPosture]()
        var weightSum = 0.0

        for m in metrics {
            let tid = m.th.theaterId
            let posture: TheaterStrategicPosture
            let w: Double
            if tid == primaryId {
                posture = .schwerpunktKnockout
                // 若拥有内线优势，进一步提高主攻重拳集中度（高达 60–72%）
                w = topology.hasInteriorLinesAdvantage ? 2.45 : 1.95
            } else if m.th.enemyTroopsNearFront < ctx.myTotalTroops * 0.12 && m.knockout >= 0.65 {
                posture = .opportunisticSweep
                w = 0.55
            } else if m.threat >= 0.68 || m.holdability < 0.35 {
                posture = .activeHolding
                w = max(0.55, 1.05 * (1.0 - m.holdability * 0.35) * (1.0 - m.alliedCover * 0.40))
            } else {
                posture = .elasticDelay
                w = max(0.32, 0.72 * (1.0 - m.holdability * 0.42) * (1.0 - m.alliedCover * 0.45))
            }
            postures[tid] = posture
            rawWeights[tid] = w
            weightSum += w
        }

        let assignableTotal = max(1000.0, ctx.myTotalTroops * 0.88)
        var quotas = [TheaterAllocationQuota]()
        quotas.reserveCapacity(metrics.count)

        for m in metrics {
            let tid = m.th.theaterId
            let share = (rawWeights[tid] ?? 0.5) / max(0.01, weightSum)
            let targetTroops = assignableTotal * share
            let delta = targetTroops - m.currentTroops
            quotas.append(TheaterAllocationQuota(
                theaterId: tid,
                enemyNationIdx: m.th.primaryEnemyNationIdx,
                enemyNationId: m.enemyId,
                posture: postures[tid] ?? .activeHolding,
                knockoutFeasibility: m.knockout,
                homelandThreat: m.threat,
                terrainHoldability: m.holdability,
                alliedCoverage: m.alliedCover,
                targetTroopShare: share,
                targetTroops: targetTroops,
                actualAssignedTroops: m.currentTroops,
                troopBalanceDelta: delta,
                anchorProvinceIdx: m.anchorIdx
            ))
        }
        quotas.sort { a, b in
            if abs(a.targetTroopShare - b.targetTroopShare) > 1e-4 { return a.targetTroopShare > b.targetTroopShare }
            return a.theaterId < b.theaterId
        }

        // 4. 触发「内线穿梭转场流水线」：把超配额战区的空闲机动兵团高速转调至严重缺兵的重点速决/告急战区
        var shuttles = [InteriorShuttleOrder]()
        var directives = [MilitaryV2.TacticalDirective]()

        let deficitQuotas = quotas.filter { $0.troopBalanceDelta > max(1500.0, $0.targetTroops * 0.26) }
        var surplusByTheater = [Int: Double]()
        for q in quotas where q.troopBalanceDelta < -max(1500.0, q.targetTroops * 0.24) {
            surplusByTheater[q.theaterId] = -q.troopBalanceDelta
        }

        var usedShuttleArmies = Set<String>()
        for needQ in deficitQuotas {
            var remainingNeed = needQ.troopBalanceDelta
            let destIdx = needQ.anchorProvinceIdx
            guard destIdx >= 0 && destIdx < ctx.provinces.count else { continue }
            let dx = ctx.provinces[destIdx].x
            let dy = ctx.provinces[destIdx].y

            // 从所有兵力过剩的战区挑选最适合跨线转场的机动军团
            var donorCandidates = [(fromTid: Int, army: MilitaryV2.ArmySnap, score: Double)]()
            for (srcTid, surp) in surplusByTheater where surp >= 1000.0 && srcTid != needQ.theaterId {
                for a in (armiesByTheater[srcTid] ?? []) {
                    guard !usedShuttleArmies.contains(a.id), !a.isManual, !a.isEmbarked, !a.isFighting, !a.isRetreating else { continue }
                    guard a.troops >= 700.0 && a.readiness >= 0.42 else { continue }
                    let dist = hypot(a.x - dx, a.y - dy)
                    let speedBonus = 0.8 + a.speed * 0.4
                    let sc = (min(a.troops, remainingNeed) * speedBonus) / (1.0 + dist * 0.015)
                    donorCandidates.append((srcTid, a, sc))
                }
            }
            donorCandidates.sort { a, b in
                if abs(a.score - b.score) > 1e-3 { return a.score > b.score }
                return Collate.less(a.army.id, b.army.id)
            }

            for cand in donorCandidates.prefix(3) {
                guard remainingNeed >= 900.0 else { break }
                guard (surplusByTheater[cand.fromTid] ?? 0.0) >= 800.0 else { continue }
                usedShuttleArmies.insert(cand.army.id)
                surplusByTheater[cand.fromTid, default: 0.0] -= cand.army.troops
                remainingNeed -= cand.army.troops

                let destName = ctx.provinces[destIdx].name
                let note = needQ.posture == .schwerpunktKnockout
                    ? "内线穿梭调兵：抽调次要战区富余兵力驰援主攻速决方向（\(destName)）"
                    : "内线急援转场：回师增援告急防线（\(destName)）稳住大局"

                shuttles.append(InteriorShuttleOrder(
                    armyId: cand.army.id,
                    fromTheaterId: cand.fromTid,
                    toTheaterId: needQ.theaterId,
                    destinationProvinceIdx: destIdx,
                    troops: cand.army.troops,
                    rationale: note
                ))

                let prio: Double = (needQ.posture == .schwerpunktKnockout ? 70.0 : 73.5) + (needQ.homelandThreat * 6.0)
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: cand.army.id,
                    targetProvinceIdx: destIdx,
                    role: needQ.posture == .schwerpunktKnockout ? .mainSpearhead : .strategicReserve,
                    priority: prio,
                    isRetreat: false,
                    formationHint: needQ.posture == .schwerpunktKnockout ? "wedge" : "phalanx",
                    fieldOrderHint: (cand.army.supplies >= 60.0 && needQ.homelandThreat >= 0.65) ? "forcedMarch" : "normal",
                    sourceModule: "MultiFrontStrategicAllocationAI",
                    rationale: note
                ))
            }
        }

        // 5. 为处于 `elasticDelay` 弹性迟滞姿态的弱势次要战区，下达「依险固守、勿轻举妄动」的防御定锚指令
        for q in quotas where q.posture == .elasticDelay {
            guard q.anchorProvinceIdx >= 0 && q.anchorProvinceIdx < ctx.provinces.count else { continue }
            if let holdArmy = (armiesByTheater[q.theaterId] ?? []).first(where: {
                !usedShuttleArmies.contains($0.id) && !$0.isManual && !$0.isEmbarked && !$0.isFighting && $0.troops >= 800.0
            }) {
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: holdArmy.id,
                    targetProvinceIdx: q.anchorProvinceIdx,
                    role: .pinningFixer,
                    priority: 65.5,
                    isRetreat: false,
                    formationHint: "phalanx",
                    fieldOrderHint: "entrench",
                    sourceModule: "MultiFrontStrategicAllocationAI",
                    rationale: "多线节约兵力：次要方向依托\(ctx.provinces[q.anchorProvinceIdx].name)深沟高垒迟滞敌军，掩护主攻方向速决"
                ))
            }
        }

        persistAllocationSummary(r, nationId: ctx.nationId, primaryId: primaryId, quotas: quotas)

        return MultiFrontAllocationReport(
            nationId: ctx.nationId,
            day: ctx.day,
            activeTheaterCount: theaters.count,
            isMultiFrontWar: true,
            primaryKnockoutTheaterId: primaryId,
            quotas: quotas,
            shuttleOrders: shuttles,
            directives: directives
        )
    }

    private static func persistAllocationSummary(
        _ r: JS,
        nationId: String,
        primaryId: Int,
        quotas: [TheaterAllocationQuota]
    ) {
        if r.regimes.multiFrontV2.isNull { r.regimes.multiFrontV2 = .object() }
        let rec = JS.object()
        rec.primaryTheaterId = JS(primaryId)
        rec.activeTheaters = JS(quotas.count)
        if let top = quotas.first {
            rec.primaryEnemyId = JS(top.enemyNationId)
            rec.primarySharePct = JS(Int((top.targetTroopShare * 100.0).rounded()))
            rec.primaryPosture = JS(top.posture.label)
        }
        r.regimes.multiFrontV2[nationId] = rec
    }
}
