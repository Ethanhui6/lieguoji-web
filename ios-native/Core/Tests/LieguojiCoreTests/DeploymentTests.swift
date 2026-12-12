import Foundation
import XCTest
@testable import LieguojiCore

final class DeploymentTests: XCTestCase {
    func testExplicitMusterPreservesTouchAndTravelNode() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = dir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
                                      nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
                                      cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json")))
        defer { Session.uninstall(); UnitKinds.enabled = false; DeclarationEngine.temper = nil; DeclarationEngine.pact = nil; DeclarationEngine.stance = nil; ArmyAutonomy.temper = nil }
        let service = EngineService()
        let data = try Data(contentsOf: dir.appendingPathComponent("Golden/big-world.json"))
        XCTAssertTrue(service.handle("open", ["withoutState": true, "withoutMap": true], payload: data).ok)
        let engine = try XCTUnwrap(service.engine)
        engine.enableAppRules()
        let graph = try XCTUnwrap(engine.travelGraph), r = engine.run, scale = r.scale.asNumber
        let provinces = r.world.provinces.asArray, nations = r.world.nations.asArray
        let i = try XCTUnwrap(graph.provinces.indices.first { i in
            let p = Int(graph.provinces[i])
            guard provinces.indices.contains(p), let owner = provinces[p].controller.optionalString,
                  nations.contains(where: { $0.id.asString == owner }), let home = Armies.homeCells[provinces[p].id.asString] else { return false }
            return home != Int(graph.ids[i]) && graph.centers[i].x > 20 && graph.centers[i].y > 20
        })
        let p = Int(graph.provinces[i]), owner = provinces[p].controller.asString
        let n = try XCTUnwrap(nations.firstIndex { $0.id.asString == owner })
        let point = SIMD2((graph.centers[i].x + 0.0001) / scale, (graph.centers[i].y + 0.0002) / scale)
        let before = r.world.armies.length
        for invalid in [SIMD2(-1.0, 0), SIMD2(Double.nan, 2), SIMD2(1.0e12, 1)] {
            XCTAssertFalse(engine.addArmy(n, province: p, at: invalid).ok)
        }
        XCTAssertFalse(service.handle("addArmyAt", ["n": n, "province": p, "x": point.x]).ok)
        XCTAssertFalse(engine.addArmy((n + 1) % nations.count, province: p, at: point).ok)
        XCTAssertEqual(before, r.world.armies.length)
        let result = service.handle("addArmyAt", ["n": n, "province": p, "count": 3, "x": point.x, "y": point.y])
        XCTAssertTrue(result.ok, result.reason)
        XCTAssertEqual(before + 3, r.world.armies.length)
        let ids = r.world.armies.asArray.suffix(3).map { $0.id.asString }
        func verify(_ e: NativeEngine) throws {
            let state = e.gameState(includeLabels: false, slim: false)
            for id in ids {
                let a = try XCTUnwrap(state.armies.first { $0.id == id })
                XCTAssertEqual(a.province, p)
                XCTAssertEqual(a.x, Float(point.x), accuracy: 0.001)
                XCTAssertEqual(a.y, Float(point.y), accuracy: 0.001)
                let record = e.run.armyPositions.records[id]
                XCTAssertEqual(record.nodes[0].asInt, Int(graph.ids[i]))
                XCTAssertEqual(record.origin.x.asNumber, point.x * scale, accuracy: 0.000001)
            }
        }
        try verify(engine)
        let saved = engine.save()
        let loaded = try NativeEngine(world: saved)
        try verify(loaded)
        XCTAssertTrue(loaded.addArmy(n, province: p).ok)
        let last = try XCTUnwrap(loaded.run.world.armies.asArray.last)
        let defaultRecord = loaded.run.armyPositions.records[last.id.asString]
        XCTAssertEqual(defaultRecord.origin.x.asNumber, provinces[p].center.x.asNumber)
        XCTAssertEqual(defaultRecord.origin.y.asNumber, provinces[p].center.y.asNumber)
    }
}
