import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryWudai652Tests: XCTestCase {
    private let founding = "v3885_wd_nantang_founding", restore = "wd643_wu_restore_939"
    private let jing = "wd643_li_jing_943", shi = "wd643_shi_chonggui_942"
    private let war = "wd936_liao_southward_944", han = "wd643_liu_zhiyuan_947"
    private let zhou = "v3885_wd_guowei_later_zhou", gaoping = "wd936_zhongyuan_revival"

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
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "wudai_936"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var opt = NativeCreation.Options(
            seed: "real-wudai_936", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = control
        let made = try NativeCreation.generate(opt, inputs: inputs, worldId: "wudai643", runId: "wudai643")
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
        let base = DiplomacyCalendar.dayNumber((936, 12, 15))
        r.world.day = JS(1 + DiplomacyCalendar.dayNumber((year, month, day)) - base)
        r.life.currentDate.year = JS(year - (r.regimes.calendar.offset.safeOptionalInt ?? 0))
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        XCTAssertEqual(HistoricalEra.displayYear(r), year)
        HistoricalEvents.tickDay(r)
    }


    func testSeatsNamesAgesAndSeparatedCampaigns() throws {
        let game = try start()
        let r = game.run
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "wudai_936"))
        XCTAssertEqual(sc.nations.map(\.rulerName), ["石敬瑭","耶律德光","杨溥","孟昶","钱元瓘","马希范","刘龑","王昶","高从诲","李彝殷"])
        let list = HistoricalEvents.allEvents.filter { $0.scenarioIds.contains(sc.id) }
        XCTAssertEqual(list.count, 15)
        XCTAssertEqual(list.filter { HistoricalEvents.isProjection(eventId: $0.id) }.count, 2)
        XCTAssertEqual(HistoricalEvents.eventById["wd936_southern_tang_expansion"]?.triggerYear, 945)
        XCTAssertEqual(HistoricalEvents.eventById["wd643_chu_951"]?.targetSpecId, "chu_936")
        XCTAssertNil(HistoricalEvents.eventById[gaoping]?.targetSpecId)
        XCTAssertEqual(people(r, "孟昶").first?["historicalAgeEvidence"].optionalString, "estimated")
        XCTAssertEqual(people(r, "王昶").first?["historicalAgeEvidence"].optionalString, "unknown")
        XCTAssertEqual(people(r, "石敬瑭").first?["historicalAgeEvidence"].optionalString, "year")
        for name in ["郭威", "柴荣", "水丘昭券", "林仁肇", "赵延寿", "耶律屋质"] {
            XCTAssertTrue(people(r, name).isEmpty, name)
        }
        for (idx, key) in [(0, "晋阳"), (2, "江都")] {
            let nid = try XCTUnwrap(HistoricalEvents.nationId(r, specId: sc.nations[idx].id))
            XCTAssertEqual(try province(r, key).controller.optionalString, nid)
            let capital = r.world.cities.asArray.first { $0.id.optionalString == r.world.nations[idx].capitalId.optionalString }
            XCTAssertEqual(capital?.name.optionalString, key)
        }
    }

    func testWuTransferRenamesTheSamePersonAfterReload() throws {
        let game = try start()
        let r = game.run
        let nid = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "southern_tang_936"))
        let pid = try XCTUnwrap(people(r, "徐知诰").first?.id.safeOptionalInt)
        focus(r, on: [founding, restore, jing])
        try tick(r, 937, 10, 1)
        XCTAssertEqual(HistoricalTransitions.leader(r, nid)?.id.safeOptionalInt, pid)
        XCTAssertEqual(Vassals.name(r, nid), "齐")
        XCTAssertTrue(r.regimes.historicalHeadOfGov[nid].isNull)
        XCTAssertTrue(people(r, "李昪").isEmpty)
        let loaded = try NativeEngine(world: game.save())
        loaded.enableAppRules()
        let s = loaded.run
        try tick(s, 939, 2, 1)
        XCTAssertEqual(HistoricalTransitions.leader(s, nid)?.id.safeOptionalInt, pid)
        XCTAssertEqual(people(s, "李昪").first?.id.safeOptionalInt, pid)
        XCTAssertEqual(Vassals.name(s, nid), "南唐")
        XCTAssertTrue(people(s, "徐知诰").isEmpty)
        try tick(s, 943, 2, 1)
        XCTAssertEqual(HistoricalTransitions.leader(s, nid)?.identity.name.optionalString, "李璟")
        XCTAssertFalse(people(s, "李昪").first?.isAlive.isTruthy ?? true)
    }

    func testRefusalAndStaleModalDoNotForceTheWuSuccession() throws {
        for dead in [false, true] {
            let game = try start("decide")
            let r = game.run
            let nid = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "southern_tang_936"))
            focus(r, on: [founding, restore, jing])
            try tick(r, 937, 10, 1)
            XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, founding)
            if dead { People.die(r, try XCTUnwrap(people(r, "徐知诰").first), cause: "age") }
            XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: founding, choiceIndex: dead ? 0 : 1).ok)
            XCTAssertFalse(r.regimes["historyChoices"][founding]["historical"].isTruthy)
            try tick(r, 939, 2, 1)
            try tick(r, 943, 2, 1)
            XCTAssertEqual(HistoricalTransitions.leader(r, nid)?.identity.name.optionalString, "杨溥")
            XCTAssertTrue(r.regimes.firedEvents[restore].isNull)
            XCTAssertTrue(r.regimes.firedEvents[jing].isNull)
            XCTAssertNil(HistoricalRoster.peekNextSuccessor(r, nationId: nid, excludingPersonId: r.people.nations[nid].leaderId.asInt))
        }
    }

    func testJinHanZhouUseActualDecisionsAndSurvivingMinisters() throws {
        let game = try start()
        let r = game.run
        let nid = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "later_jin_936"))
        let k = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "liao_936"))
        focus(r, on: [shi, war, han, zhou, gaoping])
        try tick(r, 942, 6, 1)
        XCTAssertEqual(HistoricalTransitions.leader(r, nid)?.identity.name.optionalString, "石重贵")
        try tick(r, 944, 1, 1)
        XCTAssertEqual(Wars.relation(r, nid, k)?.status.optionalString, "war")
        XCTAssertFalse(Alliances.areAllies(r, k, nid))
        try tick(r, 947, 2, 1)
        XCTAssertEqual(HistoricalTransitions.leader(r, nid)?.identity.name.optionalString, "刘知远")
        XCTAssertEqual(Vassals.name(r, nid), "后汉")
        try tick(r, 948, 2, 1)
        XCTAssertEqual(HistoricalTransitions.leader(r, nid)?.identity.name.optionalString, "刘承祐")
        try tick(r, 951, 1, 1)
        XCTAssertEqual(HistoricalTransitions.leader(r, nid)?.identity.name.optionalString, "郭威")
        XCTAssertEqual(Vassals.name(r, nid), "后周")
        try tick(r, 954, 2, 1)
        XCTAssertEqual(HistoricalTransitions.leader(r, nid)?.identity.name.optionalString, "柴荣")
        try tick(r, 954, 3, 1)
        XCTAssertTrue(r.regimes["historyChoices"][gaoping]["historical"].isTruthy)
        for name in ["刘知远", "郭威", "柴荣"] { XCTAssertEqual(people(r,name).count, 1, name) }
    }

    func testTruceAndLegacySaveNeverInsertLaterRegimes() throws {
        for legacy in [false,true] {
            let game = try start()
            let r = game.run
            let nid = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "later_jin_936"))
            let k = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "liao_936"))
            if legacy { r.regimes["historyRevision"] = JS(624) }
            focus(r, on: [shi, war, han, zhou, gaoping])
            try tick(r, 942, 6, 1)
            try tick(r, 944, 1, 1)
            if !legacy {
                let relation = try XCTUnwrap(Wars.relation(r, nid, k))
                relation.status = JS("peace")
            }
            let loaded = try NativeEngine(world: game.save())
            loaded.enableAppRules()
            let s = loaded.run
            for date in [(947,2), (948,2), (951,1), (954,2), (954,3)] { try tick(s, date.0, date.1, 1) }
            XCTAssertEqual(HistoricalTransitions.leader(s, nid)?.identity.name.optionalString, legacy ? "石敬瑭" : "石重贵")
            XCTAssertEqual(Vassals.name(s,nid), "后晋")
            XCTAssertTrue(s.regimes.firedEvents[han].isNull)
            XCTAssertTrue(s.regimes.firedEvents[zhou].isNull)
            XCTAssertTrue(s.regimes.firedEvents[gaoping].isNull)
        }
    }
}
