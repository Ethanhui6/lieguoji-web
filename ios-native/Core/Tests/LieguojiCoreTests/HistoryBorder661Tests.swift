import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryBorder661Tests: XCTestCase {
    private let event = "cb1962_sino_indian_border"

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func october20(manual: Bool = false) throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "cuban_1962"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var opt = NativeCreation.Options(seed: "history-cuban_1962", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = manual ? "decide" : "historical"
        let made = try NativeCreation.generate(opt, inputs: inputs, worldId: sc.id, runId: "new-" + sc.id)
        let game = try NativeEngine(world: Data(made.json.utf8))
        game.enableAppRules()
        if manual {
            XCTAssertTrue(HistoricalEvents.resolveChoice(game.run, eventId: "v39_cb_u2_photos_excomm", choiceIndex: 0).ok)
        }
        game.advance(days: 4)
        XCTAssertEqual(game.run.life.currentDate.day.safeOptionalInt, 20)
        if manual { XCTAssertEqual(HistoricalEvents.pendingModal(game.run)?.id, event) }
        return game
    }

    private func countries(_ r: JS) throws -> (String, String) {
        let a = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "prc_1962"))
        let b = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "india_1962"))
        return (a, b)
    }

    private func active(_ r: JS, _ a: String, _ b: String) -> [JS] {
        r.nativeWars.campaigns.asArray.filter { $0.endedTick.isNull && Wars.coversPair($0, r.nativeWars, a, b) }
    }

    private func november22(_ r: JS) {
        HistoricalDiplomacy.advance(r, year: 1962, month: 11, day: 22)
    }

    func testOriginalBorderWarCeasesOnlyOnNovember22AcrossSave() throws {
        let game = try october20()
        let (a, b) = try countries(game.run)
        let id = try XCTUnwrap(game.run.regimes["historyChoices"][event]["borderWarId"].safeOptionalInt)
        XCTAssertEqual(active(game.run, a, b).map { $0.id.asInt }, [id])
        let loaded = try NativeEngine(world: game.save())
        loaded.enableAppRules()
        let r = loaded.run
        loaded.advance(days: 32)
        XCTAssertEqual(r.life.currentDate.month.safeOptionalInt, 11)
        XCTAssertEqual(r.life.currentDate.day.safeOptionalInt, 21)
        XCTAssertEqual(Wars.relation(r, a, b)?.status.optionalString, "war")
        XCTAssertEqual(active(r, a, b).map { $0.id.asInt }, [id])

        loaded.advance(days: 1)
        XCTAssertEqual(r.life.currentDate.day.safeOptionalInt, 22)
        let rel = try XCTUnwrap(Wars.relation(r, a, b))
        XCTAssertEqual(rel.status.optionalString, "peace")
        XCTAssertEqual(rel.truceUntilDay.safeOptionalInt, r.world.day.asInt + 30)
        XCTAssertTrue(active(r, a, b).isEmpty)
        XCTAssertFalse(r.warfare.campaigns.asArray.contains {
            $0.endedTick.isNull && Set([$0.a.asString, $0.b.asString]) == Set([a, b])
        })
        let choice = r.regimes["historyChoices"][event]
        XCTAssertTrue(choice["borderWarId"].isNull)
        XCTAssertTrue(choice["changes"].asArray.contains { $0.asString.contains("边界争议仍未解决") })
        let count = r.chronicle.entries.length
        november22(r)
        XCTAssertEqual(r.chronicle.entries.length, count)
        let saved = try NativeEngine(world: loaded.save())
        XCTAssertEqual(Wars.relation(saved.run, a, b)?.status.optionalString, "peace")
        XCTAssertEqual(saved.run.regimes["historyChoices"][event]["changes"].json, choice["changes"].json)
    }

    func testNegotiationOldSaveOrPreexistingWarCannotAuthorizeCeasefire() throws {
        let game = try october20(manual: true)
        let snapshot = game.save()
        let (a, b) = try countries(game.run)
        for variant in ["talks", "legacy", "preexisting", "chosen"] {
            let loaded = try NativeEngine(world: snapshot)
            loaded.enableAppRules()
            let r = loaded.run
            if variant == "legacy" { r.regimes.delete("borderCeasefire661") }
            if variant == "preexisting" {
                HistoricalEvents.forceHistoricalWar(r, attacker: a, defender: b, callAllies: false, reason: "先前战事")
            }
            XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: event, choiceIndex: variant == "talks" ? 1 : 0).ok)
            let choice = r.regimes["historyChoices"][event]
            XCTAssertTrue(choice["manual"].isTruthy)
            if variant == "talks" {
                XCTAssertNotEqual(Wars.relation(r, a, b)?.status.optionalString, "war")
                HistoricalEvents.forceHistoricalWar(r, attacker: a, defender: b, callAllies: false, reason: "另起战事")
            }
            XCTAssertEqual(active(r, a, b).count, 1)
            XCTAssertEqual(!choice["borderWarId"].isNull, variant == "chosen", variant)
            november22(r)
            XCTAssertEqual(Wars.relation(r, a, b)?.status.optionalString, variant == "chosen" ? "peace" : "war", variant)
            XCTAssertEqual(active(r, a, b).count, variant == "chosen" ? 0 : 1, variant)
        }
    }

    func testRenewedConflictEvenOnOriginalDayIsNotTheEventWar() throws {
        let game = try october20()
        let (a, b) = try countries(game.run)
        let snapshot = game.save()
        for variant in ["sameDay", "later", "directOrder"] {
            let loaded = try NativeEngine(world: snapshot)
            loaded.enableAppRules()
            let r = loaded.run
            let oldID = try XCTUnwrap(active(r, a, b).first?.id.safeOptionalInt)
            let since = Wars.relation(r, a, b)?.sinceDay.safeOptionalInt
            if variant == "directOrder" {
                XCTAssertTrue(GodPowersEngine.forcePeace(r, nationA: b, nationB: a).ok)
                XCTAssertTrue(GodPowersEngine.forceDeclareWar(r, attacker: a, defender: b).ok)
                XCTAssertTrue(r.regimes["historyChoices"][event]["borderWarId"].isNull)
            } else {
                HistoricalEvents.forceHistoricalPeace(r, a: a, b: b)
                if variant == "later" { loaded.advance(days: 1) }
                let relation = try XCTUnwrap(Wars.relation(r, a, b))
                XCTAssertGreaterThan(try XCTUnwrap(relation.truceUntilDay.safeOptionalInt), r.world.day.asInt)
                HistoricalEvents.forceHistoricalWar(r, attacker: a, defender: b, callAllies: false, reason: "休战期间")
                XCTAssertTrue(active(r, a, b).isEmpty, variant)
                XCTAssertEqual(relation.status.optionalString, "peace", variant)
                // Exercise the same-day and next-day replacement separately
                // from the treaty. An active truce now blocks an event war.
                relation.truceUntilDay = r.world.day.clone()
                HistoricalEvents.forceHistoricalWar(r, attacker: a, defender: b, callAllies: false, reason: "另起战事")
                XCTAssertNotEqual(try XCTUnwrap(active(r, a, b).first?.id.safeOptionalInt), oldID)
            }
            XCTAssertEqual(Wars.relation(r, a, b)?.sinceDay.safeOptionalInt == since, variant != "later")
            XCTAssertEqual(Wars.relation(r, a, b)?.status.optionalString, "war", variant)
            let replacement = try XCTUnwrap(active(r, a, b).first?.id.safeOptionalInt)
            november22(r)
            XCTAssertEqual(Wars.relation(r, a, b)?.status.optionalString, "war", variant)
            XCTAssertEqual(active(r, a, b).first?.id.safeOptionalInt, replacement, variant)
        }
    }

    func testDisappearanceThirdPartyAndSandboxPreventCeasefireButIndependentWarContinues() throws {
        let game = try october20()
        let r = game.run
        let (a, b) = try countries(r)
        let other = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "usa_1962"))
        let war = try XCTUnwrap(active(r, a, b).first)
        let rel = try XCTUnwrap(Wars.relation(r, a, b))
        func stillAtWar(_ reason: String) {
            november22(r)
            XCTAssertEqual(rel.status.optionalString, "war", reason)
            XCTAssertTrue(war.endedTick.isNull, reason)
        }
        let original = r.nativeWars.campaigns
        r.nativeWars.campaigns = .array(original.asArray.filter { $0 !== war })
        stillAtWar("原战役已消失")
        r.nativeWars.campaigns = original
        let past = rel.sinceDay.clone()
        rel.sinceDay = JS(past.asInt + 1)
        stillAtWar("同一对国家但起日已变")
        rel.sinceDay = past

        let members = war.participants
        let third = JS.object()
        third.stateId = JS(Wars.stateNumber(r, other))
        third.side = JS(1)
        war.participants = .array(members.asArray + [third])
        stillAtWar("第三国加入原战役")
        war.participants = members
        let parallel = war.clone()
        parallel.id = JS(99999)
        parallel.participants.push(third)
        r.nativeWars.campaigns = .array(original.asArray + [parallel])
        stillAtWar("另有包含双方的战役")
        r.nativeWars.campaigns = original

        let holding = r.world.provinces.asArray.filter { $0.controller.optionalString == b }
        XCTAssertFalse(holding.isEmpty)
        for p in holding { p.controller = JS(other) }
        stillAtWar("一方已无领地")
        for p in holding { p.controller = JS(b) }
        HistoricalEvents.setHistoricalRoute(r, route: "sandbox")
        stillAtWar("已切换架空路线")
        HistoricalEvents.setHistoricalRoute(r, route: "historical")

        HistoricalEvents.forceHistoricalWar(r, attacker: other, defender: a, callAllies: false, reason: "独立战事")
        let foreign = try XCTUnwrap(active(r, a, other).first)
        november22(r)
        XCTAssertEqual(rel.status.optionalString, "peace")
        XCTAssertFalse(war.endedTick.isNull)
        XCTAssertTrue(foreign.endedTick.isNull)
        XCTAssertEqual(Wars.relation(r, other, a)?.status.optionalString, "war")
    }
}
