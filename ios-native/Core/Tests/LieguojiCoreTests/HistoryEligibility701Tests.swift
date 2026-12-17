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

    // MARK: - 43.1.3 / 712

    private func truce(_ r: JS, forDays days: Int) throws -> JS {
        let a = try nation(r, us), b = try nation(r, ussr)
        let relation = Wars.relation(r, a, b) ?? JS.object()
        if relation.a.isNull {
            relation.a = JS(a)
            relation.b = JS(b)
            r.world.statecraft.relations.push(relation)
        }
        relation.status = JS("peace")
        relation.truceUntilDay = JS(r.world.day.asInt + days)
        return relation
    }

    func test712AutomaticTruceWaitsUntilDeadlineAndRemembersWhyAfterLoad() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live712_recover"
        try focus(r, [rule(id, effect: "war:\(us):\(ussr):0")], automatic: true)
        let day = r.world.day.asInt
        let relation = try truce(r, forDays: 3)
        let preview = try status(r, id)
        XCTAssertEqual(preview.status, "pending")
        XCTAssertTrue(preview.conditions.contains { !$0.met && $0.detail.contains("停战") })
        XCTAssertNil(preview.decision)
        HistoricalEvents.tickDay(r)
        let first = try XCTUnwrap(status(r, id).decision?.reason)
        XCTAssertTrue(first.contains("还剩3日"), first)
        r.world.day = JS(day + 2)
        HistoricalEvents.tickDay(r)
        let delayed = try XCTUnwrap(status(r, id).decision)
        XCTAssertEqual(delayed.reason, first)
        XCTAssertEqual(delayed.delayedDay, day)
        XCTAssertTrue(delayed.lastBlockReason?.contains("还剩1日") == true)
        XCTAssertNil(delayed.recoveryReason)
        XCTAssertTrue(r.regimes.obsoleteEvents[id].isNull)
        XCTAssertEqual(relation.status.optionalString, "peace")
        let copy = try NativeEngine(world: game.save())
        copy.enableAppRules()
        let restored = copy.run
        restored.world.day = JS(day + 3)
        XCTAssertEqual(try status(restored, id).status, "ready")
        XCTAssertNil(try status(restored, id).decision?.recoveryReason)
        HistoricalEvents.tickDay(restored)
        let choice = try XCTUnwrap(status(restored, id).decision)
        XCTAssertEqual(choice.reason, first)
        XCTAssertEqual(choice.manual, false)
        XCTAssertEqual(choice.day, day + 3)
        XCTAssertTrue(choice.recoveryReason?.contains("距首次暂缓3日") == true)
        XCTAssertEqual(HistoricalEvents.pendingModal(restored)?.recoveryReason, choice.recoveryReason)
        restored.world.day = JS(day + 4)
        HistoricalEvents.tickDay(restored)
        XCTAssertEqual(try status(restored, id).decision, choice)
    }

    func test712OldSaveKeepsItsOriginalTruceRuling() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live712_old"
        r.regimes["historyRevision"] = JS(701)
        try focus(r, [rule(id, effect: "war:\(us):\(ussr):0")], automatic: true)
        _ = try truce(r, forDays: 2)
        HistoricalEvents.tickDay(r)
        r.world.day = JS(r.world.day.asInt + 3)
        HistoricalEvents.tickDay(r)
        let row = try status(r, id)
        XCTAssertEqual(row.status, "obsolete")
        XCTAssertNil(row.decision?.recoveryReason)
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
    }

    func test712UnapprovedCardCannotUnlockSuccessorAndWithdrawnChoiceNeverAutoApplies() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live712_a", successor = "live712_b"
        var next = rule(successor)
        next["requiresEvent"] = id
        try focus(r, [rule(id, effect: "war:\(us):\(ussr):0"), next])
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertEqual(try status(r, successor).status, "pending")
        r.regimes.eventQueue = .array([r.regimes.pendingEvent.clone()])
        let relation = try truce(r, forDays: 2)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).reason.contains("停战"))
        XCTAssertNil(HistoricalEvents.pendingModal(r))
        HistoricalEvents.tickDay(r)
        XCTAssertNil(HistoricalEvents.pendingModal(r))
        XCTAssertTrue(r.regimes.obsoleteEvents[id].isNull)
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
        r.world.day = JS(r.world.day.asInt + 2)
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertNotNil(HistoricalEvents.pendingModal(r)?.recoveryReason)
        XCTAssertEqual(relation.status.optionalString, "peace")
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 1).ok)
        XCTAssertEqual(r.regimes["historyChoices"][id]["index"].safeOptionalInt, 1)
        XCTAssertEqual(try status(r, successor).status, "ready")
    }

    func test712ReplacedOfferRequiresANewDecision() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live712_edit"
        try focus(r, [rule(id, effect: "gold:\(us):999")])
        HistoricalEvents.tickDay(r)
        let actor = try nation(r, us)
        let before = r.finance.nations[actor].gold.optionalNumber
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertTrue(try install([rule(id)]).ok)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).reason.contains("选项已经更新"))
        XCTAssertEqual(r.finance.nations[actor].gold.optionalNumber, before)
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.choices.first?.effectCode, "ack")
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).ok)
        XCTAssertNotNil(try status(r, id).decision?.recoveryReason)
    }

    func test712ReversalPreviewIsPureAndAwardIsNotRepeated() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live712_reverse"
        let actor = try nation(r, us), target = try nation(r, ussr)
        try focus(r, [rule(id, effect: "cede:\(ussr):\(us):10")], automatic: true)
        let provinces = r.world.provinces.asArray
        r.regimes.initialProvCounts[actor] = JS(4 * provinces.filter { $0.controller.optionalString == actor }.count)
        r.regimes.initialProvCounts[target] = JS(provinces.filter { $0.controller.optionalString == target }.count)
        r.world.day = JS(31)
        let gold = r.finance.nations[target].gold.asNumber
        let preview = try status(r, id)
        XCTAssertEqual(preview.status, "pending")
        XCTAssertTrue(preview.conditions.contains { !$0.met && $0.detail.contains("25%") })
        XCTAssertTrue(r.regimes.butterflyEvents[id].isNull)
        XCTAssertEqual(r.finance.nations[target].gold.asNumber, gold)
        HistoricalEvents.tickDay(r)
        let row = try status(r, id)
        XCTAssertEqual(row.status, "obsolete")
        let record = try XCTUnwrap(row.decision?.lastBlockReason)
        XCTAssertTrue(record.contains("100%") && record.contains("25%"), record)
        XCTAssertEqual(r.finance.nations[target].gold.asNumber, gold + 220, accuracy: 0.01)
        r.regimes.initialProvCounts[actor] = JS(1)
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(try status(r, id).conditions.first?.detail, record)
        XCTAssertEqual(r.finance.nations[target].gold.asNumber, gold + 220, accuracy: 0.01)
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
    }

    func test712UnmappedParticipantIsNotAConqueredState() throws {
        let game = try start("cuban_1962")
        let r = game.run, id = "live712_vacant"
        let gates: [Row] = [["type":"nationDead", "specId":ussr], ["type":"provinceCountAtMost", "specId":ussr, "count":0]]
        try focus(r, [rule(id, conditions: gates, allowDead: true)])
        r.regimes.historicalSpecToNation.delete(ussr)
        let row = try status(r, id)
        XCTAssertEqual(row.conditions.filter { !$0.met }.count, 2)
        HistoricalEvents.tickDay(r)
        XCTAssertTrue(r.regimes.firedEvents[id].isNull)
    }

    func test712ImplicitHostilitiesCannotSlipPastTruceOrGrantEarlierReward() throws {
        let game = try start("cuban_1962")
        let r = game.run, actor = try nation(r, us)
        let rows = ["assault_city", "amphibious_assault", "annex"].map { operation in
            rule("live712_\(operation)", effect: "gold:\(us):200|\(operation):\(us):\(ussr):目标:3000")
        }
        try focus(r, rows, automatic: true)
        let before = r.finance.nations[actor].gold.optionalNumber
        let relation = try truce(r, forDays: 8)
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(relation.status.optionalString, "peace")
        XCTAssertEqual(r.finance.nations[actor].gold.optionalNumber, before)
        for rule in rows {
            let id = try XCTUnwrap(rule["id"] as? String)
            XCTAssertTrue(try status(r, id).decision?.reason?.contains("停战") == true)
            XCTAssertTrue(r.regimes.firedEvents[id].isNull)
        }
    }

    func test712TransferUsesTravelAndLeavesManualOrdersAlone() throws {
        let game = try start("cuban_1962")
        let r = game.run, actor = try nation(r, us)
        let site = "调令目的地712"
        let effect = "transfer_front_army:\(us):\(site):1"
        let first = "live712_locked", second = "live712_move"
        try focus(r, [rule(first, effect: effect), rule(second, effect: effect)])
        var route: (army: JS, province: JS)?
        find: for army in r.world.armies.asArray where army.nationId.optionalString == actor && army.status.optionalString == "idle" {
            let id = army.id.asString
            guard ArmyOrders.availableForOperation(r, id: id, day: r.world.day.asInt, manual: []) else { continue }
            for (index, p) in r.world.provinces.asArray.enumerated() where p.controller.optionalString == actor && p.id.asString != army.provinceId.asString {
                if case let .success(order) = ArmyOrders.resolve(r, id, .move(province: index, retreat: false)),
                   order.travel.status.optionalString == "moving" {
                    route = (army, p)
                    break find
                }
            }
        }
        let pair = try XCTUnwrap(route)
        let id = pair.army.id.asString, origin = pair.army.provinceId.optionalString
        pair.province.name = JS(site)
        r.voyages.manualArmies = .array(r.world.armies.asArray.map { $0.id.clone() })
        let initial = r.armyPositions.records[id].json
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, first)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: first, choiceIndex: 0).ok)
        XCTAssertEqual(r.armyPositions.records[id].json, initial)
        XCTAssertEqual(pair.army.provinceId.optionalString, origin)
        XCTAssertTrue(try status(r, first).decision?.changes.contains { $0.contains("没有可调") } == true)
        r.voyages.manualArmies = .array(r.voyages.manualArmies.asArray.filter { $0.optionalString != id })
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, second)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: second, choiceIndex: 0).ok)
        XCTAssertEqual(pair.army.provinceId.optionalString, origin)
        XCTAssertEqual(r.armyPositions.records[id].status.optionalString, "moving")
        XCTAssertEqual(r.regimes.campaignOrders[id].targetId.optionalString, pair.province.id.optionalString)
        XCTAssertTrue(try status(r, second).decision?.changes.contains { $0.contains("1支部队") } == true)
    }

    // MARK: - 43.2.3 / 722
    func test722ModeSwitchUsesFreeBranchAndRechecksHistoricalTruce() throws {
        for mode in ["random", "historical"] {
            let game = try start("cuban_1962", "decide")
            let r = game.run, id = "live722_\(mode)"
            try focus(r, [rule(id, effect: "war:\(us):\(ussr):0")])
            HistoricalEvents.tickDay(r)
            XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
            let relation = try truce(r, forDays: 12)
            XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: mode).ok)
            XCTAssertNil(HistoricalEvents.pendingModal(r))
            XCTAssertEqual(relation.status.optionalString, "peace")
            let choice = r.regimes["historyChoices"][id]
            let announcement = "【历史大事件】\(id)（1962年10月）"
            let entries = r.chronicle.entries.asArray.filter { $0.text.optionalString == announcement }
            XCTAssertEqual(entries.count, mode == "random" ? 1 : 0)
            XCTAssertEqual(r.world.events.asArray.filter { $0.text.optionalString == announcement }.count, entries.count)
            if mode == "random" {
                // Only the peaceful alternative is eligible, independent of the seed.
                XCTAssertEqual(choice["index"].safeOptionalInt, 1)
                XCTAssertFalse(choice["manual"].isTruthy)
                XCTAssertEqual(choice.title.optionalString, "另议")
                XCTAssertTrue(entries.first?.reason.asString.contains("另议") == true)
            } else {
                XCTAssertTrue(choice.isNull)
                XCTAssertTrue(r.regimes.firedEvents[id].isNull)
                XCTAssertTrue(try status(r, id).decision?.reason?.contains("停战") == true)
            }
        }
    }

    func test722ManualAndPriorRevisionAcknowledgementsStayQuiet() throws {
        let game = try start("cuban_1962", "decide")
        let r = game.run
        for revision in [722, 712] {
            let id = "live722_quiet_\(revision)"
            r.regimes["historyRevision"] = JS(revision)
            try focus(r, [rule(id)])
            HistoricalEvents.tickDay(r)
            XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
            if revision == 722 {
                XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).ok)
            } else {
                XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "historical").ok)
            }
            let choice = r.regimes["historyChoices"][id]
            XCTAssertEqual(choice["index"].safeOptionalInt, 0)
            XCTAssertEqual(choice["manual"].isTruthy, revision == 722)
            let announcement = "【历史大事件】\(id)（1962年10月）"
            XCTAssertFalse(r.chronicle.entries.asArray.contains { $0.text.optionalString == announcement })
            XCTAssertFalse(r.world.events.asArray.contains { $0.text.optionalString == announcement })
        }
    }

    func test722EvidenceKeepsAllWinningFactsAcrossSaveAndOmitsFailedConjunction() throws {
        let game = try start("cuban_1962", "decide")
        let r = game.run, id = "live722_facts"
        let n = try nation(r, ussr)
        let count = r.world.provinces.asArray.filter { $0.controller.optionalString == n }.count
        let leader: Row = ["type":"leaderIs", "specId":us, "personName":"约翰·肯尼迪"]
        let actual: Row = ["type":"provinceCountAtLeast", "specId":ussr, "count":count]
        let season: Row = ["type":"seasonMonths", "months":[10]]
        let failed: [Row] = [["type":"provinceCountAtLeast", "specId":ussr, "count":1],
                             ["type":"nationDead", "specId":us]]
        let winning: [Row] = [leader, actual, season, leader]
        let options: [Row] = [["type":"allOf", "children":failed], ["type":"allOf", "children":winning]]
        try focus(r, [rule(id, conditions: [["type":"anyOf", "children":options],
                                            ["type":"nationAlive", "specId":us]])])
        HistoricalEvents.tickDay(r)
        let evidence = try XCTUnwrap(HistoricalEvents.pendingModal(r)?.triggerReason)
        XCTAssertEqual(evidence.components(separatedBy: "肯尼迪").count, 2, evidence)
        XCTAssertTrue(evidence.contains("\(count)/\(count)州"), evidence)
        XCTAssertFalse(evidence.contains("\(count)/1州"), evidence)
        XCTAssertTrue(evidence.contains("时令已到10月"), evidence)
        XCTAssertTrue(evidence.contains("仍在场"), evidence)
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "historical").ok)
        let saved = try NativeEngine(world: game.save())
        saved.enableAppRules()
        XCTAssertEqual(try status(saved.run, id).decision?.triggerReason, evidence)
    }

    func test722ResolvedBulletinDoesNotStrandNextAutomaticDecision() throws {
        let game = try start("cuban_1962", "decide")
        let r = game.run, id = "live722_queue"
        let actor = try nation(r, us)
        try focus(r, [rule(id, effect: "gold:\(us):220")])
        HistoricalEvents.tickDay(r)
        let pending = r.regimes.pendingEvent.clone()
        XCTAssertEqual(pending.id.optionalString, id)
        let gold = try XCTUnwrap(r.finance.nations[actor].gold.optionalNumber)
        let news = JS.object()
        news.id = JS("previous_notice")
        news.resolved = JS(true)
        news.choices = .array()
        r.regimes.eventQueue = .array([pending, pending.clone()])
        r.regimes.pendingEvent = news
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "historical").ok)
        XCTAssertTrue(r.regimes["historyChoices"][id].isNull)
        XCTAssertEqual(r.finance.nations[actor].gold.asNumber, gold, accuracy: 0.01)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "previous_notice", choiceIndex: 0).ok)
        XCTAssertTrue(r.regimes.pendingEvent.isNull)
        XCTAssertEqual(r.regimes.eventQueue.length, 0)
        let outcome = r.regimes["historyChoices"][id]
        XCTAssertEqual(outcome["index"].safeOptionalInt, 0)
        XCTAssertFalse(outcome["manual"].isTruthy)
        XCTAssertEqual(r.finance.nations[actor].gold.asNumber, gold + 220, accuracy: 0.01)
        let announcement = "【历史大事件】\(id)（1962年10月）"
        XCTAssertEqual(r.chronicle.entries.asArray.filter { $0.text.optionalString == announcement }.count, 1)
    }

    func test722QueuedOctoberReportFollowedByDuplicateStillOpensTalksThatDay() throws {
        let game = try start("cuban_1962", "decide")
        let r = game.run
        for _ in 16..<27 {
            if let pending = HistoricalEvents.pendingModal(r) {
                XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: pending.id, choiceIndex: 0).ok)
            }
            game.advance(days: 1)
        }
        let report = "v39_cb_black_saturday_arkhipov", talks = "cb1962_black_saturday_deal"
        XCTAssertEqual(r.life.currentDate.day.asInt, 27)
        let pending = r.regimes.pendingEvent.clone()
        XCTAssertEqual(pending.id.optionalString, report)
        XCTAssertTrue(r.regimes["historyChoices"][talks].isNull)
        let news = JS.object()
        news.id = JS("previous_notice")
        news.resolved = JS(true)
        news.choices = .array()
        r.regimes.eventQueue = .array([pending, pending.clone()])
        r.regimes.pendingEvent = news
        let today = r.world.day.asInt
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "historical").ok)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "previous_notice", choiceIndex: 0).ok)
        XCTAssertEqual(r.regimes.eventQueue.length, 0)
        XCTAssertFalse(HistoricalEvents.hasBlockingPendingEvent(r))
        XCTAssertEqual(r.life.currentDate.day.asInt, 27)
        for id in [report, talks] {
            let choice = r.regimes["historyChoices"][id]
            XCTAssertEqual(choice.day.safeOptionalInt, today, id)
            XCTAssertTrue(choice["historical"].isTruthy, id)
            XCTAssertFalse(choice["manual"].isTruthy, id)
        }
    }

    // MARK: - 43.3.3 / 732
    func test732SupplyLossAfterReloadWithdrawsSiegeAndBlocksFollowUp() throws {
        let game = try start("cuban_1962", "decide")
        let r = game.run, id = "live732_front", next = "live732_follow"
        XCTAssertGreaterThanOrEqual(r.regimes["historyRevision"].safeOptionalInt ?? 0, 732)
        let actor = try nation(r, us)
        let spot = try XCTUnwrap(Armies.space(r).first {
            $0.army.nationId.optionalString == actor && $0.army.troops.asNumber > 100 &&
                $0.army.status.optionalString != "retreating" && $0.province != nil && !$0.travel.isNull
        })
        let site = "前线核对732"
        spot.province?.name = JS(site)
        let unit = spot.army.id.asString
        let near: Row = ["type":"armyNearCity", "specId":us, "keywords":[site], "maxHops":0]
        var follow = rule(next)
        follow["requiresEvent"] = id
        try focus(r, [rule(id, conditions: [near], effect: "gold:\(us):300"), follow])
        for a in r.world.armies.asArray where a.nationId.optionalString == actor {
            a.supplies = JS(0)
            a.morale = JS(90)
        }
        XCTAssertTrue(try status(r, id).conditions.first?.detail.contains("休整") == true)
        r.regimes["historyRevision"] = JS(722)
        XCTAssertEqual(try status(r, id).status, "ready")
        r.regimes["historyRevision"] = JS(732)
        HistoricalEvents.tickDay(r)
        XCTAssertNil(HistoricalEvents.pendingModal(r))
        spot.army.supplies = JS(90)
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertTrue(HistoricalEvents.pendingModal(r)?.triggerReason?.contains("军粮") == true)
        let saved = try NativeEngine(world: game.save())
        saved.enableAppRules()
        let s = saved.run
        let live = try XCTUnwrap(s.world.armies.asArray.first { $0.id.asString == unit })
        live.morale = JS(0)
        let before = s.finance.nations[actor].gold.optionalNumber
        XCTAssertTrue(HistoricalEvents.resolveChoice(s, eventId: id, choiceIndex: 0).reason.contains("休整"))
        XCTAssertEqual(s.finance.nations[actor].gold.optionalNumber, before)
        XCTAssertTrue(s.regimes.firedEvents[id].isNull)
        XCTAssertTrue(s.regimes["historyChoices"][id].isNull)
        XCTAssertEqual(try status(s, next).status, "pending")
        live.morale = JS(90)
        live.status = JS("retreating")
        XCTAssertEqual(try status(s, id).status, "pending")
        live.status = JS("idle")
        HistoricalEvents.tickDay(s)
        XCTAssertEqual(HistoricalEvents.pendingModal(s)?.id, id)
        XCTAssertNotNil(HistoricalEvents.pendingModal(s)?.recoveryReason)
    }

    func test732SameDayRegionalCessionCannotAwardAnotherProvinceOrUnlockSuccessor() throws {
        let game = try start("cuban_1962")
        let r = game.run, actor = try nation(r, us), victim = try nation(r, ussr)
        let capital = Rebellion.capitalProvince(r, victim)
        let owned = r.world.provinces.asArray.filter { $0.controller.optionalString == victim }
        XCTAssertGreaterThan(owned.count, 2)
        let site = try XCTUnwrap(owned.first { $0.id.optionalString != capital })
        site.name = JS("待交接地区732")
        let first = "live732_a", second = "live732_b", successor = "live732_c"
        let code = "cede_region:\(ussr):\(us):待交接地区732:1"
        var next = rule(successor)
        next["requiresEvent"] = second
        try focus(r, [rule(first, effect: code), rule(second, effect: "gold:\(us):300|\(code)"), next], automatic: true)
        r.world.day = JS(31)
        let before = r.finance.nations[actor].gold.optionalNumber
        XCTAssertEqual(try status(r, second).status, "ready")
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(site.controller.optionalString, actor)
        XCTAssertEqual(owned.filter { $0.controller.optionalString == actor }.count, 1)
        XCTAssertFalse(r.regimes["historyChoices"][first].isNull)
        XCTAssertTrue(r.regimes.firedEvents[second].isNull)
        XCTAssertTrue(try status(r, second).decision?.lastBlockReason?.contains("待交接地区732") == true)
        HistoricalEvents.tickDay(r)
        XCTAssertTrue(r.regimes["historyChoices"][successor].isNull)
        XCTAssertEqual(r.finance.nations[actor].gold.optionalNumber, before)
    }

    func test732FreeChoiceSkipsImpossibleOccupationAndAbsentSignatory() throws {
        let game = try start("cuban_1962", "decide")
        let r = game.run, actor = try nation(r, us), third = try nation(r, "india_1962")
        let id = "live732_occupation", absent = "live732_absent"
        let code = "gold:\(us):400|annex_if_controlled:\(us):\(ussr):50"
        try focus(r, [rule(id, effect: code), rule(absent, effect: "gold:\(us):400|vassal:\(us):india_1962")],
                  automatic: true)
        for p in r.world.provinces.asArray where p.controller.optionalString == third { p.controller = JS(actor) }
        let before = r.finance.nations[actor].gold.optionalNumber
        HistoricalEvents.tickDay(r)
        XCTAssertTrue(try status(r, id).decision?.lastBlockReason?.contains("50%") == true)
        XCTAssertTrue(try status(r, absent).decision?.lastBlockReason?.contains("双方") == true)
        XCTAssertTrue(HistoricalEvents.setEventControl(r, mode: "random").ok)
        HistoricalEvents.tickDay(r)
        for key in [id, absent] {
            XCTAssertEqual(r.regimes["historyChoices"][key]["index"].safeOptionalInt, 1, key)
        }
        XCTAssertEqual(r.finance.nations[actor].gold.optionalNumber, before)
    }

    func test732OfficialVichyUsesActualDefenderAndPreservesAlternative() throws {
        let game = try start("ww2_europe_1939")
        let r = game.run, id = "vichy_france_1940"
        let card = try XCTUnwrap(HistoricalEvents.eventById[id])
        let france = try nation(r, "france"), germany = try nation(r, "germany")
        XCTAssertEqual(card.actorSpecId, "france")
        XCTAssertEqual(card.targetSpecId, "germany")
        let provinces = r.world.provinces.asArray
        r.regimes.initialProvCounts[germany] = JS(4 * provinces.filter { $0.controller.optionalString == germany }.count)
        r.regimes.initialProvCounts[france] = JS(provinces.filter { $0.controller.optionalString == france }.count)
        var ctx = HistoricalEvents.ConditionEvalContext(r: r, curYear: 1940, curMonth: 6)
        let gold = r.finance.nations[france].gold.asNumber
        XCTAssertFalse(HistoricalEvents.checkButterflyEffectAndSanity(r, ev: card, actorNid: france,
            targetNid: germany, evalCtx: &ctx, curDay: 120, apply: false, allowAlternatives: true))
        XCTAssertTrue(r.regimes.butterflyEvents[id].isNull)
        XCTAssertTrue(HistoricalEvents.checkButterflyEffectAndSanity(r, ev: card, actorNid: france,
            targetNid: germany, evalCtx: &ctx, curDay: 120))
        XCTAssertEqual(r.regimes.butterflyEvents[id].target.optionalString, france)
        XCTAssertEqual(r.finance.nations[france].gold.asNumber, gold + 220, accuracy: 0.01)
    }
}
