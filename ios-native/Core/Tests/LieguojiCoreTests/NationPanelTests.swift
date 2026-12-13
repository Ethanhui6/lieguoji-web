import Foundation
import XCTest
@testable import LieguojiCore

final class NationPanelTests: XCTestCase {
    func testTrucesMatchDiplomacyAndSurviveReload() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        defer { Session.uninstall() }
        let engine = try NativeEngine(world: Data(contentsOf: here.appendingPathComponent("Golden/bridge-world.json")))
        let r = engine.run
        let nations = r.world.nations.asArray
        let alive = nations.indices.filter { Vassals.alive(r, nations[$0].id.asString) }
        let source = try XCTUnwrap(alive.first), target = try XCTUnwrap(alive.last)
        XCTAssertNotEqual(source, target)
        let a = nations[source].id.asString, b = nations[target].id.asString
        func pair(_ row: JS) -> Bool {
            (row.a.asString == a && row.b.asString == b) || (row.a.asString == b && row.b.asString == a)
        }
        // 人为构造刚停战的反向关系，完整外交判定仍是对照组。
        let truce = JS.object()
        truce.a = JS(b); truce.b = JS(a); truce.lastWar = r.life.gameTime; truce.warCount = JS(2)
        r.nativeDiplomacy.relations = .array([truce] + r.nativeDiplomacy.relations.asArray.filter { !pair($0) })
        r.world.statecraft.relations = .array(r.world.statecraft.relations.asArray.filter { !pair($0) })
        let dw = DiplomacyBridge.world(r)
        let info = try JS.parse(XCTUnwrap(engine.nationInfo(source)))
        let expected = alive.filter { j in
            j != source && !dw.atWar(source, j) && dw.truce(dw.relation(source, j)).blocked
        }
        XCTAssertEqual(info.truces.asArray.map { $0.nation.asInt }, expected)
        let hit = try XCTUnwrap(info.truces.asArray.first { $0.nation.asInt == target })
        let ruling = dw.truce(dw.relation(source, target))
        XCTAssertEqual(hit.required.asInt, ruling.required)
        XCTAssertEqual(hit.years.asInt, ruling.required - (ruling.elapsed ?? 0))
        XCTAssertNil(engine.nationInfo(-1))
        XCTAssertNil(engine.nationInfo(nations.count))

        let reopened = try NativeEngine(world: engine.save())
        let again = try JS.parse(XCTUnwrap(reopened.nationInfo(source)))
        XCTAssertEqual(again.truces.json, info.truces.json)
        XCTAssertEqual(again.wars.json, info.wars.json)
        let war = JS.object()
        war.a = JS(a); war.b = JS(b); war.status = JS("war")
        reopened.run.world.statecraft.relations.push(war)
        let now = try JS.parse(XCTUnwrap(reopened.nationInfo(source)))
        XCTAssertFalse(now.truces.asArray.contains { $0.nation.asInt == target })
    }
}
