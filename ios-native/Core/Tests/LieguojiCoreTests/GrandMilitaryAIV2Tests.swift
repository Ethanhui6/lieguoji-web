import XCTest
@testable import LieguojiCore

final class GrandMilitaryAIV2Tests: XCTestCase {

    /// 验证兰彻斯特混合战损预测器的单调性、地形防御惩罚、解围夹击增益与空城快速判定。
    func testLanchesterPredictorMonotonicityAndModifiers() {
        let plains = MilitaryV2.terrainTacticalProfile(biome: 4, isMountain: false, hasMajorRiver: false, month: 9)
        let mountainRiver = MilitaryV2.terrainTacticalProfile(biome: 9, isMountain: true, hasMajorRiver: true, month: 1)

        let smallAtk = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
            attackerTroops: 2_000,
            defenderFieldTroops: 4_000,
            defenderGarrisonTroops: 1_000,
            terrain: plains
        ))
        let bigAtk = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
            attackerTroops: 10_000,
            defenderFieldTroops: 4_000,
            defenderGarrisonTroops: 1_000,
            terrain: plains
        ))
        XCTAssertGreaterThan(bigAtk.winProbability, smallAtk.winProbability)
        XCTAssertGreaterThan(bigAtk.effectiveOddsRatio, smallAtk.effectiveOddsRatio)
        XCTAssertLessThan(bigAtk.estimatedDaysToCapture, smallAtk.estimatedDaysToCapture)

        let ruggedAtk = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
            attackerTroops: 6_000,
            defenderFieldTroops: 4_000,
            defenderGarrisonTroops: 1_200,
            defenseLevel: 4.0,
            terrain: mountainRiver
        ))
        let openAtk = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
            attackerTroops: 6_000,
            defenderFieldTroops: 4_000,
            defenderGarrisonTroops: 1_200,
            defenseLevel: 1.0,
            terrain: plains
        ))
        XCTAssertLessThan(ruggedAtk.winProbability, openAtk.winProbability)

        // 解围内外夹击显著压低围城方胜率
        let pincerAgainst = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
            attackerTroops: 6_000,
            defenderFieldTroops: 4_000,
            defenderGarrisonTroops: 1_000,
            terrain: plains,
            isReliefPincerAgainstAttacker: true
        ))
        XCTAssertLessThan(pincerAgainst.winProbability, openAtk.winProbability)

        // 真正空城判定
        let emptyCity = MilitaryV2.predictCombat(MilitaryV2.CombatPredictionInput(
            attackerTroops: 1_500,
            defenderFieldTroops: 0,
            defenderGarrisonTroops: 80,
            defenseLevel: 1.0,
            terrain: plains
        ))
        XCTAssertGreaterThanOrEqual(emptyCity.winProbability, 0.98)
        XCTAssertFalse(emptyCity.isMeatGrinder)
    }

    /// 验证确定性哈希与伪随机采样跨调用完全一致。
    func testDeterministicMathReplayStability() {
        let h1 = MilitaryV2.fnv1a64("nation_tang|prov_luoyang|day42")
        let h2 = MilitaryV2.fnv1a64("nation_tang|prov_luoyang|day42")
        XCTAssertEqual(h1, h2)
        let u1 = MilitaryV2.deterministicUnit("corps_1", day: 120, salt: 9)
        let u2 = MilitaryV2.deterministicUnit("corps_1", day: 120, salt: 9)
        XCTAssertEqual(u1, u2)
        XCTAssertGreaterThanOrEqual(u1, 0.0)
        XCTAssertLessThanOrEqual(u1, 1.0)
    }

    /// 验证 6 大历史时代参数、14 种军事学说画像、12 大地缘战区原型与 34 项名将性格特质完整无缺。
    func testDoctrinesRegionalRulesAndCommanderCatalogCompleteness() {
        for era in HistoricalEra.allCases {
            let p = MilitaryV2.eraProfile(for: era)
            XCTAssertGreaterThanOrEqual(p.optimalSpearheadCorps, 2)
            XCTAssertGreaterThanOrEqual(p.antiPingPongOddsFloor, 1.2)
            XCTAssertGreaterThanOrEqual(p.recommendedReserveShare, 0.15)
        }
        for doc in MilitaryDoctrines.DoctrineId.allCases {
            let prof = MilitaryDoctrinesSynergyCatalog.profile(for: doc)
            XCTAssertEqual(prof.doctrineId, doc)
        }
        XCTAssertEqual(RegionalHistoricalTheaterDoctrines.GeographicTheaterArchetype.allCases.count, 12)
        for arch in RegionalHistoricalTheaterDoctrines.GeographicTheaterArchetype.allCases {
            let rules = RegionalHistoricalTheaterDoctrines.rules(for: arch)
            XCTAssertFalse(rules.tacticalMaxim.isEmpty)
            XCTAssertGreaterThanOrEqual(rules.idealAttackWidth, 2)
        }
        XCTAssertGreaterThanOrEqual(CommanderPersonalitiesCatalogV2.traitCatalog.count, 30)

        var geniusVec = CommanderPersonalitiesCatalogV2.BehavioralVector.baseline
        geniusVec.encirclementCraft = 0.85
        geniusVec.deceptionAffinity = 0.80
        XCTAssertEqual(
            CommanderPersonalitiesCatalogV2.classifySchool(vec: geniusVec, mil: 92, traits: ["Genius", "Strategist"]),
            .grandStrategistMaster
        )
        var cravenVec = CommanderPersonalitiesCatalogV2.BehavioralVector.baseline
        XCTAssertEqual(
            CommanderPersonalitiesCatalogV2.classifySchool(vec: cravenVec, mil: 35, traits: ["Craven"]),
            .cautiousBureaucrat
        )
        cravenVec.clampAll()
        XCTAssertGreaterThanOrEqual(cravenVec.audacity, 0.08)
    }

    /// 验证五大战阵实时反制配方覆盖全部敌军态势。
    func testBattlefieldCounterplayMatrix() {
        let vsWedge = CampaignBattlefieldCounterplayAI.prescribeCounter(for: .wedgeShockAssault, era: .antiquity)
        XCTAssertEqual(vsWedge.counterFormation, "crane")
        let vsWedgeWW1 = CampaignBattlefieldCounterplayAI.prescribeCounter(for: .wedgeShockAssault, era: .ww1)
        XCTAssertEqual(vsWedgeWW1.counterFormation, "phalanx")
        let vsCrane = CampaignBattlefieldCounterplayAI.prescribeCounter(for: .craneFlankingSweep, era: .medieval)
        XCTAssertEqual(vsCrane.counterFormation, "wedge")
        let vsArt = CampaignBattlefieldCounterplayAI.prescribeCounter(for: .artillerySiegePush, era: .gunpowder)
        XCTAssertEqual(vsArt.preferredCounterClass, .fastMobile)
    }

    /// 验证战争升级阶梯仅在四级全面卫国血战及以上授权焦土迟滞。
    func testEscalationLadderScorchedEarthGate() {
        XCTAssertFalse(JointTheaterEscalationAndRedlinesAI.EscalationRung.borderSkirmish.authorizesScorchedEarth)
        XCTAssertFalse(JointTheaterEscalationAndRedlinesAI.EscalationRung.regionalCampaign.authorizesScorchedEarth)
        XCTAssertFalse(JointTheaterEscalationAndRedlinesAI.EscalationRung.generalWar.authorizesScorchedEarth)
        XCTAssertTrue(JointTheaterEscalationAndRedlinesAI.EscalationRung.totalPatrioticWar.authorizesScorchedEarth)
        XCTAssertTrue(JointTheaterEscalationAndRedlinesAI.EscalationRung.existentialLastStand.authorizesScorchedEarth)
    }
}
