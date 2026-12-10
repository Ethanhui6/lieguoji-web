import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 44：战略升级阶梯、国土红线防卫与停战前抢筹推演引擎（Joint Theater Escalation & Redlines AI）。
///
/// 核心职责：
/// 在大战略全局层面为所有战术引擎确立「不可逾越的战略红线」与「动态战争烈度阶梯」，
/// 让列强在边境摩擦、全面国战、焦土卫国与停战前夜展现出极具历史厚重感的政治—军事联动判断：
/// 1. **五级战争升级阶梯（5-Rung Strategic Escalation Ladder）**：
///    - `borderSkirmish`（边境有限冲突）：控损节制，不轻易抽空内地与盟约戒备，严禁滥用焦土；
///    - `regionalCampaign`（战区常规会战）：投入 55–70% 野战主力围绕战役计划夺取有限边疆目标；
///    - `generalWar`（全面国战动员）：解除兵团投入限制，全线协同合围与跨海破港；
///    - `totalPatrioticWar`（全面卫国血战）：法理国土沦陷 ≥ 30% 或京师遭直接威胁，授权全线筑垒与焦土迟滞；
///    - `existentialLastStand`（存亡绝续背水战）：国脉垂危（沦陷 ≥ 55% 或京师受围），撤销一切次要轴线全力勤王！
/// 2. **战略红线守卫表（National Redline Provinces）**：
///    - 自动标定京师、第一/第二大人口经济都会、唯一未封锁出海口与国土核心割点为「国家红线州」；
///    - 一旦敌军踏入红线州 1 跳警戒圈且该州守备薄弱，立即拉响最高级红线警报并调遣机动预备队提前卡位！
/// 3. **停战前夜抢筹冲刺（Pre-Armistice Bargaining-Chip Sprint）**：
///    - 当 `WarOutcomeAssessmentAI` 判定战局进入 `limitedGains` 或建议即将媾和且我方尚有余力时，
///      精准锁定 1 跳外「空城 / 巩固期 / 极低守备」的敌方边境高价值州（良港、粮仓、法理旧土），
///      发起低损短促突击抢占谈判筹码，在停战签字前锁定最大历史战果！
/// 4. **脆弱盟友防背刺与中立侧翼戒备（Flank Deterrence Hedge）**：
///    - 当战争尚未进入存亡危机阶段，提醒统筹器不在主攻方向彻底放空通往强邻的本土门户，降低被第三方趁火打劫的风险。
public enum JointTheaterEscalationAndRedlinesAI {

    // MARK: - 1. 战争升级阶梯与红线强类型模型

    public enum EscalationRung: Int, Codable, CaseIterable, Sendable, Comparable {
        case borderSkirmish = 1
        case regionalCampaign = 2
        case generalWar = 3
        case totalPatrioticWar = 4
        case existentialLastStand = 5

        public static func < (lhs: EscalationRung, rhs: EscalationRung) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public var title: String {
            switch self {
            case .borderSkirmish:       return "一级·边境有限冲突"
            case .regionalCampaign:     return "二级·战区常规会战"
            case .generalWar:           return "三级·全面国战动员"
            case .totalPatrioticWar:    return "四级·全民卫国血战"
            case .existentialLastStand: return "五级·存亡背水勤王"
            }
        }

        /// 本烈度允许授权焦土迟滞战术。
        public var authorizesScorchedEarth: Bool {
            self >= .totalPatrioticWar
        }

        /// 本烈度推荐投入一线的兵力上限比例。
        public var maxFrontCommitmentShare: Double {
            switch self {
            case .borderSkirmish:       return 0.56
            case .regionalCampaign:     return 0.72
            case .generalWar:           return 0.84
            case .totalPatrioticWar:    return 0.92
            case .existentialLastStand: return 1.00
            }
        }
    }

    public enum RedlineCategory: String, Codable, CaseIterable, Sendable {
        case nationalCapital = "national_capital"
        case economicHeartland = "economic_heartland"
        case soleSeaOutlet = "sole_sea_outlet"
        case structuralSpine = "structural_spine"

        public var label: String {
            switch self {
            case .nationalCapital:   return "国都中枢"
            case .economicHeartland: return "财赋重镇"
            case .soleSeaOutlet:     return "唯一出海口"
            case .structuralSpine:   return "国土脊梁割点"
            }
        }
    }

    public struct RedlineProvince: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let provinceName: String
        public let category: RedlineCategory
        public let enemyDistanceHops: Int
        public let defenderTroops: Double
        public let nearbyEnemyThreatTroops: Double
        public let isBreachImminent: Bool
    }

    public struct BargainingChipTarget: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceName: String
        public let isLegalCore: Bool
        public let isPort: Bool
        public let isEmptyOrConsolidating: Bool
        public let estimatedCostTroops: Double
        public let chipScore: Double
    }

    public struct EscalationRedlineReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let rung: EscalationRung
        public let homelandLostFraction: Double
        public let redlines: [RedlineProvince]
        public let imminentRedlineBreachCount: Int
        public let bargainingChips: [BargainingChipTarget]
        public let scorchedAuthorizedProvinces: [Int]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 战争烈度定级、红线预警与抢筹总入口

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        warOutcome: WarOutcomeAssessmentAI.WarOutcomeReport,
        mobilization: WarTheaterEconomyMobilizationAI.SustainabilityForecast,
        soa: WorldSoA
    ) -> EscalationRedlineReport {
        // 1. 统计法理国土沦陷比例与京师安危
        var myLegalTotal = 0
        var myLegalLost = 0
        var myControlledPorts = [Int]()
        var myControlledProvs = [MilitaryV2.ProvinceSnap]()
        var capitalEndangered = false

        for p in ctx.provinces {
            if p.legalOwnerIdx == ctx.nationIdx {
                myLegalTotal += 1
                if p.controllerIdx != ctx.nationIdx { myLegalLost += 1 }
            }
            if p.controllerIdx == ctx.nationIdx {
                myControlledProvs.append(p)
                if p.isPort && !p.isBlockaded { myControlledPorts.append(p.index) }
                if p.isCapital && (p.isUnderSiege || p.enemyTroops > 0.0 || fields.threat[p.index] >= 0.58) {
                    capitalEndangered = true
                }
            }
        }
        let lostFrac = myLegalTotal > 0 ? (Double(myLegalLost) / Double(myLegalTotal)) : 0.0

        // 2. 确定五级战略升级阶梯
        let rung: EscalationRung
        if warOutcome.existentialCrisisLevel >= 0.78 || lostFrac >= 0.52
            || (ctx.capitalProvinceIdx.map { ctx.provinces[$0].isUnderSiege } ?? false) {
            rung = .existentialLastStand
        } else if warOutcome.existentialCrisisLevel >= 0.52 || lostFrac >= 0.28 || capitalEndangered {
            rung = .totalPatrioticWar
        } else if ctx.enemyNationIndices.count >= 2 || ctx.enemyTotalTroops >= ctx.myTotalTroops * 0.72 || myControlledProvs.count >= 16 {
            rung = .generalWar
        } else if ctx.enemyTotalTroops >= 3500.0 || topology.theaters.count >= 1 && (topology.theaters.first?.enemyFrontProvinces.count ?? 0) >= 3 {
            rung = .regionalCampaign
        } else {
            rung = .borderSkirmish
        }

        // 3. 标定全国战略红线州集合（去重且保留最高等级类别）
        let enemySet = Set(ctx.enemyNationIndices)
        var redlineCategoryByProv = [Int: RedlineCategory]()

        if let capIdx = ctx.capitalProvinceIdx, ctx.provinces[capIdx].controllerIdx == ctx.nationIdx {
            redlineCategoryByProv[capIdx] = .nationalCapital
        }
        if myControlledPorts.count == 1 {
            let sole = myControlledPorts[0]
            if redlineCategoryByProv[sole] == nil { redlineCategoryByProv[sole] = .soleSeaOutlet }
        }
        let topEcon = myControlledProvs.sorted { a, b in
            if abs(a.population - b.population) > 1.0 { return a.population > b.population }
            return a.index < b.index
        }
        for ep in topEcon.prefix(2) where ep.population >= 40_000.0 {
            if redlineCategoryByProv[ep.index] == nil {
                redlineCategoryByProv[ep.index] = .economicHeartland
            }
        }
        for artic in topology.friendlyArticulationProvinces.sorted().prefix(3) {
            if ctx.provinces[artic].controllerIdx == ctx.nationIdx && redlineCategoryByProv[artic] == nil {
                redlineCategoryByProv[artic] = .structuralSpine
            }
        }

        // 检查每一处红线州的敌军威胁距离（0 = 入寇本州，1 = 兵临毗邻，2 = 2 跳警戒）
        var redlines = [RedlineProvince]()
        var breachImminentCount = 0
        for pi in redlineCategoryByProv.keys.sorted() {
            guard let cat = redlineCategoryByProv[pi] else { continue }
            let p = ctx.provinces[pi]
            let scan = scanEnemyProximity(around: pi, enemySet: enemySet, ctx: ctx, intel: intel, soa: soa)
            let myDef = p.friendlyTroops + p.alliedTroops * 0.6 + p.garrisonTroops * 0.9
            let imminent = (scan.minHops <= 1 && scan.threatTroops > myDef * 0.92 && scan.threatTroops >= 800.0) || p.isUnderSiege
            if imminent { breachImminentCount += 1 }
            redlines.append(RedlineProvince(
                provinceIdx: pi,
                provinceId: p.id,
                provinceName: p.name,
                category: cat,
                enemyDistanceHops: scan.minHops,
                defenderTroops: myDef,
                nearbyEnemyThreatTroops: scan.threatTroops,
                isBreachImminent: imminent
            ))
        }
        redlines.sort { a, b in
            if a.isBreachImminent != b.isBreachImminent { return a.isBreachImminent }
            if a.enemyDistanceHops != b.enemyDistanceHops { return a.enemyDistanceHops < b.enemyDistanceHops }
            return a.provinceIdx < b.provinceIdx
        }

        // 4. 签发红线急防与焦土迟滞授权军令
        var directives = [MilitaryV2.TacticalDirective]()
        var scorchedAuthorized = [Int]()
        var usedArmies = Set<String>()

        for rl in redlines where rl.isBreachImminent {
            let p = ctx.provinces[rl.provinceIdx]
            let isCap = (rl.category == .nationalCapital)
            let maxAssign = isCap ? 3 : 2
            let candidates = ctx.myArmies.filter { a in
                !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isRetreating
                    && (!a.isFighting || isCap) && a.provinceIdx != rl.provinceIdx && a.troops >= 700.0
            }.sorted { a, b in
                let da = hypot(a.x - p.x, a.y - p.y)
                let db = hypot(b.x - p.x, b.y - p.y)
                return abs(da - db) > 1e-3 ? da < db : Collate.less(a.id, b.id)
            }
            var assigned = 0
            for c in candidates where assigned < maxAssign {
                let dist = hypot(c.x - p.x, c.y - p.y)
                guard isCap || dist <= 185.0 else { continue }
                usedArmies.insert(c.id)
                assigned += 1
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: c.id,
                    targetProvinceIdx: rl.provinceIdx,
                    role: p.isUnderSiege ? .reliefColumn : .pinningFixer,
                    priority: isCap ? 94.0 : 84.5,
                    isRetreat: false,
                    formationHint: "phalanx",
                    fieldOrderHint: c.supplies >= 48.0 ? "forcedMarch" : "entrench",
                    sourceModule: "JointTheaterEscalationAndRedlinesAI",
                    rationale: "国家红线警报[\(rl.category.label)]：火速抢防\(rl.provinceName)（敌压境约 \(Int(rl.nearbyEnemyThreatTroops))）"
                ))
            }
        }

        // 若已升级至四级以上全面卫国血战，在即将失守的非核心边缘前沿州授权焦土迟滞，拖垮敌后勤！
        if rung.authorizesScorchedEarth {
            for th in topology.theaters {
                for fpi in th.friendlyFrontProvinces {
                    let fp = ctx.provinces[fpi]
                    guard fp.controllerIdx == ctx.nationIdx && redlineCategoryByProv[fpi] == nil else { continue }
                    guard fp.enemyTroops > fp.friendlyTroops * 1.8 && fp.friendlyTroops >= 400.0 && fp.grain >= 3000.0 else { continue }
                    scorchedAuthorized.append(fpi)
                    if let delayArmy = ctx.myArmies.first(where: { $0.provinceIdx == fpi && !usedArmies.contains($0.id) && !$0.isManual && !$0.isEmbarked }) {
                        usedArmies.insert(delayArmy.id)
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: delayArmy.id,
                            targetProvinceIdx: fpi,
                            role: .pinningFixer,
                            priority: 76.5,
                            isRetreat: false,
                            formationHint: "skirmish",
                            fieldOrderHint: "scorched",
                            sourceModule: "JointTheaterEscalationAndRedlinesAI",
                            rationale: "卫国焦土迟滞：于边缘前沿\(fp.name)坚壁清野消耗强敌粮秣"
                        ))
                    }
                    if scorchedAuthorized.count >= 2 { break }
                }
                if scorchedAuthorized.count >= 2 { break }
            }
        }

        // 5. 停战前夜抢筹冲刺（当处于夺要收官/僵持破局或准备单独议和，且本土无红线告急时）
        var chips = [BargainingChipTarget]()
        let peaceWindow = (warOutcome.overallWarAim == .limitedGains || warOutcome.overallWarAim == .stalemateGrind || warOutcome.priorityPeaceEnemyId != nil)
        if peaceWindow && breachImminentCount == 0 && mobilization.tempo != .emergencyPreservation {
            for th in topology.theaters {
                for epi in th.enemyFrontProvinces {
                    let ep = ctx.provinces[epi]
                    guard enemySet.contains(ep.controllerIdx) else { continue }
                    let def = ep.enemyTroops + ep.garrisonTroops
                    let easy = ep.isEmptyCity || ep.isConsolidating || (def <= 950.0 && ep.defenseLevel <= 2.2)
                    guard easy else { continue }
                    let isCore = (ep.legalOwnerIdx == ctx.nationIdx)
                    let sc = (isCore ? 55.0 : 20.0) + (ep.isPort ? 32.0 : 0.0) + (ep.isEmptyCity ? 36.0 : 12.0)
                        + min(25.0, ep.population / 3500.0) - def * 0.02
                    chips.append(BargainingChipTarget(
                        provinceIdx: epi,
                        provinceName: ep.name,
                        isLegalCore: isCore,
                        isPort: ep.isPort,
                        isEmptyOrConsolidating: ep.isEmptyCity || ep.isConsolidating,
                        estimatedCostTroops: max(400.0, def * 0.32),
                        chipScore: sc
                    ))
                }
            }
            chips.sort { a, b in
                if abs(a.chipScore - b.chipScore) > 1e-3 { return a.chipScore > b.chipScore }
                return a.provinceIdx < b.provinceIdx
            }
            if let topChip = chips.first {
                let cp = ctx.provinces[topChip.provinceIdx]
                let minForce = max(850.0, (cp.enemyTroops + cp.garrisonTroops) * 1.25)
                if let grabber = ctx.myArmies.filter({ a in
                    !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating
                        && a.troops >= minForce && a.supplies >= 50.0
                }).min(by: { a, b in
                    let da = hypot(a.x - cp.x, a.y - cp.y)
                    let db = hypot(b.x - cp.x, b.y - cp.y)
                    return abs(da - db) > 1e-3 ? da < db : Collate.less(a.id, b.id)
                }), hypot(grabber.x - cp.x, grabber.y - cp.y) <= 130.0 {
                    usedArmies.insert(grabber.id)
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: grabber.id,
                        targetProvinceIdx: topChip.provinceIdx,
                        role: .mainSpearhead,
                        priority: 73.0,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "JointTheaterEscalationAndRedlinesAI",
                        rationale: "议和前抢筹：乘守备空虚短促夺占\(topChip.provinceName)，锁定谈判筹码"
                    ))
                }
            }
        }

        // 持久化升级阶梯供外交与财政状态机读取
        if r.regimes.escalationV2.isNull { r.regimes.escalationV2 = .object() }
        let rec = JS.object()
        rec.rung = JS(rung.rawValue)
        rec.rungTitle = JS(rung.title)
        rec.lostPct = JS(Int((lostFrac * 100.0).rounded()))
        rec.imminentRedlines = JS(breachImminentCount)
        rec.scorchedAuthorized = JS(rung.authorizesScorchedEarth)
        r.regimes.escalationV2[ctx.nationId] = rec

        return EscalationRedlineReport(
            nationId: ctx.nationId,
            day: ctx.day,
            rung: rung,
            homelandLostFraction: lostFrac,
            redlines: redlines,
            imminentRedlineBreachCount: breachImminentCount,
            bargainingChips: Array(chips.prefix(5)),
            scorchedAuthorizedProvinces: scorchedAuthorized,
            directives: directives
        )
    }

    private static func scanEnemyProximity(
        around originIdx: Int,
        enemySet: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        soa: WorldSoA
    ) -> (minHops: Int, threatTroops: Double) {
        var minHops = 9
        var threat = 0.0
        if ctx.provinces[originIdx].enemyTroops > 0.0 {
            minHops = 0
            threat += ctx.provinces[originIdx].enemyTroops * 1.4
        }
        let s = Int(soa.adjOffsets[originIdx]), e = Int(soa.adjOffsets[originIdx + 1])
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            let np = ctx.provinces[nb]
            if enemySet.contains(np.controllerIdx) || np.enemyTroops > 0.0 {
                minHops = min(minHops, 1)
                let cell = intel.cellsByProvince[nb]
                threat += max(np.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0)
            } else if minHops > 1 {
                let s2 = Int(soa.adjOffsets[nb]), e2 = Int(soa.adjOffsets[nb + 1])
                for e2i in s2..<e2 {
                    let nb2 = Int(soa.adjList[e2i])
                    let np2 = ctx.provinces[nb2]
                    if enemySet.contains(np2.controllerIdx) && np2.enemyTroops > 0.0 {
                        minHops = min(minHops, 2)
                        threat += np2.enemyTroops * 0.30
                    }
                }
            }
        }
        return (minHops, threat)
    }
}
