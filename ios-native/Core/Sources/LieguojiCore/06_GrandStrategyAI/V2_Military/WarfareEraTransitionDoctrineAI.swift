import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 43：跨时代代差非对称作战与军事近代化转型参谋引擎（Warfare Era Transition & Asymmetry AI）。
///
/// 核心职责：
/// 刻画人类军事史从「冷兵器方阵 → 重装铁骑 → 线列火炮 → 堑壕总动员 → 机械化闪击 → 现代联合作战」的代际跃迁，
/// 特别解决**技术代差悬殊时的非对称智慧**（先进强国如何用火力与机动碾压低损失收割，落后弱国如何靠地形伏击
/// 与避战消耗避免平原作战被一触即溃），同时向治国引擎输出真实的「军事近代化建设蓝图」：
/// 1. **六大时代军事现代化指数评估（Force Modernization Score）**：
///    - 结合本国军科等级、现役部队精锐/火炮/高机动兵种构成、制空与海军规模，对比所有交战敌国的平均技术水准，
///      精确算出「代差优势系数（`techAsymmetryDelta`）」；
/// 2. **三类非对称战场作战准则（Asymmetric Warfare Paradigms）**：
///    - `.technologicalOvermatch`（我方代差碾压，delta >= +1.5）：在开阔平原主动寻歼敌大兵团、以重炮/快骑打出极低战损的决战收割；
///    - `.peerEraSymmetry`（旗鼓相当，-1.5 < delta < +1.5）：标准诸兵种协同与战役学说对抗；
///    - `.asymmetricUnderdogSurvival`（敌军代差碾压，delta <= -1.5）：严禁在开阔平原与先进强敌正面浪战！
///      主动将主力收缩至山地/密林/沼泽/坚城依托地利打伏击，同时派出轻兵专袭敌昂贵补给线，拖长战争换取时间追赶军科！
/// 3. **军政联动的军事转型缺口建议（`r.regimes.modernizationV2[nationId]`）**：
///    - 自动诊断本国当前最致命的军备短板（缺重炮破城 / 缺高机动穿插 / 军科严重落后 / 缺制海舰队 / 缺防空与机场），
///      直接供 `FiscalBudgetAI` 与 `LongTermDevelopmentAI` 调整军费与基建投资优先级！
public enum WarfareEraTransitionDoctrineAI {

    // MARK: - 1. 时代代差与近代化转型模型

    public enum AsymmetryPosture: String, Codable, CaseIterable, Sendable {
        case technologicalOvermatch = "tech_overmatch"       // 技术代差碾压：平畴寻歼决战速胜
        case peerEraSymmetry = "peer_symmetry"               // 同代旗鼓相当：诸兵种常规会战
        case asymmetricUnderdogSurvival = "underdog_survival"// 代差处于劣势：拒平野战、凭险伏击破袭

        public var label: String {
            switch self {
            case .technologicalOvermatch:     return "代差碾压·平畴决战"
            case .peerEraSymmetry:            return "同代对决·诸兵协同"
            case .asymmetricUnderdogSurvival: return "以弱制强·凭险伏击"
            }
        }
    }

    public enum ModernizationGap: String, Codable, CaseIterable, Sendable {
        case none = "none"
        case militaryTechLag = "military_tech_lag"     // 军科代差落后，急需加大科研投入
        case lackFirepower = "lack_firepower"          // 缺弓弩/重炮火力，攻城折损过高
        case lackMobility = "lack_mobility"            // 缺骑兵/装甲穿插，难以合围追击
        case lackFortification = "lack_fortification"  // 边境要塞薄弱，抵御代差进攻吃力
        case lackAirOrNaval = "lack_air_naval"         // 海空联合作战体系缺位

        public var label: String {
            switch self {
            case .none:              return "军备齐整"
            case .militaryTechLag:   return "急补军科代差"
            case .lackFirepower:     return "急补重炮火力"
            case .lackMobility:      return "急补机动突击"
            case .lackFortification: return "急筑险隘要塞"
            case .lackAirOrNaval:    return "急建海空战力"
            }
        }
    }

    public struct EraTransitionReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let era: HistoricalEra
        public let myModernizationScore: Double
        public let enemyAverageModernizationScore: Double
        /// 正值 = 我方拥有技术/军制代差优势；负值 = 敌方拥有代差优势。
        public let techAsymmetryDelta: Double
        public let posture: AsymmetryPosture
        public let primaryGap: ModernizationGap
        public let recommendedMilitaryTechPriority: Double
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 代差评估、非对称战法与近代化诊断总入口

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> EraTransitionReport {
        // 1. 计算己方军事现代化分（结合军科等级 + 兵种构成质量 + 精锐比例）
        let myClassStats = analyzeRosterComposition(ctx.myArmies)
        let myModScore = Double(ctx.militaryTech) * 1.45
            + myClassStats.fireShare * 2.2
            + myClassStats.mobileShare * 1.6
            + myClassStats.eliteShare * 2.4
            + (ctx.airEnabled ? 0.8 : 0.0)

        // 2. 计算所有交战敌国的平均军事现代化分
        var enemyScoreSum = 0.0
        var enemyCount = 0
        for ei in ctx.enemyNationIndices where ei >= 0 && ei < soa.nationCount {
            let eid = soa.nationIds[ei]
            let eTech = WorldDepth.techLevel(r, nation: eid, branch: .military)
            let dossier = intel.dossiers[ei]
            let eFire = dossier?.artilleryShare ?? 0.15
            let eMob = dossier?.mobileForceShare ?? 0.20
            let eQual = dossier?.bayesianQualityFactor ?? 1.0
            let sc = Double(eTech) * 1.45 + eFire * 2.2 + eMob * 1.6 + (eQual - 1.0) * 3.0 + (ctx.airEnabled ? 0.8 : 0.0)
            enemyScoreSum += sc
            enemyCount += 1
        }
        let enemyAvgMod = enemyCount > 0 ? (enemyScoreSum / Double(enemyCount)) : myModScore
        let delta = myModScore - enemyAvgMod

        // 3. 判定非对称作战姿态
        let posture: AsymmetryPosture
        if delta >= 1.55 {
            posture = .technologicalOvermatch
        } else if delta <= -1.45 {
            posture = .asymmetricUnderdogSurvival
        } else {
            posture = .peerEraSymmetry
        }

        // 4. 诊断军备近代化最大短板（供治国 AI 读取调整预算与基建）
        let gap: ModernizationGap
        let techPriority: Double
        if delta <= -1.2 {
            gap = .militaryTechLag
            techPriority = MilitaryV2.clamp(0.75 + abs(delta) * 0.08, 0.75, 1.0)
        } else if myClassStats.fireShare < idealFireShare(for: ctx.era) * 0.60 {
            gap = .lackFirepower
            techPriority = 0.62
        } else if myClassStats.mobileShare < idealMobileShare(for: ctx.era) * 0.55 {
            gap = .lackMobility
            techPriority = 0.58
        } else if posture == .asymmetricUnderdogSurvival {
            gap = .lackFortification
            techPriority = 0.72
        } else if (ctx.era == .ww2 || ctx.era == .modern) && !ctx.airEnabled {
            gap = .lackAirOrNaval
            techPriority = 0.65
        } else {
            gap = .none
            techPriority = 0.45
        }

        // 5. 按非对称作战姿态下发针对性地形与兵力部署军令
        var directives = [MilitaryV2.TacticalDirective]()
        switch posture {
        case .asymmetricUnderdogSurvival:
            // 以弱制强：把暴露在开阔无险平原且面临先进强敌威胁的部队，主动拉回相邻山地/密林/沼泽/高城防伏击点！
            let enemySet = Set(ctx.enemyNationIndices)
            var relocated = 0
            for a in ctx.myArmies {
                guard relocated < 2 else { break }
                guard !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating && a.troops >= 900.0 else { continue }
                guard a.provinceIdx >= 0 && a.provinceIdx < ctx.provinces.count else { continue }
                let curP = ctx.provinces[a.provinceIdx]
                // 若当前位于开阔低防平原且正面对强敌压力，寻找紧邻山地/森林/沼泽或高城防阵地避锐击惰
                if curP.controllerIdx == ctx.nationIdx && !curP.terrain.isChokepointTerrain && curP.defenseLevel < 2.2 && fields.threat[a.provinceIdx] >= 0.36 {
                    let s = Int(soa.adjOffsets[a.provinceIdx]), e = Int(soa.adjOffsets[a.provinceIdx + 1])
                    var bestAmbush = -1
                    var bestAmbushScore = curP.terrain.defenseMultiplier + curP.terrain.ambushBonus * 2.0
                    for edge in s..<e {
                        let nb = Int(soa.adjList[edge])
                        let np = ctx.provinces[nb]
                        guard np.controllerIdx == ctx.nationIdx && np.enemyTroops <= 0.0 && !np.isUnderSiege else { continue }
                        let sc = np.terrain.defenseMultiplier + np.terrain.ambushBonus * 2.4 + np.defenseLevel * 0.18
                        if sc > bestAmbushScore + 0.22 {
                            bestAmbushScore = sc
                            bestAmbush = nb
                        }
                    }
                    if bestAmbush >= 0 {
                        relocated += 1
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: bestAmbush,
                            role: .pinningFixer,
                            priority: 72.5,
                            isRetreat: false,
                            formationHint: "skirmish",
                            fieldOrderHint: "entrench",
                            sourceModule: "WarfareEraTransitionDoctrineAI",
                            rationale: "非对称避锐：敌军技战术领先，主力避开平野决战，依托\(ctx.provinces[bestAmbush].name)险地设伏消耗"
                        ))
                    }
                } else if a.tacticalClass == .fastMobile && a.supplies >= 55.0 {
                    // 同时尝试找一处无重兵看守的敌后薄弱边州实施骚扰断粮
                    let s = Int(soa.adjOffsets[a.provinceIdx]), e = Int(soa.adjOffsets[a.provinceIdx + 1])
                    for edge in s..<e {
                        let nb = Int(soa.adjList[edge])
                        let np = ctx.provinces[nb]
                        if enemySet.contains(np.controllerIdx) && np.enemyTroops <= 250.0 && np.garrisonTroops <= 500.0 {
                            relocated += 1
                            directives.append(MilitaryV2.TacticalDirective(
                                armyId: a.id,
                                targetProvinceIdx: nb,
                                role: .logisticsRaider,
                                priority: 68.0,
                                isRetreat: false,
                                formationHint: "skirmish",
                                fieldOrderHint: "forcedMarch",
                                sourceModule: "WarfareEraTransitionDoctrineAI",
                                rationale: "非对称破袭：避敌主力锋芒，轻兵奔袭敌空虚粮区\(np.name)迫敌回援"
                            ))
                            break
                        }
                    }
                }
            }

        case .technologicalOvermatch:
            // 技术代差碾压：优先在开阔平原地形集中重炮/装甲/王牌主力寻求低损野战歼灭！
            let enemySet = Set(ctx.enemyNationIndices)
            if let openTarget = topology.theaters.flatMap(\.enemyFrontProvinces).filter({ pi in
                let p = ctx.provinces[pi]
                return enemySet.contains(p.controllerIdx) && !p.terrain.isMountain && p.terrain.biomeId != 12
                    && p.enemyTroops >= 800.0 && p.defenseLevel <= 3.0
            }).max(by: { a, b in
                let sa = ctx.provinces[a].enemyTroops * ctx.provinces[a].terrain.attackMultiplier
                let sb = ctx.provinces[b].enemyTroops * ctx.provinces[b].terrain.attackMultiplier
                return abs(sa - sb) > 1.0 ? sa < sb : a > b
            }) {
                let tp = ctx.provinces[openTarget]
                if let elite = ctx.myArmies.first(where: { a in
                    !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating
                        && (a.tacticalClass == .eliteGuard || a.tacticalClass == .heavyShock || a.tacticalClass == .fireSupport)
                        && a.troops >= max(1400.0, (tp.enemyTroops + tp.garrisonTroops) * 0.92)
                }) {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: elite.id,
                        targetProvinceIdx: openTarget,
                        role: .mainSpearhead,
                        priority: 71.5,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "normal",
                        sourceModule: "WarfareEraTransitionDoctrineAI",
                        rationale: "代差平畴决战：凭技术火力代差优势，主动于开阔地\(tp.name)寻歼敌野战主力"
                    ))
                }
            }

        case .peerEraSymmetry:
            break
        }

        // 将军事近代化短板诊断写入 `r.regimes.modernizationV2[nationId]` 供治国引擎消费
        if r.regimes.modernizationV2.isNull { r.regimes.modernizationV2 = .object() }
        let rec = JS.object()
        rec.era = JS(ctx.era.rawValue)
        rec.posture = JS(posture.rawValue)
        rec.delta = JS((delta * 100.0).rounded() / 100.0)
        rec.gap = JS(gap.rawValue)
        rec.gapLabel = JS(gap.label)
        rec.techPriority = JS(techPriority)
        r.regimes.modernizationV2[ctx.nationId] = rec

        return EraTransitionReport(
            nationId: ctx.nationId,
            day: ctx.day,
            era: ctx.era,
            myModernizationScore: myModScore,
            enemyAverageModernizationScore: enemyAvgMod,
            techAsymmetryDelta: delta,
            posture: posture,
            primaryGap: gap,
            recommendedMilitaryTechPriority: techPriority,
            directives: directives
        )
    }

    // MARK: - 3. 兵种结构比例分析与时代理想基准

    private static func analyzeRosterComposition(_ armies: [MilitaryV2.ArmySnap]) -> (fireShare: Double, mobileShare: Double, eliteShare: Double) {
        let total = max(1.0, armies.reduce(0.0) { $0 + $1.troops })
        var fire = 0.0, mob = 0.0, elite = 0.0
        for a in armies {
            switch a.tacticalClass {
            case .fireSupport: fire += a.troops
            case .fastMobile:  mob += a.troops
            case .eliteGuard:  elite += a.troops
            default: break
            }
        }
        return (fire / total, mob / total, elite / total)
    }

    private static func idealFireShare(for era: HistoricalEra) -> Double {
        switch era {
        case .antiquity: return 0.14
        case .medieval:  return 0.16
        case .gunpowder: return 0.24
        case .ww1:       return 0.32
        case .ww2:       return 0.26
        case .modern:    return 0.28
        }
    }

    private static func idealMobileShare(for era: HistoricalEra) -> Double {
        switch era {
        case .antiquity: return 0.20
        case .medieval:  return 0.24
        case .gunpowder: return 0.18
        case .ww1:       return 0.10
        case .ww2:       return 0.28
        case .modern:    return 0.32
        }
    }
}
