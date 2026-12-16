import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryTang642Tests: XCTestCase {
    private let opening = "anshi_755"
    private let mawei = "mawei_mutiny_756"
    private let lingwu = "tongguan_lingwu_756"
    private let shifts = ["tang637_an_qingxu", "tang637_shi_siming", "tang637_shi_chaoyi"]

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func start(_ control: String = "historical") throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "tang_755"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var opt = NativeCreation.Options(
            seed: "real-tang_755", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = control
        let made = try NativeCreation.generate(opt, inputs: inputs, worldId: "tang637", runId: "tang637")
        let engine = try NativeEngine(world: Data(made.json.utf8))
        engine.enableAppRules()
        return engine
    }

    private func people(_ r: JS, _ name: String) -> [JS] {
        r.kin.persons.objectValues.filter { $0.identity.name.optionalString == name }
    }

    private func province(_ r: JS, _ name: String) throws -> JS {
        let city = r.world.cities.asArray.first { $0.name.optionalString == name }
        return try XCTUnwrap(r.world.provinces.asArray.first {
            $0.name.optionalString == name || $0.id.optionalString == city?.provinceId.optionalString
        }, name)
    }

    // Advance to a documented date without playing unrelated wars during the intervening years.
    private func focus(_ r: JS, on ids: Set<String>) {
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array()
        r.regimes.obsoleteEvents = .object()
        for event in HistoricalEvents.allEvents where !ids.contains(event.id) {
            r.regimes.obsoleteEvents[event.id] = JS(1)
        }
    }

    private func tick(_ r: JS, _ year: Int, _ month: Int, _ day: Int) throws {
        let base = DiplomacyCalendar.dayNumber((755, 12, 16))
        r.world.day = JS(1 + DiplomacyCalendar.dayNumber((year, month, day)) - base)
        r.life.currentDate.year = JS(year - (r.regimes.calendar.offset.safeOptionalInt ?? 0))
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        XCTAssertEqual(HistoricalEra.displayYear(r), year)
        HistoricalEvents.tickDay(r)
    }

    func testTangCatalogSeparatesProjectionsFromDatedRecords() throws {
        let events = HistoricalEvents.allEvents.filter { $0.scenarioIds.contains("tang_755") }
        XCTAssertEqual(Set(events.filter { $0.id.hasPrefix("tang637_") }.map(\.id)), Set(shifts))
        XCTAssertEqual(Set(events.filter { HistoricalEvents.isProjection(eventId: $0.id) }.map(\.id)), [
            "nanzhao_tianbao_756", "v39_tg_nanzhao_alliance", "bohai_haidong_758",
            "abbasid_silkroad_759", "abbasid_baghdad_trade_765", "v39_tg_bohai_silla_sea"
        ])
        XCTAssertTrue(HistoricalScenarios.briefing(for: "tang_755")?.recommended.contains {
            $0.id == "anlushan"
        } == true)
        let expectedYears = ["v39_tg_guozhiyi_uyghur": 765, "nanzhao_reconcile_768": 794,
                             "yuanhe_revival_772": 817, "guiyijun_hexi_776": 848]
        for (id, year) in expectedYears {
            let event = try XCTUnwrap(HistoricalEvents.eventById[id])
            XCTAssertEqual(event.triggerYear, year)
            XCTAssertNil(event.triggerDay)
        }
    }

    func testFanyangStartsOnTheMapAndAtWarWithTheCourt() throws {
        let game = try start()
        let r = game.run
        let tang = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "tang"))
        let fan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "anlushan"))
        let hui = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "uyghur"))
        XCTAssertEqual(r.world.nations[7].id.optionalString, fan)
        XCTAssertEqual(r.world.statecraft.relations.asArray.filter { $0.status.optionalString == "war" }.count, 1)
        XCTAssertEqual(Wars.relation(r, fan, tang)?.status.optionalString, "war")
        XCTAssertTrue(r.nativeWars.campaigns.asArray.contains {
            $0.endedTick.isNull && Wars.coversPair($0, r.nativeWars, tang, fan)
        })
        XCTAssertFalse(HistoricalDiplomacy.links(r, nationId: tang).contains { $0.partnerId == hui })
        let capital = try XCTUnwrap(r.world.cities.asArray.first {
            $0.id.optionalString == r.world.nations[7].capitalId.optionalString
        })
        XCTAssertEqual(capital.name.optionalString, "范阳")
        XCTAssertEqual(try province(r, "范阳").controller.optionalString, fan)
        for name in ["长安", "洛阳", "灵武", "睢阳"] {
            XCTAssertEqual(try province(r, name).controller.optionalString, tang, name)
        }
        XCTAssertTrue(r.regimes["historyChoices"][opening]["historical"].isTruthy)
        XCTAssertEqual(HistoricalTransitions.leader(r, fan)?.identity.name.optionalString, "安禄山")
        for name in ["安庆绪", "史思明", "郭子仪"] { XCTAssertEqual(people(r, name).count, 1, name) }
        for name in ["李光弼", "张巡", "李愬"] { XCTAssertTrue(people(r, name).isEmpty, name) }
        focus(r, on: ["changshan_yan_756"])
        let guo = try XCTUnwrap(people(r, "郭子仪").first)
        let feng = try XCTUnwrap(people(r, "封常清").first)
        try tick(r, 755, 12, 22)
        XCTAssertEqual(guo.historicalTitle.optionalString, "九原太守")
        try tick(r, 755, 12, 23)
        XCTAssertEqual(guo.historicalTitle.optionalString, "朔方节度使")
        XCTAssertEqual(feng.historicalTitle.optionalString, "安西节度使")
        try tick(r, 755, 12, 24)
        XCTAssertEqual(feng.historicalTitle.optionalString, "范阳、平卢节度使")
        XCTAssertEqual(try province(r, "范阳").controller.optionalString, fan)
        try tick(r, 756, 1, 1)
        for name in ["李光弼", "张巡"] { XCTAssertEqual(people(r, name).count, 1, name) }
        XCTAssertTrue(r.regimes["historyChoices"]["changshan_yan_756"]["historical"].isTruthy)
    }

    func testMaweiNeedsAThreatAndLingwuNeedsTheLostCapitalAfterReload() throws {
        let openingGame = try start()
        let r = openingGame.run
        let tang = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "tang"))
        let fan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "anlushan"))
        focus(r, on: [mawei, lingwu])
        try tick(r, 756, 7, 15)
        XCTAssertTrue(r.regimes.firedEvents[mawei].isNull)
        let yang = try XCTUnwrap(people(r, "杨国忠").first)
        XCTAssertTrue(yang.isAlive.isTruthy)
        let city = try province(r, "长安")
        city.controller = JS(fan)
        try tick(r, 756, 7, 16)
        XCTAssertTrue(r.regimes["historyChoices"][mawei]["historical"].isTruthy)
        XCTAssertFalse(yang.isAlive.isTruthy)
        let game = try NativeEngine(world: openingGame.save())
        game.enableAppRules()
        let loaded = game.run
        try tick(loaded, 756, 8, 11)
        XCTAssertTrue(loaded.regimes.firedEvents[lingwu].isNull)
        let changan = try province(loaded, "长安")
        changan.controller = JS(tang)
        try tick(loaded, 756, 8, 12)
        XCTAssertTrue(loaded.regimes.firedEvents[lingwu].isNull)
        changan.controller = JS(fan)
        try tick(loaded, 756, 8, 13)
        XCTAssertTrue(loaded.regimes["historyChoices"][lingwu]["historical"].isTruthy)
        XCTAssertEqual(HistoricalTransitions.leader(loaded, tang)?.identity.name.optionalString, "李亨")
        XCTAssertEqual(loaded.regimes.historicalSuccessors[tang][0].name.optionalString, "李豫")
        let retired = try XCTUnwrap(people(loaded, "李隆基").first)
        XCTAssertTrue(retired.isAlive.isTruthy)
        XCTAssertEqual(retired.historicalTitle.optionalString, "太上皇")
        XCTAssertEqual(people(loaded, "李亨").count, 1)
    }

    func testThreeRebelSuccessionsReappointTheExistingMenOnce() throws {
        let game = try start()
        let r = game.run
        let fan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "anlushan"))
        focus(r, on: Set(shifts))
        let names = ["安禄山", "安庆绪", "史思明", "史朝义"]
        let dates = [(757, 1), (759, 4), (761, 4)]
        for (index, date) in dates.enumerated() {
            let outgoing = try XCTUnwrap(HistoricalTransitions.leader(r, fan))
            XCTAssertEqual(outgoing.identity.name.optionalString, names[index])
            let incoming = people(r, names[index + 1]).first?.id.safeOptionalInt
            try tick(r, date.0, date.1, 1)
            XCTAssertTrue(r.regimes["historyChoices"][shifts[index]]["historical"].isTruthy, shifts[index])
            XCTAssertFalse(outgoing.isAlive.isTruthy)
            let leader = try XCTUnwrap(HistoricalTransitions.leader(r, fan))
            XCTAssertEqual(leader.identity.name.optionalString, names[index + 1])
            if let existing = incoming { XCTAssertEqual(leader.id.safeOptionalInt, existing) }
            XCTAssertEqual(people(r, names[index + 1]).count, 1)
        }
        let loaded = try NativeEngine(world: game.save()).run
        XCTAssertEqual(HistoricalTransitions.leader(loaded, fan)?.identity.name.optionalString, "史朝义")
        XCTAssertTrue(loaded.regimes.historicalSuccessors[fan].asArray.isEmpty)
    }

    func testOpeningTruceCancelsBothLinesEvenWhenWarResumes() throws {
        let game = try start("decide")
        let r = game.run
        let tang = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "tang"))
        let fan = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "anlushan"))
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, opening)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: opening, choiceIndex: 1).ok)
        let relation = try XCTUnwrap(Wars.relation(r, tang, fan))
        XCTAssertNotEqual(relation.status.optionalString, "war")
        relation.status = JS("war")
        try province(r, "长安").controller = JS(fan)
        focus(r, on: Set(shifts + [mawei, lingwu]))
        try tick(r, 756, 7, 15)
        try tick(r, 756, 8, 12)
        try tick(r, 757, 1, 1)
        for id in [mawei, lingwu, shifts[0]] { XCTAssertTrue(r.regimes.firedEvents[id].isNull, id) }
        XCTAssertEqual(HistoricalTransitions.leader(r, tang)?.identity.name.optionalString, "李隆基")
        XCTAssertEqual(HistoricalTransitions.leader(r, fan)?.identity.name.optionalString, "安禄山")
    }
}
