import Foundation
import XCTest
@testable import LieguojiCore

final class MarchPace648Tests: XCTestCase {
    private func load(_ saved: Data? = nil) throws -> NativeEngine {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = dir.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let enabled = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        addTeardownBlock {
            Session.uninstall()
            UnitKinds.enabled = enabled
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let engine = try NativeEngine(world: saved ?? Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        return engine
    }

    func testSpeedsFollowPlayerRuleWithoutFlatteningUnitDifferences() throws {
        let engine = try load(), r = engine.run
        let soa = WorldSoA.shared(for: r)
        let army = try XCTUnwrap(r.world.armies.asArray.first)
        let id = army.id.asString, nation = army.nationId.asString, pid = army.provinceId.asString
        let p = try XCTUnwrap(soa.provIndex[pid])
        let kinds = ["Infantry", "Cavalry", "ArmoredDivision"]
        // 控制分部一致，实改军籍后再比较兵种。未任命分部的骑兵会另获前锋加成。
        if r.regimes.armyBranches.isNull { r.regimes.armyBranches = .object() }
        r.regimes.armyBranches[id] = JS(Regimes.ArmyBranch.field.rawValue)
        if r.units.isNull { r.units = .object() }
        var prior = [Double](repeating: 0, count: kinds.count)
        for percent in [25, 100, 150, 200, 250, 300] {
            XCTAssertTrue(engine.setWorldRule("march", value: Double(percent)).ok)
            let ctx = ForceMotion.NationSpeedContext.cached(r, soa: soa)
            XCTAssertEqual(ctx.ruleMarch, Double(percent) / 100, accuracy: 1e-12)
            XCTAssertEqual(ForceMotion.NationSpeedContext(r, soa: soa).ruleMarch, ctx.ruleMarch)
            var row = [Double]()
            for (i, key) in kinds.enumerated() {
                r.units[id] = JS(key)
                func speed(_ ctx: ForceMotion.NationSpeedContext?) -> Double {
                    ForceMotion.effectiveAppUnitSpeed(r, armyId: id, nationId: nation, unitKey: key,
                                                    provinceId: pid, provinceIndex: p, soa: soa, speedCtx: ctx)
                }
                let live = speed(ctx)
                XCTAssertEqual(live, speed(nil), accuracy: 1e-12)
                XCTAssertGreaterThan(live, prior[i])
                XCTAssertLessThanOrEqual(live, ForceMotion.appUnitSpeedCap)
                row.append(live)
            }
            XCTAssertLessThan(row[0], row[1])
            XCTAssertLessThan(row[1], row[2])
            prior = row
        }
        XCTAssertEqual(ForceMotion.boundedUnitSpeed(1.4), 1.4)
        XCTAssertEqual(ForceMotion.boundedUnitSpeed(.infinity), 1)
        XCTAssertLessThanOrEqual(ForceMotion.boundedUnitSpeed(1e20), 3.60)
    }

    func testLandAndSeaPaceUseTheirOwnScale() throws {
        let engine = try load()
        let graph = try XCTUnwrap(Armies.bridge?.graph)
        func speed(_ cell: Int, unit: Double = 1) -> Double {
            ForceMotion.armySpeed(base: 1, unitSpeed: unit, cell: cell, graph: graph, secondsPerTick: 1)
                / ForceMotion.mapUnitsPerNativeUnit
        }
        let land = graph.provinces.indices.filter { graph.provinces[$0] >= 0 }
        let mountain = try XCTUnwrap(land.first { graph.mountain[Int(graph.provinces[$0])] })
        let plain = try XCTUnwrap(land.first {
            !graph.mountain[Int(graph.provinces[$0])] && !graph.plateau[Int(graph.provinces[$0])]
                && graph.faceBiomes[Int(graph.faces[$0])] == 4
        })
        let sea = try XCTUnwrap(graph.provinces.firstIndex { $0 < 0 })
        XCTAssertEqual(speed(mountain), 0.5, accuracy: 1e-6)
        XCTAssertEqual(speed(plain), 1.06, accuracy: 1e-6)
        XCTAssertGreaterThan(speed(plain), speed(mountain))
        XCTAssertEqual(speed(sea), 1.5 * 1.32, accuracy: 1e-6)
        XCTAssertEqual(speed(sea, unit: 3), speed(sea))
        XCTAssertEqual(engine.run.world.day.asInt, 40)
    }

    func testLastApproachRequiresActualArrivalCellAndLiveTrip() {
        let city = TravelPoint(x: 4, y: 0)
        var t = ArmyTravel(origin: .init(x: 0, y: 0), nodes: [1, 2, 3])
        func finish(_ cell: Int = 3) -> Bool { ArmyOrders.enteringPost(t, at: cell, post: 3, city: city) }
        XCTAssertFalse(finish())
        t.leg = 1
        XCTAssertFalse(finish(2))
        t.crossed = true
        XCTAssertTrue(finish())
        t.status = .blocked
        XCTAssertFalse(finish())
        t = ArmyTravel(origin: .init(x: 2, y: 0), nodes: [3])
        t.status = .moving
        t.destination = city
        XCTAssertTrue(finish())
        t.destination = .init(x: 5, y: 0)
        XCTAssertFalse(finish())
    }

    /// Before the new decision the column already has a real, partly travelled route.
    /// Keep its other war active when the destination changes to a neutral controller.
    private func campaign(_ engine: NativeEngine, neutral: Bool) throws -> (JS, String, Int, TravelPoint) {
        let r = engine.run, bridge = try XCTUnwrap(Armies.bridge), g = bridge.graph
        let unit = try XCTUnwrap(r.world.armies.asArray.first { $0.status.asString == "idle" && !ArmyOrders.enemies(r, $0.nationId.asString).isEmpty })
        let nation = unit.nationId.asString, id = unit.id.asString
        let enemy = try XCTUnwrap(ArmyOrders.enemies(r, nation).first).nation
        let other = try XCTUnwrap(r.world.nations.asArray.map(\.id.asString).first {
            !RunWindow.atWar(r, nation, $0) && !RunWindow.access(r, nation, $0)
        })
        let provinces = r.world.provinces.asArray
        let start = try XCTUnwrap(provinces.indices.first { provinces[$0].controller.asString == nation && g.targetCell(province: $0) != nil })
        let c = try XCTUnwrap(g.targetCell(province: start))
        let (goal, route) = try XCTUnwrap(provinces.indices.lazy.compactMap { p -> (Int, [Int])? in
            guard p != start, let to = g.targetCell(province: p),
                  let path = g.path(from: c, to: to, allowSea: false, canEnterProvince: { _ in true }),
                  path.nodes.count >= 2 else { return nil }
            return (p, path.nodes)
        }.first)
        for province in provinces { province.controller = JS(nation); province.legalOwner = JS(nation) }
        provinces[start].controller = JS(neutral ? nation : enemy)
        provinces[goal].controller = JS(neutral ? other : enemy)
        r.world.armies = .array([unit])
        r.voyages.manualArmies = .array()
        r.battles.engagements = .array()
        r.forceContacts.pairs = .array()
        r.reorganization.active.delete(id)
        unit.provinceId = provinces[start].id.clone()
        unit.supplies = JS(neutral ? 100 : 0)
        unit.morale = JS(90)
        let rec = JS.object()
        rec.version = JS(1); rec.armyId = JS(id)
        var trip = ArmyTravel(origin: g.targets[start], nodes: route)
        trip.offset = min(0.1, (g.segment(trip)?.toGate ?? 0) * 0.5)
        bridge.write(trip, to: rec)
        r.armyPositions.records[id] = rec
        RunWindow.noteTravelRecordMutation()
        let row = r.armyAutonomy.armies[id]
        row.targetId = provinces[goal].id.clone()
        row.decision = JS("attacking")
        row.nextTick = JS(r.clock.tick.asInt + 360)
        let day = r.world.day.asInt
        HistoricalEvents.registerCampaignOrder(r, armyId: id, targetProvinceId: row.targetId.asString,
                                               untilDay: day + 14, amphibious: false)
        UnifiedMilitaryDirector.recordCommitment(r, armyId: id, targetProvinceIdx: goal, authority: .operational,
                                                 score: 82, commitDays: 14, day: day)
        return (unit, id, goal, g.location(trip).point)
    }

    func testNeutralCampaignTargetCancelsOnlyTheOldOrderAndKeepsItsPosition() throws {
        let engine = try load(), r = engine.run
        let (unit, id, _, position) = try campaign(engine, neutral: true)
        let bridge = try XCTUnwrap(Armies.bridge)
        XCTAssertFalse(ArmyOrders.enemies(r, unit.nationId.asString).isEmpty)
        r.armyBatch.lastTick = JS(r.clock.tick.asInt - 120)
        XCTAssertTrue(ArmyOrders.issueBatch(r))
        let trip = bridge.travel(r.armyPositions.records[id])
        XCTAssertEqual(trip.status, .halted)
        XCTAssertEqual(bridge.graph.location(trip).point, position)
        XCTAssertTrue(r.regimes.campaignOrders[id].isNull)
        XCTAssertTrue(r.regimes.cmdLock[id].isNull)
        XCTAssertTrue(r.armyAutonomy.armies[id].targetId.isNull)
    }

    func testRelief720RechecksFriendlyOriginOfOrderBeforeStoppingAtLoss() throws {
        let engine = try load(), r = engine.run
        let (unit, id, goal, position) = try campaign(engine, neutral: false)
        let bridge = try XCTUnwrap(Armies.bridge)
        let start = try XCTUnwrap(r.world.provinces.asArray.first { $0.id.asString == unit.provinceId.asString })
        start.controller = unit.nationId.clone()
        unit.supplies = JS(100)
        let city = r.world.provinces[goal], enemy = city.controller.clone()
        let order = r.regimes.campaignOrders[id]
        order.role = JS("reinforce")
        let before = r.armyPositions.records[id].json
        // An old, unmarked counterattack may intentionally head for an enemy city.
        WorldSoA.clearSharedCache()
        ArmyOrders.selection(r, [id])
        XCTAssertEqual(r.armyPositions.records[id].json, before)
        XCTAssertFalse(order.reliefWasFriendly.isTruthy)
        city.controller = unit.nationId.clone()
        WorldSoA.clearSharedCache()
        ArmyOrders.selection(r, [id])
        XCTAssertTrue(order.reliefWasFriendly.isTruthy)
        XCTAssertEqual(r.armyPositions.records[id].json, before)
        city.controller = enemy
        WorldSoA.clearSharedCache()
        r.armyBatch.lastTick = JS(r.clock.tick.asInt - 120)
        XCTAssertTrue(ArmyOrders.issueBatch(r))
        XCTAssertTrue(r.regimes.campaignOrders[id].isNull)
        XCTAssertTrue(r.regimes.cmdLock[id].isNull)
        let stopped = bridge.travel(r.armyPositions.records[id])
        XCTAssertEqual(stopped.status, .halted)
        XCTAssertEqual(bridge.graph.location(stopped).point, position)
        XCTAssertTrue(r.armyAutonomy.armies[id].reason.asString.contains("失守"))
        XCTAssertTrue(r.armyAutonomy.armies[id].targetId.isNull)
    }

    func testEmptySupplyAllowsWithdrawalWithoutInterruptingManualOrders() throws {
        let engine = try load(), r = engine.run
        let (unit, id, _, position) = try campaign(engine, neutral: false)
        let before = r.armyPositions.records[id].json
        r.voyages.manualArmies = .array([JS(id)])
        ArmyOrders.selection(r, [id])
        XCTAssertEqual(r.armyPositions.records[id].json, before)
        XCTAssertFalse(r.regimes.campaignOrders[id].isNull)
        r.voyages.manualArmies = .array()
        ArmyOrders.selection(r, [id])
        XCTAssertTrue(r.regimes.campaignOrders[id].isNull)
        XCTAssertEqual(unit.status.asString, "retreating")
        let bridge = try XCTUnwrap(Armies.bridge)
        let trip = bridge.travel(r.armyPositions.records[id])
        XCTAssertEqual(trip.origin, position)
        XCTAssertEqual(trip.status, .moving)
        let q = Int(bridge.graph.provinces[try XCTUnwrap(trip.nodes.last)])
        XCTAssertEqual(r.world.provinces[q].controller.asString, unit.nationId.asString)
    }

    func testRelief720OnlyItsOwnUrgentReceiptCanReleaseTheLock() throws {
        let engine = try load(), r = engine.run
        let (unit, id, goal, position) = try campaign(engine, neutral: false)
        let bridge = try XCTUnwrap(Armies.bridge)
        let start = try XCTUnwrap(r.world.provinces.asArray.first { $0.id.asString == unit.provinceId.asString })
        start.controller = unit.nationId.clone()
        unit.supplies = JS(100)
        r.regimes.campaignOrders.delete(id)
        WorldSoA.clearSharedCache()
        let row = r.armyAutonomy.armies[id]
        ArmyOrders.recordOrder(r, id, .move(province: goal, retreat: false), player: false, coordinated: true)
        let receipt = try XCTUnwrap(row.orderReceipts.asArray.last)
        row.decision = JS("supporting")
        row.issuedTick = r.clock.tick.clone()
        UnifiedMilitaryDirector.recordCommitment(r, armyId: id, targetProvinceIdx: goal, authority: .emergency,
                                                 score: 88, commitDays: 3, day: r.world.day.asInt)
        let before = r.armyPositions.records[id].json
        r.armyBatch.lastTick = JS(r.clock.tick.asInt - 120)
        XCTAssertFalse(ArmyOrders.issueBatch(r))
        XCTAssertEqual(r.armyPositions.records[id].json, before)
        receipt.reliefNation = unit.nationId.clone()
        r.armyBatch.lastTick = JS(r.clock.tick.asInt - 120)
        XCTAssertTrue(ArmyOrders.issueBatch(r))
        XCTAssertTrue(r.regimes.cmdLock[id].isNull)
        let stopped = bridge.travel(r.armyPositions.records[id])
        XCTAssertEqual(stopped.status, .halted)
        XCTAssertEqual(bridge.graph.location(stopped).point, position)
        XCTAssertTrue(row.targetId.isNull)
    }

    func testStaleCampaignDoesNotReplaceEmergencyOrDifferentDestination() throws {
        let engine = try load(), r = engine.run
        let (_, id, goal, _) = try campaign(engine, neutral: true)
        let before = r.armyPositions.records[id].json
        for (authority, target) in [(UnifiedMilitaryDirector.OrderAuthority.emergency, goal),
                                    (.operational, (goal + 1) % r.world.provinces.length)] {
            UnifiedMilitaryDirector.recordCommitment(r, armyId: id, targetProvinceIdx: target,
                                                     authority: authority, score: 100, commitDays: 14,
                                                     day: r.world.day.asInt)
            r.armyBatch.lastTick = JS(r.clock.tick.asInt - 120)
            XCTAssertFalse(ArmyOrders.issueBatch(r))
            XCTAssertEqual(r.armyPositions.records[id].json, before)
            XCTAssertEqual(r.regimes.cmdLock[id].a.safeOptionalInt, authority.rawValue)
            XCTAssertEqual(r.regimes.cmdLock[id].t.safeOptionalInt, target)
        }
    }
}
