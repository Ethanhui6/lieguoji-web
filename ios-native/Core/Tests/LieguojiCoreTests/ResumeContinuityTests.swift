import Foundation
import XCTest
@testable import LieguojiCore

final class ResumeContinuityTests: XCTestCase {
    private func open(_ fixture: String) throws -> NativeEngine {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = dir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
                                      nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
                                      cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json")))
        let e = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/" + fixture + ".json")))
        e.enableAppRules()
        return e
    }

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        NativeWorldStore.clearSharedCache()
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    func testScheduleSurvivesStoreEvictionAndBorderChange() throws {
        let e = try open("bridge-world")
        let r = e.run
        r.regimes.delete("nobilitySchedule") // Older saves have no cadence stamp.
        r.world.day = JS(30)
        XCTAssertTrue(NativeWorldStore.shared(for: r).shouldRunNobilityToday(r))
        NativeWorldStore.clearSharedCache()
        XCTAssertFalse(NativeWorldStore.shared(for: r).shouldRunNobilityToday(r))
        r.world.day = JS(31)
        XCTAssertFalse(NativeWorldStore.shared(for: r).shouldRunNobilityToday(r))
        let province = r.world.provinces[0]
        let next = try XCTUnwrap(r.world.nations.asArray.first { $0.id.asString != province.controller.asString })
        province.controller = next.id
        XCTAssertTrue(NativeWorldStore.shared(for: r).shouldRunNobilityToday(r, soa: WorldSoA(r)))
        XCTAssertFalse(NativeWorldStore.shared(for: r).shouldRunNobilityToday(r, soa: WorldSoA(r)))
    }

    private func checkResume(_ fixture: String, extraDays: Int) throws {
        let engine = try open(fixture)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        _ = engine.gameState(includeLabels: false, slim: false)
        for _ in 0..<30 {
            engine.advance(days: 1)
            _ = engine.gameState(includeLabels: false, slim: false)
        }
        let save = engine.save()
        func nextDay(_ e: NativeEngine) throws -> Data {
            e.advance(days: 1)
            return try encoder.encode(e.gameState(includeLabels: false, slim: false))
        }
        let expected = try (0..<extraDays).map { _ in try nextDay(engine) }
        let reopened = try NativeEngine(world: save)
        reopened.enableAppRules()
        for (offset, snapshot) in expected.enumerated() {
            let actual = try nextDay(reopened)
            guard actual == snapshot else {
                XCTFail("\(fixture) diverged on simulated day \(31 + offset) after saving on day 30.")
                return
            }
        }
    }

    func testEconomyAndHistoryAfterResume() throws {
        try checkResume("big-world", extraDays: 21)
    }

    func testReciprocalFrontAfterResume() throws {
        try checkResume("bridge-world", extraDays: 6)
    }
}
