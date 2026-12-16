import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryChoices642Tests: XCTestCase {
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


    private func entry(_ game: NativeEngine, _ id: String) throws -> HistoricalEvents.DecisionSnapshot {
        let all = HistoricalEvents.upcomingEventStatuses(game.run).filter { $0.id == id }
        XCTAssertEqual(all.count, 1)
        return try XCTUnwrap(all.first?.decision)
    }

    func testPendingDecisionActualLabelRepeatTapAndSavedBranch() throws {
        let game = try start("cuban_1962", "decide")
        let id = "v39_cb_u2_photos_excomm"
        let before = try entry(game, id)
        XCTAssertTrue(before.awaiting)
        XCTAssertNil(before.title)
        let r = game.run
        let title = try XCTUnwrap(r.regimes.pendingEvent.choices[1].title.optionalString)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 1).ok)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).ok)
        let result = try entry(game, id)
        XCTAssertFalse(result.awaiting)
        XCTAssertEqual(result.title, title)
        XCTAssertEqual(result.historical, false)
        XCTAssertEqual(result.manual, true)
        XCTAssertEqual(result.day, 0)
        let copy = try NativeEngine(world: game.save())
        copy.enableAppRules()
        copy.advance(days: 4)
        XCTAssertTrue(HistoricalEvents.resolveChoice(copy.run, eventId: "cb1962_sino_indian_border", choiceIndex: 0).ok)
        copy.advance(days: 8)
        let blocked = try entry(copy, "cb1962_quarantine_blockade")
        XCTAssertNotNil(blocked.reason)
        XCTAssertNotNil(blocked.delayedDay)
        XCTAssertNil(blocked.title)
        XCTAssertEqual(try entry(copy, id), result)
        let reopened = try NativeEngine(world: copy.save())
        reopened.enableAppRules()
        XCTAssertEqual(try entry(reopened, "cb1962_quarantine_blockade"), blocked)
        let other = try start("cuban_1962")
        XCTAssertEqual(try entry(other, id).manual, false)
        XCTAssertEqual(try entry(other, id).historical, true)
        XCTAssertEqual(try entry(game, id), result)
    }

    func testChangesSurviveArchiveTurnoverAndOldRecordsDoNotInventAuthorship() throws {
        let game = try start("sengoku_1560")
        let id = "okehazama_1560"
        let result = try entry(game, id)
        XCTAssertEqual(result.changes.count, 1)
        XCTAssertTrue(result.changes.first?.contains("今川义元身故，今川氏真接任") == true)
        let r = game.run
        for i in 0..<2800 {
            _ = People.announce(r, kind: "event", text: "年记 \(i)", reason: "后续", nations: [], province: nil)
        }
        let saved = try NativeEngine(world: game.save())
        saved.enableAppRules()
        XCTAssertEqual(try entry(saved, id), result)
        let old = saved.run.regimes["historyChoices"][id]
        old["title"] = .null
        old["manual"] = .null
        old["changes"] = .null
        let earlier = try entry(saved, id)
        XCTAssertNil(earlier.manual)
        XCTAssertTrue(earlier.changes.isEmpty)
        XCTAssertEqual(earlier.title, result.title)
        old["index"] = JS(999)
        XCTAssertNil(try entry(saved, id).title)
        saved.run.regimes["historyChoices"] = .null
        XCTAssertNil(HistoricalEvents.upcomingEventStatuses(saved.run).first { $0.id == id }?.decision)
    }
}
