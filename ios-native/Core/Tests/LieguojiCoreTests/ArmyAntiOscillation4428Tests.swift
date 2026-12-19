import XCTest
import Foundation
@testable import LieguojiCore

/// v44.2.8 军队策略反徘徊与确定性回归套件：
/// 1. 验证进退滞回休整门禁（Schmitt Trigger）覆盖敌境撤退线且在休整中提高出征线，根治边界鬼畜进退；
/// 2. 验证突出部/陷阱退避记忆在抵达停步后依然阻止常规军令次日原路派回，且到期/紧急令自动放行；
/// 3. 验证多国 60 日战局下军队策略 100% 确定性且无失控连续往返乒乓。
final class ArmyAntiOscillation4428Tests: XCTestCase {

    private func cleanup() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        ArmyOrders.clearWarPlanCache()
    }

    func testRestHysteresisCoversRetreatFloorAndPreventsBorderPingPong() {
        // 常规触发线覆盖敌境高才撤退线（morale < 33.25 或 troopRatio <= 0.35）
        XCTAssertNotNil(WarCouncil.restReasonWithHysteresis(
            morale: 31.0, supplies: 90.0, troopRatio: 0.80,
            retreatMorale: 33.25, retreatTroopFloor: 0.35, wasResting: false
        ))
        XCTAssertNotNil(WarCouncil.restReasonWithHysteresis(
            morale: 85.0, supplies: 90.0, troopRatio: 0.30,
            retreatMorale: 33.25, retreatTroopFloor: 0.35, wasResting: false
        ))

        // 正在休整中必须恢复到明显高于撤退线的出征门槛才放行（滞回防抽搐）
        XCTAssertNotNil(WarCouncil.restReasonWithHysteresis(
            morale: 42.0, supplies: 90.0, troopRatio: 0.70,
            retreatMorale: 33.25, retreatTroopFloor: 0.35, wasResting: true
        ))
        XCTAssertNotNil(WarCouncil.restReasonWithHysteresis(
            morale: 85.0, supplies: 38.0, troopRatio: 0.70,
            retreatMorale: 33.25, retreatTroopFloor: 0.35, wasResting: true
        ))
        XCTAssertNotNil(WarCouncil.restReasonWithHysteresis(
            morale: 85.0, supplies: 90.0, troopRatio: 0.45,
            retreatMorale: 33.25, retreatTroopFloor: 0.35, wasResting: true
        ))

        // 达到恢复出征线后正常放行
        XCTAssertNil(WarCouncil.restReasonWithHysteresis(
            morale: 60.0, supplies: 60.0, troopRatio: 0.60,
            retreatMorale: 33.25, retreatTroopFloor: 0.35, wasResting: true
        ))
    }

    func testProvinceAvoidanceBlocksImmediateReturnAfterSalientRetreat() {
        defer { cleanup() }
        UnitKinds.enabled = true
        let r = JS.object()
        let reg = JS.object()
        reg.enabled = JS.bool(true)
        r.regimes = reg

        let pos = JS.object()
        let recs = JS.object()
        let aRec = JS.object()
        aRec.status = JS.str("arrived")
        recs["a1"] = aRec
        pos.records = recs
        r.armyPositions = pos

        let world = JS.object()
        let a1 = JS.object()
        a1.id = JS.str("a1")
        a1.troops = JS.int(4000)
        a1.status = JS.str("idle")
        world.armies = .array([a1])
        world.day = JS.int(10)
        r.world = world

        UnifiedMilitaryDirector.recordProvinceAvoidance(r, armyId: "a1", provinceIdx: 9, days: 8, day: 10)
        XCTAssertTrue(UnifiedMilitaryDirector.isProvinceAvoided(r, armyId: "a1", provinceIdx: 9, day: 11))

        // 即使抵达邻州已停步，冷却期内也不得把刚撤出的部队次日原路派回突出部 9
        XCTAssertFalse(UnifiedMilitaryDirector.shouldAcceptOrder(
            r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 9,
            authority: .tactical, score: 60, soa: nil, day: 11
        ))
        // 改派其他州或紧急军令照常放行
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(
            r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 10,
            authority: .tactical, score: 50, soa: nil, day: 11
        ))
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(
            r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 9,
            authority: .emergency, score: 90, soa: nil, day: 11
        ))
        // 冷却期满后恢复正常并被周期清理
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(
            r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 9,
            authority: .tactical, score: 50, soa: nil, day: 19
        ))
        UnifiedMilitaryDirector.pruneExpiredLocks(r, day: 19)
        XCTAssertTrue(r.regimes.avoidProv["a1"].isNull)
    }

    func testMultiNation60DayWarAntiOscillationAndDeterminism() throws {
        defer { cleanup() }
        let inputs = try NativeCreationTests.inputs()
        func runWar() throws -> (day: Int, owners: [String], troops: Int, live: Int, loopUnits: Int) {
            var opt = NativeCreation.Options(seed: "v4428-anti-osc-war", template: "continents", count: 10, cityCount: 110)
            opt.organicBorders = true
            opt.realisticGeography = true
            let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "w-4428", runId: "r-4428", deferStaticsEncoding: true)
            let engine = try NativeEngine(created: built)
            engine.enableAppRules()
            let r = engine.run
            if r.world.nations.length >= 4 {
                _ = engine.politics(declare: true, 0, 1)
                _ = engine.politics(declare: true, 2, 3)
            }
            var targetHistory = [String: [String]]()
            var loopedUnits = Set<String>()
            for _ in 0..<60 {
                engine.advance(days: 1)
                let auto = r.armyAutonomy.armies
                for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
                    let aid = a.fieldString("id")
                    guard let tid = auto[aid].optFieldString("targetId"), !tid.isEmpty else { continue }
                    var seq = targetHistory[aid] ?? []
                    if seq.last != tid {
                        seq.append(tid)
                        if seq.count > 12 { seq.removeFirst(seq.count - 12) }
                        targetHistory[aid] = seq
                        let mapped = seq.map { $0.hashValue }
                        if MarchProgress.repeated(mapped) {
                            loopedUnits.insert(aid)
                        }
                    }
                }
            }
            let owners = r.world.provinces.asArray.map { $0.fieldString("controller") }
            var troops = 0, live = 0
            for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
                troops += Int(a.fieldNumber("troops").rounded())
                live += 1
            }
            return (r.world.day.asInt, owners, troops, live, loopedUnits.count)
        }

        let first = try runWar()
        cleanup()
        let second = try runWar()

        XCTAssertEqual(first.day, second.day)
        XCTAssertEqual(first.owners, second.owners)
        XCTAssertEqual(first.troops, second.troops)
        XCTAssertEqual(first.live, second.live)
        XCTAssertGreaterThan(first.live, 0)
        // 60 日多国战局中连续三轮目标乒乓徘徊的部队数应严控在极低水位
        XCTAssertLessThanOrEqual(first.loopUnits, max(2, first.live / 12))
    }
}
