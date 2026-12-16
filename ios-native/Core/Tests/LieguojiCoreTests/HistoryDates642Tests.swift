import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryDates642Tests: XCTestCase {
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

    private let queen = "v39_vc_01_queen_victoria"
    private let smoke = "v39_vc_03_humen_opium"
    private let blockade = "v642_vc_pearl_estuary"
    private let alex = "v642_vc_alexander"

    func testVictoriaAccedesOnceAndDoesNotBecomeHerUnclesChild() throws {
        let game = try start("victorian_1836")
        let r = game.run
        let britain = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "britain"))
        let king = try XCTUnwrap(HistoricalTransitions.leader(r, britain))
        XCTAssertEqual(king.identity.name.optionalString, "威廉四世")
        let pid = try XCTUnwrap(r.regimes.historicalSuccessors[britain][0].personId.safeOptionalInt)
        let heiress = try XCTUnwrap(People.person(r, pid))
        XCTAssertEqual(heiress.gender.safeOptionalInt, 1)
        XCTAssertEqual(heiress.identity.name.optionalString, "维多利亚")
        XCTAssertNotEqual(heiress.fatherId.safeOptionalInt, king.id.safeOptionalInt)
        XCTAssertEqual(heiress.historicalTitle.optionalString, "肯特的维多利亚公主")
        focus(r, on: [queen, alex])
        try tick(r, 1837, 6, 19)
        XCTAssertTrue(r.regimes.firedEvents[queen].isNull)
        let original = try game.save()
        try tick(r, 1837, 6, 20)
        XCTAssertEqual(HistoricalTransitions.leader(r, britain)?.id.safeOptionalInt, pid)
        XCTAssertFalse(king.isAlive.isTruthy)
        XCTAssertEqual(heiress.identity.name.optionalString, "维多利亚女王")
        XCTAssertEqual(heiress.historicalTitle.optionalString, "联合王国女王")
        XCTAssertEqual(r.regimes["historyChoices"][queen]["changes"].length, 1)
        let next = try NativeEngine(world: game.save())
        next.enableAppRules()
        try tick(next.run, 1855, 3, 2)
        let ru = try XCTUnwrap(HistoricalEvents.nationId(next.run, specId: "russia"))
        XCTAssertEqual(HistoricalTransitions.leader(next.run, ru)?.identity.name.optionalString, "亚历山大二世")
        XCTAssertEqual(HistoricalTransitions.leader(next.run, britain)?.id.safeOptionalInt, pid)
        let changed = try NativeEngine(world: original)
        changed.enableAppRules()
        try XCTUnwrap(People.person(changed.run, pid)).isAlive = JS(false)
        try tick(changed.run, 1837, 6, 20)
        XCTAssertTrue(changed.run.regimes.firedEvents[queen].isNull)
        XCTAssertEqual(HistoricalTransitions.leader(changed.run, britain)?.identity.name.optionalString, "威廉四世")
    }

    func testDecliningAccessionLeavesNoAutomaticReformAfterReload() throws {
        let game = try start("victorian_1836")
        let r = game.run
        let reform = "v39_vc_14_russia_serf_emancipation"
        let ru = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "russia"))
        focus(r, on: [alex, reform])
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "decide").ok)
        try tick(r, 1855, 3, 2)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, alex)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: alex, choiceIndex: 1).ok)
        let saved = try NativeEngine(world: game.save())
        saved.enableAppRules()
        try tick(saved.run, 1861, 3, 3)
        XCTAssertEqual(HistoricalTransitions.leader(saved.run, ru)?.identity.name.optionalString, "尼古拉一世")
        XCTAssertFalse(saved.run.regimes["historyChoices"][alex]["historical"].isTruthy)
        XCTAssertTrue(saved.run.regimes.firedEvents[reform].isNull)
        XCTAssertFalse(saved.run.regimes.obsoleteEvents[reform].isNull)
        XCTAssertNotNil(HistoricalEvents.upcomingEventStatuses(saved.run).first { $0.id == reform }?.decision?.reason)
    }

    func testHumenDoesNotStartWarAndAnAlternativeDoesNotTriggerTheBlockade() throws {
        let game = try start("victorian_1836")
        let r = game.run
        let britain = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "britain"))
        let qing = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "qing"))
        focus(r, on: [smoke, blockade])
        try tick(r, 1839, 6, 2)
        XCTAssertTrue(r.regimes.firedEvents[smoke].isNull)
        let original = try game.save()
        try tick(r, 1839, 6, 3)
        XCTAssertFalse(r.regimes.firedEvents[smoke].isNull)
        XCTAssertNotEqual(Wars.relation(r, britain, qing)?.status.optionalString, "war")
        let restored = try NativeEngine(world: game.save())
        restored.enableAppRules()
        try tick(restored.run, 1840, 5, 31)
        XCTAssertTrue(restored.run.regimes.firedEvents[blockade].isNull)
        try tick(restored.run, 1840, 6, 1)
        XCTAssertFalse(restored.run.regimes.firedEvents[blockade].isNull)
        XCTAssertEqual(Wars.relation(restored.run, britain, qing)?.status.optionalString, "war")
        let changed = try NativeEngine(world: original)
        changed.enableAppRules()
        XCTAssertTrue(HistoricalEvents.setEventControl(changed.run, mode: "decide").ok)
        try tick(changed.run, 1839, 6, 3)
        XCTAssertEqual(HistoricalEvents.pendingModal(changed.run)?.id, smoke)
        XCTAssertTrue(HistoricalEvents.resolveChoice(changed.run, eventId: smoke, choiceIndex: 1).ok)
        try tick(changed.run, 1840, 6, 1)
        XCTAssertTrue(changed.run.regimes.firedEvents[blockade].isNull)
        XCTAssertFalse(changed.run.regimes.obsoleteEvents[blockade].isNull)
        XCTAssertNotEqual(Wars.relation(changed.run, britain, qing)?.status.optionalString, "war")
    }

    func testCalendarAndArtworkAcrossScenarios() throws {
        XCTAssertTrue(HistoricalRoster.establishesParent("孙权之子", name: "孙权", title: "吴王"))
        XCTAssertTrue(HistoricalRoster.establishesParent("腓特烈·威廉三世之子", name: "腓特烈·威廉三世", title: "国王"))
        XCTAssertFalse(HistoricalRoster.establishesParent("威廉四世的侄女，肯特公爵爱德华之女", name: "威廉四世", title: "国王"))
        for (event, day) in [("v39_vc_08_black_ships_japan", 8), ("v642_vc_kanagawa",31),
                             ("v39_vc_10_us_railroad_boom",1), ("v642_vc_promontory",10),
                             ("v3885_cb_berlin_reassurance",26), ("v3885_cb_tokyo_revival_1964",1),
                             ("v39_vc_12_suez_canal_1869",17), ("yalta_conference_1945",4),
                             ("v39_e44_14_yalta_conference",4), ("v181_free_france_resistance_1941",18),
                             ("fp1870_battle_of_sedan",2), ("fp1870_versailles_german_empire",18)] {
            XCTAssertEqual(HistoricalEvents.eventById[event]?.triggerDay, day, event)
        }
        XCTAssertFalse(HistoricalEvents.illustrationFits(eventId: smoke, key: "event_chibi_208"))
        XCTAssertFalse(HistoricalEvents.illustrationFits(eventId: "fp1870_battle_of_sedan", key: "scroll_verdun_1916"))
        XCTAssertTrue(HistoricalEvents.illustrationFits(eventId: "anshi_755", key: "scroll_anshi_755"))
        XCTAssertTrue(HistoricalEvents.illustrationFits(eventId: "okehazama_1560", key: "event_sengoku_gun"))
        XCTAssertTrue(HistoricalEvents.illustrationFits(eventId: "custom", key: "custom_art"))
        let protected = HistoricalEvents.allEvents.filter { !HistoricalEvents.illustrationFits(eventId: $0.id, key: $0.illustration) }
        print("跨年代和地区插图回退", protected.count)
        XCTAssertTrue(HistoricalEvents.validateCatalog().issues.isEmpty)
    }

    func testJiawuOpeningNegotiationPeaceAndReformUseSeparateDates() throws {
        let game = try start("jiawu_1894")
        let r = game.run
        let dates: [(String, Int, Int, Int)] = [
            ("v3885_jw_pungdo_declaration", 1894, 8, 1),
            ("jw650_pyongyang_1894", 1894, 9, 15),
            ("jw1894_yellow_sea_battle", 1894, 9, 17),
            ("jw1894_pyongyang_yalu_front", 1894, 10, 24),
            ("jw1894_weihaiwei_last_stand", 1895, 2, 15),
            ("jw650_shimonoseki_talks", 1895, 3, 20),
            ("v3885_jw_shimonoseki_taiwan", 1895, 4, 17),
            ("jw650_petition_1895", 1895, 5, 2),
            ("jw1894_wuxu_modernization", 1898, 6, 11),
            ("jw650_wuxu_coup", 1898, 9, 21)
        ]
        focus(r, on: Set(dates.map { $0.0 }))
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan_1894"))
        for (id, year, month, day) in dates {
            // Dates alone never imply conquest. Verify the block first,
            // then reproduce the territorial prerequisite on the real map.
            if id == "jw1894_pyongyang_yalu_front" || id == "jw1894_weihaiwei_last_stand" {
                try tick(r, year, month, day)
                XCTAssertTrue(r.regimes.firedEvents[id].isNull, id)
                var ctx = HistoricalEvents.ConditionEvalContext(r: r, curYear: year, curMonth: month)
                let city = year == 1894 ? "平壤" : "旅顺"
                let province = try XCTUnwrap(ctx.matchingProvinces(keywords: [city]).first, city)
                province.controller = JS(japan)
                try tick(r, year, month, day + 1)
            } else if id.hasPrefix("jw650_") || id == "jw1894_wuxu_modernization" {
                try tick(r, year, month, day - 1)
                XCTAssertTrue(r.regimes.firedEvents[id].isNull, id)
            }
            if id != "jw1894_pyongyang_yalu_front" && id != "jw1894_weihaiwei_last_stand" {
                try tick(r, year, month, day)
            }
            XCTAssertTrue(r.regimes["historyChoices"][id]["historical"].isTruthy,
                id + (r.regimes["historyDivergence"][id].reason.optionalString ?? ""))
        }
        let restored = try NativeEngine(world: game.save())
        restored.enableAppRules()
        let w = restored.run
        for (id, _, _, _) in dates {
            XCTAssertTrue(w.regimes["historyChoices"][id]["historical"].isTruthy, id)
        }
        w.regimes["historyChoices"]["jw1894_wuxu_modernization"]["historical"] = JS(false)
        XCTAssertNotNil(HistoricalEvents.branchBlock(w, try XCTUnwrap(HistoricalEvents.eventById["jw650_wuxu_coup"])))
    }
}
