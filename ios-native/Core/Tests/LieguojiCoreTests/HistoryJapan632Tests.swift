import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryJapan632Tests: XCTestCase {
    private func start(_ id: String, _ control: String = "historical") throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var opt = NativeCreation.Options(seed: "history-\(id)", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = control
        let made = try NativeCreation.generate(opt, inputs: inputs, worldId: id, runId: "new-\(id)")
        let game = try NativeEngine(world: Data(made.json.utf8))
        game.enableAppRules()
        return game
    }
    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    func testOkehazamaBothChoicesAndHonnojiSuccession() throws {
        let game = try start("sengoku_1560", "decide")
        let r = game.run
        let imagawa = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "imagawa"))
        let oda = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "oda"))
        let matsu = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "matsudaira"))
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, "okehazama_1560")
        let original = try game.save()
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "okehazama_1560", choiceIndex: 1).ok)
        XCTAssertEqual(HistoricalTransitions.leader(r, imagawa)?.identity.name.optionalString, "今川义元")
        XCTAssertEqual(Vassals.overlord(r, matsu), imagawa)
        let alt = try NativeEngine(world: game.save())
        alt.enableAppRules()
        XCTAssertNotNil(HistoricalEvents.branchBlock(alt.run, try XCTUnwrap(HistoricalEvents.eventById["kiyosu_alliance_1562"])))

        let restored = try NativeEngine(world: original)
        restored.enableAppRules()
        let w = restored.run
        let former = try XCTUnwrap(HistoricalTransitions.leader(w, imagawa))
        XCTAssertTrue(HistoricalEvents.resolveChoice(w, eventId: "okehazama_1560", choiceIndex: 0).ok)
        XCTAssertFalse(former.isAlive.isTruthy)
        XCTAssertEqual(HistoricalTransitions.leader(w, imagawa)?.identity.name.optionalString, "今川氏真")
        XCTAssertNil(Vassals.overlord(w, matsu))
        // Jump the calendar, leaving all unrelated events resolved to isolate this succession.
        w.life.currentDate.year = JS(23)
        w.life.currentDate.month = JS(6)
        w.life.currentDate.day = JS(2)
        w.world.day = JS(8050)
        for event in HistoricalEvents.allEvents where event.scenarioIds.contains("sengoku_1560") && event.id != "honnoji_1582" {
            w.regimes.firedEvents[event.id] = JS(1)
        }
        HistoricalEvents.tickDay(w)
        XCTAssertEqual(HistoricalEvents.pendingModal(w)?.id, "honnoji_1582")
        let before = try restored.save()
        XCTAssertTrue(HistoricalEvents.resolveChoice(w, eventId: "honnoji_1582", choiceIndex: 1).ok)
        XCTAssertEqual(HistoricalTransitions.leader(w, oda)?.identity.name.optionalString, "织田信长")
        let historical = try NativeEngine(world: before)
        historical.enableAppRules()
        let final = historical.run
        XCTAssertTrue(HistoricalEvents.resolveChoice(final, eventId: "honnoji_1582", choiceIndex: 0).ok)
        XCTAssertEqual(HistoricalTransitions.leader(final, oda)?.identity.name.optionalString, "织田秀信")
        XCTAssertFalse(final.regimes.historicalSuccessors[oda].asArray.contains { $0.name.asString == "织田信忠" })
        XCTAssertTrue(HistoricalTransitions.mismatch(final, event: "honnoji_1582"))
    }
}
