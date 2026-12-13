import Foundation
import XCTest
@testable import LieguojiCore

final class DefensePositionTests: XCTestCase {
    func testStoppedRetreatCanTakeOrdersAwayFromEnemyContact() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let saved = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = saved
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: here.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run
        var g = try XCTUnwrap(Armies.bridge?.graph)
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        let tri: [Float] = [99.5,99, 100.5,99, 100,101]
        let water = LakeBarrier(map, rivers: tri + tri)
        g.installLakes(water, scale: 1, source: water.encoded)
        let b = ForceBridge(graph: g)
        Armies.bridge = b
        let cities = Set(r.world.cities.asArray.map { $0.provinceId.asString })
        let i = try XCTUnwrap(r.world.provinces.asArray.firstIndex { cities.contains($0.id.asString) })
        let province = r.world.provinces[i], cell = try XCTUnwrap(g.targetCell(province: i))
        let army = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString == province.controller.asString })
        let foe = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString != army.nationId.asString })
        let relation = JS.object()
        relation.a = army.nationId.clone(); relation.b = foe.nationId.clone(); relation.status = JS("war")
        r.world.statecraft.relations = .array([relation])
        r.world.armies = .array([army,foe])
        r.navy.fleets = .array()
        r.forceContacts.pairs = .array()
        r.battles.engagements = .array()
        r.scale = JS(1)
        let id = army.id.asString, city = g.targets[i]
        func point(_ x: Double, _ y: Double = 100) -> TravelPoint { TravelPoint(x: x, y: y) }
        func place(_ a: JS, _ point: TravelPoint, status: String, at c: Int? = nil) {
            let rec = JS.object()
            rec.version = JS(1); rec.armyId = a.id.clone()
            b.write(.stationed(at: point, cell: c ?? cell), to: rec)
            r.armyPositions.records[a.id.asString] = rec
            a.status = JS(status); a.troops = JS(1000)
            RunWindow.noteTravelRecordMutation()
        }
        func check(_ from: TravelPoint, _ enemy: TravelPoint, safe: Bool) throws {
            place(army, from, status: "retreating")
            place(foe, enemy, status: "idle")
            let space = Armies.space(r)
            let current = try XCTUnwrap(space.first { $0.army === army })
            XCTAssertEqual(ArmyOrders.safeRetreatEnd(r, current, space), safe)
            _ = RunWindow.motion(r, seconds: 0.1)
            XCTAssertEqual(army.status.asString, safe ? "idle" : "retreating")
            XCTAssertEqual(b.graph.location(b.travel(r.armyPositions.records[id])).point, from)
            XCTAssertTrue(r.forceContacts.pairs.asArray.isEmpty)
        }
        try check(point(99), point(101), safe: true)  // Lake between two nearby columns.
        try check(point(96), point(98), safe: false)
        XCTAssertFalse(ArmyOrders.issue(r, id, .move(province: i, retreat: false), player: true))
        try check(city, point(city.x + 2.5, city.y), safe: true)
        try check(city, point(city.x + 1, city.y), safe: false)
        let field = point(city.x + 6, city.y)
        try check(field, point(city.x + 16, city.y), safe: true)
        army.status = JS("retreating")
        XCTAssertTrue(ArmyOrders.issue(r, id, .move(province: i, retreat: false), player: true))
        XCTAssertEqual(army.status.asString, "idle")
        XCTAssertEqual(b.travel(r.armyPositions.records[id]).origin, field)
        province.controller = foe.nationId.clone()
        try check(field, point(city.x + 16, city.y), safe: false)
        province.controller = army.nationId.clone()
        let sea = try XCTUnwrap(g.provinces.firstIndex { $0 < 0 })
        place(army, g.centers[sea], status: "retreating", at: sea)
        _ = RunWindow.motion(r, seconds: 0.1)
        XCTAssertEqual(army.status.asString, "idle")
        UnitKinds.enabled = false
        try check(field, point(city.x + 30, city.y), safe: false)
    }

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
