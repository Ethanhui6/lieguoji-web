import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryCrisis632Tests: XCTestCase {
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

    private let chain = [
        16: ["v39_cb_u2_photos_excomm"], 20: ["cb1962_sino_indian_border"],
        22: ["cb1962_quarantine_blockade"], 24: ["cb1962_quarantine_in_force"],
        27: ["v39_cb_black_saturday_arkhipov", "cb1962_black_saturday_deal"],
        28: ["cb1962_public_response"]
    ]

    func testThirteenDaysFromTheActualOpening() throws {
        let engine = try start("cuban_1962")
        for day in 16...28 {
            if day > 16 { engine.advance(days: 1) }
            let r = engine.run
            XCTAssertEqual(r.life.currentDate.day.asInt, day)
            for (date, ids) in chain {
                for id in ids {
                    XCTAssertEqual(!r.regimes.firedEvents[id].isNull, date <= day, "Oct \(day) · \(id)")
                    if day == date { XCTAssertTrue(r.regimes["historyChoices"][id]["historical"].isTruthy, id) }
                }
            }
            XCTAssertTrue(r.regimes.firedEvents["cb1962_lift_quarantine"].isNull)
            XCTAssertTrue(r.regimes.firedEvents["cb1963_direct_link"].isNull)
        }
        engine.advance(days: 22)
        XCTAssertTrue(engine.run.regimes.firedEvents["cb1962_lift_quarantine"].isNull)
        engine.advance(days: 1)
        XCTAssertFalse(engine.run.regimes.firedEvents["cb1962_lift_quarantine"].isNull)
    }

    func testRejectTalksAndOpeningEscalationAfterSave() throws {
        let engine = try start("cuban_1962","decide")
        let initial = try engine.save()
        for day in 16...28 {
            if day > 16 { engine.advance(days: 1) }
            let r = engine.run
            if day == 27 {
                let sea = "v39_cb_black_saturday_arkhipov"
                XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, sea)
                XCTAssertEqual(HistoricalEvents.pendingModal(r)?.choices.count, 2)
                XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: sea, choiceIndex: 1).ok)
                XCTAssertEqual(r.life.currentDate.day.asInt, 27)
                XCTAssertEqual(r.regimes["historyChoices"][sea]["index"].asInt, 1)
                XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: sea, choiceIndex: 0).ok)
                XCTAssertEqual(r.regimes["historyChoices"][sea]["index"].asInt, 1)
            }
            if let id = chain[day]?.last, day < 28 {
                XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
                XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: day == 27 ? 1 : 0).ok, id)
            }
        }
        let saved = try NativeEngine(world: engine.save())
        saved.enableAppRules()
        saved.advance(days: 2)
        XCTAssertTrue(saved.run.regimes.firedEvents["cb1962_public_response"].isNull)
        XCTAssertFalse(saved.run.regimes["historyChoices"]["cb1962_black_saturday_deal"]["historical"].isTruthy)
        let other = try NativeEngine(world: initial)
        other.enableAppRules()
        let r = other.run
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "v39_cb_u2_photos_excomm", choiceIndex: 1).ok)
        let us = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "usa_1962"))
        let cu = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cuba_1962"))
        XCTAssertEqual(Wars.relation(r, us, cu)?.status.asString, "war")
        other.advance(days: 4)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "cb1962_sino_indian_border", choiceIndex: 0).ok)
        other.advance(days: 8)
        XCTAssertEqual(r.life.currentDate.day.asInt, 28)
        XCTAssertTrue(r.regimes.firedEvents["cb1962_quarantine_blockade"].isNull)
        XCTAssertTrue(r.regimes.firedEvents["cb1962_black_saturday_deal"].isNull)
        XCTAssertTrue(r.regimes.firedEvents["cb1962_public_response"].isNull)
        XCTAssertEqual(Wars.relation(r, us, cu)?.status.asString, "war")
    }
}
