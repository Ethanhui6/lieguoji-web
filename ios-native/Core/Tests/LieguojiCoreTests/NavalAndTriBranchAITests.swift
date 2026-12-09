import XCTest
@testable import LieguojiCore

final class NavalAndTriBranchAITests: XCTestCase {

    override func tearDown() {
        super.tearDown()
        AIConfig.setOverride(nil)
        AIProfile.clearCache()
        PortSlotSystem.clearCache()
    }

    func testAIConfigLoadsFromBundleAndSanitizesOutOfBoundsValues() throws {
        AIConfig.reload()
        let cfg = AIConfig.current
        XCTAssertEqual(cfg.schemaVersion, 1)
        XCTAssertEqual(cfg.antiJitter.hysteresisSwitchRatio, 1.25, accuracy: 1e-6)
        XCTAssertEqual(cfg.portSlots.innerRingSlots, 6)
        XCTAssertEqual(cfg.portSlots.outerRingSlots, 10)
        XCTAssertEqual(cfg.autoMerge.seaTinyTransportTroops, 1000, accuracy: 1e-6)

        // 极端越界 JSON 应被自动钳制在物理安全范围
        let badJSON = """
        {
          "schemaVersion": 1,
          "antiJitter": {
            "fleetDecisionCooldownTicks": 1,
            "fleetMinStateDurationTicks": 10,
            "armyDecisionCooldownTicks": 99999,
            "armyMinStateDurationTicks": 5,
            "hysteresisSwitchRatio": 0.5
          },
          "portSlots": {
            "innerRingSlots": 0,
            "outerRingSlots": 999,
            "innerRingRadius": -5,
            "outerRingRadius": 1,
            "berthArrivalTolerance": 0
          },
          "autoMerge": {
            "minExpeditionaryArmyTroops": 10,
            "seaTinyTransportTroops": 1,
            "seaMergeProximity": 1,
            "fleetMergeSmallShipThreshold": 99,
            "fleetMergeMaxShips": 1,
            "fleetMergeProximity": 1,
            "mergeCadenceDays": 0
          },
          "talentCurve": {
            "minTalent": -50,
            "maxTalent": 500,
            "noiseAtLowTalent": 3.0,
            "noiseAtHighTalent": -1.0,
            "threatErrAtLowTalent": 2.0,
            "threatErrAtHighTalent": -1.0,
            "intervalMultAtLowTalent": 10.0,
            "intervalMultAtHighTalent": 0.1,
            "retreatThresholdAtLowTalent": 0.0,
            "retreatThresholdAtHighTalent": 0.99,
            "coordinationWaitThreshold": 1.5,
            "coordinationLooseThreshold": 1.2
          },
          "traitTradeOffs": {
            "blitzkrieg": { "attackWeight": 1.35, "defenseWeight": 0.78, "supplyBurnMult": 1.18, "retreatFloorShift": -0.06 },
            "navalSupremacy": { "seaControlWeight": 1.40, "amphibiousWeight": 1.35, "escortDisciplineBonus": 0.15, "landFocusPenalty": 0.90 },
            "airSuperiority": { "airStrikeWeight": 1.40, "readinessBurnMult": 1.18, "casPriorityBonus": 1.25 },
            "defensive": { "defenseWeight": 1.40, "attackThresholdMult": 1.28, "fortPreferenceBonus": 1.30 },
            "guerrilla": { "raidWeight": 1.45, "frontalAvoidMult": 1.35, "flankBonus": 1.30, "siegePatienceMult": 0.85 }
          },
          "difficultyAndAggression": { "difficultyTalentDeltaScale": 0.4, "aggressionThresholdScale": 0.35, "maxDifficultyTalentShift": 30 },
          "branchBalance": { "idealLandShareAirEra": 0.55, "idealNavyShareAirEra": 0.28, "idealAirShareAirEra": 0.17, "idealLandSharePreAir": 0.68, "idealNavySharePreAir": 0.32, "overBuildPenaltyExp": 1.6 },
          "watchdog": { "unitCheckCadenceDays": 0, "unitStuckDaysThreshold": 0, "unitMaxPathFails": 0, "seaRetreatMaxDays": 0, "nationCheckCadenceDays": 0, "nationWarStallDays": 0 },
          "timeSlicing": { "strategicSliceMod": 0, "strategicMaxPerDay": 0, "operationalSliceMod": 0, "operationalMaxPerDay": 0 }
        }
        """
        let decoded = try AIConfig.decode(from: Data(badJSON.utf8))
        XCTAssertGreaterThanOrEqual(decoded.antiJitter.hysteresisSwitchRatio, 1.05)
        XCTAssertGreaterThanOrEqual(decoded.antiJitter.fleetDecisionCooldownTicks, 40)
        XCTAssertGreaterThanOrEqual(decoded.portSlots.innerRingSlots, 3)
        XCTAssertGreaterThan(decoded.portSlots.outerRingRadius, decoded.portSlots.innerRingRadius)
        XCTAssertLessThanOrEqual(decoded.talentCurve.noiseAtLowTalent, 0.55)
        XCTAssertLessThan(decoded.talentCurve.coordinationLooseThreshold, decoded.talentCurve.coordinationWaitThreshold)
    }

    private func makeMiniRun(
        nationA: String = "alpha",
        nationB: String = "beta",
        milA: Int = 92,
        milB: Int = 18,
        troopsA: Int = 5000,
        troopsB: Int = 5000,
        doctrineA: MilitaryDoctrines.DoctrineId = .carrierTaskForce,
        doctrineB: MilitaryDoctrines.DoctrineId = .blitzkrieg,
        atWar: Bool = true
    ) -> JS {
        let r = JS.object()
        r.world = JS.object()
        r.world.day = JS(30)
        r.world.nations = .array([
            { let n = JS.object(); n.id = JS(nationA); n.name = JS("甲国"); return n }(),
            { let n = JS.object(); n.id = JS(nationB); n.name = JS("乙国"); return n }()
        ])
        r.world.provinces = .array([
            { let p = JS.object(); p.id = JS("p1"); p.name = JS("甲岛"); p.controller = JS(nationA); p.legalOwner = JS(nationA); return p }(),
            { let p = JS.object(); p.id = JS("p2"); p.name = JS("乙岛"); p.controller = JS(nationB); p.legalOwner = JS(nationB); return p }()
        ])
        r.world.armies = .array([
            { let a = JS.object(); a.id = JS("a1"); a.nationId = JS(nationA); a.provinceId = JS("p1"); a.troops = JS(troopsA); a.status = JS("idle"); return a }(),
            { let a = JS.object(); a.id = JS("a2"); a.nationId = JS(nationB); a.provinceId = JS("p2"); a.troops = JS(troopsB); a.status = JS("idle"); return a }()
        ])
        r.world.statecraft = JS.object()
        if atWar {
            let rel = JS.object(); rel.a = JS(nationA); rel.b = JS(nationB); rel.status = JS("war")
            r.world.statecraft.relations = .array([rel])
        } else {
            r.world.statecraft.relations = .array([])
        }
        r.people = JS.object()
        r.people.nations = JS.object()
        r.kin = JS.object()
        r.kin.persons = JS.object()
        let lnA = JS.object(); lnA.leaderId = JS(1); r.people.nations[nationA] = lnA
        let lnB = JS.object(); lnB.leaderId = JS(2); r.people.nations[nationB] = lnB
        let b1 = JS.object(); b1.military = JS(milA); b1.administrative = JS(70); b1.diplomatic = JS(60); b1.charisma = JS(70)
        let p1 = JS.object(); p1.id = JS(1); p1.name = JS("名将甲"); p1.base = b1; p1.traits = .array([]); r.kin.persons["1"] = p1
        let b2 = JS.object(); b2.military = JS(milB); b2.administrative = JS(30); b2.diplomatic = JS(30); b2.charisma = JS(30)
        let p2 = JS.object(); p2.id = JS(2); p2.name = JS("庸将乙"); p2.base = b2; p2.traits = .array([]); r.kin.persons["2"] = p2

        r.regimes = JS.object()
        r.regimes.enabled = JS(true)
        r.regimes.world = JS.object()
        r.regimes.doctrines = JS.object()
        r.regimes.doctrines[nationA] = JS(doctrineA.rawValue)
        r.regimes.doctrines[nationB] = JS(doctrineB.rawValue)
        r.navy = JS.object(); r.navy.fleets = .array([])
        r.finance = JS.object(); r.finance.nations = JS.object()
        return r
    }

    func testMilitaryTalentCurvesAndNonCheatingDifficultyModulation() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeMiniRun(milA: 94, milB: 16, doctrineA: .carrierTaskForce, doctrineB: .classicalManeuver)
        let high = AIProfile.evaluate(r, nationId: "alpha")
        let low = AIProfile.evaluate(r, nationId: "beta")

        XCTAssertGreaterThan(high.militaryTalent, low.militaryTalent + 30.0)
        XCTAssertLessThan(high.scoringNoise, low.scoringNoise, "高才能效用噪点应明显低于低才能")
        XCTAssertGreaterThan(high.threatEstimationAccuracy, low.threatEstimationAccuracy, "高才能兵力评估应更精准")
        XCTAssertLessThan(high.decisionIntervalMult, low.decisionIntervalMult, "高才能反应速度应更快")
        XCTAssertGreaterThan(high.retreatThreshold, low.retreatThreshold, "高才能应更早止损撤退保全主力")
        XCTAssertGreaterThan(high.coordinationLevel, low.coordinationLevel, "高才能三军协同等级应明显更高")

        // 验证全局非作弊难度（50% vs 150%）通过调节有效才能影响智商而非数值作弊
        r.regimes.world["aiDifficulty"] = JS(50)
        AIProfile.clearCache()
        let easyProf = AIProfile.evaluate(r, nationId: "alpha")
        r.regimes.world["aiDifficulty"] = JS(150)
        AIProfile.clearCache()
        let hardProf = AIProfile.evaluate(r, nationId: "alpha")
        XCTAssertGreaterThan(hardProf.militaryTalent, easyProf.militaryTalent)
        XCTAssertLessThan(hardProf.scoringNoise, easyProf.scoringNoise)
    }

    func testDoctrineTradeOffsAndSmallPowerCaution() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        // 陆权闪击（高进攻权重 + 更高补给消耗权衡代价）vs 固守防御（高防御权重 + 更高进攻门槛代价）
        let r1 = makeMiniRun(milA: 70, milB: 70, doctrineA: .blitzkrieg, doctrineB: .grandBattleplan)
        let blitz = AIProfile.evaluate(r1, nationId: "alpha")
        let def = AIProfile.evaluate(r1, nationId: "beta")
        XCTAssertGreaterThan(blitz.attackWeight, def.attackWeight)
        XCTAssertGreaterThan(blitz.supplyBurnMult, 1.05, "陆权闪击必须伴随更高补给消耗权衡代价")
        XCTAssertGreaterThan(def.defenseWeight, blitz.defenseWeight)
        XCTAssertGreaterThan(def.attackOddsThreshold, blitz.attackOddsThreshold, "固守防御必须伴随更高的主动出击门槛")

        // 国力 × 才能耦合：小国高才面对超级大国时应大幅抬高正面强攻门槛、转向防御/游击
        let r2 = makeMiniRun(milA: 90, milB: 45, troopsA: 2000, troopsB: 20000, doctrineA: .classicalManeuver, doctrineB: .classicalManeuver)
        let smallSmart = AIProfile.evaluate(r2, nationId: "alpha")
        let bigMediocre = AIProfile.evaluate(r2, nationId: "beta")
        XCTAssertLessThan(smallSmart.relativePowerRatio, 0.3)
        XCTAssertGreaterThan(smallSmart.attackOddsThreshold, bigMediocre.attackOddsThreshold + 0.35)
    }

    func testTacticalUtilityArmyHysteresisCoordinationAndStopLoss() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeMiniRun(milA: 95, milB: 15, doctrineA: .carrierTaskForce, doctrineB: .blitzkrieg)
        let smart = AIProfile.evaluate(r, nationId: "alpha")
        let reckless = AIProfile.evaluate(r, nationId: "beta")

        // 1. 迟滞与状态锁保护：锁定期间不乱切换状态
        let locked = TacticalUtilityAI.evaluateArmy(
            context: .init(
                armyId: "a1", troops: 2400, fullTroops: 3000, morale: 80, supplies: 80,
                localFriendlyPower: 2400, localEnemyPower: 1800, targetIsCrossSea: false,
                seaReady: true, homelandInvaded: false, atWar: true,
                currentState: .defend, currentScore: 90.0, lockActive: true, day: 30
            ),
            profile: smart
        )
        XCTAssertEqual(locked.state, .defend)
        XCTAssertFalse(locked.switched)

        // 2. 濒危止损撤退（高才 30% 血量即主动撤退，低才继续死拼）
        let smartRetreat = TacticalUtilityAI.evaluateArmy(
            context: .init(
                armyId: "a1", troops: 850, fullTroops: 3000, morale: 45, supplies: 60,
                localFriendlyPower: 850, localEnemyPower: 2000, targetIsCrossSea: false,
                seaReady: true, homelandInvaded: false, atWar: true,
                currentState: .attack, currentScore: 80.0, lockActive: true, day: 30
            ),
            profile: smart
        )
        XCTAssertEqual(smartRetreat.state, .retreat, "高才能在兵力低于撤退线时应果断止损撤退")

        // 3. 跨海无护航时：高协同国家等待护航，低协同国家容易冒险强渡
        let smartCross = TacticalUtilityAI.evaluateArmy(
            context: .init(
                armyId: "a1", troops: 3000, fullTroops: 3000, morale: 90, supplies: 90,
                localFriendlyPower: 3000, localEnemyPower: 1000, targetIsCrossSea: true,
                seaReady: false, homelandInvaded: false, atWar: true,
                currentState: .idle, currentScore: 0, lockActive: false, day: 30
            ),
            profile: smart
        )
        XCTAssertEqual(smartCross.state, .waitForTransport)

        let recklessCross = TacticalUtilityAI.evaluateArmy(
            context: .init(
                armyId: "a2", troops: 3000, fullTroops: 3000, morale: 90, supplies: 90,
                localFriendlyPower: 3000, localEnemyPower: 1000, targetIsCrossSea: true,
                seaReady: false, homelandInvaded: false, atWar: true,
                currentState: .idle, currentScore: 0, lockActive: false, day: 30
            ),
            profile: reckless
        )
        XCTAssertNotEqual(recklessCross.state, .waitForTransport)
    }

    func testTacticalUtilityNavalRolesAndAirForceEraGating() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeMiniRun(milA: 88, milB: 40, doctrineA: .carrierTaskForce, doctrineB: .airLandBattle)
        let navProf = AIProfile.evaluate(r, nationId: "alpha")

        // 主力战舰（战）优先寻歼敌舰；守卫舰（守）优先护航运输队；残血强制撤退维修
        let capAct = TacticalUtilityAI.evaluateFleet(
            context: .init(
                fleetId: "f1", role: .capital, hullRatio: 0.90, foodRatio: 0.85, atWar: true,
                enemyFleetInZone: true, friendlyConvoyNeedsEscort: true, enemyCoastOrPortAvailable: true,
                currentAction: .outerRingPatrol, currentScore: 25, lockActive: false, day: 30
            ),
            profile: navProf
        )
        XCTAssertEqual(capAct.action, .huntEnemyFleet)

        let escAct = TacticalUtilityAI.evaluateFleet(
            context: .init(
                fleetId: "f2", role: .escort, hullRatio: 0.90, foodRatio: 0.85, atWar: true,
                enemyFleetInZone: true, friendlyConvoyNeedsEscort: true, enemyCoastOrPortAvailable: true,
                currentAction: .outerRingPatrol, currentScore: 25, lockActive: false, day: 30
            ),
            profile: navProf
        )
        XCTAssertEqual(escAct.action, .escortConvoy)

        let refitAct = TacticalUtilityAI.evaluateFleet(
            context: .init(
                fleetId: "f3", role: .capital, hullRatio: 0.22, foodRatio: 0.85, atWar: true,
                enemyFleetInZone: true, friendlyConvoyNeedsEscort: true, enemyCoastOrPortAvailable: true,
                currentAction: .huntEnemyFleet, currentScore: 100, lockActive: true, day: 30
            ),
            profile: navProf
        )
        XCTAssertEqual(refitAct.action, .refit)

        // 空军严格受时代门控：古代/中世纪/火药时代恒返回 standby；二战/现代可触发防空拦截、对海打击与油弹耗尽返航
        let ancientAir = TacticalUtilityAI.evaluateAirBase(
            context: .init(
                baseId: "b1", era: .antiquity, atWar: true, readiness: 1.0, localSuperiority: 0.3,
                enemyAirThreat: true, activeGroundBattle: true, enemyFleetInRange: true,
                jointAmphibiousRequested: true, day: 30
            ),
            profile: navProf
        )
        XCTAssertEqual(ancientAir, .standby, "古代/中世纪/火药时代空军必须严格禁用")

        let ww2NavalStrike = TacticalUtilityAI.evaluateAirBase(
            context: .init(
                baseId: "b2", era: .ww2, atWar: true, readiness: 0.90, localSuperiority: 0.72,
                enemyAirThreat: false, activeGroundBattle: false, enemyFleetInRange: true,
                jointAmphibiousRequested: true, day: 30
            ),
            profile: navProf
        )
        XCTAssertEqual(ww2NavalStrike, .navalStrike, "制空安全且两栖需要时应优先对海打击敌舰")

        let ww2RTB = TacticalUtilityAI.evaluateAirBase(
            context: .init(
                baseId: "b2", era: .ww2, atWar: true, readiness: 0.15, localSuperiority: 0.72,
                enemyAirThreat: true, activeGroundBattle: true, enemyFleetInRange: true,
                jointAmphibiousRequested: true, day: 30
            ),
            profile: navProf
        )
        XCTAssertEqual(ww2RTB, .rtb, "油弹/完好率跌破阈值时必须强制返航补给")
    }

    func testWorldRulesAlliedDirectiveAndDeterministicNoise() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        XCTAssertTrue(Regimes.ruleKeys.contains("aiDifficulty"))
        XCTAssertTrue(Regimes.ruleKeys.contains("aiAggression"))
        XCTAssertEqual(Regimes.ruleRanges["aiDifficulty"], 50...200)
        XCTAssertEqual(Regimes.ruleRanges["aiAggression"], 50...200)

        let r = makeMiniRun()
        AIProfile.setAlliedDirective(r, nationId: "alpha", directive: .assistAttack(provinceId: "p2"))
        XCTAssertEqual(AIProfile.alliedDirective(r, nationId: "alpha"), .assistAttack(provinceId: "p2"))
        AIProfile.setAlliedDirective(r, nationId: "alpha", directive: .defendHomeland)
        XCTAssertEqual(AIProfile.alliedDirective(r, nationId: "alpha"), .defendHomeland)
        AIProfile.setAlliedDirective(r, nationId: "alpha", directive: .free)
        XCTAssertEqual(AIProfile.alliedDirective(r, nationId: "alpha"), .free)

        // 确定性噪声可复现性校验
        let n1 = AIProfile.deterministicUnitNoise(seedKey: "army_42|atk", day: 120, amplitude: 0.25)
        let n2 = AIProfile.deterministicUnitNoise(seedKey: "army_42|atk", day: 120, amplitude: 0.25)
        XCTAssertEqual(n1, n2)
        XCTAssertLessThanOrEqual(abs(n1), 0.25)

        // 兵种均衡防畸形膨胀校验：纯陆军国家建造海军应得到鼓励（>= 1.0），继续堆陆军应受压抑（< 1.0）
        let landMul = AIProfile.branchBuildMultiplier(r, nationId: "alpha", branch: .land)
        let navyMul = AIProfile.branchBuildMultiplier(r, nationId: "alpha", branch: .navy)
        XCTAssertLessThan(landMul, 1.0)
        XCTAssertGreaterThanOrEqual(navyMul, 1.0)
    }
}
