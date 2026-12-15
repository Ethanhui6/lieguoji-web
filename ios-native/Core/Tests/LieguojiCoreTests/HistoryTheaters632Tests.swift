import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryTheaters632Tests: XCTestCase {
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

    func testJapaneseCalendarRequiresTheWesternMarchAndContinuedWar() throws {
        let engine = try start("sengoku_1560")
        let r = engine.run
        let march = "shingen_west_march_1572"
        let battle = "mikata_ga_hara_1572"
        let takeda = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "takeda"))
        let tokugawa = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "matsudaira"))
        let event = try XCTUnwrap(HistoricalEvents.eventById[battle])
        XCTAssertTrue(event.dateLabel.contains("旧历"))
        XCTAssertEqual(event.triggerDay, 22)
        XCTAssertEqual(event.requiresEvent, march)
        XCTAssertTrue(event.requiresHistoricalChoice)
        focus(r, on: [march, battle])
        try tick(r, 1572, 10, 1)
        XCTAssertTrue(r.regimes["historyChoices"][march]["historical"].isTruthy)
        let relation = try XCTUnwrap(Wars.relation(r, takeda, tokugawa))
        XCTAssertEqual(relation.status.asString, "war")
        try tick(r, 1572, 12, 21)
        XCTAssertTrue(r.regimes.firedEvents[battle].isNull)
        relation.status = JS("peace")
        try tick(r, 1572, 12, 22)
        XCTAssertTrue(r.regimes.firedEvents[battle].isNull)
        relation.status = JS("war")
        try tick(r, 1572, 12, 22)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, battle)
        XCTAssertTrue(r.regimes["historyChoices"][battle]["historical"].isTruthy)
        let receipt = r.regimes.firedEvents[battle].safeOptionalInt
        XCTAssertNotNil(receipt)
        try tick(r, 1572, 12, 23)
        XCTAssertEqual(r.regimes.firedEvents[battle].safeOptionalInt, receipt)
    }

    func testJapaneseSeaBattleDoesNotFollowCancelledPreparations() throws {
        let r = JS.object()
        r.regimes = .object()
        r.regimes["historyRevision"] = JS(624)
        r.regimes["historyChoices"] = .object()
        r.regimes["historyBackground"] = .object()
        let prep = "v39_sgk_kizugawaguchi_ironclad"
        let battle = try XCTUnwrap(HistoricalEvents.eventById["kizugawaguchi_ironclad_1578"])
        XCTAssertEqual(battle.requiresEvent, prep)
        XCTAssertEqual(battle.triggerYear, 1578)
        XCTAssertEqual(battle.triggerMonth, 11)
        XCTAssertEqual(battle.triggerDay, 6)
        XCTAssertNotNil(HistoricalEvents.branchBlock(r, battle))
        let decision = JS.object()
        decision["historical"] = JS(false)
        r.regimes["historyChoices"][prep] = decision
        XCTAssertNotNil(HistoricalEvents.branchBlock(r, battle))
        decision["historical"] = JS(true)
        XCTAssertNil(HistoricalEvents.branchBlock(r, battle))
    }

    func testProtractedWarRequiresTheLectureDateAndPlace() throws {
        let game = try start("china_1937")
        let r = game.run
        let id = "china_protracted_war_1938"
        let cpc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cpc"))
        let reform = "china_red_army_reorganization_1937"
        focus(r, on: [reform, id])
        try tick(r, 1937, 8, 25)
        XCTAssertTrue(r.regimes["historyChoices"][reform]["historical"].isTruthy)
        try tick(r, 1938, 5, 25)
        XCTAssertTrue(r.regimes.firedEvents[id].isNull)
        try tick(r, 1938, 5, 26)
        XCTAssertFalse(r.regimes.firedEvents[id].isNull)
        XCTAssertTrue(NationalSpirits.has(r, nationId: cpc, spiritId: "spirit_protracted_war_guerrilla"))
    }

    func testBriefingsReflectKnowledgeAtTheStart() throws {
        let china = try XCTUnwrap(HistoricalScenarios.briefing(for: "china_1937"))
        XCTAssertTrue(china.preface.contains("卢沟桥事变"))
        XCTAssertTrue(china.preface.contains("还在谈判"))
        XCTAssertTrue(china.preface.contains("9月才公开"))
        XCTAssertFalse(china.preface.contains("正式铸就"))
        let cuba = try XCTUnwrap(HistoricalScenarios.briefing(for: "cuban_1962"))
        XCTAssertTrue(cuba.preface.contains("10月16日"))
        XCTAssertTrue(cuba.preface.contains("海上隔离也未开始"))
        XCTAssertFalse(([cuba.preface, cuba.keyFocus] + cuba.recommended.map(\.tip))
            .contains { $0.contains("热线") || $0.contains("密约") || $0.contains("撤弹") })
        XCTAssertTrue(HistoricalScenarios.briefing(for: "jiawu_1894")?.preface.contains("丰岛") == true)
    }

    func testJulyCoordinationPrecedesReorganizationAndSeptemberDeclaration() throws {
        let engine = try start("china_1937")
        let r = engine.run
        let august = "china_red_army_reorganization_1937"
        let september = "china_cooperation_declaration_1937"
        let spirit = "spirit_united_front_1937"
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let cpc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cpc"))
        let civil = try XCTUnwrap(Wars.relation(r, roc, cpc))
        let conflict = try XCTUnwrap(Wars.relation(r, japan, cpc))
        XCTAssertFalse(r.regimes.firedEvents["v3904_c37_lugouqiao"].isNull)
        XCTAssertTrue(UnitedFront.shareFront(r, roc, cpc))
        XCTAssertTrue(RunWindow.access(r, roc, cpc))
        XCTAssertTrue(HistoricalEvents.isWarLocked(r, a: japan, b: roc))
        XCTAssertFalse(HistoricalEvents.isWarLocked(r, a: japan, b: cpc))
        XCTAssertNotEqual(conflict.status.asString, "war")
        XCTAssertEqual(r.world.statecraft.relations.asArray.filter { $0.status.asString == "war" }.count, 1)
        engine.advance(days: 2)
        XCTAssertNotEqual(conflict.status.asString, "war")
        XCTAssertFalse(NationalSpirits.has(r, nationId: roc, spiritId: spirit))
        XCTAssertFalse(NationalSpirits.has(r, nationId: roc, spiritId: "spirit_songhu_flesh_wall"))
        XCTAssertFalse(NationalSpirits.has(r, nationId: cpc, spiritId: "spirit_protracted_war_guerrilla"))
        let armyCount = r.world.armies.length
        focus(r, on: [august, september])
        try tick(r, 1937, 8, 24)
        XCTAssertTrue(r.regimes.firedEvents[august].isNull)
        civil.status = JS("war")
        try tick(r, 1937, 8, 25)
        XCTAssertTrue(r.regimes.firedEvents[august].isNull)
        civil.status = JS("peace")
        try tick(r, 1937, 8, 25)
        XCTAssertTrue(r.regimes["historyChoices"][august]["historical"].isTruthy)
        XCTAssertEqual(r.world.armies.length, armyCount)
        XCTAssertEqual(Wars.relation(r, japan, cpc)?.status.asString, "war")
        XCTAssertTrue(HistoricalEvents.isWarLocked(r, a: japan, b: cpc))
        try tick(r, 1937, 9, 21)
        XCTAssertTrue(r.regimes.firedEvents[september].isNull)
        conflict.status = JS("peace")
        try tick(r, 1937, 9, 22)
        XCTAssertTrue(r.regimes.firedEvents[september].isNull)
        XCTAssertFalse(NationalSpirits.has(r, nationId: roc, spiritId: spirit))
        conflict.status = JS("war")
        try tick(r, 1937, 9, 22)
        let first = try XCTUnwrap(r.regimes.firedEvents[september].safeOptionalInt)
        XCTAssertTrue(NationalSpirits.has(r, nationId: roc, spiritId: spirit))
        try tick(r, 1937, 9, 23)
        XCTAssertEqual(r.regimes.firedEvents[september].safeOptionalInt, first)
        XCTAssertEqual(UnitedFront.activeFronts(r).filter { $0.id.asString == "uf_china_1937" }.count, 1)
        XCTAssertEqual(r.world.armies.length, armyCount)
    }

    func testDecliningReorganizationBlocksBothHistoricalFollowups() throws {
        let engine = try start("china_1937")
        let r = engine.run
        let august = "china_red_army_reorganization_1937"
        let september = "china_cooperation_declaration_1937"
        let battle = "v3904_c37_pingxingguan"
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        focus(r, on: [august, september, battle])
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "decide").ok)
        try tick(r, 1937, 8, 25)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, august)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: august, choiceIndex: 1).ok)
        XCTAssertFalse(r.regimes["historyChoices"][august]["historical"].isTruthy)
        try tick(r, 1937, 9, 25)
        for id in [september, battle] {
            XCTAssertTrue(r.regimes.firedEvents[id].isNull)
            XCTAssertFalse(r.regimes.obsoleteEvents[id].isNull)
        }
        XCTAssertFalse(NationalSpirits.has(r, nationId: roc, spiritId: "spirit_united_front_1937"))
    }

    func testPingxingguanWaitsForSeptember25ActiveWarAndNorthernFront() throws {
        let engine = try start("china_1937")
        let r = engine.run
        let id = "v3904_c37_pingxingguan"
        let next = "v39_c37_pingxingguan_1937"
        let japan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let roc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let cpc = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "cpc"))
        let relation = try XCTUnwrap(Wars.relation(r, japan, roc))
        XCTAssertFalse(r.regimes.firedEvents["v3904_c37_lugouqiao"].isNull)
        let august = "china_red_army_reorganization_1937"
        focus(r, on: [august, id, next])
        try tick(r, 1937, 8, 25)
        XCTAssertTrue(r.regimes["historyChoices"][august]["historical"].isTruthy)
        let locations = ["北平", "天津", "大同", "张家口"]
        var ctx = HistoricalEvents.ConditionEvalContext(r: r, curYear: 1937, curMonth: 9)
        let front = ctx.matchingProvinces(keywords: locations)
        let province = try XCTUnwrap(front.first)
        let originalArmies = r.world.armies
        r.world.armies = .array(originalArmies.asArray.filter { $0.nationId.asString != japan })
        for p in front where p.controller.asString == japan { p.controller = JS(roc) }
        province.controller = JS(japan)
        relation.status = JS("war")
        try tick(r, 1937, 9, 24)
        XCTAssertTrue(r.regimes.firedEvents[id].isNull)
        XCTAssertTrue(r.regimes["historyDivergence"][id].isNull)
        relation.status = JS("peace")
        Wars.relation(r, japan, cpc)?.status = JS("peace")
        try tick(r, 1937, 9, 25)
        XCTAssertTrue(r.regimes.firedEvents[id].isNull, "已停战")
        relation.status = JS("war")
        province.controller = JS(roc)
        try tick(r, 1937, 9, 25)
        XCTAssertTrue(r.regimes.firedEvents[id].isNull, "已交战但尚未到达华北战场")
        province.controller = JS(japan)
        r.world.armies = originalArmies
        try tick(r, 1937, 9, 25)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, id)
        XCTAssertTrue(r.regimes["historyChoices"][id]["historical"].isTruthy)
        XCTAssertTrue(r.regimes.firedEvents[next].isNull)
        let first = try XCTUnwrap(r.regimes.firedEvents[id].safeOptionalInt)
        try tick(r, 1937, 9, 26)
        XCTAssertEqual(r.regimes.firedEvents[id].safeOptionalInt, first)
        XCTAssertEqual(r.regimes.eventQueue.length, 0)
        let rows = HistoricalEvents.upcomingEventStatuses(r)
        XCTAssertEqual(rows.filter { $0.title.contains("平型关") }.map(\.id), [id])
        XCTAssertEqual(rows.filter { $0.title.contains("忻口") }.map(\.id), [next])
    }

    func testChineseAliasesShareOneTimelineEntryAndKeepTheAsianScenario() throws {
        let catalog = HistoricalEvents.resolvedCatalog()
        let entries = try XCTUnwrap(catalog.byScenario["china_1931"])
        for (first, second) in [
            ("tanggu_truce_1933", "v181_tanggu_truce_1933"),
            ("he_umezu_north_china_1935", "v181_dec9_movement_1935"),
            ("suiyuan_1936", "bailingmiao_1936"),
            ("nanjing_chongqing_relocation_1937", "v181_nanjing_chongqing_1937"),
            ("changsha_1939_china31", "v181_changsha_furnace_1939"),
            ("hundred_regiments_1940", "v181_hundred_regiments_1940"),
            ("xuefeng_1945", "v181_xuefeng_victory_1945")
        ] {
            let a = try XCTUnwrap(catalog.byId[first])
            let b = try XCTUnwrap(catalog.byId[second])
            XCTAssertEqual(a.forbidsEvent, second)
            XCTAssertEqual(b.forbidsEvent, first)
            XCTAssertEqual(a.title, b.title)
            XCTAssertEqual(a.dateLabel, b.dateLabel)
            XCTAssertEqual(entries.filter { $0.id == first || $0.id == second }.count, 1, first)
        }
        let asia = try XCTUnwrap(catalog.byScenario["ww2_asia_1941"])
        XCTAssertEqual(asia.filter { $0.title == "湘西会战" }.count, 1)
        for id in ["xiangxi_xuefeng_1945", "v39_w2a_west_hunan_1945"] {
            XCTAssertNotNil(catalog.byId[id])
        }
        XCTAssertEqual(asia.filter { $0.id == "v181_xuefeng_victory_1945" }.count, 1)
        for sc in ["china_1931", "china_1937"] {
            let list = try XCTUnwrap(catalog.byScenario[sc])
            let ping = list.filter { $0.title.contains("平型关") }
            let xin = list.filter { $0.title.contains("忻口") }
            XCTAssertEqual(ping.count, 1)
            XCTAssertEqual(xin.count, 1)
            XCTAssertEqual(ping.first?.triggerMonth, 9)
            XCTAssertEqual(ping.first?.triggerDay, 25)
            XCTAssertEqual(xin.first?.triggerMonth, 10)
            XCTAssertEqual(xin.first?.triggerDay, 13)
        }
    }
}
