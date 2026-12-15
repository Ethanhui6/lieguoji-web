import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryBranches632Tests: XCTestCase {
    private let richard = "v3879_crusade_richard_coronation_1189"
    private let cyprus = "v3879_crusade_cyprus_base_1191"
    private let acre = "crusade_siege_of_acre_1191"
    private let arsuf = "v3879_crusade_arsuf_battle_1191"
    private let jaffa = "crusade_treaty_of_jaffa_1192"

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func begin() throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "crusades_1187"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "crusades-631", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        options.historicalScenario = sc
        options.historicalRoute = "historical"
        options.eventControl = "decide"
        let made = try NativeCreation.generate(options, inputs: inputs, worldId: "world-crusades", runId: "crusades-631")
        let game = try NativeEngine(world: Data(made.json.utf8))
        game.enableAppRules()
        let r = game.run
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array()
        r.regimes.obsoleteEvents = .object()
        let focused: Set<String> = [richard, cyprus, acre, arsuf, jaffa]
        for event in HistoricalEvents.allEvents where event.scenarioIds.contains(sc.id) && !focused.contains(event.id) {
            r.regimes.obsoleteEvents[event.id] = JS(1)
        }
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "decide").ok)
        tick(r, 1189, 9, 30)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, richard)
        return game
    }

    private func tick(_ r: JS, _ year: Int, _ month: Int, _ day: Int) {
        r.world.day = JS(1 + DiplomacyCalendar.dayNumber((year, month, day)) - DiplomacyCalendar.dayNumber((1187, 7, 4)))
        r.life.currentDate.year = JS(year - (r.regimes.calendar.offset.safeOptionalInt ?? 0))
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        XCTAssertEqual(HistoricalEra.displayYear(r), year)
        HistoricalEvents.tickDay(r)
    }

    private func relation(_ r: JS) throws -> JS {
        let england = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "england_crusade"))
        let ayyubid = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "ayyubid"))
        return try XCTUnwrap(Wars.relation(r, england, ayyubid))
    }

    func testDecliningExpeditionSurvivesReloadAndLaterWarDoesNotSupplyConsent() throws {
        let game = try begin()
        XCTAssertTrue(HistoricalEvents.resolveChoice(game.run, eventId: richard, choiceIndex: 1).ok)
        let restored = try NativeEngine(world: game.save())
        restored.enableAppRules()
        let r = restored.run
        let choice = r.regimes["historyChoices"][richard]
        XCTAssertFalse(choice.isNull)
        XCTAssertFalse(choice["historical"].isTruthy)
        let war = try relation(r)
        war.status = JS("war")
        tick(r, 1191, 5, 31)
        tick(r, 1191, 6, 8)
        tick(r, 1191, 9, 7)
        for id in [cyprus, acre, arsuf] {
            XCTAssertTrue(r.regimes.firedEvents[id].isNull, id)
        }
        XCTAssertFalse(r.regimes.obsoleteEvents[cyprus].isNull)
        XCTAssertFalse(r.regimes.obsoleteEvents[acre].isNull)
    }

    func testAcreRequiresWarAndEgyptianDiversionStillAllowsNegotiations() throws {
        let game = try begin()
        let r = game.run
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: richard, choiceIndex: 0).ok)
        let war = try relation(r)
        XCTAssertEqual(war.status.asString, "war")
        tick(r, 1191, 5, 31)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, cyprus)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: cyprus, choiceIndex: 0).ok)
        tick(r, 1191, 6, 7)
        XCTAssertTrue(r.regimes.firedEvents[acre].isNull)
        war.status = JS("peace")
        tick(r, 1191, 6, 8)
        XCTAssertTrue(r.regimes.firedEvents[acre].isNull)
        war.status = JS("war")
        tick(r, 1191, 6, 8)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, acre)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: acre, choiceIndex: 1).ok)
        tick(r, 1191, 9, 7)
        XCTAssertTrue(r.regimes.firedEvents[arsuf].isNull)
        XCTAssertFalse(r.regimes.obsoleteEvents[arsuf].isNull)
        tick(r, 1192, 9, 1)
        XCTAssertTrue(r.regimes.firedEvents[jaffa].isNull)
        tick(r, 1192, 9, 2)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, jaffa)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: jaffa, choiceIndex: 0).ok)
        XCTAssertEqual(try relation(r).status.asString, "peace")
    }

    func testPackedAndNativeParentIdsResolveAcrossCatalogs() throws {
        let byId = HistoricalEvents.eventById
        for (id, parent) in [
            (cyprus, richard), (acre, richard), (arsuf, acre),
            ("v3879_punic_pergamon_fleet_211", "punic_macedon_pact_215bce"),
            ("v3879_fp1870_siege_of_paris", "fp1870_battle_of_sedan"),
            ("v39_kr_08_mig_alley_ussr", "v39_kr_05_pva_cross_yalu")
        ] {
            let event = try XCTUnwrap(byId[id])
            let before = try XCTUnwrap(byId[parent])
            XCTAssertEqual(event.requiresEvent, parent)
            XCTAssertTrue(event.requiresHistoricalChoice)
            XCTAssertNotNil(event.requireAtWar)
            XCTAssertTrue(before.choices.contains { !$0.isHistorical })
            XCTAssertFalse(event.scenarioIds.isDisjoint(with: before.scenarioIds))
        }
        XCTAssertEqual(byId[arsuf]?.triggerDay, 7)
        XCTAssertEqual(byId[jaffa]?.requiresEvent, acre)
        XCTAssertEqual(byId[jaffa]?.requiresHistoricalChoice, false)
        let plan = try XCTUnwrap(byId["v39_kr_17_prc_first_five_year"])
        XCTAssertNil(plan.requiresEvent)
        XCTAssertNil(plan.requireAtWar)
    }
}
