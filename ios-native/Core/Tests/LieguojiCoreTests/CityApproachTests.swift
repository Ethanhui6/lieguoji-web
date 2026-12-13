import Foundation
import XCTest
@testable import LieguojiCore

final class CityApproachTests: XCTestCase {
    private var directory: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent() }
    private var resources: URL {
        directory.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
    }

    func testGateUsesMapAxesAndRejectsUnknownDirection() {
        let end = TravelPoint(x: 41, y: 12)
        func gate(_ dx: Double, _ dy: Double) -> CityGate? {
            CityApproach.direction(from: TravelPoint(x: end.x + dx, y: end.y + dy), to: end)
        }
        XCTAssertEqual(gate(1, -5), .north)
        XCTAssertEqual(gate(3, -2), .east)
        XCTAssertEqual(gate(-1, 5), .south)
        XCTAssertEqual(gate(-3, 2), .west)
        XCTAssertNil(gate(0, 0))
        XCTAssertNil(gate(.infinity, 1))
    }

    func testFinalLandLinkIsRequiredAndAnExactLocalMoveCanArrive() throws {
        let g = try TravelGraph(data: Data(contentsOf: resources.appendingPathComponent("World/travel.bin")))
        let target = try XCTUnwrap(g.targetCell(province: 0))
        let city = g.targets[0]
        let near = TravelPoint(x: city.x, y: city.y - 0.25)
        var tr = ArmyTravel(origin: near, nodes: [target])
        func gate() -> CityGate? {
            CityApproach.gate(graph: g, travel: tr, cell: target, province: 0, city: city)
        }
        XCTAssertNil(gate(), "v1 stationing carries no city order")
        tr.destination = city
        XCTAssertNil(gate(), "an arrived label alone cannot finish an in-cell leg")
        tr.status = .moving
        XCTAssertEqual(gate(), .north)
        tr.status = .arrived
        tr.offset = 0.25
        XCTAssertEqual(gate(), .north)
        XCTAssertNil(CityApproach.gate(graph: g, travel: tr, cell: target, province: 0, city: near))
        let compact = try TravelGraph(data: g.encodeCompactV2())
        XCTAssertEqual(CityApproach.gate(graph: compact, travel: tr, cell: target,
                                         province: 0, city: city), .north,
                       "a compute-only graph retains an existing full-precision order")
        tr.status = .halted
        XCTAssertNil(gate())
        tr.status = .blocked
        XCTAssertNil(gate())
        tr.status = .arrived
        tr.destination = near
        XCTAssertNil(gate())
        let distant = try XCTUnwrap(g.provinces.indices.first {
            !g.isSea($0) && $0 != target && g.link(from: $0, to: target) == nil
        })
        tr.nodes = [distant, target]
        tr.leg = 1
        tr.offset = 0
        tr.destination = city
        XCTAssertNil(gate(), "a disconnected final leg must not draw a shortcut")
    }

    func testRealOrderCacheRechecksTransitControlAndSaveReload() throws {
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
        let engine = try NativeEngine(world: Data(contentsOf: directory.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run, bridge = try XCTUnwrap(Armies.bridge), g = bridge.graph
        let army = try XCTUnwrap(r.world.armies.asArray.first { $0.id.asString == "force-1" })
        let id = army.id.asString
        let target = try XCTUnwrap(g.targetCell(province: 0))
        let start = try XCTUnwrap(g.provinces.indices.first {
            $0 != target && g.provinces[$0] == 0 && g.link(from: $0, to: target) != nil
        })
        let station = JS.object()
        station.version = JS(1)
        station.armyId = JS(id)
        bridge.write(.stationed(at: g.centers[start], cell: start), to: station)
        r.armyPositions.records[id] = station
        RunWindow.noteTravelRecordMutation()
        func row(_ e: NativeEngine, slim: Bool = false) throws -> GameState.Army {
            try XCTUnwrap(e.gameState(includeLabels: false, slim: slim).armies.first { $0.id == id })
        }
        XCTAssertNil(try row(engine).cityGate)
        let order = engine.order(armyId: id, provinceIndex: 0)
        XCTAssertTrue(order.ok, order.reason)
        let marching = try row(engine)
        XCTAssertEqual(marching.travel, "moving")
        XCTAssertEqual(marching.destination, 0)
        let gate = try XCTUnwrap(marching.cityGate)

        let arrived = r.armyPositions.records[id].clone()
        arrived.status = JS("arrived")
        arrived.leg = JS(arrived.nodes.length - 1)
        arrived.crossed = JS(false)
        arrived.offset = JS(0)
        r.armyPositions.records[id] = arrived
        RunWindow.noteTravelRecordMutation()
        let settled = try row(engine)
        XCTAssertEqual(settled.cityGate, gate)
        XCTAssertEqual(settled.troops, marching.troops)
        XCTAssertEqual(try row(engine, slim: true).cityGate, gate)
        let state = engine.gameState(includeLabels: false)
        let decoded = try XCTUnwrap(BinaryStateWire.decode(BinaryStateWire.encode(state)))
        XCTAssertEqual(decoded.armies.first { $0.id == id }?.cityGate, gate)

        // These changes leave the travel record intact, exercising the hot return path.
        r.regimes.armyWaypoints = .object()
        r.regimes.armyWaypoints[id] = .array([JS(1)])
        XCTAssertNil(try row(engine).cityGate)
        r.regimes.armyWaypoints.delete(id)
        XCTAssertEqual(try row(engine).cityGate, gate)
        r.regimes.mergingInto = .object()
        r.regimes.mergingInto[id] = JS("force-2")
        XCTAssertNil(try row(engine).cityGate)
        r.regimes.mergingInto.delete(id)
        for status in ["fighting", "retreating"] {
            army.status = JS(status)
            XCTAssertNil(try row(engine).cityGate)
        }
        army.status = JS("idle")
        let province = r.world.provinces[0], controller = province.controller
        province.controller = JS("n-1")
        WorldSoA.clearSharedCache()
        XCTAssertNil(try row(engine).cityGate)
        province.controller = controller
        WorldSoA.clearSharedCache()
        XCTAssertEqual(try row(engine).cityGate, gate)
        let restored = try NativeEngine(world: engine.save())
        restored.enableAppRules()
        let reopened = try row(restored)
        XCTAssertEqual(reopened.cityGate, gate)
        XCTAssertEqual(reopened.travel, "arrived")
        XCTAssertEqual(reopened.id, id)
        XCTAssertEqual(reopened.troops, settled.troops)
        XCTAssertEqual(reopened.x, settled.x)
        XCTAssertEqual(reopened.y, settled.y)
    }
}
