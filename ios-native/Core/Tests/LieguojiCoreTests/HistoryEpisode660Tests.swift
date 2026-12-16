import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryEpisode660Tests: XCTestCase {
    private func start(_ id: String, control: String = "historical") throws -> NativeEngine {
        let enabled = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        addTeardownBlock {
            Session.uninstall()
            UnitKinds.enabled = enabled
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(seed: "history-\(id)", template: "continents", count: scenario.nations.count,
            cityCount: scenario.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        options.eventControl = control
        let made = try NativeCreation.generate(options, inputs: inputs, worldId: id, runId: "new-\(id)")
        return try load(Data(made.json.utf8))
    }

    private func load(_ data: Data) throws -> NativeEngine {
        let game = try NativeEngine(world: data)
        game.enableAppRules()
        return game
    }

    private func person(_ r: JS, _ name: String) throws -> JS {
        try XCTUnwrap(r.kin.persons.objectValues.first { $0.identity.name.optionalString == name }, name)
    }

    private func ids(_ game: NativeEngine, _ person: JS) -> [String] {
        game.personView(person, role: "")["historyEpisodes"].asArray.map { $0.id.asString }
    }

    func testCrisisDistinguishesJointEventsAndPreservesAnOutgoingPresident() throws {
        let game = try start("cuban_1962")
        game.advance(days: 12)
        let r = game.run, us = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "usa_1962"))
        let john = try person(r, "约翰·肯尼迪"), nikita = try person(r, "尼基塔·赫鲁晓夫")
        let joint = ["cb1962_black_saturday_deal", "cb1962_public_response"]
        let personal = ["v39_cb_u2_photos_excomm", "cb1962_quarantine_blockade"]
        XCTAssertEqual(ids(game, john).sorted(), (personal + joint).sorted())
        XCTAssertEqual(ids(game, nikita).sorted(), joint.sorted())
        let day = r.regimes["historyChoices"][joint[0]].day.safeOptionalInt
        for leader in [john, nikita] {
            let episode = try XCTUnwrap(leader["historyEpisodes"].asArray.first { $0.id.asString == joint[0] })
            XCTAssertEqual(episode.day.safeOptionalInt, day)
            XCTAssertTrue(episode["historical"].isTruthy)
            XCTAssertFalse(episode["manual"].isNull)
            XCTAssertFalse(episode["manual"].isTruthy)
        }
        let successor = try person(r, "林登·约翰逊")
        _ = People.appointKnownPerson(r, us, successor, cause: "abdication")
        // Isolate the recorder from the event queue. Neither the outgoing leader
        // nor his successor can be the named incumbent at a later appearance.
        let later = try XCTUnwrap(HistoricalEvents.eventById["v3885_cb_berlin_reassurance"])
        let alternative = try XCTUnwrap(later.choices.first)
        HistoricalParticipants.record(r, event: later, choice: alternative.title,
                                      manual: false, historical: alternative.isHistorical)
        let saved = try load(game.save())
        let former = try XCTUnwrap(People.person(saved.run, john.id.asInt))
        let current = try XCTUnwrap(HistoricalTransitions.leader(saved.run, us))
        XCTAssertEqual(current.id.asInt, successor.id.asInt)
        XCTAssertEqual(ids(saved, former).sorted(), (personal + joint).sorted())
        XCTAssertTrue(ids(saved, current).isEmpty)
    }

    func testManualAlternativeIsRecordedOnceAndAnOldSaveDoesNotGuess() throws {
        let game = try start("cuban_1962", control: "decide")
        let r = game.run, id = "v39_cb_u2_photos_excomm"
        let john = try person(r, "约翰·肯尼迪")
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        let choice = try XCTUnwrap(r.regimes.pendingEvent.choices[1].title.optionalString)
        XCTAssertTrue(ids(game, john).isEmpty)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 1).ok)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).ok)
        let copy = try load(game.save()), actor = try XCTUnwrap(People.person(copy.run, john.id.asInt))
        for _ in 0..<2 {
            let entries = copy.personView(actor, role: "总统")["historyEpisodes"]
            XCTAssertEqual(entries.length, 1)
            let row = entries[0]
            XCTAssertEqual(row.id.asString, id)
            XCTAssertEqual(row.title.optionalString, HistoricalEvents.eventById[id]?.title)
            XCTAssertEqual(row.day.safeOptionalInt, 0)
            XCTAssertEqual(row["choice"].optionalString, choice)
            XCTAssertTrue(row["manual"].isTruthy)
            XCTAssertFalse(row["historical"].isNull)
            XCTAssertFalse(row["historical"].isTruthy)
        }
        XCTAssertEqual(actor["historyEpisodes"].length, 1)
        actor.delete("historyEpisodes")
        let old = try load(copy.save()), previous = try XCTUnwrap(People.person(old.run, john.id.asInt))
        XCTAssertEqual(old.run.regimes["historyChoices"][id].title.optionalString, choice)
        XCTAssertTrue(ids(old, previous).isEmpty)
        XCTAssertTrue(previous["historyEpisodes"].isNull)
    }

    func testChengpuRecordsBeforeDeathAndRejectsANameOnlyMatch() throws {
        let game = try start("chunqiu_632bce", control: "decide")
        let r = game.run, wen = try person(r, "姬重耳"), ziyu = try person(r, "成得臣")
        let xian = try person(r, "先轸")
        let duplicate = xian.clone()
        duplicate.id = JS((r.kin.persons.objectValues.map { $0.id.asInt }.max() ?? 0) + 1)
        duplicate.source = JS("generated")
        duplicate.identity.mode = JS("generated")
        r.kin.persons[String(duplicate.id.asInt)] = duplicate
        let events = ["cq632_retreat_three_she", "v652_cq_chengpu", "v652_cq_song_relief"]
        // All three take place in the opening fourth month. Move only the calendar.
        for (day, id) in zip([2, 6, 12], events) {
            r.world.day = JS(day)
            r.life.currentDate.day = JS(day)
            HistoricalEvents.tickDay(r)
            XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
            XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).ok)
        }
        XCTAssertEqual(ids(game, wen).sorted(), events.sorted())
        XCTAssertEqual(ids(game, xian), [events[0]])
        XCTAssertTrue(ids(game, duplicate).isEmpty)
        XCTAssertFalse(ziyu.isAlive.isTruthy)
        People.die(r, xian)
        let later = try XCTUnwrap(HistoricalEvents.eventById["cq632_qin_xiao_ambush"])
        let choice = try XCTUnwrap(later.choices.first)
        HistoricalParticipants.record(r, event: later, choice: choice.title, manual: false, historical: choice.isHistorical)
        XCTAssertEqual(ids(game, xian), [events[0]])
        XCTAssertTrue(ids(game, duplicate).isEmpty)
        r.kin.persons.delete(String(duplicate.id.asInt))
        let saved = try load(game.save()), late = try XCTUnwrap(People.person(saved.run, ziyu.id.asInt))
        XCTAssertEqual(ids(saved, late).sorted(), events.sorted())
    }

    func testLiuBangKeepsEightMostRecentNamedDecisions() throws {
        let game = try start("chu_han_206bce", control: "decide")
        let r = game.run, liu = try person(r, "刘邦")
        let events = ["v39_ch_01_dengtan", "v39_ch_02_chencang", "v642_ch_luoyang", "v39_ch_05_pengcheng",
                      "v39_ch_10_suihe_yingbu", "v39_ch_14_honggou_treaty", "v39_ch_15_gaixia_ambush",
                      "v39_ch_18_han_empire_founding", "v39_ch_17_hengshan_wurui"]
        // Exercise only the recording boundary here, without simulating four years of politics.
        for (day, id) in (events + [events[0]]).enumerated() {
            let event = try XCTUnwrap(HistoricalEvents.eventById[id], id)
            let index = try XCTUnwrap(event.choices.firstIndex(where: \.isHistorical), id)
            r.world.day = JS(day)
            HistoricalEvents.recordDecision(r, id: id, index: index, historical: true,
                                             title: event.choices[index].title, manual: false)
            if day == 0 { XCTAssertEqual(ids(game, liu), [id]) }
        }
        XCTAssertEqual(liu["historyEpisodes"].length, 8)
        XCTAssertEqual(ids(game, liu).sorted(), events.dropFirst().sorted())
    }
}
