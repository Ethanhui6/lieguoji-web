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

    func testEirokuVacancyInvestitureKyotoAndOdawara() throws {
        let game = try start("sengoku_1560", "decide")
        let w = game.run
        let seat = try XCTUnwrap(HistoricalEvents.nationId(w, specId: "ashikaga"))
        let hojo = try XCTUnwrap(HistoricalEvents.nationId(w, specId: "hojo"))
        let head = try XCTUnwrap(HistoricalTransitions.leader(w, hojo))
        XCTAssertEqual(head.identity.name.optionalString, "北条氏政")
        XCTAssertEqual(w.regimes.historicalSuccessors[hojo][0].name.optionalString, "北条氏直")
        XCTAssertGreaterThanOrEqual(w.regimes["historyRevision"].asInt, 650)
        XCTAssertTrue(HistoricalEvents.resolveChoice(w, eventId: "okehazama_1560", choiceIndex: 0).ok)
        let sequence = ["v650_jp_eiroku", "v650_jp_yoshihide", "kyoto_joraku_1568", "v650_jp_hojo"]
        for ev in HistoricalEvents.allEvents where ev.scenarioIds.contains("sengoku_1560") && !sequence.contains(ev.id) {
            w.regimes.firedEvents[ev.id] = JS(1)
        }
        func reach(_ r: JS, _ index: Int) throws {
            let ev = try XCTUnwrap(HistoricalEvents.eventById[sequence[index]])
            r.life.currentDate.year = JS(ev.triggerYear - 1559)
            r.life.currentDate.month = JS(ev.triggerMonth)
            r.life.currentDate.day = JS(ev.triggerDay ?? 1)
            r.world.day = JS(365 * (ev.triggerYear - 1560) + 30 * ev.triggerMonth)
            HistoricalEvents.tickDay(r)
            XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, ev.id)
        }
        let former = try XCTUnwrap(HistoricalTransitions.leader(w, seat))
        try reach(w, 0)
        let pending = game.save()
        XCTAssertTrue(HistoricalEvents.resolveChoice(w, eventId: sequence[0], choiceIndex: 1).ok)
        XCTAssertTrue(former.isAlive.isTruthy)
        XCTAssertNotNil(HistoricalSengoku650.reason(w, sequence[1]))
        XCTAssertTrue(HistoricalTransitions.mismatch(w, event: sequence[2]))
        let resumed = try NativeEngine(world: pending)
        resumed.enableAppRules()
        let r = resumed.run
        let incumbent = try XCTUnwrap(HistoricalTransitions.leader(r, seat))
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: sequence[0], choiceIndex: 0).ok)
        XCTAssertFalse(incumbent.isAlive.isTruthy)
        let candidate = try XCTUnwrap(HistoricalTransitions.leader(r, seat))
        XCTAssertEqual(candidate.identity.name.optionalString, "足利义荣")
        XCTAssertEqual(candidate.historicalTitle.optionalString, "将军候选人")
        try reach(r, 1)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: sequence[1], choiceIndex: 0).ok)
        XCTAssertEqual(candidate.historicalTitle.optionalString, "征夷大将军")
        try reach(r, 2)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: sequence[2], choiceIndex: 0).ok)
        XCTAssertEqual(HistoricalTransitions.leader(r, seat)?.identity.name.optionalString, "足利义昭")
        let parent = try XCTUnwrap(HistoricalTransitions.leader(r, hojo))
        try reach(r, 3)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: sequence[3], choiceIndex: 0).ok)
        XCTAssertEqual(HistoricalTransitions.leader(r, hojo)?.identity.name.optionalString, "北条氏直")
        XCTAssertTrue(parent.isAlive.isTruthy)
        XCTAssertFalse(HistoricalEvents.illustrationFits(eventId: sequence[0], key: "scroll_sekigahara_1600"))
        XCTAssertTrue(HistoricalEvents.illustrationFits(eventId: "sekigahara_1600", key: "scroll_sekigahara_1600"))
    }

    func testOldRevisionsAndChangedCast() throws {
        let game = try start("jiawu_1894")
        let r = game.run
        let mission = try XCTUnwrap(HistoricalEvents.eventById["jw650_shimonoseki_talks"])
        XCTAssertNil(HistoricalParticipants.reason(r, for: mission))
        let delegate = try XCTUnwrap(r.kin.persons.objectValues.first { $0.identity.name.optionalString == "陆奥宗光" })
        delegate.isAlive = JS(false)
        XCTAssertTrue(HistoricalParticipants.reason(r, for: mission)?.contains("陆奥宗光") == true)
        r.regimes["historyRevision"] = JS(643)
        for id in ["jw650_shimonoseki_talks", "jw650_pyongyang_1894", "jw650_petition_1895",
                   "jw650_wuxu_coup", "v650_jp_hojo", "v650_jp_eiroku", "v650_jp_yoshihide"] {
            let event = try XCTUnwrap(HistoricalEvents.eventById[id])
            XCTAssertTrue(HistoricalParticipants.reason(r, for: event)?.contains("旧档") == true)
        }
    }

    func testActualCabinetsAndPresidentsDuring1936() throws {
        let game = try start("ww2_eve_1936")
        let r = game.run
        let fr = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "france"))
        let pl = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "poland"))
        func verify(_ id: String, _ name: String) {
            let sid = r.people.nations[id].id.asInt
            XCTAssertEqual(Offices.holder(r, id, "Chancellor", sid)?.identity.name.optionalString, name)
            XCTAssertEqual(r.regimes.historicalHeadOfGov[id].name.optionalString, name)
        }
        verify(fr, "皮埃尔·赖伐尔")
        verify(pl, "马里安·曾德拉姆-科希恰乌科夫斯基")
        HistoricalTransitions.advance(r, year: 1936, month: 1, day: 24)
        verify(fr, "阿尔贝·萨罗")
        HistoricalTransitions.advance(r, year: 1936, month: 5, day: 15)
        verify(pl, "费利齐安·斯瓦沃伊-斯克瓦德科夫斯基")
        HistoricalTransitions.advance(r, year: 1936, month: 6, day: 4)
        verify(fr, "莱昂·布鲁姆")
        XCTAssertEqual(HistoricalTransitions.leader(r, fr)?.identity.name.optionalString, "阿尔贝·勒布伦")
        XCTAssertEqual(HistoricalTransitions.leader(r, pl)?.identity.name.optionalString, "伊格纳齐·莫希齐茨基")
    }
}
