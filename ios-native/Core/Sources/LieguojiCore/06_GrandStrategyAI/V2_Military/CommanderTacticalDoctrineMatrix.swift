import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 18：十八大古今奇正战法与临机战机捕捉引擎（Commander Tactical Gambit Matrix）。
///
/// 核心职责：
/// 让 AI 名将不仅会「按部就班推战线」，更能在战场上捕捉转瞬即逝的经典战机，打出真正具观赏性的名场面：
/// 1. **半渡而击（Strike at Half-Crossing / Anti-Beachhead Crush）**：侦测敌军正在强渡大江或抢滩登陆（承受 −22%～−45% 折损）的瞬间，就近全军痛击！
/// 2. **围魏救赵（Indirect Relief via Enemy Heartland）**：敌重兵围我坚城而其后方都城/核心大港空虚时，遣精锐快马直插敌腹心迫敌回援！
/// 3. **斜行阵集中破翼（Oblique Order / Leuthen Flank）**：拒止弱翼、把绝对优势砸在敌军最外侧一翼卷击全线！
/// 4. **铁砧战锤（Hammer & Anvil）**：重步兵正面钉死敌军，高速骑兵/装甲绕后封断退路并背刺！
/// 5. **暗度陈仓（Hidden Flank Bypass）**：绕开 Lv.4+ 雄关要塞，沿次要弱防通道穿插敌后！
/// 6. **蛙跳越点（Leapfrog Fortress Isolation）**：对孤立无援的高防硬堡只留偏师监视，主力绕过直取软肋腹地！
/// 7. **车悬轮战（Kuruma-Gakari Continuous Rotation）**：在拉锯高烈度要地以满血生力军替换残血军团持续施压！
/// 8. **断桥孤敌 / 寒冬袭疲 / 夜袭空垒 / 连营互救 / 十面埋伏 / 长驱斩首**等完整十八战法触发条件、文化契合度与指令生成器！
public enum CommanderTacticalDoctrineMatrix {

    // MARK: - 1. 十八大经典战法枚举与知识库条目

    public enum BattlefieldGambit: String, Codable, CaseIterable, Sendable {
        case strikeAtHalfCrossing = "strike_half_crossing"     // 半渡而击（渡河/抢滩歼敌）
        case weiJiuZhaoIndirect = "wei_jiu_zhao"               // 围魏救赵（攻敌必救解己围）
        case obliqueOrderFlank = "oblique_order"               // 斜行阵卷击（集中单翼）
        case hammerAndAnvil = "hammer_and_anvil"               // 铁砧战锤（正面钉死+侧后重击）
        case concealedFlankBypass = "concealed_bypass"         // 暗度陈仓（绕关奇袭）
        case leapfrogFortress = "leapfrog_fortress"            // 蛙跳越点（围而不打直捣腹地）
        case kurumaWheelRotation = "kuruma_wheel"              // 车悬轮战（梯次接力施压）
        case winterExhaustionStrike = "winter_counterstrike"   // 寒冬反击（趁敌严寒断粮猛打）
        case bridgeCutIsolation = "bridge_cut"                 // 断桥孤敌（斩断割点锁死前锋）
        case decapitationThrust = "decapitation_thrust"        // 长驱直入斩首（突袭防守空虚敌都）
        case counterPocketSurge = "counter_pocket_surge"       // 口袋反冲锋（趁敌拉长战线腰斩）
        case mutualCampSupport = "mutual_camp_support"         // 连营互救（相邻守军互相掩护防逐个击破）
        case tenSidesAmbush = "ten_sides_ambush"               // 十面埋伏（多面合围孤立残敌）
        case fireSupplyRaid = "fire_supply_raid"               // 火攻烧粮（直扑敌军粮草重镇）
        case portSeizureStrangle = "port_strangle"             // 夺港锁喉（封断海运补给）
        case nightEmptySnatch = "night_empty_snatch"           // 疾袭空垒（轻骑闪电接管空城）
        case scorchedDelayTrap = "scorched_delay_trap"         // 坚壁诱疲（引敌入焦土再反击）
        case reverseHostAssault = "reverse_host_assault"       // 反客为主（击退攻势顺势反推）

        public var title: String {
            switch self {
            case .strikeAtHalfCrossing:   return "半渡而击"
            case .weiJiuZhaoIndirect:     return "围魏救赵"
            case .obliqueOrderFlank:      return "斜行卷翼"
            case .hammerAndAnvil:         return "铁砧战锤"
            case .concealedFlankBypass:   return "暗度陈仓"
            case .leapfrogFortress:       return "蛙跳越点"
            case .kurumaWheelRotation:    return "车悬轮战"
            case .winterExhaustionStrike: return "寒冬反攻"
            case .bridgeCutIsolation:     return "断桥孤敌"
            case .decapitationThrust:     return "长驱斩首"
            case .counterPocketSurge:     return "腰斩反包"
            case .mutualCampSupport:      return "连营互救"
            case .tenSidesAmbush:         return "十面埋伏"
            case .fireSupplyRaid:         return "奇兵烧粮"
            case .portSeizureStrangle:    return "夺港锁喉"
            case .nightEmptySnatch:       return "疾袭空垒"
            case .scorchedDelayTrap:      return "坚壁诱疲"
            case .reverseHostAssault:     return "反客为主"
            }
        }
    }

    /// 战法知识库条目（定义门槛才能、适用时代、进攻属性与风险系数）。
    public struct GambitSpec: Equatable, Sendable {
        public let gambit: BattlefieldGambit
        public let minTalent: Double
        public let preferredArchetypes: [CoalitionGeneralshipAI.GeneralArchetype]
        public let basePriority: Double
        public let formation: String
        public let fieldOrder: String
        public let minPowerRatio: Double
        public let description: String
    }

    /// 实战捕捉到的战法执行机会。
    public struct TriggeredGambit: Equatable, Sendable {
        public let gambit: BattlefieldGambit
        public let targetProvinceIdx: Int
        public let secondaryProvinceIdx: Int?
        public let participatingArmyIds: [String]
        public let opportunityScore: Double
        public let summary: String
    }

    public struct GambitMatrixReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let triggeredGambits: [TriggeredGambit]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    /// 十八大战法完整静态知识库。
    public static let catalog: [BattlefieldGambit: GambitSpec] = [
        .strikeAtHalfCrossing: GambitSpec(
            gambit: .strikeAtHalfCrossing, minTalent: 42.0,
            preferredArchetypes: [.aggressorBlitz, .fabianMaster, .ironDefender],
            basePriority: 93.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 0.55,
            description: "趁敌军强渡大河或抢滩登岸立足未稳时全线猛攻痛击"
        ),
        .weiJiuZhaoIndirect: GambitSpec(
            gambit: .weiJiuZhaoIndirect, minTalent: 64.0,
            preferredArchetypes: [.fabianMaster, .cavalryRaider, .aggressorBlitz],
            basePriority: 87.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 0.72,
            description: "敌重兵围我坚城而其本土核心空虚，遣奇兵直捣敌必救之地迫敌撤围"
        ),
        .obliqueOrderFlank: GambitSpec(
            gambit: .obliqueOrderFlank, minTalent: 58.0,
            preferredArchetypes: [.aggressorBlitz, .fabianMaster],
            basePriority: 82.0, formation: "wedge", fieldOrder: "normal", minPowerRatio: 0.85,
            description: "拒止一翼、集中优势锋矢猛击敌军最弱外翼并顺势横卷"
        ),
        .hammerAndAnvil: GambitSpec(
            gambit: .hammerAndAnvil, minTalent: 55.0,
            preferredArchetypes: [.aggressorBlitz, .cavalryRaider, .siegeEngineer],
            basePriority: 84.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 0.90,
            description: "步阵正面钉死敌主力，机动铁骑绕击侧翼后背夹击全歼"
        ),
        .concealedFlankBypass: GambitSpec(
            gambit: .concealedFlankBypass, minTalent: 60.0,
            preferredArchetypes: [.fabianMaster, .cavalryRaider],
            basePriority: 80.0, formation: "skirmish", fieldOrder: "forcedMarch", minPowerRatio: 0.78,
            description: "避开敌方高防山关与超级要塞，从隐蔽薄弱侧翼绕后奇袭"
        ),
        .leapfrogFortress: GambitSpec(
            gambit: .leapfrogFortress, minTalent: 62.0,
            preferredArchetypes: [.aggressorBlitz, .cavalryRaider],
            basePriority: 79.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 1.05,
            description: "对孤立高防硬垒围而不攻，主力越点直插敌软肋腹地"
        ),
        .kurumaWheelRotation: GambitSpec(
            gambit: .kurumaWheelRotation, minTalent: 56.0,
            preferredArchetypes: [.masterLogistician, .ironDefender, .aggressorBlitz],
            basePriority: 81.0, formation: "standard", fieldOrder: "normal", minPowerRatio: 0.80,
            description: "在高烈度拉锯重镇轮换生力军接力攻坚，始终保持满士气施压"
        ),
        .winterExhaustionStrike: GambitSpec(
            gambit: .winterExhaustionStrike, minTalent: 54.0,
            preferredArchetypes: [.ironDefender, .fabianMaster, .masterLogistician],
            basePriority: 83.0, formation: "wedge", fieldOrder: "normal", minPowerRatio: 0.70,
            description: "待严冬耗尽敌前线粮草与士气，以饱食预备队发动冬季大反攻"
        ),
        .bridgeCutIsolation: GambitSpec(
            gambit: .bridgeCutIsolation, minTalent: 52.0,
            preferredArchetypes: [.fabianMaster, .cavalryRaider, .aggressorBlitz],
            basePriority: 86.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 0.75,
            description: "优先夺取敌领土割点州，一剑切断敌整条战区补给线"
        ),
        .decapitationThrust: GambitSpec(
            gambit: .decapitationThrust, minTalent: 50.0,
            preferredArchetypes: [.aggressorBlitz, .cavalryRaider],
            basePriority: 89.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 0.95,
            description: "发现敌都城门户洞开且守军薄弱，集中精锐长驱直入一战定鼎"
        ),
        .counterPocketSurge: GambitSpec(
            gambit: .counterPocketSurge, minTalent: 60.0,
            preferredArchetypes: [.fabianMaster, .ironDefender],
            basePriority: 85.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 0.72,
            description: "趁敌贪功冒进拉成狭长突出部，狠咬腰部将其前锋变成孤立饺子"
        ),
        .mutualCampSupport: GambitSpec(
            gambit: .mutualCampSupport, minTalent: 45.0,
            preferredArchetypes: [.ironDefender, .masterLogistician],
            basePriority: 78.0, formation: "phalanx", fieldOrder: "entrench", minPowerRatio: 0.40,
            description: "相邻防线军团互为犄角，及时支援濒危邻翼防被各各击破"
        ),
        .tenSidesAmbush: GambitSpec(
            gambit: .tenSidesAmbush, minTalent: 55.0,
            preferredArchetypes: [.fabianMaster, .aggressorBlitz],
            basePriority: 84.0, formation: "crane", fieldOrder: "normal", minPowerRatio: 1.00,
            description: "对已被多面夹击的孤立敌主力多方向同时发起向心总攻"
        ),
        .fireSupplyRaid: GambitSpec(
            gambit: .fireSupplyRaid, minTalent: 52.0,
            preferredArchetypes: [.cavalryRaider, .fabianMaster],
            basePriority: 77.0, formation: "skirmish", fieldOrder: "forcedMarch", minPowerRatio: 0.55,
            description: "绕过主力直扑敌军前线储粮重镇，断其粮秣"
        ),
        .portSeizureStrangle: GambitSpec(
            gambit: .portSeizureStrangle, minTalent: 48.0,
            preferredArchetypes: [.siegeEngineer, .aggressorBlitz],
            basePriority: 81.0, formation: "crane", fieldOrder: "normal", minPowerRatio: 0.85,
            description: "优先夺占敌沿海补给海港，窒息其海外援军与商路税收"
        ),
        .nightEmptySnatch: GambitSpec(
            gambit: .nightEmptySnatch, minTalent: 35.0,
            preferredArchetypes: [.cavalryRaider, .aggressorBlitz, .masterLogistician],
            basePriority: 85.0, formation: "wedge", fieldOrder: "forcedMarch", minPowerRatio: 0.40,
            description: "侦察发现真正空城立即以轻骑闪电进占并布防"
        ),
        .scorchedDelayTrap: GambitSpec(
            gambit: .scorchedDelayTrap, minTalent: 56.0,
            preferredArchetypes: [.ironDefender, .fabianMaster],
            basePriority: 76.0, formation: "skirmish", fieldOrder: "scorched", minPowerRatio: 0.35,
            description: "以小股精干殿后在敌必经要道坚壁清野消耗其锋芒"
        ),
        .reverseHostAssault: GambitSpec(
            gambit: .reverseHostAssault, minTalent: 50.0,
            preferredArchetypes: [.ironDefender, .aggressorBlitz, .fabianMaster],
            basePriority: 82.0, formation: "wedge", fieldOrder: "normal", minPowerRatio: 0.80,
            description: "敌强攻我坚城失血过半后，立刻变守为攻反推敌出发阵地"
        )
    ]

    // MARK: - 2. 战场奇正战机实时捕捉主入口

    public static func detectAndTrigger(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        coalition: CoalitionGeneralshipAI.CoalitionCoordinationReport,
        soa: WorldSoA
    ) -> GambitMatrixReport {
        let talent = ctx.aiProfile.militaryTalent
        let archetype = coalition.generalship.archetype
        var triggered = [TriggeredGambit]()
        var directives = [MilitaryV2.TacticalDirective]()
        var usedArmies = Set<String>()

        // 战机 1：【半渡而击】扫描处于抢滩登陆罚值（landingDays > 0）或正在己方大河州强渡的敌军！
        if talent >= 42.0 {
            for eArmy in ctx.enemyArmies where eArmy.provinceIdx >= 0 && eArmy.provinceIdx < ctx.provinces.count {
                let landingLeft = (!r.regimes.landingDays.isNull) ? (r.regimes.landingDays[eArmy.id].optionalNumber ?? 0.0) : 0.0
                let ep = ctx.provinces[eArmy.provinceIdx]
                let isVulnerableCrossing = landingLeft > 0.0 || (ep.controllerIdx == ctx.nationIdx && ep.terrain.hasMajorRiver && eArmy.troops >= 800.0)
                guard isVulnerableCrossing else { continue }

                if let striker = pickBestStrikeArmy(near: ep.index, minTroops: max(800.0, eArmy.troops * 0.72), preferFast: true, excluding: usedArmies, ctx: ctx) {
                    usedArmies.insert(striker.id)
                    let reason = landingLeft > 0.0
                        ? "半渡而击：趁敌军于\(ep.name)抢滩登岸立足未稳（−45% 罚值）猛扑歼敌！"
                        : "半渡而击：敌军强渡\(ep.name)大江阵脚未稳，立即集结反冲！"
                    triggered.append(TriggeredGambit(
                        gambit: .strikeAtHalfCrossing, targetProvinceIdx: ep.index, secondaryProvinceIdx: nil,
                        participatingArmyIds: [striker.id], opportunityScore: 95.0, summary: reason
                    ))
                    if striker.provinceIdx != ep.index {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: striker.id, targetProvinceIdx: ep.index, role: .reliefColumn,
                            priority: 93.0, isRetreat: false, formationHint: "wedge", fieldOrderHint: "forcedMarch",
                            sourceModule: "CommanderTacticalDoctrineMatrix", rationale: reason
                        ))
                    }
                    break
                }
            }
        }

        // 战机 2：【长驱直入斩首】发现 1–2 跳内敌都城守备薄弱且可速破，立刻挥师斩首！
        if talent >= 50.0 && ctx.powerRatio >= 0.90 {
            let enemySet = Set(ctx.enemyNationIndices)
            for p in ctx.provinces where p.isCapital && enemySet.contains(p.controllerIdx) {
                let distFromFront = intel.cellsByProvince[p.index]?.distanceFromFront ?? 9
                guard distFromFront <= 2 else { continue }
                let totalDef = p.enemyTroops + p.garrisonTroops * (p.isConsolidating ? 0.7 : 1.0)
                if totalDef <= ctx.myTotalTroops * 0.35 {
                    var strikers = [MilitaryV2.ArmySnap]()
                    var sumT = 0.0
                    let needT = max(2_200.0, totalDef * 1.30)
                    for a in ctx.myArmies where !a.isManual && !a.isEmbarked && !a.isFighting && !usedArmies.contains(a.id) && a.healthRatio >= 0.55 && a.provinceIdx >= 0 {
                        if jsHypot(a.x - p.x, a.y - p.y) <= 230.0 {
                            strikers.append(a)
                            sumT += a.troops
                            if strikers.count >= 3 || sumT >= needT * 1.35 { break }
                        }
                    }
                    if sumT >= needT && !strikers.isEmpty {
                        for st in strikers {
                            usedArmies.insert(st.id)
                            if st.provinceIdx != p.index {
                                directives.append(MilitaryV2.TacticalDirective(
                                    armyId: st.id, targetProvinceIdx: p.index, role: .mainSpearhead,
                                    priority: 89.0, isRetreat: false, formationHint: "wedge", fieldOrderHint: "forcedMarch",
                                    sourceModule: "CommanderTacticalDoctrineMatrix",
                                    rationale: "长驱斩首：敌都\(p.name)守备空虚，集结 \(Int(sumT)) 精锐直捣中枢！"
                                ))
                            }
                        }
                        triggered.append(TriggeredGambit(
                            gambit: .decapitationThrust, targetProvinceIdx: p.index, secondaryProvinceIdx: nil,
                            participatingArmyIds: strikers.map(\.id), opportunityScore: 92.0,
                            summary: "长驱斩首敌都\(p.name)"
                        ))
                        break
                    }
                }
            }
        }

        // 战机 3：【围魏救赵】己方高防重镇被敌重兵围攻，同时敌方某核心州/割点/都城 1–2 跳内守备空虚！
        if talent >= 62.0 {
            let besiegedHeavy = ctx.provinces.first { $0.controllerIdx == ctx.nationIdx && $0.isUnderSiege && $0.defenseLevel >= 3.0 && $0.siegeResistanceRatio >= 0.40 }
            if let besieged = besiegedHeavy {
                let enemySet = Set(ctx.enemyNationIndices)
                let softVitalEnemy = ctx.provinces.filter { p in
                    enemySet.contains(p.controllerIdx)
                        && (p.isCapital || p.isPort || topology.enemyArticulationProvinces.contains(p.index))
                        && (intel.cellsByProvince[p.index]?.distanceFromFront ?? 9) <= 2
                        && (p.enemyTroops + p.garrisonTroops) <= 2_400.0
                }.max { a, b in
                    let sa = (a.isCapital ? 90.0 : 40.0) + (a.isPort ? 20.0 : 0.0) - a.enemyTroops * 0.02
                    let sb = (b.isCapital ? 90.0 : 40.0) + (b.isPort ? 20.0 : 0.0) - b.enemyTroops * 0.02
                    return abs(sa - sb) > 1e-4 ? sa < sb : a.index > b.index
                }
                if let vital = softVitalEnemy,
                   let raider = pickBestStrikeArmy(near: vital.index, minTroops: 1_400.0, preferFast: true, excluding: usedArmies, ctx: ctx) {
                    usedArmies.insert(raider.id)
                    let reason = "围魏救赵：敌重兵顿于\(besieged.name)城下，遣精骑直袭敌要害\(vital.name)迫敌回援！"
                    triggered.append(TriggeredGambit(
                        gambit: .weiJiuZhaoIndirect, targetProvinceIdx: vital.index, secondaryProvinceIdx: besieged.index,
                        participatingArmyIds: [raider.id], opportunityScore: 88.0, summary: reason
                    ))
                    if raider.provinceIdx != vital.index {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: raider.id, targetProvinceIdx: vital.index, role: .flankingPincer,
                            priority: 87.0, isRetreat: false, formationHint: "wedge", fieldOrderHint: "forcedMarch",
                            sourceModule: "CommanderTacticalDoctrineMatrix", rationale: reason
                        ))
                    }
                }
            }
        }

        // 战机 4：【断桥孤敌】敌领土存在 1 跳可达的弱防割点州（攻克即可腰斩敌军补给网！）
        if talent >= 52.0 {
            let bridgeTarget = topology.enemyArticulationProvinces.sorted().first { pi in
                let p = ctx.provinces[pi]
                let dist = intel.cellsByProvince[pi]?.distanceFromFront ?? 9
                return dist == 1 && !coalition.stalledBlacklistedProvinces.contains(pi)
                    && (p.enemyTroops + p.garrisonTroops) <= 3_500.0
            }
            if let bpi = bridgeTarget,
               let cutter = pickBestStrikeArmy(near: bpi, minTroops: max(1_400.0, (ctx.provinces[bpi].enemyTroops + ctx.provinces[bpi].garrisonTroops) * 1.15), preferFast: true, excluding: usedArmies, ctx: ctx) {
                usedArmies.insert(cutter.id)
                let pName = ctx.provinces[bpi].name
                let reason = "断桥孤敌：直取敌国割点咽喉\(pName)，腰斩敌战区补给生命线！"
                triggered.append(TriggeredGambit(
                    gambit: .bridgeCutIsolation, targetProvinceIdx: bpi, secondaryProvinceIdx: nil,
                    participatingArmyIds: [cutter.id], opportunityScore: 86.0, summary: reason
                ))
                if cutter.provinceIdx != bpi {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: cutter.id, targetProvinceIdx: bpi, role: .flankingPincer,
                        priority: 86.0, isRetreat: false, formationHint: "wedge", fieldOrderHint: "forcedMarch",
                        sourceModule: "CommanderTacticalDoctrineMatrix", rationale: reason
                    ))
                }
            }
        }

        // 战机 5：【寒冬反攻 / 反客为主】严冬敌军低补给虚弱或强攻我城折损惨重时，饱食生力军立刻反推！
        if talent >= 50.0 && (WorldSeason.of(month: ctx.month) == .winter || archetype == .ironDefender) {
            let exhaustedEnemy = ctx.enemyArmies.first { ea in
                ea.provinceIdx >= 0 && ea.provinceIdx < ctx.provinces.count
                    && (ea.supplies < 38.0 || (ea.morale < 42.0 && ea.healthRatio < 0.55))
                    && (intel.cellsByProvince[ea.provinceIdx]?.distanceFromFront ?? 9) <= 1
            }
            if let ex = exhaustedEnemy,
               let fresh = pickBestStrikeArmy(near: ex.provinceIdx, minTroops: max(1_200.0, ex.troops * 1.1), preferFast: false, excluding: usedArmies, ctx: ctx),
               fresh.supplies >= 68.0 && fresh.morale >= 65.0 {
                usedArmies.insert(fresh.id)
                let pName = ctx.provinces[ex.provinceIdx].name
                let gambitKind: BattlefieldGambit = (WorldSeason.of(month: ctx.month) == .winter) ? .winterExhaustionStrike : .reverseHostAssault
                let reason = "\(gambitKind.title)：敌于\(pName)粮弹告罄士气低迷，我饱食锐师即刻反攻！"
                triggered.append(TriggeredGambit(
                    gambit: gambitKind, targetProvinceIdx: ex.provinceIdx, secondaryProvinceIdx: nil,
                    participatingArmyIds: [fresh.id], opportunityScore: 84.0, summary: reason
                ))
                if fresh.provinceIdx != ex.provinceIdx {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: fresh.id, targetProvinceIdx: ex.provinceIdx, role: .mainSpearhead,
                        priority: 83.0, isRetreat: false, formationHint: "wedge", fieldOrderHint: "normal",
                        sourceModule: "CommanderTacticalDoctrineMatrix", rationale: reason
                    ))
                }
            }
        }

        // 战机 6：【夺港锁喉】优先夺取为敌前线提供海运的未封锁薄弱敌港
        if talent >= 48.0 && ctx.powerRatio >= 0.85 {
            let enemySet = Set(ctx.enemyNationIndices)
            let softPort = ctx.provinces.first { p in
                enemySet.contains(p.controllerIdx) && p.isPort && !p.isBlockaded
                    && (intel.cellsByProvince[p.index]?.distanceFromFront ?? 9) == 1
                    && (p.enemyTroops + p.garrisonTroops) <= 2_800.0
                    && !coalition.allySaturatedEnemyProvinces.contains(p.index)
            }
            if let sp = softPort,
               let taker = pickBestStrikeArmy(near: sp.index, minTroops: max(1_200.0, (sp.enemyTroops + sp.garrisonTroops) * 1.2), preferFast: false, excluding: usedArmies, ctx: ctx) {
                usedArmies.insert(taker.id)
                let reason = "夺港锁喉：攻占敌海运生命线良港\(sp.name)，截断海外援军与关税"
                triggered.append(TriggeredGambit(
                    gambit: .portSeizureStrangle, targetProvinceIdx: sp.index, secondaryProvinceIdx: nil,
                    participatingArmyIds: [taker.id], opportunityScore: 81.0, summary: reason
                ))
                if taker.provinceIdx != sp.index {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: taker.id, targetProvinceIdx: sp.index, role: .mainSpearhead,
                        priority: 81.0, isRetreat: false, formationHint: "crane", fieldOrderHint: "normal",
                        sourceModule: "CommanderTacticalDoctrineMatrix", rationale: reason
                    ))
                }
            }
        }

        return GambitMatrixReport(
            nationId: ctx.nationId,
            day: ctx.day,
            triggeredGambits: triggered,
            directives: directives
        )
    }

    private static func pickBestStrikeArmy(
        near targetIdx: Int,
        minTroops: Double,
        preferFast: Bool,
        excluding used: Set<String>,
        ctx: MilitaryV2.NationBattleContext
    ) -> MilitaryV2.ArmySnap? {
        guard targetIdx >= 0 && targetIdx < ctx.provinces.count else { return nil }
        let tp = ctx.provinces[targetIdx]
        return ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !a.isFighting && !used.contains(a.id)
                && a.provinceIdx >= 0 && a.troops >= minTroops && a.healthRatio >= 0.55
                && jsHypot(a.x - tp.x, a.y - tp.y) <= 230.0
        }.max { a, b in
            let da = jsHypot(a.x - tp.x, a.y - tp.y)
            let db = jsHypot(b.x - tp.x, b.y - tp.y)
            let sa = a.readiness * 30.0 + (preferFast && a.tacticalClass == .fastMobile ? 25.0 : 0.0) - da * 0.22
            let sb = b.readiness * 30.0 + (preferFast && b.tacticalClass == .fastMobile ? 25.0 : 0.0) - db * 0.22
            return abs(sa - sb) > 1e-4 ? sa < sb : Collate.less(b.id, a.id)
        }
    }
}
