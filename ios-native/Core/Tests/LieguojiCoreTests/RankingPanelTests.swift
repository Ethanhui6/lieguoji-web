import Foundation
import XCTest
@testable import LieguojiCore

final class RankingPanelTests: XCTestCase {
    func testRankingOrderMembershipAndReadback() throws {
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
        let categories = ["power", "population", "economy", "campaigns", "war", "religion"]
        for category in categories {
            let rows = try JS.parse(engine.statistics(category)).asArray
            if ["power", "population", "economy"].contains(category) {
                XCTAssertEqual(rows.map { $0.nation.asInt }.sorted(), alive)
                for row in rows { XCTAssertEqual(row.name.asString, nations[row.nation.asInt].name.asString) }
            }
            for (a, b) in zip(rows, rows.dropFirst()) {
                if a.value.asNumber == b.value.asNumber { XCTAssertLessThanOrEqual(a.name.asString, b.name.asString) }
                else { XCTAssertGreaterThan(a.value.asNumber, b.value.asNumber) }
            }
        }

        // 同日并吞后榜单必须立刻反映领地变化，不能复用上一次的存亡表。
        let survivor = try XCTUnwrap(alive.first), lost = try XCTUnwrap(alive.last)
        XCTAssertNotEqual(survivor, lost)
        XCTAssertTrue(engine.annex(lost, by: survivor).ok)
        let remaining = try JS.parse(engine.statistics("economy")).asArray.map { $0.nation.asInt }
        XCTAssertTrue(remaining.contains(survivor))
        XCTAssertFalse(remaining.contains(lost))
        let saved = engine.save()
        let expected = categories.map { engine.statistics($0) }
        let reopened = try NativeEngine(world: saved)
        for (c, bytes) in zip(categories, expected) {
            XCTAssertEqual(reopened.statistics(c), bytes, c)
        }
    }
}
