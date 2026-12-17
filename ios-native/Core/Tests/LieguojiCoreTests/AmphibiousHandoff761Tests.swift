import XCTest
@testable import LieguojiCore

final class AmphibiousHandoff761Tests: XCTestCase {
    private func voyage() throws -> (NativeEngine, JS, JS) {
        let inputs = try NativeCreationTests.inputs()
        let atlas = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))
        var options = NativeCreation.Options(seed: "audit372-jiawu_1894", template: "continents",
            count: scenario.nations.count, cityCount: scenario.provinceCount, relations: "historical",
            naming: "historical-names", cultures: [])
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        let engine = try NativeEngine(created: NativeCreation.generate(options, inputs: inputs,
            worldId: "audit-jiawu_1894", runId: "run-jiawu_1894"))
        addTeardownBlock {
            Session.uninstall()
            UnitKinds.enabled = false
            DeclarationEngine.temper = nil
            DeclarationEngine.pact = nil
            DeclarationEngine.stance = nil
            ArmyAutonomy.temper = nil
            Naval.sea = nil
            Naval.cellsCache = nil
        }
        engine.enableAppRules()
        let run = engine.run, nation = "n-1", target = "p-1"
        let control = run.portControl.ports[target]
        let owner = try XCTUnwrap(control.landOwnerId.optionalString)
        XCTAssertTrue(Naval.portAttack(control, nation, 1, 6, { $0 == owner }))
        Naval.revise(run)
        let sea = try XCTUnwrap(Naval.sea), bridge = try XCTUnwrap(Armies.bridge)
        let soa = WorldSoA.shared(for: run)
        let port = try XCTUnwrap(sea.ports.first { $0.provinceId == target })
        let component = sea.component(port.node)
        let home = try XCTUnwrap(sea.ports.first {
            sea.component($0.node) == component && OperationalAI.canEmbark(run, from: $0.provinceId,
                by: nation, component: component, soa: soa, sea: sea, bridge: bridge)
                && !CarrierTransit.piers($0, bridge, sea, soa).isEmpty
        })
        let pier = try XCTUnwrap(CarrierTransit.piers(home, bridge, sea, soa).first)
        let ship = try XCTUnwrap(Naval.fleets(run).first { $0.nationId.optionalString == nation })
        let army = try XCTUnwrap(run.world.armies.asArray.first { $0.nationId.optionalString == nation })
        army.troops = JS(3500)
        ship.crew = JS(800)
        ship.ships = JS(4)
        bridge.write(.stationed(at: pier.point, cell: pier.wet), to: run.fleetPositions.records[ship.id.asString])
        let claim = JS.object()
        claim.id = JS("crossing-761")
        claim.armyId = army.id.clone()
        claim.carrierFleetId = ship.id.clone()
        claim.targetProvId = JS(target)
        claim.embarkProvId = JS(home.provinceId)
        claim.seaComp = JS(component)
        claim.loaded = JS(true)
        ship.passageId = claim.id.clone()
        ship.passageArmyId = army.id.clone()
        CarrierTransit.register(run, claim, nation: nation)
        let passage = run.regimes.passages[army.id.asString]
        passage.stage = JS("offshore")
        passage.reviewRevision = run.portControl.revision.clone()
        passage.retryTick = JS(run.clock.tick.asInt + 120)
        run.regimes.blockadedPorts = .object()
        return (engine, passage, ship)
    }

    func testLostPortBypassesCooldownAndReturnsToFriendlyBerth() throws {
        let (engine, passage, ship) = try voyage()
        let run = engine.run
        CarrierTransit.review(run)
        XCTAssertEqual(passage.stage.optionalString, "offshore")
        run.portControl.ports[passage.targetProvId.asString].occupierId = .null
        CarrierTransit.review(run)
        XCTAssertTrue(passage.returning.isTruthy)
        XCTAssertEqual(passage.stage.optionalString, "returning")
        let port = try XCTUnwrap(Naval.sea?.ports.first { $0.id == passage.destinationPort.optionalString })
        XCTAssertNotEqual(port.provinceId, passage.targetProvId.optionalString)
        XCTAssertTrue(passage.loaded.isTruthy)
        let bridge = try XCTUnwrap(Armies.bridge)
        let wet = try XCTUnwrap(passage.destinationWet.safeOptionalInt)
        bridge.write(.stationed(at: bridge.graph.centers[wet], cell: wet), to: run.fleetPositions.records[ship.id.asString])
        run.clock.tick = JS(run.clock.tick.asInt + 1)
        CarrierTransit.review(run)
        XCTAssertEqual(passage.stage.optionalString, "landing")
        XCTAssertFalse(passage.loaded.isTruthy)
    }

    func testCapacityLossDivertsAndUnloadsSafelyAtFriendlyPort() throws {
        let (engine, passage, ship) = try voyage()
        let run = engine.run
        ship.ships = JS(3)
        CarrierTransit.review(run)
        XCTAssertTrue(passage.returning.isTruthy)
        XCTAssertEqual(passage.stage.optionalString, "returning")
        let returnPortId = try XCTUnwrap(passage.destinationPort.optionalString)
        let returnPort = try XCTUnwrap(Naval.sea?.ports.first { $0.id == returnPortId })
        XCTAssertNotEqual(returnPort.provinceId, passage.targetProvId.optionalString)
        XCTAssertTrue(passage.loaded.isTruthy)
        // Once arriving at the assigned open friendly return port, even with damaged carrier capacity,
        // the fleet MUST safely unload its passengers ashore instead of deadlocking at sea.
        let bridge = try XCTUnwrap(Armies.bridge)
        let wet = try XCTUnwrap(passage.destinationWet.safeOptionalInt)
        bridge.write(.stationed(at: bridge.graph.centers[wet], cell: wet), to: run.fleetPositions.records[ship.id.asString])
        run.clock.tick = JS(run.clock.tick.asInt + 1)
        CarrierTransit.review(run)
        XCTAssertEqual(passage.stage.optionalString, "landing")
        XCTAssertFalse(passage.loaded.isTruthy)
    }

    func testReturningOffshoreWaitRespectsCooldownWhenOldTargetLostOrBlockaded() throws {
        let (engine, passage, _) = try voyage()
        let run = engine.run
        run.portControl.ports[passage.targetProvId.asString].occupierId = .null
        run.regimes.blockadedPorts[passage.targetProvId.asString] = JS(true)
        passage.returning = JS(true)
        passage.stage = JS("offshore")
        passage.delete("destinationPort")
        passage.delete("destinationWet")
        passage.reviewRevision = run.portControl.revision.clone()
        passage.retryTick = JS(run.clock.tick.asInt + 120)
        CarrierTransit.review(run)
        XCTAssertEqual(passage.stage.optionalString, "offshore")
        XCTAssertNil(passage.destinationPort.optionalString)
    }

    func testBlockadeKeepsApproachButNotLandingAndDivertsAtDeadline() throws {
        let (engine, passage, ship) = try voyage()
        let run = engine.run, bridge = try XCTUnwrap(Armies.bridge)
        run.navy.fleets = .array([ship])
        bridge.invalidateForcesCache()
        Daily.clearFrameCaches()
        passage.retryTick = run.clock.tick.clone()
        CarrierTransit.review(run)
        let wet = try XCTUnwrap(passage.destinationWet.safeOptionalInt)
        let record = run.fleetPositions.records[ship.id.asString]
        XCTAssertEqual(bridge.travel(record).status, .moving)
        run.regimes.blockadedPorts[passage.targetProvId.asString] = JS(true)
        CarrierTransit.review(run)
        XCTAssertEqual(passage.destinationWet.safeOptionalInt, wet)
        XCTAssertEqual(passage.stage.optionalString, "sailing")
        let start = run.clock.tick.asInt
        bridge.write(.stationed(at: bridge.graph.centers[wet], cell: wet), to: record)
        run.clock.tick = JS(start + 239)
        XCTAssertFalse(Naval.presence(run).held.contains(Naval.fleetKey(ship.id.asString)))
        CarrierTransit.review(run)
        XCTAssertFalse(passage.returning.isTruthy)
        XCTAssertTrue(passage.loaded.isTruthy)
        XCTAssertEqual(passage.stage.optionalString, "offshore")
        XCTAssertGreaterThan(passage.retryTick.asInt, start + 240)
        run.clock.tick = JS(start + 240)
        CarrierTransit.review(run)
        XCTAssertEqual(passage.stage.optionalString, "returning")
        XCTAssertTrue(passage.loaded.isTruthy)
        XCTAssertEqual(bridge.travel(run.fleetPositions.records[ship.id.asString]).status, .moving)
    }

    func testCombatAtOpenBerthPreventsUnloading() throws {
        let (engine, passage, ship) = try voyage()
        let run = engine.run, bridge = try XCTUnwrap(Armies.bridge)
        passage.retryTick = run.clock.tick.clone()
        CarrierTransit.review(run)
        let wet = try XCTUnwrap(passage.destinationWet.safeOptionalInt)
        bridge.write(.stationed(at: bridge.graph.centers[wet], cell: wet), to: run.fleetPositions.records[ship.id.asString])
        run.clock.tick = JS(run.clock.tick.asInt + 1)
        XCTAssertTrue(Naval.presence(run).held.contains(Naval.fleetKey(ship.id.asString)))
        CarrierTransit.review(run)
        XCTAssertTrue(passage.loaded.isTruthy)
        XCTAssertNotEqual(passage.stage.optionalString, "landing")
    }

    func testPortRankingIgnoresPermutation() {
        typealias Candidate = AmphibiousHandoffPolicy.PortCandidate
        let ports = [Candidate(portId: "z", provinceId: "1", distance: 1, blockaded: true, isOriginalEmbark: false),
                     Candidate(portId: "b", provinceId: "2", distance: 100, blockaded: false, isOriginalEmbark: false),
                     Candidate(portId: "a", provinceId: "3", distance: 100, blockaded: false, isOriginalEmbark: false),
                     Candidate(portId: "home", provinceId: "4", distance: 105, blockaded: false, isOriginalEmbark: true)]
        for index in ports.indices {
            let rotated = Array(ports[index...] + ports[..<index])
            for order in [rotated, Array(rotated.reversed())] {
                XCTAssertEqual(AmphibiousHandoffPolicy.rankPorts(order).map(\.portId), ["home", "a", "b", "z"])
            }
        }
    }

    private func operation() -> SeaZoneControl.AmphibiousOperation {
        .init(id: "crossing", attackerNationId: "red", defenderNationId: "blue", embarkPortProvinceId: "home",
              targetProvinceId: "target", seaZoneId: "sea", armyIds: ["army"], escortFleetIds: ["escort"])
    }

    func testFlickeringEmbarkBlockadeExhaustsWait() {
        var operation = operation()
        for day in 1...14 {
            let result = SeaZoneControl.stepAmphibious(&operation, attackerSeaControl: 0.8,
                activeEscortCapitalShips: 1, embarkPortFriendlyAndOpen: !day.isMultiple(of: 2), targetCaptured: false)
            XCTAssertEqual(operation.waitingDays, day)
            XCTAssertEqual(result.phase, day == 14 ? .aborted : day.isMultiple(of: 2) ? .navalStaging : .embarking)
        }
    }

    func testIsolatedBeachheadAbortsOnlyBelowControlThreshold() {
        var operation = operation()
        operation.phase = .beachheadAssault
        operation.escortFleetIds = []
        operation.beachheadSupplyDays = 1
        for control in [0.15, 0.14] {
            let result = SeaZoneControl.stepAmphibious(&operation, attackerSeaControl: control,
                activeEscortCapitalShips: 0, embarkPortFriendlyAndOpen: false, targetCaptured: false)
            XCTAssertEqual(result.phase, control == 0.15 ? .beachheadAssault : .aborted)
            XCTAssertFalse(result.seaSupplyIntact)
        }
    }
}
