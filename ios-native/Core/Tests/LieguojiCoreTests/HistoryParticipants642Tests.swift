import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryParticipants642Tests: XCTestCase {
    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func start(_ id: String) throws -> NativeEngine {
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "theaters629-\(id)", template: "continents", count: scenario.nations.count,
            cityCount: scenario.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        options.eventControl = "historical"
        let made = try NativeCreation.generate(options, inputs: inputs, worldId: "world-\(id)", runId: "run-\(id)")
        let engine = try NativeEngine(world: Data(made.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // Use real scenario maps and event execution. Keep unrelated events out of
    // the test when advancing directly to a date instead of playing every day.
    private func focus(_ r: JS, on ids: Set<String>) {
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array()
        r.regimes.obsoleteEvents = .object()
        for event in HistoricalEvents.allEvents where !ids.contains(event.id) {
            r.regimes.obsoleteEvents[event.id] = JS(1)
        }
    }

    private func tick(_ r: JS, _ year: Int, _ month: Int, _ day: Int) throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: r.regimes.historicalScenarioId.asString))
        let start = DiplomacyCalendar.dayNumber((sc.year, sc.startMonth ?? 1, sc.startDay ?? 1))
        r.world.day = JS(1 + DiplomacyCalendar.dayNumber((year, month, day)) - start)
        r.life.currentDate.year = JS(year - (r.regimes.calendar.offset.safeOptionalInt ?? 0))
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        XCTAssertEqual(HistoricalEra.displayYear(r), year)
        HistoricalEvents.tickDay(r)
    }

    func testLectureRequiresTheSpeakerAndControlOfTheCity() throws {
        let game = try start("china_1937")
        let r = game.run
        let event = "china_protracted_war_1938"
        let party = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cpc"))
        let other = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        focus(r, on: ["china_red_army_reorganization_1937", event])
        try tick(r, 1937, 8, 25)
        let baseline = game.save()
        let leader = try XCTUnwrap(HistoricalTransitions.leader(r, party))
        leader.isAlive = JS(false)
        try tick(r, 1938, 5, 26)
        XCTAssertTrue(r.regimes.firedEvents[event].isNull)
        XCTAssertTrue(r.regimes["historyDivergence"][event].reason.asString.contains("毛泽东"))
        XCTAssertFalse(NationalSpirits.has(r, nationId: party, spiritId: "spirit_protracted_war_guerrilla"))
        let occupied = try NativeEngine(world: baseline)
        occupied.enableAppRules()
        let changed = occupied.run
        let cities = changed.world.provinces.asArray.filter { $0.name.asString.contains("延安") }
        XCTAssertFalse(cities.isEmpty)
        for city in cities { city.controller = JS(other) }
        try tick(changed, 1938, 5, 26)
        XCTAssertTrue(changed.regimes.firedEvents[event].isNull)
        XCTAssertFalse(NationalSpirits.has(changed, nationId: party, spiritId: "spirit_protracted_war_guerrilla"))
    }

    func testChangingThePresidentStopsTheNamedBroadcastAndItsFollowup() throws {
        let game = try start("cuban_1962")
        let r = game.run
        let us = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "usa_1962"))
        let first = try XCTUnwrap(HistoricalTransitions.leader(r, us))
        // The scheduled succession opens in 1963. A player may instead choose an incumbent today.
        let successor = try XCTUnwrap(r.kin.persons.objectValues.first {
            $0.stateId.asInt == first.stateId.asInt && $0.identity.name.optionalString == "林登·约翰逊"
        })
        _ = People.appointKnownPerson(r, us, successor, cause: "abdication")
        XCTAssertEqual(HistoricalTransitions.leader(r, us)?.identity.name.optionalString, "林登·约翰逊")
        let saved = try NativeEngine(world: game.save())
        saved.enableAppRules()
        saved.advance(days: 10)
        let state = saved.run.regimes
        XCTAssertTrue(state.firedEvents["cb1962_quarantine_blockade"].isNull)
        XCTAssertTrue(state.firedEvents["cb1962_quarantine_in_force"].isNull)
        XCTAssertTrue(state["historyDivergence"]["cb1962_quarantine_blockade"].reason.asString.contains("肯尼迪"))
        XCTAssertFalse(state.firedEvents["cb1962_sino_indian_border"].isNull)
    }

    func testOfficialConditionsResolveWithinEveryScenario() {
        let audit = HistoricalEvents.validateCatalog()
        XCTAssertTrue(audit.issues.isEmpty, String(describing: audit.issues.prefix(5)))
    }
}
