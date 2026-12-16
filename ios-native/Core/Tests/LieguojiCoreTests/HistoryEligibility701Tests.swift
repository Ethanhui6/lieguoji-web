import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryEligibility701Tests: XCTestCase {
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
        HistoricalEvents.resetExternalEvents()
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }


    private typealias Row = [String: Any]
    private let us = "usa_1962", ussr = "ussr_1962"

    private func rule(_ id: String, conditions: [Row] = [], effect: String = "ack", allowDead: Bool = false) -> Row {
        let choices: [Row] = [
            ["title":"接受", "subtitle":"", "isHistorical":true, "effectCode":effect],
            ["title":"另议", "subtitle":"", "isHistorical":false, "effectCode":"ack"]
        ]
        return ["id": id, "scenarioIds": ["cuban_1962"], "triggerYear": 1962, "triggerMonth": 10, "triggerDay": 16,
                "minDay": 0, "title": id, "headline": "议事", "dateLabel": "1962年10月", "body": "待议",
                "effectSummary": "本局选择", "illustration": "diplomacy", "actorSpecId": us, "targetSpecId": ussr,
                "choices": choices, "conditions": conditions, "allowDeadTarget": allowDead]
    }

    private func install(_ rules: [Row]) throws -> HistoricalEvents.ExternalPackLoadResult {
        let pack: Row = ["packVersion":1, "packId":"live701", "events": rules]
        return HistoricalEvents.loadExternalEventPack(jsonData: try JSONSerialization.data(withJSONObject: pack))
    }

    private func focus(_ r: JS, _ rules: [Row], automatic: Bool = false) throws {
        let result = try install(rules)
        XCTAssertTrue(result.ok, result.reason)
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array()
        r.regimes.obsoleteEvents = .object()
        let active = Set(rules.compactMap { $0["id"] as? String })
        for event in HistoricalEvents.allEvents where !active.contains(event.id) {
            r.regimes.obsoleteEvents[event.id] = JS(1)
        }
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: automatic ? "historical" : "decide").ok)
    }

    private func nation(_ r: JS, _ spec: String) throws -> String {
        try XCTUnwrap(HistoricalEvents.nationId(r, specId: spec))
    }

    private func status(_ r: JS, _ id: String) throws -> HistoricalEvents.EventStatusSnapshot {
        try XCTUnwrap(HistoricalEvents.upcomingEventStatuses(r).first { $0.id == id })
    }

    func testNamedLeaderDiesBeforeApprovalAfterLoad() throws {
        let game = try start("cuban_1962", "decide")
        let id = "v39_cb_u2_photos_excomm"
        let original = try XCTUnwrap(HistoricalEvents.pendingModal(game.run)?.triggerReason)
        XCTAssertEqual(try status(game.run, id).decision?.triggerReason, original)
        let copy = try NativeEngine(world: game.save())
        copy.enableAppRules()
        let r = copy.run
        let president = try XCTUnwrap(HistoricalTransitions.leader(r, try nation(r, us)))
        president.isAlive = JS(false)
        let reply = HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0)
        XCTAssertTrue(reply.reason.contains("肯尼迪"), reply.reason)
        XCTAssertTrue(r.regimes.firedEvents[id].isNull)
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
        XCTAssertNil(HistoricalEvents.pendingModal(r))
        let row = try status(r, id)
        XCTAssertEqual(row.status, "obsolete")
        XCTAssertEqual(row.decision?.triggerReason, original)
        XCTAssertEqual(row.decision?.reason, reply.reason)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 1).ok)
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
    }

    func testTruceStopsAQueuedEscalationAndKeepsUnrelatedChoice() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live701_war"
        let a = try nation(r, us), b = try nation(r, ussr)
        try focus(r, [rule(id, effect: "war:\(us):\(ussr):0")])
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        let stale = r.regimes.pendingEvent.clone()
        let other = JS.object()
        other.id = JS("other")
        other.resolved = JS(true)
        r.regimes.eventQueue = .array([stale, other])
        let relation = Wars.relation(r, a, b) ?? JS.object()
        if relation.a.isNull {
            relation.a = JS(a)
            relation.b = JS(b)
            r.world.statecraft.relations.push(relation)
        }
        relation.status = JS("peace")
        relation.truceUntilDay = JS(r.world.day.asInt + 25)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).reason.contains("停战"))
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
        XCTAssertTrue(r.regimes.firedEvents[id].isNull)
        XCTAssertEqual(relation.status.asString, "peace")
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, "other")
        XCTAssertEqual(r.regimes.eventQueue.length, 0)
        XCTAssertTrue(try status(r, id).decision?.reason?.contains("停战") == true)
    }

    func testTruceStillAllowsAPeacefulReply() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live701_peaceful"
        let a = try nation(r, us), b = try nation(r, ussr)
        try focus(r, [rule(id, effect: "war:\(us):\(ussr):0")])
        let relation = Wars.relation(r, a, b) ?? JS.object()
        if relation.a.isNull {
            relation.a = JS(a)
            relation.b = JS(b)
            r.world.statecraft.relations.push(relation)
        }
        relation.status = JS("peace")
        relation.truceUntilDay = JS(r.world.day.asInt + 25)
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 1).ok)
        XCTAssertEqual(r.regimes["historyChoices"][id]["index"].safeOptionalInt, 1)
        XCTAssertEqual(relation.status.asString, "peace")
    }

    func testLostContactAndLostTerritoryDoNotCountAsPeaceOrOccupation() throws {
        let game = try start("cuban_1962")
        let r = game.run
        let a = try nation(r, us), b = try nation(r, ussr), third = try nation(r, "india_1962")
        let provinces = r.world.provinces.asArray.filter { $0.controller.optionalString == b }
        XCTAssertGreaterThan(provinces.count, 2)
        let occupied: Row = ["type":"occupiedRatio", "specId":us, "otherSpecId":ussr, "minRatio":0.5]
        let peace: Row = ["type":"atPeace", "specId":us, "otherSpecId":ussr]
        let fell: Row = ["type":"nationDead", "specId":ussr]
        let id = "live701_occupation"
        try focus(r, [rule(id, conditions: [occupied]), rule("live701_peace", conditions: [peace], allowDead: true),
                      rule("live701_successor", conditions: [fell], allowDead: true)])
        r.regimes["chronologyVersion"] = .null
        for p in provinces { p.legalOwner = JS(b); p.controller = JS(third) }
        XCTAssertFalse(try XCTUnwrap(status(r, id).conditions.first).met)
        XCTAssertFalse(try XCTUnwrap(status(r, "live701_peace").conditions.first).met)
        for p in provinces.dropFirst() { p.controller = JS(a) }
        provinces.first?.controller = JS(b)
        XCTAssertTrue(try XCTUnwrap(status(r, id).conditions.first).met)
        for p in provinces { p.controller = JS(third) }
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, "live701_successor")
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "live701_successor", choiceIndex: 1).ok)
        XCTAssertEqual(r.regimes["historyChoices"]["live701_successor"]["index"].safeOptionalInt, 1)
    }

    func testProofUsesSatisfiedBranchAndCurrentControlOnNextDecision() throws {
        let game = try start("cuban_1962")
        let r = game.run
        let victim = try nation(r, ussr)
        let count = r.world.provinces.asArray.filter { $0.controller.optionalString == victim }.count
        XCTAssertGreaterThan(count, 2)
        let before: Row = ["type":"provinceCountAtLeast", "specId":ussr, "count":count]
        let alternative: [Row] = [
            ["type":"leaderIs", "specId":us, "personName":"不存在的首脑"],
            ["type":"leaderIs", "specId":us, "personName":"约翰·肯尼迪"]
        ]
        let first = "live701_a", second = "live701_b"
        try focus(r, [rule(first, conditions: [before, ["type":"anyOf", "children":alternative]],
                               effect: "cede:\(ussr):\(us):20"),
                      rule(second, conditions: [before])], automatic: true)
        HistoricalEvents.tickDay(r)
        let frozen = try XCTUnwrap(status(r, first).decision?.triggerReason)
        XCTAssertTrue(frozen.contains("肯尼迪"), frozen)
        XCTAssertFalse(frozen.contains("不存在的首脑"))
        XCTAssertTrue(frozen.contains("\(count)/\(count)州"), frozen)
        XCTAssertLessThan(r.world.provinces.asArray.filter { $0.controller.optionalString == victim }.count, count)
        XCTAssertTrue(r.regimes.firedEvents[second].isNull)
        let copy = try NativeEngine(world: game.save())
        copy.enableAppRules()
        XCTAssertEqual(try status(copy.run, first).decision?.triggerReason, frozen)
    }

    func testMalformedNestedConditionDoesNotEraseParticipant() throws {
        let id = "live701_invalid"
        let members: [Row] = [["type":"nationAlive", "specId":us], ["type":"personAlive", "specId":us]]
        let result = try install([rule(id, conditions: [["type":"allOf", "children":members]])])
        XCTAssertFalse(result.ok)
        XCTAssertEqual(result.errors.first?.code, "invalid_condition")
        XCTAssertNil(HistoricalEvents.eventById[id])
    }
}
