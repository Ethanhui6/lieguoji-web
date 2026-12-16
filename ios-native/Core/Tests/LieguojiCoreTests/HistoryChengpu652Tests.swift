import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryChengpu652Tests: XCTestCase {
    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func start(mode: String = "decide") throws -> NativeEngine {
        let id = "chunqiu_632bce"
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "chengpu643-\(id)", template: "continents", count: scenario.nations.count,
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

    // Jump only the calendar and treaty clock. Tests still execute the real event and succession logic.
    private func tick(_ r: JS, _ year: Int, _ month: Int, _ day: Int) throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: r.regimes.historicalScenarioId.asString))
        let start = DiplomacyCalendar.dayNumber((sc.year, sc.startMonth ?? 1, sc.startDay ?? 1))
        r.world.day = JS(1 + DiplomacyCalendar.dayNumber((year, month, day)) - start)
        r.regimes.month = JS((year - sc.year) * 12 + month - 4)
        r.life.currentDate.year = JS(year - (r.regimes.calendar.offset.safeOptionalInt ?? 0))
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        XCTAssertEqual(HistoricalEra.displayYear(r), year)
        HistoricalEvents.tickDay(r)
    }

    private let rescue = "cq632_retreat_three_she"
    private let battle = "v652_cq_chengpu"
    private let relief = "v652_cq_song_relief"
    private let meeting = "cq632_jiantu_alliance"
    private let siege = "v652_cq_xinzheng"
    private let envoy = "v3885_cq_zhuzhiwu_zheng"
    private let expedition = "v652_cq_qin_expedition"
    private let xiao = "cq632_qin_xiao_ambush"
    private let bi = "v3885_cq_battle_of_bi"

    private func nation(_ r: JS, _ key: String) throws -> String {
        try XCTUnwrap(HistoricalEvents.nationId(r, specId: key + "_632"))
    }

    private func wars(_ r: JS) throws -> Set<String> {
        let states = ["jin", "song", "qi", "qin", "zheng", "chu", "wu", "yue", "lu", "yan"]
        var result = Set<String>()
        for (index, left) in states.enumerated() {
            for right in states.dropFirst(index + 1) {
                if Wars.relation(r, try nation(r, left), try nation(r, right))?.status.asString == "war" {
                    result.insert(left + "-" + right)
                }
            }
        }
        return result
    }

    private func person(_ r: JS, _ name: String) throws -> JS {
        try XCTUnwrap(r.kin.persons.objectValues.first { $0.identity.name.optionalString == name }, name)
    }

    private func choose(_ r: JS, _ id: String, _ index: Int = 0) throws {
        let modal = try XCTUnwrap(HistoricalEvents.pendingModal(r), id)
        XCTAssertEqual(modal.id, id)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: index).ok)
        XCTAssertEqual(r.regimes["historyChoices"][id]["index"].safeOptionalInt, index)
    }

    private func reload(_ game: NativeEngine) throws -> NativeEngine {
        let restored = try NativeEngine(world: game.save())
        restored.enableAppRules()
        return restored
    }

    func testOpeningRescueConferenceAndActualFourPartyCeasefire() throws {
        let game = try start()
        let r = game.run
        XCTAssertGreaterThanOrEqual(r.regimes["historyRevision"].asInt, 643)
        XCTAssertEqual(try wars(r), ["song-chu"])
        let chu = try nation(r, "chu")
        let zheng = try nation(r, "zheng")
        XCTAssertTrue(HistoricalDiplomacy.links(r, nationId: chu).contains {
            $0.partnerId == zheng && $0.kind == "军援协助"
        })
        XCTAssertFalse(Alliances.areAllies(r, chu, zheng))
        try tick(r, -632, 4, 2)
        try choose(r, rescue)
        XCTAssertEqual(try wars(r), ["jin-chu", "song-chu"])
        try tick(r, -632, 4, 6)
        try choose(r, battle)
        XCTAssertEqual(try wars(r), ["jin-chu", "song-chu", "qi-chu", "qin-chu"])
        XCTAssertTrue(try person(r, "成得臣").isAlive.isTruthy)
        try tick(r, -632, 4, 12)
        try choose(r, relief)
        XCTAssertTrue(try wars(r).isEmpty)
        XCTAssertFalse(try person(r, "成得臣").isAlive.isTruthy)
        XCTAssertEqual(r.regimes["historyChoices"][relief]["changes"][0].asString, "成得臣身故")
        try tick(r, -632, 5, 1)
        try choose(r, meeting)
        XCTAssertTrue(DiplomacyDeep.hasTreaty(r, try nation(r, "jin"), zheng, kind: "pact"))
        XCTAssertTrue(try wars(r).isEmpty)
        XCTAssertFalse(Alliances.areAllies(r, try nation(r, "jin"), try nation(r, "lu")))
    }

    func testRefusalSurvivesReloadAndDoesNotScheduleAllies() throws {
        let game = try start()
        try tick(game.run, -632, 4, 2)
        try choose(game.run, rescue, 1)
        let restored = try reload(game)
        let r = restored.run
        try tick(r, -632, 4, 6)
        try tick(r, -632, 4, 12)
        try tick(r, -632, 5, 3)
        try tick(r, -630, 9, 2)
        for id in [battle, relief, meeting, siege, envoy] {
            XCTAssertTrue(r.regimes.firedEvents[id].isNull, id)
        }
        XCTAssertEqual(try wars(r), ["song-chu"])
        XCTAssertTrue(try person(r, "成得臣").isAlive.isTruthy)
    }

    func testMissingCommanderPactAndLossOfSongEachStopTheOriginalChain() throws {
        let game = try start()
        let pristine = try game.save()
        let r = game.run
        People.die(r, try person(r, "成得臣"))
        try tick(r, -632, 4, 2)
        XCTAssertTrue(r.regimes.firedEvents[rescue].isNull)
        XCTAssertEqual(try wars(r), ["song-chu"])

        let pact = try NativeEngine(world: pristine)
        pact.enableAppRules()
        let s = pact.run
        try tick(s, -632, 4, 2)
        try choose(s, rescue)
        DiplomacyDeep.upsertTreaty(s, a: try nation(s, "qin"), b: try nation(s, "chu"), kind: "pact", years: 1)
        try tick(s, -632, 4, 6)
        XCTAssertTrue(s.regimes.firedEvents[battle].isNull)
        XCTAssertEqual(try wars(s), ["song-chu", "jin-chu"])

        let lost = try NativeEngine(world: pristine)
        lost.enableAppRules()
        let t = lost.run
        try tick(t, -632, 4, 2)
        try choose(t, rescue)
        try tick(t, -632, 4, 6)
        try choose(t, battle)
        var ctx = HistoricalEvents.ConditionEvalContext(r: t, curYear: -632, curMonth: 4)
        let capital = ctx.matchingProvinces(keywords: ["商丘"])
        XCTAssertFalse(capital.isEmpty)
        for province in capital { province.controller = JS(try nation(t, "chu")) }
        try tick(t, -632, 4, 12)
        try tick(t, -632, 5, 1)
        XCTAssertTrue(t.regimes.firedEvents[relief].isNull)
        XCTAssertTrue(t.regimes.firedEvents[meeting].isNull)
        XCTAssertTrue(try person(t, "成得臣").isAlive.isTruthy)
    }

    func testWithdrawalBeforeTheBattleAndContinuedSiegeAreDistinct() throws {
        let game = try start()
        let r = game.run
        try tick(r, -632, 4, 2)
        try choose(r, rescue)
        try tick(r, -632, 4, 6)
        let pending = try game.save()
        try choose(r, battle, 1)
        try tick(r, -632, 4, 12)
        try tick(r, -632, 5, 1)
        XCTAssertTrue(try wars(r).isEmpty)
        XCTAssertTrue(r.regimes.firedEvents[meeting].isNull)
        XCTAssertTrue(try person(r, "成得臣").isAlive.isTruthy)

        let siegeGame = try NativeEngine(world: pending)
        siegeGame.enableAppRules()
        let s = siegeGame.run
        try choose(s, battle)
        try tick(s, -632, 4, 12)
        try choose(s, relief, 1)
        try tick(s, -632, 5, 1)
        XCTAssertEqual(try wars(s), ["jin-chu", "song-chu", "qi-chu", "qin-chu"])
        XCTAssertTrue(s.regimes.firedEvents[meeting].isNull)
        XCTAssertTrue(try person(s, "成得臣").isAlive.isTruthy)
    }

    private func automaticConference(_ r: JS) throws {
        for day in [2, 6, 12] { try tick(r, -632, 4, day) }
        try tick(r, -632, 5, 1)
        for id in [rescue, battle, relief, meeting] {
            XCTAssertTrue(r.regimes["historyChoices"][id]["historical"].isTruthy, id)
        }
    }

    func testBothArmiesMustStillBesiegeZhengBeforeTheEnvoyCanLeave() throws {
        let game = try start(mode: "historical")
        let r = game.run
        try automaticConference(r)
        XCTAssertFalse(r.kin.persons.objectValues.contains { $0.identity.name.optionalString == "烛之武" })
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "decide").ok)
        try tick(r, -630, 9, 1)
        try choose(r, siege)
        XCTAssertEqual(try wars(r), ["jin-zheng", "qin-zheng"])
        let saved = try game.save()
        HistoricalEvents.forceHistoricalPeace(r, a: try nation(r, "jin"), b: try nation(r, "zheng"))
        try tick(r, -630, 9, 2)
        XCTAssertTrue(r.regimes.firedEvents[envoy].isNull)
        XCTAssertEqual(try wars(r), ["qin-zheng"])

        let complete = try NativeEngine(world: saved)
        complete.enableAppRules()
        let s = complete.run
        try tick(s, -630, 9, 2)
        try choose(s, envoy)
        XCTAssertTrue(try wars(s).isEmpty)
        try tick(s, -629, 7, 1)
        try choose(s, "v3885_cq_qingyuan_five_armies")
        try tick(s, -628, 12, 1)
        try choose(s, expedition, 1)
        try tick(s, -627, 4, 1)
        XCTAssertTrue(s.regimes.firedEvents[xiao].isNull)
        XCTAssertTrue(try wars(s).isEmpty)
    }

    func testHistoricalDecisionsAcrossTheReignsWithoutPrematurePersonsOrWars() throws {
        let game = try start(mode: "historical")
        let r = game.run
        try automaticConference(r)
        for (year, month, day) in [(-630, 9, 1), (-630, 9, 2), (-629, 7, 1), (-628, 4, 1),
                                   (-628, 12, 1), (-627, 4, 1)] {
            try tick(r, year, month, day)
        }
        XCTAssertEqual(HistoricalTransitions.leader(r, try nation(r, "jin"))?.identity.name.asString, "姬欢")
        XCTAssertEqual(HistoricalTransitions.leader(r, try nation(r, "zheng"))?.identity.name.asString, "姬兰")
        XCTAssertTrue(r.regimes["historyChoices"][xiao]["historical"].isTruthy)
        XCTAssertEqual(try wars(r), ["jin-qin"])
        XCTAssertFalse(r.kin.persons.objectValues.contains { $0.identity.name.optionalString == "华元" })
        for (year, month) in [(-627,12), (-626,10), (-623,1), (-621,4), (-621,8), (-620,4), (-613,5),
                              (-613,7), (-613,9), (-611,8), (-611,11), (-609,5), (-607,9),
                              (-606,10), (-605,6), (-600,9), (-597,1)] {
            try tick(r, year, month, 1)
        }
        XCTAssertEqual(HistoricalTransitions.leader(r, try nation(r, "chu"))?.identity.name.asString, "熊侣")
        XCTAssertEqual(HistoricalTransitions.leader(r, try nation(r, "jin"))?.identity.name.asString, "姬据")
        XCTAssertEqual(try wars(r), ["jin-qin", "zheng-chu"])
        try tick(r, -597, 3, 1)
        XCTAssertEqual(try wars(r), ["jin-qin"])
        try tick(r, -597, 6, 1)
        XCTAssertTrue(r.regimes["historyChoices"][bi]["historical"].isTruthy)
        XCTAssertEqual(try wars(r), ["jin-qin", "jin-chu"])
        for (year, month) in [(-591,7), (-589,8), (-581,6), (-580,10), (-579,5)] {
            try tick(r, year, month, 1)
        }
        XCTAssertEqual(HistoricalTransitions.leader(r, try nation(r, "chu"))?.identity.name.asString, "熊审")
        XCTAssertEqual(try wars(r), ["jin-qin"])
        XCTAssertTrue(r.regimes.firedEvents["cq632_wu_yue_rivalry"].isNull)
        // A date jump alone leaves the original rulers in office. Use real local
        // succession before the later conflict, without importing a future king.
        let before = try game.save()
        for side in ["wu", "yue"] {
            let nid = try nation(r, side)
            let ruler = try XCTUnwrap(HistoricalTransitions.leader(r, nid))
            People.die(r, ruler)
            _ = try XCTUnwrap(HistoricalTransitions.leader(r, nid))
        }
        try tick(r, -496, 5, 1)
        XCTAssertEqual(try wars(r), ["jin-qin", "wu-yue"])
        let spring = HistoricalEvents.allEvents.filter { $0.scenarioIds.contains("chunqiu_632bce") }
        XCTAssertEqual(spring.count, 17)
        for item in spring {
            XCTAssertTrue(r.regimes["historyChoices"][item.id]["historical"].isTruthy, item.id)
        }

        let unchanged = try NativeEngine(world: before)
        unchanged.enableAppRules()
        try tick(unchanged.run, -496, 5, 1)
        XCTAssertTrue(unchanged.run.regimes.firedEvents["cq632_wu_yue_rivalry"].isNull)
    }

    func testOldSaveDoesNotAcquireNewInterventionsOrReassignItsLeaders() throws {
        let game = try start(mode: "historical")
        let r = game.run
        r.regimes["historyRevision"] = JS(624)
        let original = try nation(r, "jin")
        let oldLeader = HistoricalTransitions.leader(r, original)?.id.safeOptionalInt
        for party in ["jin", "qin", "qi"] {
            HistoricalEvents.forceHistoricalWar(r, attacker: try nation(r, party), defender: try nation(r, "chu"),
                                                callAllies: false, reason: "旧档原有交战")
        }
        let restored = try reload(game)
        let s = restored.run
        try tick(s, -632, 4, 18)
        XCTAssertTrue(s.regimes.firedEvents[battle].isNull)
        XCTAssertTrue(s.regimes.firedEvents[relief].isNull)
        XCTAssertEqual(try wars(s), ["jin-chu", "song-chu", "qi-chu", "qin-chu"])
        try tick(s, -628, 12, 1)
        XCTAssertEqual(HistoricalTransitions.leader(s, original)?.id.safeOptionalInt, oldLeader)
        XCTAssertTrue(s.regimes.firedEvents[expedition].isNull)
    }
}
