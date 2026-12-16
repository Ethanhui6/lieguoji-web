import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryFronts642Tests: XCTestCase {
    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func start(_ id: String, mode: String = "historical") throws -> NativeEngine {
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "fronts636-\(id)", template: "continents", count: scenario.nations.count,
            cityCount: scenario.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        options.eventControl = mode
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

    private let reform = "china_red_army_reorganization_1937"
    private let july = "marco_polo_1937"
    private let bridge = "v3904_c37_lugouqiao"
    private let shanghai = "v3904_c37_songhu"
    private let move = "v642_c37_chongqing_1937"
    private let hundred = "v3904_c37_hundred_regiments"

    private func cities(_ r: JS, _ names: String...) throws -> [JS] {
        var ctx = HistoricalEvents.ConditionEvalContext(r: r, curYear: 1937, curMonth: 11)
        let cities = ctx.matchingProvinces(keywords: names)
        _ = try XCTUnwrap(cities.first, names.joined(separator: "/"))
        return cities
    }

    private func decide(_ r: JS, _ id: String, _ index: Int) throws {
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: index).ok)
        XCTAssertEqual(r.regimes["historyChoices"][id]["index"].safeOptionalInt, index)
    }

    func testRefusingTangguAndXianSurvivesReloadAndJulyMobilization() throws {
        let game = try start("china_1931")
        let r = game.run
        let wall = "great_wall_1933"
        let tanggu = "tanggu_truce_1933"
        let xian = "xian_incident_1936"
        focus(r, on: [wall, tanggu, xian, july, reform])
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let cpc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cpc"))
        try cities(r, "沈阳")[0].controller = JS(japan)
        try tick(r, 1933, 3, 9)
        XCTAssertEqual(Wars.relation(r, japan, roc)?.status.asString, "war")
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "decide").ok)
        try tick(r, 1933, 5, 31)
        try decide(r, tanggu, 1)
        XCTAssertEqual(Wars.relation(r, japan, roc)?.status.asString, "war")
        Wars.relation(r, roc, cpc)?.status = JS("war")
        try tick(r, 1936, 12, 12)
        try decide(r, xian, 1)
        let saved = try NativeEngine(world: game.save())
        saved.enableAppRules()
        let s = saved.run
        let count = s.world.armies.length
        try tick(s, 1937, 7, 7)
        try decide(s, july, 0)
        XCTAssertEqual(s.world.armies.length, count)
        XCTAssertEqual(Wars.relation(s, japan, roc)?.status.asString, "war")
        XCTAssertEqual(Wars.relation(s, roc, cpc)?.status.asString, "war")
        XCTAssertFalse(HistoricalEvents.isWarLocked(s, a: japan, b: cpc))
        XCTAssertFalse(UnitedFront.shareFront(s, roc, cpc))
        Wars.relation(s, roc, cpc)?.status = JS("peace")
        try tick(s, 1937, 8, 25)
        XCTAssertTrue(s.regimes.firedEvents[reform].isNull)
        XCTAssertNotEqual(Wars.relation(s, japan, cpc)?.status.asString, "war")
    }

    func testSettlementAllowsTransitThenReorganizationWithoutNewArmies() throws {
        let game = try start("china_1931")
        let r = game.run
        let xian = "xian_incident_1936"
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let cpc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cpc"))
        focus(r, on: [xian, july, reform])
        Wars.relation(r, roc, cpc)?.status = JS("war")
        try cities(r, "沈阳")[0].controller = JS(japan)
        try tick(r, 1936, 12, 12)
        XCTAssertTrue(r.regimes["historyChoices"][xian]["historical"].isTruthy)
        XCTAssertNotEqual(Wars.relation(r, roc, cpc)?.status.asString, "war")
        try tick(r, 1937, 7, 7)
        XCTAssertTrue(r.regimes["historyChoices"][july]["historical"].isTruthy)
        XCTAssertTrue(UnitedFront.shareFront(r, roc, cpc))
        XCTAssertTrue(RunWindow.access(r, roc, cpc))
        XCTAssertTrue(HistoricalEvents.isWarLocked(r, a: japan, b: roc))
        XCTAssertFalse(HistoricalEvents.isWarLocked(r, a: japan, b: cpc))
        XCTAssertNotEqual(Wars.relation(r, japan, cpc)?.status.asString, "war")
        let count = r.world.armies.length
        try tick(r, 1937, 8, 25)
        XCTAssertTrue(r.regimes["historyChoices"][reform]["historical"].isTruthy)
        XCTAssertTrue(HistoricalEvents.isWarLocked(r, a: japan, b: cpc))
        XCTAssertEqual(Wars.relation(r, japan, cpc)?.status.asString, "war")
        XCTAssertEqual(r.world.armies.length, count)
    }

    func testAlternateJulyDecisionDoesNotStartShanghaiOrReorganization() throws {
        let game = try start("china_1937", mode: "decide")
        let r = game.run
        try decide(r, bridge, 1)
        focus(r, on: [shanghai, reform])
        try tick(r, 1937, 8, 25)
        for id in [shanghai, reform] {
            XCTAssertTrue(r.regimes.firedEvents[id].isNull)
            XCTAssertFalse(r.regimes.obsoleteEvents[id].isNull)
        }
    }

    func testHundredRegimentsRequiresReorganizationAndCurrentNorthernWar() throws {
        let game = try start("china_1937")
        let r = game.run
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let cpc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cpc"))
        focus(r, on: [reform, hundred])
        try cities(r, "北平", "天津")[0].controller = JS(japan)
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "decide").ok)
        try tick(r, 1937, 8, 25)
        let initial = try game.save()
        try decide(r, reform, 1)
        let saved = try NativeEngine(world: game.save())
        saved.enableAppRules()
        Wars.relation(saved.run, japan, cpc)?.status = JS("war")
        try tick(saved.run, 1940, 8, 20)
        XCTAssertTrue(saved.run.regimes.firedEvents[hundred].isNull)
        XCTAssertFalse(saved.run.regimes.obsoleteEvents[hundred].isNull)
        let agreed = try NativeEngine(world: initial)
        agreed.enableAppRules()
        let s = agreed.run
        try decide(s, reform, 0)
        let conflict = try XCTUnwrap(Wars.relation(s, japan, cpc))
        XCTAssertEqual(conflict.status.asString, "war")
        try tick(s, 1940, 8, 19)
        XCTAssertTrue(s.regimes.firedEvents[hundred].isNull)
        conflict.status = JS("peace")
        try tick(s, 1940, 8, 20)
        XCTAssertTrue(s.regimes.firedEvents[hundred].isNull)
        conflict.status = JS("war")
        try tick(s, 1940, 8, 20)
        try decide(s, hundred, 0)
    }

    func testRelocationRequiresShanghaiPressureAndSafeDestinationAndPaysOnce() throws {
        let game = try start("china_1937")
        let r = game.run
        let bay = "v3904_c37_jinshanwei"
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let sichuan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "sichuan"))
        let destination = try cities(r, "重庆")
        let coast = try cities(r, "上海", "吴淞", "宝山")
        focus(r, on: [shanghai, bay, move])
        for p in coast { p.controller = JS(japan) }
        try tick(r, 1937, 8, 13)
        XCTAssertTrue(r.regimes.firedEvents[shanghai].isNull)
        for p in coast { p.controller = JS(roc) }
        try tick(r, 1937, 8, 13)
        XCTAssertTrue(r.regimes["historyChoices"][shanghai]["historical"].isTruthy)
        let industry = r.regimes.hoi4.nations[roc]
        let bonus = industry.eventICBonus.asNumber
        try tick(r, 1937, 11, 5)
        XCTAssertTrue(r.regimes["historyChoices"][bay]["historical"].isTruthy)
        XCTAssertEqual(industry.eventICBonus.asNumber, bonus)
        try cities(r, "上海")[0].controller = JS(japan)
        for p in destination { p.controller = JS(japan) }
        try tick(r, 1937, 11, 20)
        XCTAssertTrue(r.regimes.firedEvents[move].isNull)
        for p in destination { p.controller = JS(sichuan) }
        let relation = try XCTUnwrap(Wars.relation(r, roc, sichuan))
        relation.status = JS("war")
        try tick(r, 1937, 11, 20)
        XCTAssertTrue(r.regimes.firedEvents[move].isNull)
        relation.status = JS("peace")
        r.finance.nations[roc].gold = JS(1000)
        r.finance.nations[roc].goldPerMonth = JS(100)
        try tick(r, 1937, 11, 20)
        XCTAssertTrue(r.regimes["historyChoices"][move]["historical"].isTruthy)
        XCTAssertTrue(NationalSpirits.has(r, nationId: roc, spiritId: "spirit_chongqing_war_capital"))
        XCTAssertTrue(destination.allSatisfy { $0.controller.asString == sichuan })
        XCTAssertEqual(r.finance.nations[roc].gold.asNumber, 800)
        XCTAssertEqual(industry.eventICBonus.asNumber, bonus + 12)
        try tick(r, 1937, 11, 21)
        XCTAssertEqual(industry.eventICBonus.asNumber, bonus + 12)
        XCTAssertEqual(r.finance.nations[roc].gold.asNumber, 800)
    }

    func testShanghaiRefusalAndCeasefireEachPreventAutomaticRelocation() throws {
        let game = try start("china_1937")
        let r = game.run
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        focus(r, on: [shanghai, move])
        try cities(r, "上海")[0].controller = JS(roc)
        try cities(r, "重庆")[0].controller = JS(roc)
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "decide").ok)
        try tick(r, 1937, 8, 13)
        let before = try game.save()
        try decide(r, shanghai, 1)
        try cities(r, "上海")[0].controller = JS(japan)
        try tick(r, 1937, 11, 20)
        XCTAssertTrue(r.regimes.firedEvents[move].isNull)
        XCTAssertFalse(r.regimes.obsoleteEvents[move].isNull)
        let saved = try NativeEngine(world: before)
        saved.enableAppRules()
        let s = saved.run
        try decide(s, shanghai, 0)
        try cities(s, "上海")[0].controller = JS(japan)
        let relation = try XCTUnwrap(Wars.relation(s, japan, roc))
        relation.status = JS("peace")
        try tick(s, 1937, 11, 20)
        XCTAssertTrue(s.regimes.firedEvents[move].isNull)
        XCTAssertTrue(s.regimes.obsoleteEvents[move].isNull)
        relation.status = JS("war")
        try tick(s, 1937, 11, 21)
        let bonus = s.regimes.hoi4.nations[roc].eventICBonus.asNumber
        try decide(s, move, 1)
        XCTAssertFalse(NationalSpirits.has(s, nationId: roc, spiritId: "spirit_chongqing_war_capital"))
        XCTAssertEqual(s.regimes.hoi4.nations[roc].eventICBonus.asNumber, bonus)
    }

    func testOldWorldWithoutDecisionJournalDoesNotRequireAnInventedChoice() throws {
        let r = JS.object()
        r.regimes = .object()
        r.regimes.historicalScenarioId = JS("china_1931")
        let event = try XCTUnwrap(HistoricalEvents.eventById[reform])
        XCTAssertNil(HistoricalEvents.branchBlock(r, event))
        r.regimes["historyRevision"] = JS(624)
        r.regimes["historyChoices"] = .object()
        XCTAssertNotNil(HistoricalEvents.branchBlock(r, event))
        let chosen = JS.object()
        chosen["historical"] = JS(true)
        r.regimes["historyChoices"][july] = chosen
        XCTAssertNotNil(HistoricalEvents.branchBlock(r, event))
        let early = JS.object()
        early["index"] = JS(1)
        r.regimes["historyChoices"]["early_united_front_1934"] = early
        XCTAssertNil(HistoricalEvents.branchBlock(r, event))
        r.regimes.historicalScenarioId = JS("china_1937")
        XCTAssertNotNil(HistoricalEvents.branchBlock(r, event))
        r.regimes["historyChoices"][bridge] = chosen
        XCTAssertNil(HistoricalEvents.branchBlock(r, event))
    }

    func testWuhanMustChangeHandsAndWestHunanMustBeReachableFrom1937() throws {
        let game = try start("china_1937")
        let r = game.run
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let wuhan = "v181_wuhan_stalemate_1938"
        let west = "xuefeng_1945"
        focus(r, on: [wuhan, west])
        let citiesInHubei = try cities(r, "武汉", "武昌", "汉口")
        for p in citiesInHubei { p.controller = JS(roc) }
        try tick(r, 1938, 10, 25)
        XCTAssertTrue(r.regimes.firedEvents[wuhan].isNull)
        citiesInHubei[0].controller = JS(japan)
        try tick(r, 1938, 10, 25)
        XCTAssertTrue(r.regimes["historyChoices"][wuhan]["historical"].isTruthy)
        XCTAssertTrue(NationalSpirits.has(r, nationId: japan, spiritId: "spirit_overextended_china_quagmire"))
        try cities(r, "长沙", "衡阳", "邵阳")[0].controller = JS(japan)
        try tick(r, 1945, 4, 10)
        XCTAssertTrue(r.regimes["historyChoices"][west]["historical"].isTruthy)
    }
}
