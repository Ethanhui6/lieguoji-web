import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 41：实时战场阵法反制、敌军动向见招拆招与战术反应矩阵（Campaign Battlefield Counterplay AI）。
///
/// 核心职责：
/// 让战场两支 AI 军队在交锋前与交锋中展现出真正的「见招拆招、以奇破正、以逸制劳」战术对抗观赏性，
/// 不再只是各自按静态剧本各打各的，而是实时读取敌方前线兵团的**战阵（`formation`）、军令（`order`）、
/// 兵种配比（骑/炮/重装）与行军动向**，立刻生成针锋相对的克制部署：
/// 1. **五大战阵实时生克反制表（5×5 Formation Counter Matrix）**：
///    - 侦见敌锋矢阵（`wedge`）重兵强突 → 自动切鹤翼阵（`crane`）两翼兜抄或方阵（`phalanx`）深沟迎顶；
///    - 侦见敌鹤翼阵（`crane`）宽面展开 → 自动切锋矢阵（`wedge`）中央凿穿其薄弱中军；
///    - 侦见敌方阵（`phalanx`）死守硬抗 → 自动切散兵游击（`skirmish`）消耗或调集重炮远轰破阵；
///    - 侦见敌散兵阵（`skirmish`）袭扰 → 自动切标准均衡阵（`standard`）或锋矢轻骑快速驱逐；
/// 2. **敌方四大野外军令实时反制（Field Order Counterplay）**：
///    - 侦见敌军开启急行军（`forcedMarch`）孤军冒进 → 敌军补给锐减、阵脚不稳，立即调遣就近生力军「以逸待劳伏击截杀」；
///    - 侦见敌军全面掘壕（`entrench`）固守 → 立即停止低效步兵硬撞，转为绕翼包抄或呼唤重炮破壕；
///    - 侦见敌军焦土撤退（`scorched`） → 警告主力切勿盲目超载追入断粮焦土，改派轻装先锋尾随监视；
/// 3. **敌方兵种倾向克制与反诱饵警觉（Arms-Mix & Bait Counterplay）**：
///    - 针对敌重骑/装甲集群，优先把长枪步阵/坚壁方阵压至河山隘口；
///    - 针对敌重炮攻城纵队，优先指派高速轻骑绕后偷袭其暴露侧背；
///    - 针对敌方明显处于高围攻危险中的「诱饵空城」（周围重兵埋伏），触发反诱饵警告防止我军自投罗网！
public enum CampaignBattlefieldCounterplayAI {

    // MARK: - 1. 见招拆招反制模型

    public enum EnemyTacticalPosture: String, Codable, CaseIterable, Sendable {
        case wedgeShockAssault = "wedge_shock"           // 敌锋矢重拳突击
        case craneFlankingSweep = "crane_flank"          // 敌鹤翼宽翼包抄
        case phalanxEntrenchedWall = "phalanx_wall"      // 敌方阵掘壕铁壁
        case skirmishMobileHarass = "skirmish_harass"    // 敌散兵轻骑袭扰
        case forcedMarchOverextend = "forced_overextend" // 敌急行军长途冒进
        case scorchedDelayRetreat = "scorched_retreat"   // 敌焦土迟滞后撤
        case artillerySiegePush = "artillery_siege"      // 敌重炮集群推进
        case balancedMixedLine = "balanced_line"         // 敌均衡常规战线

        public var label: String {
            switch self {
            case .wedgeShockAssault:     return "敌锋矢猛突"
            case .craneFlankingSweep:    return "敌鹤翼包抄"
            case .phalanxEntrenchedWall: return "敌方阵固垒"
            case .skirmishMobileHarass:  return "敌散兵袭扰"
            case .forcedMarchOverextend: return "敌急行冒进"
            case .scorchedDelayRetreat:  return "敌焦土迟滞"
            case .artillerySiegePush:    return "敌重炮攻坚"
            case .balancedMixedLine:     return "敌常规展开"
            }
        }
    }

    public struct CounterplayPrescription: Equatable, Sendable {
        public let enemyPosture: EnemyTacticalPosture
        public let counterFormation: String
        public let counterFieldOrder: String
        public let preferredCounterClass: MilitaryV2.UnitTacticalClass
        public let aggressionMultiplier: Double
        public let flankingBiasBonus: Double
        public let cautionLabel: String
    }

    public struct BaitTrapDetection: Equatable, Sendable {
        public let baitProvinceIdx: Int
        public let baitProvinceName: String
        public let surroundingEnemyAmbushTroops: Double
        public let trapConfidence: Double
    }

    public struct CounterplayReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let dominantEnemyPosture: EnemyTacticalPosture
        public let prescription: CounterplayPrescription
        public let detectedBaitTraps: [BaitTrapDetection]
        public let counterAmbushTargets: [Int]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 敌军战法实时侦测与见招拆招总入口

    public static func react(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> CounterplayReport {
        guard !ctx.enemyArmies.isEmpty, !ctx.myArmies.isEmpty else {
            let def = prescribeCounter(for: .balancedMixedLine, era: ctx.era)
            return CounterplayReport(
                nationId: ctx.nationId,
                day: ctx.day,
                dominantEnemyPosture: .balancedMixedLine,
                prescription: def,
                detectedBaitTraps: [],
                counterAmbushTargets: [],
                directives: []
            )
        }

        // 1. 扫描敌军前线各兵团实际启用的阵型（formation）、野外军令（order）与兵种结构
        var wedgePower = 0.0
        var cranePower = 0.0
        var phalanxPower = 0.0
        var skirmishPower = 0.0
        var forcedMarchPower = 0.0
        var entrenchPower = 0.0
        var scorchedPower = 0.0
        var artilleryPower = 0.0
        var totalObserved = 0.0

        var overextendedEnemyArmies = [(army: MilitaryV2.ArmySnap, weakness: Double)]()

        for ea in ctx.enemyArmies {
            guard ea.provinceIdx >= 0 && ea.provinceIdx < ctx.provinces.count else { continue }
            let cell = intel.cellsByProvince[ea.provinceIdx]
            // 仅对侦察覆盖到的敌前线与近纵深军团读取阵型特征（尊重战争迷雾）
            let conf = cell?.confidence ?? 0.35
            guard conf >= 0.32 || ctx.provinces[ea.provinceIdx].controllerIdx == ctx.nationIdx else { continue }

            let w = ea.troops * conf
            totalObserved += w

            let tac = r.regimes.armyTactics.isNull ? JS.null : r.regimes.armyTactics[ea.id]
            let form = tac.isNull ? "standard" : (tac.formation.optionalString ?? "standard")
            let ord = tac.isNull ? "normal" : (tac.order.optionalString ?? "normal")

            switch form {
            case "wedge":    wedgePower += w
            case "crane":    cranePower += w
            case "phalanx":  phalanxPower += w
            case "skirmish": skirmishPower += w
            default: break
            }
            switch ord {
            case "forcedMarch": forcedMarchPower += w
            case "entrench":    entrenchPower += w
            case "scorched":    scorchedPower += w
            default: break
            }
            if ea.tacticalClass == .fireSupport { artilleryPower += w }

            // 识别孤军急行军、补给跌低、且已踏入我境或贴近我前沿的「疲敝冒进敌军」——绝佳反杀战机！
            if (ord == "forcedMarch" || ea.supplies < 48.0 || ea.morale < 55.0)
                && (ctx.provinces[ea.provinceIdx].controllerIdx == ctx.nationIdx || (cell?.distanceFromFront ?? 9) <= 1) {
                let weakness = (ord == "forcedMarch" ? 0.35 : 0.0)
                    + MilitaryV2.clamp((60.0 - ea.supplies) / 60.0, 0.0, 0.45)
                    + MilitaryV2.clamp((65.0 - ea.morale) / 65.0, 0.0, 0.35)
                if weakness >= 0.38 {
                    overextendedEnemyArmies.append((ea, weakness))
                }
            }
        }

        // 2. 判定敌方当前主导战场态势
        let denom = max(1000.0, totalObserved)
        let dominant: EnemyTacticalPosture = {
            if forcedMarchPower / denom >= 0.32 && !overextendedEnemyArmies.isEmpty { return .forcedMarchOverextend }
            if scorchedPower / denom >= 0.28 { return .scorchedDelayRetreat }
            if artilleryPower / denom >= 0.26 { return .artillerySiegePush }
            if phalanxPower / denom >= 0.34 || entrenchPower / denom >= 0.38 { return .phalanxEntrenchedWall }
            if wedgePower / denom >= 0.32 { return .wedgeShockAssault }
            if cranePower / denom >= 0.30 { return .craneFlankingSweep }
            if skirmishPower / denom >= 0.30 { return .skirmishMobileHarass }
            return .balancedMixedLine
        }()

        let prescription = prescribeCounter(for: dominant, era: ctx.era)

        // 3. 识别「敌方诱饵空城陷阱」：看似无人空城，实则四面紧邻 2+ 个高敌兵州且我方一旦进入即陷入多面合围
        let enemySet = Set(ctx.enemyNationIndices)
        var baitTraps = [BaitTrapDetection]()
        for th in topology.theaters {
            for epi in th.enemyFrontProvinces {
                let ep = ctx.provinces[epi]
                guard enemySet.contains(ep.controllerIdx) else { continue }
                let localEnemy = ep.enemyTroops + ep.garrisonTroops
                guard localEnemy <= 450.0 else { continue }
                let s = Int(soa.adjOffsets[epi]), e = Int(soa.adjOffsets[epi + 1])
                var enemyNeighborCount = 0
                var friendlyNeighborCount = 0
                var surroundingAmbush = 0.0
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    let np = ctx.provinces[nb]
                    if enemySet.contains(np.controllerIdx) {
                        enemyNeighborCount += 1
                        let cell = intel.cellsByProvince[nb]
                        surroundingAmbush += max(np.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0)
                    } else if np.controllerIdx == ctx.nationIdx {
                        friendlyNeighborCount += 1
                    }
                }
                // 仅 1 面连我、≥3 面连敌且周边重兵伏伺 → 经典天炉口袋陷阱！
                if friendlyNeighborCount <= 1 && enemyNeighborCount >= 3 && surroundingAmbush >= max(3200.0, ctx.myTotalTroops * 0.20) {
                    let conf = MilitaryV2.clamp(Double(enemyNeighborCount) * 0.20 + surroundingAmbush / 12_000.0, 0.55, 0.96)
                    baitTraps.append(BaitTrapDetection(
                        baitProvinceIdx: epi,
                        baitProvinceName: ep.name,
                        surroundingEnemyAmbushTroops: surroundingAmbush,
                        trapConfidence: conf
                    ))
                }
            }
        }
        baitTraps.sort { a, b in
            if abs(a.surroundingEnemyAmbushTroops - b.surroundingEnemyAmbushTroops) > 1.0 {
                return a.surroundingEnemyAmbushTroops > b.surroundingEnemyAmbushTroops
            }
            return a.baitProvinceIdx < b.baitProvinceIdx
        }

        // 4. 签发针锋相对的反制军令（伏击疲师 / 偷袭敌炮 / 克制战阵顶防）
        var directives = [MilitaryV2.TacticalDirective]()
        var counterTargets = [Int]()
        var usedArmies = Set<String>()

        // 反制动作 A：对急行冒进或断粮疲敝的敌军发动「以逸待劳」精准围歼！
        overextendedEnemyArmies.sort { a, b in
            if abs(a.weakness - b.weakness) > 1e-3 { return a.weakness > b.weakness }
            return Collate.less(a.army.id, b.army.id)
        }
        for target in overextendedEnemyArmies.prefix(2) {
            let tpi = target.army.provinceIdx
            let tp = ctx.provinces[tpi]
            let s = Int(soa.adjOffsets[tpi]), e = Int(soa.adjOffsets[tpi + 1])
            var adjSet = Set<Int>([tpi])
            for edge in s..<e { adjSet.insert(Int(soa.adjList[edge])) }

            let strikeCandidates = ctx.myArmies.filter { a in
                !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating
                    && adjSet.contains(a.provinceIdx) && a.readiness >= 0.55 && a.supplies >= 55.0
            }.sorted { a, b in a.troops > b.troops }

            var assembled = 0.0
            var picked = [MilitaryV2.ArmySnap]()
            for c in strikeCandidates.prefix(2) {
                picked.append(c)
                assembled += c.troops
                if assembled >= target.army.troops * 1.22 { break }
            }
            if assembled >= max(900.0, target.army.troops * 1.12) {
                counterTargets.append(tpi)
                for pArmy in picked {
                    usedArmies.insert(pArmy.id)
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: pArmy.id,
                        targetProvinceIdx: tpi,
                        role: .flankingPincer,
                        priority: 75.5,
                        isRetreat: false,
                        formationHint: "crane",
                        fieldOrderHint: "normal",
                        sourceModule: "CampaignBattlefieldCounterplayAI",
                        rationale: "见招拆招：敌军于\(tp.name)急行疲敝断粮，生力军立即合围歼灭"
                    ))
                }
            }
        }

        // 反制动作 B：敌方以重炮纵队压境时，选派轻骑/高速机动兵团切其侧背或突袭炮兵集结地
        if dominant == .artillerySiegePush {
            if let enemyArt = ctx.enemyArmies.first(where: { ea in
                ea.tacticalClass == .fireSupport && ea.provinceIdx >= 0 && ea.provinceIdx < ctx.provinces.count
                    && (intel.cellsByProvince[ea.provinceIdx]?.distanceFromFront ?? 9) <= 1
            }) {
                let epi = enemyArt.provinceIdx
                let ep = ctx.provinces[epi]
                if let cav = ctx.myArmies.first(where: { a in
                    !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isFighting
                        && a.tacticalClass == .fastMobile && a.troops >= max(1000.0, ep.enemyTroops * 1.05) && a.supplies >= 50.0
                }) {
                    usedArmies.insert(cav.id)
                    counterTargets.append(epi)
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: cav.id,
                        targetProvinceIdx: epi,
                        role: .logisticsRaider,
                        priority: 73.0,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "CampaignBattlefieldCounterplayAI",
                        rationale: "斩炮奇袭：轻骑直扑\(ep.name)敌重炮集群，摧毁敌攻城火力"
                    ))
                }
            }
        }

        // 反制动作 C：敌锋矢重拳突击或鹤翼宽包时，把最匹配克制兵种的军团布阵于最高威胁己州实施精准迎击
        if dominant == .wedgeShockAssault || dominant == .craneFlankingSweep {
            if let hotFriendly = intel.topThreatenedFriendlyProvinces.first(where: { pi in
                ctx.provinces[pi].controllerIdx == ctx.nationIdx && fields.threat[pi] >= 0.42
            }) {
                let hx = ctx.provinces[hotFriendly].x
                let hy = ctx.provinces[hotFriendly].y
                if let counterArmy = ctx.myArmies.filter({ a in
                    !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating
                        && a.troops >= 1200.0
                }).min(by: { a, b in
                    let matchA = a.tacticalClass == prescription.preferredCounterClass ? 0.72 : 1.0
                    let matchB = b.tacticalClass == prescription.preferredCounterClass ? 0.72 : 1.0
                    let da = hypot(a.x - hx, a.y - hy) * matchA
                    let db = hypot(b.x - hx, b.y - hy) * matchB
                    return abs(da - db) > 1e-3 ? da < db : Collate.less(a.id, b.id)
                }), hypot(counterArmy.x - hx, counterArmy.y - hy) <= 135.0 {
                    usedArmies.insert(counterArmy.id)
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: counterArmy.id,
                        targetProvinceIdx: hotFriendly,
                        role: .pinningFixer,
                        priority: 70.0,
                        isRetreat: false,
                        formationHint: prescription.counterFormation,
                        fieldOrderHint: prescription.counterFieldOrder,
                        sourceModule: "CampaignBattlefieldCounterplayAI",
                        rationale: "阵法生克：针对\(dominant.label)，于\(ctx.provinces[hotFriendly].name)改布\(prescription.cautionLabel)"
                    ))
                }
            }
        }

        return CounterplayReport(
            nationId: ctx.nationId,
            day: ctx.day,
            dominantEnemyPosture: dominant,
            prescription: prescription,
            detectedBaitTraps: baitTraps,
            counterAmbushTargets: Array(Set(counterTargets)).sorted(),
            directives: directives
        )
    }

    // MARK: - 3. 五大战阵 × 六大时代精确生克反制配方

    public static func prescribeCounter(
        for posture: EnemyTacticalPosture,
        era: HistoricalEra
    ) -> CounterplayPrescription {
        switch posture {
        case .wedgeShockAssault:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: era == .ww1 ? "phalanx" : "crane",
                counterFieldOrder: "entrench",
                preferredCounterClass: .lineInfantry,
                aggressionMultiplier: 0.92,
                flankingBiasBonus: 0.26,
                cautionLabel: "鹤翼反包与深沟方阵钝化敌锋矢"
            )
        case .craneFlankingSweep:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: "wedge",
                counterFieldOrder: "normal",
                preferredCounterClass: .heavyShock,
                aggressionMultiplier: 1.14,
                flankingBiasBonus: -0.10,
                cautionLabel: "锋矢铁拳中央凿穿敌薄弱中军"
            )
        case .phalanxEntrenchedWall:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: "skirmish",
                counterFieldOrder: "normal",
                preferredCounterClass: .fireSupport,
                aggressionMultiplier: 0.86,
                flankingBiasBonus: 0.34,
                cautionLabel: "重炮远轰配翼侧绕行，严禁步兵硬撞铁壁"
            )
        case .skirmishMobileHarass:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: "standard",
                counterFieldOrder: "normal",
                preferredCounterClass: .fastMobile,
                aggressionMultiplier: 1.06,
                flankingBiasBonus: 0.14,
                cautionLabel: "严整本阵配轻骑驱逐袭扰之敌"
            )
        case .forcedMarchOverextend:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: "crane",
                counterFieldOrder: "normal",
                preferredCounterClass: .fastMobile,
                aggressionMultiplier: 1.24,
                flankingBiasBonus: 0.30,
                cautionLabel: "以逸待劳合围截杀急行疲敝之师"
            )
        case .scorchedDelayRetreat:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: "skirmish",
                counterFieldOrder: "normal",
                preferredCounterClass: .fastMobile,
                aggressionMultiplier: 0.80,
                flankingBiasBonus: 0.22,
                cautionLabel: "轻兵尾随监视，防主力深入焦土断粮"
            )
        case .artillerySiegePush:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: "wedge",
                counterFieldOrder: "forcedMarch",
                preferredCounterClass: .fastMobile,
                aggressionMultiplier: 1.10,
                flankingBiasBonus: 0.38,
                cautionLabel: "飞骑穿插斩杀敌炮群，破除敌火力压制"
            )
        case .balancedMixedLine:
            return CounterplayPrescription(
                enemyPosture: posture,
                counterFormation: "standard",
                counterFieldOrder: "normal",
                preferredCounterClass: .eliteGuard,
                aggressionMultiplier: 1.00,
                flankingBiasBonus: 0.10,
                cautionLabel: "诸兵协同稳步推进"
            )
        }
    }
}
