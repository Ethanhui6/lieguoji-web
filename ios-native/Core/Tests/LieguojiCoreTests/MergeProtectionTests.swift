import Foundation
import XCTest
@testable import LieguojiCore

final class MergeProtectionTests: XCTestCase {
    func testPendingMergeChecksBothSidesAndRespectsPlayerOrder() throws {
        let old = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = old }
        let r = try JS.parse(Data(#"""
        {"world":{"day":4,"provinces":[],"armies":[
        {"id":"d","nationId":"n","name":"河右营","status":"moving","troops":300},
        {"id":"a","nationId":"n","name":"天水军","status":"idle","troops":800}]},
        "regimes":{"enabled":true,"world":{},"mergingInto":{}},
        "voyages":{"manualArmies":[]},"units":{},"reorganization":{"active":{}}}
        """#.utf8))
        let donor = r.world.armies[0], anchor = r.world.armies[1]
        func blocked(file: StaticString = #filePath, line: UInt = #line) {
            r.regimes.mergingInto["d"] = JS("a")
            XCTAssertEqual(MotionSmoothingV178.advancePendingMerges(r), 0, file: file, line: line)
            XCTAssertTrue(r.regimes.mergingInto["d"].isNull, file: file, line: line)
            XCTAssertEqual(donor.troops.asInt, 300, file: file, line: line)
            XCTAssertEqual(anchor.troops.asInt, 800, file: file, line: line)
        }
        r.voyages.manualArmies = .array([JS("d")]); blocked()
        r.voyages.manualArmies = .array([JS("a")]); blocked()
        r.voyages.manualArmies = .array()
        donor.namedFormation = JS(true); blocked()
        donor.delete("namedFormation")
        anchor.watchedByPlayer = JS(true); blocked()
        anchor.delete("watchedByPlayer")
        r.regimes.world.autoConsolidate = JS(0); blocked()
        // 玩家主动下达的汇合允许执行，且不被世界自动整编开关误伤。
        r.regimes.mergingInto["d"] = JS("a")
        r.regimes.requestedMerges = .object()
        r.regimes.requestedMerges["d"] = JS("a")
        donor.watchedByPlayer = JS(true)
        XCTAssertEqual(MotionSmoothingV178.advancePendingMerges(r), 1)
        XCTAssertEqual(anchor.troops.asInt, 1100)
        XCTAssertEqual(donor.troops.asInt, 0)
        XCTAssertTrue(r.regimes.requestedMerges["d"].isNull)
        XCTAssertEqual(r.regimes.armyRemovals[0].targetId.optionalString, "a")
        XCTAssertEqual(r.regimes.armyRemovals[0].targetName.optionalString, "天水军")
    }

    func testWatchCommandPersistsAndDoesNotTakeManualControl() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = dir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
                                      nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
                                      cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json")))
        defer {
            Session.uninstall()
            UnitKinds.enabled = false
            DeclarationEngine.temper = nil
            DeclarationEngine.pact = nil
            DeclarationEngine.stance = nil
            ArmyAutonomy.temper = nil
        }
        let engine = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let original = try XCTUnwrap(engine.gameState(includeLabels: false).armies.first { $0.troops > 0 })
        let service = EngineService()
        _ = service.adopt(engine)
        let id = original.id
        XCTAssertNil(original.watched)
        let result = service.handle("watchArmy", ["armyId": id, "manual": true])
        XCTAssertTrue(result.ok)
        let current = try XCTUnwrap(engine.gameState(includeLabels: false).armies.first { $0.id == id })
        XCTAssertEqual(current.watched, true)
        XCTAssertEqual(current.manual, original.manual)
        XCTAssertFalse(engine.watchUnit("invalid", fleet: true, enabled: true).ok)
        XCTAssertTrue(engine.renameArmy(id, name: "河右营").ok)
        let saved = engine.save()
        let loaded = try NativeEngine(world: saved)
        loaded.enableAppRules()
        let restored = try XCTUnwrap(loaded.run.world.armies.asArray.first { $0.id.asString == id })
        XCTAssertTrue(restored.fieldBool("watchedByPlayer"))
        XCTAssertTrue(loaded.watchUnit(id, fleet: false, enabled: false).ok)
        XCTAssertFalse(restored.fieldBool("watchedByPlayer"))
        XCTAssertTrue(MotionSmoothingV178.protectedFormation(restored, manual: []))
    }

    func testBinaryWatchAndRemovalTailAreOptionalAndBounded() throws {
        var a = GameState.Army(id: "a", name: "任城军", nation: 0, troops: 900, unit: "Infantry",
                               status: "idle", travel: "arrived", province: 0, supplies: 99, morale: 85,
                               x: 2, y: 2, manual: false, destination: nil, mission: nil)
        var f = GameState.Fleet(id: "f", name: "江东舰队", nation: 0, ships: 4, crew: 1200, food: 90, hull: 1,
                                status: "sailing", travel: "moving", x: 8, y: 10, decision: "", reason: "",
                                port: 0, manual: false, patrol: true)
        var state = GameState(day: 18, date: GameState.Date(year: 180, month: 1, day: 19),
                              owners: [], labels: nil, nations: [], armies: [a], fleets: [f], wars: [], sieges: [], events: [])
        let baseline = state
        let old = try XCTUnwrap(BinaryStateWire.decode(BinaryStateWire.encode(state)))
        XCTAssertNil(old.armies.first?.watched)
        XCTAssertNil(old.removedArmies)
        a.watched = true
        f.watched = true
        state.armies = [a]
        state.fleets = [f]
        state.removedArmies = (0..<60).map {
            GameState.ArmyRemoval(id: "fleet-\($0)", name: "东港", nation: 0, unit: "Fleet", province: -1,
                                  day: 18, reason: "merged", targetName: f.name, targetId: f.id)
        }
        let bytes = BinaryStateWire.encode(state)
        let next = try XCTUnwrap(BinaryStateWire.decode(bytes))
        XCTAssertEqual(next.armies.first?.watched, true)
        XCTAssertEqual(next.fleets?.first?.watched, true)
        XCTAssertEqual(next.removedArmies?.count, 36)
        XCTAssertEqual(next.removedArmies?.last?.targetId, f.id)
        XCTAssertNil(BinaryStateWire.decode(Data(bytes.dropLast())))
        state.fleetDeltaMode = true
        state.removedFleetIds = ["fleet-49"]
        let delta = try XCTUnwrap(BinaryStateWire.decode(BinaryStateWire.encode(state)))
        XCTAssertEqual(delta.removedArmies?.map(\.id), ["fleet-49"])
        let patch = try XCTUnwrap(BinaryStateWire.encodeLGB4Delta(previous: baseline, current: state))
        let merged = try XCTUnwrap(BinaryStateWire.decodeLGB4Delta(base: baseline, delta: patch))
        XCTAssertEqual(merged.removedArmies, state.removedArmies)
        XCTAssertEqual(merged.fleets?.first?.watched, true)
    }
}
