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


    func testTransferChecksBoundOrdersAndPreservesWeightedTotals() throws {
        let old = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = old }
        let r = try JS.parse(Data(#"""
        {"world":{"day":15,"provinces":[],"armies":[
         {"id":"d","name":"北营","nationId":"n","status":"idle","troops":301,"supplies":21.25,"morale":87},
         {"id":"a","name":"东军","nationId":"n","status":"idle","troops":500,"supplies":70,"morale":25}]},
         "regimes":{"enabled":true,"world":{"autoConsolidate":100},"armyXP":{"d":55,"a":10},
         "mergingInto":{},"requestedMerges":{},"manualOrders":{},"armyCommanders":{},"passages":{}},
         "voyages":{"manualArmies":[]},"navy":{"fleets":[]},"units":{},"reorganization":{"active":{}}}
        """#.utf8))
        let donor = r.world.armies[0], anchor = r.world.armies[1]
        func attempt(requested: Bool = false) -> Int {
            r.regimes.mergingInto["d"] = JS("a")
            if requested { r.regimes.requestedMerges["d"] = JS("a") }
            return MotionSmoothingV178.advancePendingMerges(r)
        }
        for id in ["d", "a"] {
            r.regimes.manualOrders[id] = .object()
            XCTAssertEqual(attempt(), 0)
            r.regimes.manualOrders.delete(id)
            r.regimes.passages[id] = .object()
            XCTAssertEqual(attempt(requested: true), 0)
            r.regimes.passages.delete(id)
            let ship = JS.object()
            ship.passageArmyId = JS(id)
            r.navy.fleets = .array([ship])
            XCTAssertEqual(attempt(requested: true), 0)
            r.navy.fleets = .array()
            r.voyages.missions = .object()
            r.voyages.missions["trip"] = .object()
            r.voyages.missions["trip"].armyId = JS(id)
            XCTAssertEqual(attempt(), 0)
            r.voyages.missions.delete("trip")
            r.transports = .object()
            let cargo = JS.object()
            cargo.army = .object()
            cargo.army.id = JS(id)
            r.transports.cargo = .array([cargo])
            XCTAssertEqual(attempt(), 0)
            r.transports.cargo = .array()
            r.forceContacts = .object()
            let pair = JS.object()
            pair.a = JS(Daily.key("army", id))
            pair.b = JS(Daily.key("army", "enemy"))
            r.forceContacts.pairs = .array([pair])
            XCTAssertEqual(attempt(), 0)
            r.forceContacts.pairs = .array()
        }
        let officer = JS.object()
        officer.name = JS("林")
        r.regimes.armyCommanders["d"] = officer
        XCTAssertEqual(attempt(), 0)
        r.regimes.armyCommanders.delete("d")
        r.armyPositions = .object()
        XCTAssertFalse(MotionSmoothingV178.canMergePhysically(r, donorId: "d", anchorId: "a"))
        r.delete("armyPositions")
        XCTAssertFalse(MotionSmoothingV178.executePhysicalMerge(r, donor: donor, anchor: anchor, maxCorpsTroops: 800))
        XCTAssertEqual(donor.troops.asInt, 301)
        XCTAssertEqual(attempt(), 1)
        XCTAssertEqual(attempt(), 0)
        XCTAssertEqual(anchor.troops.asInt, 801)
        XCTAssertEqual(anchor.supplies.asNumber * 801, 41396.25, accuracy: 0.00001)
        XCTAssertEqual(anchor.morale.asNumber * 801, 38687, accuracy: 0.00001)
        XCTAssertEqual(r.regimes.armyXP["a"].asNumber * 801, 21555, accuracy: 0.00001)
        XCTAssertTrue(r.regimes.armyXP["d"].isNull)
        XCTAssertEqual(r.regimes.mergeHistory.length, 1)
        XCTAssertEqual(r.regimes.mergeHistory[0].strength.asInt, 301)
        XCTAssertEqual(r.regimes.mergeHistory[0].targetId.optionalString, "a")
    }

    func testTransferArchiveKeepsRecentReportChainAndTerminalExit() throws {
        let old = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = old }
        let r = try JS.parse(Data(#"""
        {"world":{"day":7},"regimes":{"enabled":true,"campaigns":{"list":[{"armies":["a"]}]}},"units":{}}
        """#.utf8))
        let u = JS.object()
        u.nationId = JS("n")
        u.name = JS("旧名")
        u.troops = JS(501)
        func write(_ id: String, _ target: String?) {
            u.id = JS(id)
            Daily.recordArmyRemoval(r, army: u, reason: target == nil ? "combat" : "merged", targetId: target)
        }
        write("a", "b"); write("b", "c"); write("c", nil)
        u.name = JS("改名")
        u.watchedByPlayer = JS(true)
        write("watch", "end")
        u.delete("watchedByPlayer")
        for i in 1...210 {
            r.world.day = JS(10 + i)
            write("new\(i)", "other")
        }
        let rows = r.regimes.mergeHistory.asArray
        XCTAssertEqual(rows.count, Daily.transferLimit)
        XCTAssertEqual(rows.prefix(4).map(\.id.asString), ["a","b","c","watch"])
        XCTAssertEqual(rows.first?.name.optionalString, "旧名")
        XCTAssertEqual(rows[2].reason.optionalString, "combat")
        XCTAssertEqual(rows.last?.id.optionalString, "new210")
        XCTAssertGreaterThan(r.regimes.mergeArchiveThroughDay.asInt, 0)
        XCTAssertLessThanOrEqual(r.regimes.armyRemovals.length, 48)
    }

    func testFleetCompositionAndRationsAreConservedAcrossTransferAndReload() throws {
        defer {
            Session.uninstall()
            UnitKinds.enabled = false
            DeclarationEngine.temper = nil
            DeclarationEngine.pact = nil
            DeclarationEngine.stance = nil
            ArmyAutonomy.temper = nil
            Naval.sea = nil
            Naval.cellsCache = nil
        }
        let inputs = try NativeCreationTests.inputs()
        let atlas = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))
        var options = NativeCreation.Options(seed: "audit372-jiawu_1894", template: "continents",
            count: sc.nations.count, cityCount: sc.provinceCount, relations: "historical",
            naming: "historical-names", cultures: [])
        options.historicalScenario = sc
        options.historicalRoute = "historical"
        let engine = try NativeEngine(created: NativeCreation.generate(options, inputs: inputs,
            worldId: "audit-jiawu_1894", runId: "run-jiawu_1894"))
        engine.enableAppRules()
        let r = engine.run
        let port = try XCTUnwrap(Naval.sea?.ports.first {
            r.portControl.ports[$0.provinceId].landOwnerId.optionalString == "n-1"
        })
        if r.regimes.world.isNull { r.regimes.world = .object() }
        r.regimes.world.autoConsolidate = JS(100)
        for unit in Naval.fleets(r) { unit.watchedByPlayer = JS(true) }
        let a = try XCTUnwrap(SeaDominion.launchNewFleet(r, nation: "n-1", port: port, heavy: 1, light: 1, gunboats: 1))
        let b = try XCTUnwrap(SeaDominion.launchNewFleet(r, nation: "n-1", port: port, heavy: 0, light: 0, gunboats: 2))
        let id = a.id.asString, source = b.id.asString
        let meta = r.regimes.fleetMeta[id]
        meta.xp = JS(30.5)
        r.regimes.fleetMeta[source].xp = JS(10.5)
        r.maritime.hulls[id] = JS(210.5)
        r.maritime.hulls[source] = JS(90.25)
        meta.mission = JS("escort")
        XCTAssertEqual(Naval.consolidateFleets(r), 0)
        meta.mission = JS("patrol")
        b.passageArmyId = JS("passenger")
        XCTAssertEqual(Naval.consolidateFleets(r), 0)
        b.delete("passageArmyId")
        Naval.settleFleetFood(r)
        let food = a.food.asNumber + b.food.asNumber
        let consumed = a.lastRationConsumed.asNumber + b.lastRationConsumed.asNumber
        let crew = a.crew.asInt + b.crew.asInt
        XCTAssertEqual(Naval.consolidateFleets(r), 1)
        XCTAssertEqual([meta.heavy.asInt, meta.light.asInt, meta.gunboats.asInt], [1, 1, 3])
        XCTAssertEqual(a.ships.asInt, 5)
        XCTAssertEqual(a.crew.asInt, crew)
        XCTAssertEqual(r.maritime.hulls[id].asNumber, 300.75)
        XCTAssertEqual(meta.xp.asNumber, 22.5)
        XCTAssertEqual(a.lastRationConsumed.asNumber, consumed)
        XCTAssertEqual(r.regimes.mergeHistory[0].strength.asInt, 2)
        XCTAssertEqual(r.regimes.mergeHistory[0].targetId.optionalString, id)
        XCTAssertTrue(r.regimes.shipyard.home[source].isNull)
        let restored = try NativeEngine(world: engine.saveV4(title: "合编", embedStatics: true).archive)
        restored.enableAppRules()
        Naval.settleFleetFood(restored.run)
        XCTAssertEqual(Naval.consolidateFleets(restored.run), 0)
        let recipient = try XCTUnwrap(Naval.fleets(restored.run).first { $0.id.asString == id })
        XCTAssertEqual(recipient.food.asNumber, food)
        XCTAssertEqual(restored.run.regimes.mergeHistory.length, 1)
        XCTAssertTrue(restored.run.regimes.shipyard.home[source].isNull)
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
        XCTAssertNil(old.mergeHistory)
        state.mergeHistory = [.init(id: "fleet-49", name: "旧舟", nation: 0, unit: "Fleet", province: -1,
                                    day: 18, reason: "merged", targetName: f.name, targetId: f.id, strength: 3)]
        state.mergeArchiveThroughDay = 2
        let bytes = BinaryStateWire.encode(state)
        let next = try XCTUnwrap(BinaryStateWire.decode(bytes))
        XCTAssertEqual(next.mergeHistory, state.mergeHistory)
        XCTAssertEqual(next.mergeArchiveThroughDay, 2)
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
        XCTAssertEqual(merged.mergeHistory, state.mergeHistory)
        let clear = try XCTUnwrap(BinaryStateWire.encodeLGB4Delta(previous: state, current: baseline))
        let clean = try XCTUnwrap(BinaryStateWire.decodeLGB4Delta(base: state, delta: clear))
        XCTAssertNil(clean.mergeHistory)
        XCTAssertNil(clean.mergeArchiveThroughDay)
        XCTAssertEqual(merged.removedArmies, state.removedArmies)
        XCTAssertEqual(merged.fleets?.first?.watched, true)
    }
}
