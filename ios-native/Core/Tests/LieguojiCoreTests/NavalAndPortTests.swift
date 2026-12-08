import XCTest
@testable import LieguojiCore

final class NavalAndPortTests: XCTestCase {

    func testOccupiedPortRetainsMarineGarrisonWithSlowDecayInAppMode() {
        let prev = UnitKinds.enabled
        defer { UnitKinds.enabled = prev }

        // App 模式：夺港后初始控制度 38，舰队离开 10 秒仅衰减 1.8（不再 5 秒清空）
        UnitKinds.enabled = true
        let pApp = JS.object()
        pApp.landOwnerId = JS("roc"); pApp.occupierId = JS("roc"); pApp.value = JS(5)
        let captured = Naval.portAttack(pApp, "japan", 1.0, 2.0) { $0 == "roc" }
        XCTAssertTrue(captured)
        XCTAssertEqual(pApp.occupierId.asString, "japan")
        XCTAssertEqual(pApp.value.asNumber, 38, accuracy: 0.01)

        Naval.portRecovery(pApp, "roc", false, false, 10.0, ownerPresent: false)
        XCTAssertEqual(pApp.occupierId.asString, "japan", "舰队暂离后占领港应保留守备控制")
        XCTAssertGreaterThan(pApp.value.asNumber, 35.0)

        // 敌主舰队返港强夺时加速衰减（1.8/s）
        Naval.portRecovery(pApp, "roc", false, false, 10.0, ownerPresent: true)
        XCTAssertLessThan(pApp.value.asNumber, 20.0)

        // 经典 Golden 模式保持原 10 控制度与 2/s 衰减
        UnitKinds.enabled = false
        let pClassic = JS.object()
        pClassic.landOwnerId = JS("a"); pClassic.occupierId = JS("a"); pClassic.value = JS(5)
        XCTAssertTrue(Naval.portAttack(pClassic, "b", 1.0, 2.0) { $0 == "a" })
        XCTAssertEqual(pClassic.value.asNumber, 10, accuracy: 0.01)
        Naval.portRecovery(pClassic, "a", false, false, 6.0)
        XCTAssertEqual(pClassic.occupierId.asString, "a")
    }

    func testMultiOperationEscortQueueSupportsFiveConcurrentAxesAndPrunesStale() {
        let r = JS.object()
        r.world = JS.object(); r.world.day = JS(10)
        r.regimes = JS.object(); r.regimes.enabled = JS(true)

        // 兼容旧存档单对象自动迁移
        let legacy = JS.object()
        legacy.embarkProvId = JS("nagasaki"); legacy.targetProvId = JS("shanghai"); legacy.seaComp = JS(0); legacy.day = JS(9)
        r.regimes.navalEscortRequests = JS.object()
        r.regimes.navalEscortRequests["japan"] = legacy

        for (idx, tgt) in ["guangzhou", "hongkong", "qingdao", "xiamen", "fuzhou", "ningbo"].enumerated() {
            Naval.enqueueEscortRequest(r, nation: "japan", embarkProvId: "sasebo", targetProvId: tgt, seaComp: 0, priority: idx >= 4 ? 4 : 2)
        }
        let active = Naval.activeEscortRequests(r, nation: "japan", seaComp: 0)
        XCTAssertEqual(active.count, Naval.maxEscortRequestsPerNation, "护航队列应支持最多 5 路并发请求")
        let topTarget = active.first?.targetProvId.optionalString
        XCTAssertTrue(topTarget == "fuzhou" || topTarget == "ningbo", "高优先级护航请求应排在队首")

        // 推进 25 天后过期请求自动清空
        r.world.day = JS(40)
        XCTAssertTrue(Naval.activeEscortRequests(r, nation: "japan", seaComp: 0).isEmpty)
    }

    func testPortEconomicStrangulationSlashesTariffAndCoastalOutput() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = JS.object()
        r.regimes = JS.object(); r.regimes.enabled = JS(true); r.regimes.blockadedPorts = JS.object()
        r.portControl = JS.object(); r.portControl.ports = JS.object()
        let p1 = JS.object(); p1.landOwnerId = JS("roc"); p1.occupierId = JS("japan")
        let p2 = JS.object(); p2.landOwnerId = JS("roc"); p2.occupierId = JS("roc")
        r.portControl.ports["shanghai"] = p1
        r.portControl.ports["guangzhou"] = p2
        r.regimes.blockadedPorts["guangzhou"] = JS(true)

        let impact = MaritimeWarfare.portEconomicImpact(r, nation: "roc")
        XCTAssertEqual(impact.totalPorts, 2)
        XCTAssertEqual(impact.blockadedOrOccupied, 2)
        XCTAssertEqual(impact.occupiedByEnemy, 1)
        XCTAssertEqual(impact.tariffMultiplier, 0.20, accuracy: 1e-6, "全港封锁/敌占应削减 80% 海贸关税")
        XCTAssertGreaterThanOrEqual(impact.incomePenalty, 0.35)
        XCTAssertGreaterThan(impact.destinyDrain, 0.30)
    }

    func testHistoricalNavalBonusClampLiftedAndStrategicPortScoring() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = JS.object()
        r.regimes = JS.object(); r.regimes.enabled = JS(true)
        r.regimes.historicalFleets = JS.object()
        let ijn = JS.object(); ijn.navalPowerBonus = JS(1.30)
        let weak = JS.object(); weak.navalPowerBonus = JS(-0.40)
        r.regimes.historicalFleets["japan"] = ijn
        r.regimes.historicalFleets["minor"] = weak
        XCTAssertEqual(Naval.historicalNavalBonus(r, nation: "japan"), 1.30, accuracy: 1e-6)
        XCTAssertEqual(Naval.historicalNavalBonus(r, nation: "minor"), -0.40, accuracy: 1e-6)

        let sh = TheaterCommandAI.scoreAmphibiousPortTarget(name: "上海", enemyTroops: 12_000, defenseLevel: 2, isCapital: false, portAlreadyHeldByAttacker: true)
        let rural = TheaterCommandAI.scoreAmphibiousPortTarget(name: "荒滩村", enemyTroops: 12_000, defenseLevel: 2, isCapital: false, portAlreadyHeldByAttacker: false)
        XCTAssertGreaterThan(sh, rural + 100.0)
    }
}
