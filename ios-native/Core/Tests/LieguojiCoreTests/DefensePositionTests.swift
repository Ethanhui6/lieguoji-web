import Foundation
import XCTest
@testable import LieguojiCore

final class DefensePositionTests: XCTestCase {
    func testHeldDefenderDoesNotMoveWhenOpponentsChange() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let oldUnits = UnitKinds.enabled
        let oldTemper = DeclarationEngine.temper, oldPact = DeclarationEngine.pact
        let oldStance = DeclarationEngine.stance, oldAutonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = oldUnits
            DeclarationEngine.temper = oldTemper
            DeclarationEngine.pact = oldPact
            DeclarationEngine.stance = oldStance
            ArmyAutonomy.temper = oldAutonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: here.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run
        let bridge = try XCTUnwrap(Armies.bridge)
        let troops = Armies.space(r)
        let defender = try XCTUnwrap(troops.first {
            $0.province?.controller.asString == $0.army.nationId.asString && $0.army.troops.asNumber > 0
        })
        let id = defender.army.id.asString
        let opponents = troops.filter { $0.army.nationId.asString != defender.army.nationId.asString }
        let foe = try XCTUnwrap(opponents.first), second = try XCTUnwrap(opponents.last)
        XCTAssertFalse(foe.army === second.army)
        let location = bridge.graph.location(bridge.travel(defender.travel))
        let point = location.point, cell = Int(bridge.graph.ids[location.cell])
        let scale = r.scale.asNumber
        // Keep the journey fixed. A change in the contact set is not a movement order.
        func pair(_ other: Armies.Located, dx: Double, dy: Double) -> JS {
            let edge = TravelPoint(x: point.x + dx * scale, y: point.y + dy * scale)
            return ForceBridge.json(ForceContact(a: Daily.key("army", id), b: Daily.key("army", other.army.id.asString),
                                                 cellA: cell, cellB: cell, pointA: point, pointB: edge, area: "land/" + defender.province!.id.asString))
        }
        let a = pair(foe, dx: 16, dy: 0), b = pair(second, dx: 0, dy: 16)
        r.voyages.manualArmies = .array([JS(id)])
        let journey = r.armyPositions.records[id].json
        for contacts in [[JS](), [a], [a,b], [b], []] {
            r.forceContacts.pairs = .array(contacts)
            defender.army.status = JS(contacts.isEmpty ? "idle" : "fighting")
            for slim in [false, true] {
                let state = engine.gameState(includeLabels: false, slim: slim)
                let i = try XCTUnwrap(state.armies.firstIndex { $0.id == id })
                let army = state.armies[i]
                XCTAssertEqual(army.x, Float(point.x / scale))
                XCTAssertEqual(army.y, Float(point.y / scale))
                XCTAssertEqual(army.status, defender.army.status.asString)
                XCTAssertTrue(army.manual)
                XCTAssertEqual(state.contacts?.filter { $0.contains(i) }.count, contacts.count)
                XCTAssertEqual(r.armyPositions.records[id].json, journey)
            }
        }
    }
}
