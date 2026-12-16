import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryAlliances642Tests: XCTestCase {
    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func start(_ scene: String, events: Set<String>) throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: scene))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var opts = NativeCreation.Options(seed: "courts-638-" + scene, template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        opts.historicalScenario = sc
        opts.historicalRoute = "historical"
        opts.eventControl = "decide"
        let made = try NativeCreation.generate(opts, inputs: inputs, worldId: scene, runId: "courts")
        let game = try NativeEngine(world: Data(made.json.utf8))
        game.enableAppRules()
        // Advance to the dates under test, without queuing unrelated decisions.
        let r = game.run
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array()
        r.regimes.obsoleteEvents = .object()
        for ev in HistoricalEvents.allEvents where !events.contains(ev.id) { r.regimes.obsoleteEvents[ev.id] = JS(1) }
        return game
    }

    private func reload(_ data: Data) throws -> NativeEngine {
        let game = try NativeEngine(world: data)
        game.enableAppRules()
        return game
    }

    private func nation(_ r: JS, _ key: String) throws -> String {
        try XCTUnwrap(HistoricalEvents.nationId(r, specId: key), key)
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

    private func decide(_ r: JS, _ id: String, _ index: Int = 0) throws {
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: index).ok)
        XCTAssertEqual(r.regimes["historyChoices"][id]["index"].safeOptionalInt, index, id)
    }

    private func wars(_ r: JS) -> Set<String> {
        var result = Set<String>()
        for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
            let pair = [rel.a.asString, rel.b.asString].map { r.regimes.historicalSpecIds[$0].asString }
            result.insert(pair.sorted().joined(separator: "/"))
        }
        return result
    }

    private let initial: Set<String> = ["britain/france", "france/spain", "france/portugal", "france/russia", "britain/denmark"]

    func testOpeningAndMadridRespectDateAndTheSalamancaChoice() throws {
        let battle = "salamanca_1812", madrid = "v642_np_madrid_1812"
        let game = try start("napoleon_1812", events: [battle, madrid])
        let r = game.run
        XCTAssertEqual(wars(r), initial)
        let uk = try nation(r, "britain"), france = try nation(r, "france")
        XCTAssertFalse(Alliances.areAllies(r, uk, try nation(r, "russia")))
        XCTAssertTrue(Alliances.areAllies(r, france, try nation(r, "denmark")))
        XCTAssertTrue(Alliances.areAllies(r, uk, try nation(r, "portugal")))
        XCTAssertTrue(r.regimes["historyBackground"]["ottoman_danube_1812"].isTruthy)
        let aid = HistoricalDiplomacy.links(r, nationId: france).filter { $0.kind == "辅助军协约" }
        XCTAssertEqual(Set(aid.map(\.partnerId)), [try nation(r, "prussia"), try nation(r, "austria")])
        try tick(r, 1812, 7, 22)
        let saved = game.save()
        try decide(r, battle, 1)
        let alternate = try reload(game.save())
        try tick(alternate.run, 1812, 8, 12)
        XCTAssertTrue(alternate.run.regimes.firedEvents[madrid].isNull)
        let yes = try reload(saved)
        try decide(yes.run, battle)
        try tick(yes.run, 1812, 8, 11)
        XCTAssertTrue(yes.run.regimes.firedEvents[madrid].isNull)
        try tick(yes.run, 1812, 8, 12)
        try decide(yes.run, madrid)
        XCTAssertEqual(wars(yes.run), initial)
    }

    func testPrussianNeutralityAllianceAndWarAreSeparateAndAustriaCanDecline() throws {
        let tau = "v39_np_tauroggen_prussia", pact = "v642_np_kalisz_1813", pr = "prussia_liberation_1813"
        let talks = "armistice_plaswitz_1813", au = "austria_coalition_1813", battle = "leipzig_nations_1813"
        let game = try start("napoleon_1812", events: [tau, pact, pr, talks, au, battle])
        let r = game.run
        let berlin = try nation(r, "prussia"), moscow = try nation(r, "russia")
        try tick(r, 1812, 12, 30)
        let before = game.save()
        try decide(r, tau)
        XCTAssertFalse(Alliances.areAllies(r, berlin, moscow))
        XCTAssertEqual(wars(r), initial)
        try tick(r, 1813, 2, 28)
        try decide(r, pact)
        XCTAssertTrue(Alliances.areAllies(r, berlin, moscow))
        XCTAssertEqual(wars(r), initial)
        try tick(r, 1813, 3, 17)
        try decide(r, pr)
        XCTAssertEqual(wars(r), initial.union(["france/prussia"]))
        try tick(r, 1813, 6, 4)
        try decide(r, talks)
        try tick(r, 1813, 8, 12)
        let pending = game.save()
        try decide(r, au, 1)
        try tick(r, 1813, 10, 16)
        XCTAssertTrue(r.regimes.firedEvents[battle].isNull)
        XCTAssertEqual(wars(r), initial.union(["france/prussia"]))
        let accepting = try reload(pending)
        try decide(accepting.run, au)
        XCTAssertEqual(wars(accepting.run), initial.union(["france/prussia", "austria/france"]))
        try tick(accepting.run, 1813, 10, 16)
        try decide(accepting.run, battle)
        let refusing = try reload(before)
        try decide(refusing.run, tau, 1)
        try tick(refusing.run, 1813, 2, 28)
        try tick(refusing.run, 1813, 3, 17)
        XCTAssertTrue(refusing.run.regimes.firedEvents[pr].isNull)
        XCTAssertFalse(Alliances.areAllies(refusing.run, berlin, moscow))
        XCTAssertEqual(wars(refusing.run), initial)
    }

    func testSwedishTreatyDoesNotStartANordicWarAndKielEndsBothWars() throws {
        let agreement = "v642_np_sweden_treaty_1813", action = "sweden_coalition_1813"
        let north = "v642_np_holstein_1813", kiel = "treaty_of_kiel_1814"
        let game = try start("napoleon_1812", events: [agreement, action, north, kiel])
        let r = game.run
        try tick(r, 1813, 3, 3)
        try decide(r, agreement)
        XCTAssertEqual(wars(r), initial)
        try tick(r, 1813, 5, 15)
        try decide(r, action)
        XCTAssertEqual(wars(r), initial.union(["france/sweden"]))
        try tick(r, 1813, 12, 5)
        XCTAssertTrue(r.regimes.firedEvents[north].isNull)
        r.regimes.firedEvents["v39_np_leipzig_nations"] = JS(475)
        try tick(r, 1813, 12, 6)
        try decide(r, north)
        XCTAssertEqual(wars(r), initial.union(["france/sweden", "denmark/sweden"]))
        let denmark = try nation(r, "denmark")
        let held = r.world.provinces.asArray.filter { $0.controller.asString == denmark }.count
        try tick(r, 1814, 1, 14)
        try decide(r, kiel)
        XCTAssertFalse(Alliances.areAllies(r, denmark, try nation(r, "france")))
        XCTAssertEqual(wars(r), initial.subtracting(["britain/denmark"]).union(["france/sweden"]))
        XCTAssertEqual(r.world.provinces.asArray.filter { $0.controller.asString == denmark }.count, held)
    }

    func testChuHanHasNoAutomaticWarsAndYingBuCanStayOut() throws {
        let command = "v39_ch_01_dengtan", qi = "v39_ch_03_tianrong_qi", camp = "v642_ch_qi_campaign"
        let march = "v39_ch_02_chencang", emperor = "v39_ch_04_yidi_assassination", han = "v642_ch_luoyang"
        let battle = "v39_ch_05_pengcheng", envoy = "v39_ch_10_suihe_yingbu"
        let game = try start("chu_han_206bce", events: [command, qi, camp, march, emperor, han, battle, envoy])
        let r = game.run
        let chu = try nation(r, "xichu"), bu = try nation(r, "jiujiang"), liu = try nation(r, "han_liu")
        let rui = try nation(r, "hengshan")
        XCTAssertNil(Vassals.overlord(r, bu))
        XCTAssertFalse(Alliances.areAllies(r, chu, rui))
        XCTAssertTrue(wars(r).isEmpty)
        try tick(r, -206, 6, 5)
        try decide(r, command)
        try tick(r, -206, 7, 5)
        try decide(r, qi)
        XCTAssertTrue(wars(r).isEmpty)
        try tick(r, -206, 8, 5)
        try decide(r, march)
        XCTAssertEqual(wars(r), ["han_liu/yong_qin"])
        XCTAssertEqual(Vassals.overlord(r, try nation(r, "sai_qin")), liu)
        try tick(r, -206, 10, 5)
        try decide(r, emperor)
        XCTAssertEqual(wars(r), ["han_liu/yong_qin"])
        try tick(r, -205, 1, 5)
        try decide(r, camp)
        XCTAssertEqual(wars(r), ["han_liu/yong_qin", "qi_tian/xichu"])
        try tick(r, -205, 3, 5)
        try decide(r, han)
        try tick(r, -205, 4, 5)
        try decide(r, battle)
        try tick(r, -205, 6, 5)
        let save = game.save()
        try decide(r, envoy, 1)
        XCTAssertFalse(Alliances.areAllies(r, bu, liu))
        XCTAssertFalse(wars(r).contains("jiujiang/xichu"))
        let agree = try reload(save)
        try decide(agree.run, envoy)
        XCTAssertTrue(Alliances.areAllies(agree.run, bu, liu))
        XCTAssertTrue(wars(agree.run).contains("jiujiang/xichu"))
        XCTAssertFalse(wars(agree.run).contains { $0.contains("hengshan") })
        XCTAssertNil(Vassals.overlord(agree.run, rui))
    }

    func testWuRuiRequiresHanAccessionAndPeaceAndDoesNotFollowYingBuAutomatically() throws {
        let gaixia = "v39_ch_15_gaixia_ambush", throne = "v39_ch_18_han_empire_founding"
        let fief = "v39_ch_17_hengshan_wurui"
        let game = try start("chu_han_206bce", events: [gaixia, throne, fief])
        let r = game.run
        let chu = try nation(r, "xichu"), liu = try nation(r, "han_liu"), rui = try nation(r, "hengshan")
        // Only the antecedent to Gaixia is preselected. The accession and
        // reassignment use the actual choice resolver and live diplomacy.
        let treaty = "v39_ch_14_honggou_treaty"
        r.regimes.firedEvents[treaty] = JS(1)
        r.regimes["historyChoices"][treaty] = .object()
        r.regimes["historyChoices"][treaty]["historical"] = JS(true)
        HistoricalEvents.forceHistoricalWar(r, attacker: liu, defender: chu, callAllies: false, reason: "楚汉相争")
        try tick(r, -202, 1, 5)
        try decide(r, gaixia)
        try tick(r, -202, 2, 2)
        XCTAssertTrue(r.regimes.firedEvents[throne].isNull)
        XCTAssertTrue(r.regimes.firedEvents[fief].isNull)
        HistoricalEvents.forceHistoricalPeace(r, a: liu, b: chu)
        try tick(r, -202, 2, 3)
        try decide(r, throne)
        try tick(r, -202, 2, 4)
        let pending = game.save()
        try decide(r, fief, 1)
        XCTAssertNil(Vassals.overlord(r, rui))
        let accepted = try reload(pending)
        try decide(accepted.run, fief)
        XCTAssertEqual(Vassals.overlord(accepted.run, rui), liu)
        XCTAssertTrue(wars(accepted.run).isEmpty)
    }
}
