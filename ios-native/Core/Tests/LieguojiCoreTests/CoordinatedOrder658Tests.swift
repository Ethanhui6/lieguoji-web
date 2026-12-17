import Foundation
import XCTest
@testable import LieguojiCore

final class CoordinatedOrder658Tests: XCTestCase {
    private struct Fixture {
        let engine: NativeEngine
        let bridge: ForceBridge
        let army: JS
        let home: Int
        var r: JS { engine.run }
        var id: String { army.id.asString }
        var row: JS { r.armyAutonomy.armies[id] }

        func send(_ target: Int, reason: String, retreat: Bool = false) throws -> Bool {
            let space = Armies.space(r)
            let here = try XCTUnwrap(space.first { $0.army.id.asString == id })
            let soa = WorldSoA.shared(for: r)
            return UnifiedMilitaryDirector.issueCoordinated(
                r, armyId: id, nationIdx: soa.nationIndex[army.nationId.asString],
                targetProvinceIdx: target, retreat: retreat, authority: retreat ? .emergency : .operational,
                score: 82, commitDays: 6, space: space, here: here, soa: soa, reason: reason
            )
        }

        func display(slim: Bool = false) throws -> GameState.Army {
            try XCTUnwrap(engine.gameState(includeLabels: false, slim: slim).armies.first { $0.id == id })
        }
    }

    private func fixture(distance: Double = 12) throws -> Fixture {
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
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let engine = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run, bridge = try XCTUnwrap(Armies.bridge), g = bridge.graph
        let army = try XCTUnwrap(r.world.armies.asArray.first {
            $0.status.asString == "idle" && !ArmyOrders.enemies(r, $0.nationId.asString).isEmpty
        })
        let provinces = r.world.provinces.asArray, id = army.id.asString
        let home = try XCTUnwrap(provinces.indices.first {
            provinces[$0].controller.asString == army.nationId.asString && g.targetCell(province: $0) != nil
        })
        let cell = try XCTUnwrap(g.targetCell(province: home)), city = g.targets[home]
        r.world.armies = .array([army])
        r.voyages.manualArmies = .array()
        r.battles.engagements = .array()
        r.forceContacts.pairs = .array()
        r.reorganization.active.delete(id)
        army.provinceId = provinces[home].id.clone()
        army.supplies = JS(100)
        let rec = JS.object()
        rec.version = JS(1)
        rec.armyId = JS(id)
        bridge.write(.stationed(at: TravelPoint(x: city.x + distance, y: city.y), cell: cell), to: rec)
        r.armyPositions.records[id] = rec
        RunWindow.noteTravelRecordMutation()
        WorldSoA.clearSharedCache()
        let f = Fixture(engine: engine, bridge: bridge, army: army, home: home)
        f.row.targetId = provinces[home].id.clone()
        f.row.decision = JS("guarding")
        f.row.reason = JS("上一道留守令")
        f.row.issuedTick = .null
        XCTAssertTrue(f.row.orderReceipts.isNull)
        return f
    }

    func testFirstOrderUsesReceiptOnSameCellEvenIfOldPostMatches() throws {
        let f = try fixture(), reason = "先到出发港集结，准备渡海。"
        XCTAssertTrue(try f.send(f.home, reason: reason))
        let trip = f.bridge.travel(f.r.armyPositions.records[f.id])
        XCTAssertEqual(trip.nodes.count, 1)
        XCTAssertEqual(trip.status, .moving)
        XCTAssertEqual(f.row.reason.asString, "上一道留守令", "调度回执不改写原岗位")
        let record = try JS.parse(XCTUnwrap(f.engine.armyRecord(f.id)))
        XCTAssertEqual(record.orders.length, 1)
        XCTAssertEqual(record.orders[0].source.optionalString, "coordination")
        XCTAssertEqual(record.orders[0].targetId.optionalString, f.r.world.provinces[f.home].id.optionalString)
        XCTAssertEqual(record.orders[0].reason.optionalString, reason)
        for slim in [false, true] {
            let reading = try f.display(slim: slim)
            XCTAssertEqual(reading.destination, f.home)
            XCTAssertEqual(reading.dispatchNote, reason)
            XCTAssertNil(reading.duty)
        }
        let history = f.row.orderReceipts.jsonData()
        XCTAssertFalse(try f.send(f.home, reason: "重复指令"))
        XCTAssertEqual(f.row.orderReceipts.jsonData(), history)
        XCTAssertEqual(f.bridge.travel(f.r.armyPositions.records[f.id]), trip)

        // A later dispatch to the same place must not borrow the old reason.
        let pid = f.r.world.provinces[f.home].id.asString, now = f.r.clock.tick.asInt
        XCTAssertNil(NativeEngine.liveOrderReason(f.row, destination: pid, retreat: false, tick: now - 1))
        XCTAssertEqual(NativeEngine.liveOrderReason(f.row, destination: pid, retreat: false, tick: now + 120), reason)
        f.row.issuedTick = JS(now + 1)
        XCTAssertNil(NativeEngine.liveOrderReason(f.row, destination: pid, retreat: false, tick: now + 120))
    }

    func testOrdinaryMarchKeepsAcceptedReasonInSlimAndFullStateAfterReview() throws {
        let f = try fixture(), r = f.r
        let original = Armies.space(r), loc = try XCTUnwrap(original.first)
        let reason = "轮换驻地，沿原路入城。"
        XCTAssertTrue(ArmyOrders.issue(r, f.id, .move(province: f.home, retreat: false),
                                       space: original, here: loc, coordinatedReason: reason, assignment: "garrison"))
        let pid = r.world.provinces[f.home].id.asString, now = r.clock.tick.asInt
        XCTAssertEqual(f.row.orderReceipts[0].source.optionalString, "auto")
        let before = r.armyPositions.records[f.id].jsonData(), orders = f.row.orderReceipts.jsonData()
        f.row.reason = JS("正在沿原定路线前往驻地，保留既有行军进度。")
        for slim in [false, true] {
            XCTAssertEqual(try f.display(slim: slim).dispatchNote, reason)
        }
        let saved = try JS.parse(f.row.jsonData())
        XCTAssertEqual(NativeEngine.liveOrderReason(saved, destination: pid, retreat: false, tick: now), reason)
        XCTAssertNil(NativeEngine.liveOrderReason(saved, destination: "other", retreat: false, tick: now))
        saved.issuedTick = JS(now + 1)
        XCTAssertNil(NativeEngine.liveOrderReason(saved, destination: pid, retreat: false, tick: now + 2))
        // A second planner still owns the old spatial snapshot. It may not
        // stop the new march, write a receipt, or reset the departure point.
        XCTAssertFalse(ArmyOrders.issue(r, f.id, .halt, space: original, here: loc))
        XCTAssertEqual(r.armyPositions.records[f.id].jsonData(), before)
        XCTAssertEqual(f.row.orderReceipts.jsonData(), orders)
        f.row.decision = JS("no-route")
        XCTAssertNil(try f.display().dispatchNote)
    }

    func testRefusedLandingDoesNotInstallCampaignOrLoseARealWithdrawal() throws {
        let f = try fixture(), r = f.r
        let snapshot = r.armyPositions.records[f.id].jsonData()
        // The target is on this very cell. There is no sea crossing to escort.
        XCTAssertFalse(ArmyOrders.issue(r, f.id, .move(province: f.home, retreat: false),
                                        coordinatedReason: "跨海", assignment: "attacking", landingSea: 0))
        XCTAssertEqual(r.armyPositions.records[f.id].jsonData(), snapshot)
        XCTAssertTrue(f.row.orderReceipts.isNull)
        XCTAssertTrue(r.regimes.campaignOrders[f.id].isNull)
        XCTAssertTrue(r.regimes.cmdLock[f.id].isNull)
        r.armyAutonomy.armies.delete(f.id)
        XCTAssertTrue(ArmyOrders.issue(r, f.id, .move(province: f.home, retreat: true),
                                       coordinatedReason: "回到驻地休整。"))
        XCTAssertEqual(f.row.decision.optionalString, "returning")
        XCTAssertEqual(try f.display(slim: true).dispatchNote, "回撤 · 回到驻地休整。")
    }

    func testSameCityRetreatChangesOrdersOnceAtCurrentPosition() throws {
        let f = try fixture(), r = f.r
        XCTAssertTrue(try f.send(f.home, reason: "先到城内集结。"))
        let live = r.armyPositions.records[f.id]
        live.offset = JS(5)
        RunWindow.noteTravelRecordMutation()
        let point = f.bridge.graph.location(f.bridge.travel(live)).point
        XCTAssertTrue(try f.send(f.home, reason: "撤至城内休整。", retreat: true))
        let next = f.bridge.travel(r.armyPositions.records[f.id])
        XCTAssertEqual(next.origin, point)
        XCTAssertEqual(try f.display().dispatchNote, "回撤 · 撤至城内休整。")
        XCTAssertFalse(try f.send(f.home, reason: "重复撤回。", retreat: true))
        XCTAssertEqual(f.row.orderReceipts.length, 2)
        XCTAssertEqual(f.bridge.travel(r.armyPositions.records[f.id]), next)
    }

    func testRestoredColumnWithoutCouncilRowBindsItsFirstReliefOrder() throws {
        let f = try fixture(distance: 34), r = f.r
        let pid = r.world.provinces[f.home].id.asString
        HistoricalEvents.registerCampaignOrder(r, armyId: f.id, targetProvinceId: pid,
                                                untilDay: r.world.day.asInt + 5, amphibious: false, role: "reinforce")
        r.armyAutonomy.armies.delete(f.id)
        ArmyOrders.selection(r, [f.id])
        XCTAssertEqual(f.row.targetId.optionalString, pid)
        XCTAssertEqual(f.row.decision.optionalString, "supporting")
        XCTAssertEqual(f.row.orderReceipts.length, 1)
        XCTAssertEqual(try f.display().dispatchNote, "奉命赶往受援城池。")
        ArmyOrders.selection(r, [f.id])
        XCTAssertEqual(f.row.orderReceipts.length, 1)
        XCTAssertEqual(try f.display(slim: true).dispatchNote, "奉命赶往受援城池。")
    }

    func testReturnSearchChecksBeyondNearestFourAndSurvivesReload() throws {
        let owned = [5, 4, 3, 2, 1, 0, 6, 7, 8, 9]
        var row = JS.object()
        row.decision = JS("no-route")
        row.strandedTick = JS(0)
        row.returnCursor = JS(-40)
        row.returnFromCell = JS(12)
        var tried = [Int]()
        for expected in [[1, 0, 3, 2], [5, 4, 6, 7], [8, 9]] {
            let search = ArmyOrders.returnPosts(owned, row: row, cell: 12) { Double($0 / 2) }
            XCTAssertEqual(search.posts, expected)
            tried.append(contentsOf: search.posts)
            ArmyOrders.clearReturnSearch(row)
            if let next = search.next {
                row.returnCursor = JS(next)
                row.returnFromCell = JS(12)
                XCTAssertEqual(ArmyOrders.returnPosts(owned, row: row, cell: 1) { Double($0 / 2) }.posts,
                               [1, 0, 3, 2])
            }
            row = try JS.parse(row.jsonData())
        }
        XCTAssertTrue(row.strandedTick.isNull)
        XCTAssertTrue(row.returnCursor.isNull)
        XCTAssertEqual(tried.sorted(), owned.sorted())
    }

    func testManualAndInServiceColumnsAreNeverClaimedByAnotherOperation() throws {
        let f = try fixture(), r = f.r
        let day = r.world.day.asInt
        func available() -> Bool { ArmyOrders.availableForOperation(r, id: f.id, day: day, manual: []) }
        XCTAssertTrue(available())
        XCTAssertFalse(ArmyOrders.availableForOperation(r, id: f.id, day: day, manual: [f.id]))
        if r.regimes.campaignOrders.isNull { r.regimes.campaignOrders = .object() }
        let camp = JS.object()
        camp.untilDay = JS(day)
        camp.role = JS("reinforce")
        r.regimes.campaignOrders[f.id] = camp
        XCTAssertFalse(available())
        camp.untilDay = JS(day - 1)
        XCTAssertTrue(available())
        if r.regimes.armyWaypoints.isNull { r.regimes.armyWaypoints = .object() }
        r.regimes.armyWaypoints[f.id] = .array([JS("p1")])
        XCTAssertFalse(available())
    }

    func testCachedRallyChecksOwnershipAndStoresBeforeLeavingHome() throws {
        let f = try fixture(distance: 0), r = f.r
        let nation = f.army.nationId.asString
        let enemy = try XCTUnwrap(ArmyOrders.enemies(r, nation).first).nation
        let provinces = r.world.provinces.asArray
        for (index, province) in provinces.enumerated() {
            province.controller = JS(index == f.home ? nation : enemy)
            province.legalOwner = province.controller.clone()
        }
        f.army.morale = JS(90)
        r.occupation.sieges = .array()
        ArmyOrders.clearWarPlanCache()
        WorldSoA.clearSharedCache()
        let soa = WorldSoA.shared(for: r)
        let goal = try XCTUnwrap(provinces.indices.first { i in
            let edges = Int(soa.adjOffsets[i])..<Int(soa.adjOffsets[i + 1])
            return i != f.home && !edges.contains { Int(soa.adjList[$0]) == f.home }
        })
        // First persist an authentic plan signature. Then simulate restoring
        // a cached staging post that has fallen since the plan was made.
        f.row.nextTick = JS(r.clock.tick.asInt + 1)
        ArmyOrders.selection(r, [f.id])
        let saved = r.regimes.warPlanSnap.nations[nation].plan
        XCTAssertFalse(saved.isNull)
        let before = r.armyPositions.records[f.id].jsonData()
        func review(post: Int) {
            saved[f.id] = JS("s:\(post):\(goal)")
            ArmyOrders.clearWarPlanCache()
            f.row.nextTick = JS(0)
            ArmyOrders.selection(r, [f.id])
        }
        review(post: goal)
        XCTAssertEqual(f.row.decision.optionalString, "no-route")
        XCTAssertTrue(f.row.pledge.isNull)
        XCTAssertTrue(f.row.targetId.isNull)
        XCTAssertTrue(try f.display().routeNote?.contains("集结") == true)
        f.army.supplies = JS(12)
        review(post: f.home)
        XCTAssertEqual(f.row.decision.optionalString, "waiting")
        XCTAssertTrue(try f.display().routeNote?.contains("军粮") == true)
        f.army.supplies = JS(90)
        review(post: f.home)
        XCTAssertEqual(f.row.decision.optionalString, "staging")
        XCTAssertEqual(f.row.pledge.optionalString, provinces[goal].id.asString)
        XCTAssertEqual(f.row.pledgeTick.safeOptionalInt, r.clock.tick.asInt)
        XCTAssertEqual(try f.display().duty, "staging")
        XCTAssertTrue(f.row.orderReceipts.isNull)
        XCTAssertEqual(r.armyPositions.records[f.id].jsonData(), before)
    }

    func testMuster730OperationCannotRedraftAnArrivedColumnAfterReload() throws {
        let f = try fixture(distance: 0), r = f.r
        let nation = f.army.nationId.asString
        let enemy = try XCTUnwrap(ArmyOrders.enemies(r, nation).first).nation
        let provinces = r.world.provinces.asArray
        let goal = try XCTUnwrap(provinces.indices.first { $0 != f.home })
        provinces[goal].controller = JS(enemy)
        WorldSoA.clearSharedCache()
        let soa = WorldSoA.shared(for: r)
        let here = try XCTUnwrap(Armies.space(r).first { $0.army.id.asString == f.id })
        func reserved() -> Bool { ArmyOrders.isRestingOrGathering(r, here: here, soa: soa) }
        f.army.morale = JS(90)
        XCTAssertFalse(reserved())
        f.army.morale = JS(22)
        XCTAssertTrue(reserved())
        f.army.morale = JS(90)
        f.army.supplies = JS(18)
        XCTAssertTrue(reserved())
        f.army.supplies = JS(90)
        ArmyOrders.acceptRally(f.row, post: provinces[f.home].id.asString, goal: provinces[goal].id.asString,
                               tick: r.clock.tick.asInt, arrived: true, changed: true)
        f.row.decision = JS("staging")
        XCTAssertTrue(reserved())
        r.armyAutonomy.armies[f.id] = try JS.parse(f.row.jsonData())
        XCTAssertTrue(reserved())
        f.row.pledge = provinces[f.home].id.clone()
        XCTAssertFalse(reserved(), "目标已经不再敌对")
        f.row.pledge = provinces[goal].id.clone()
        f.row.targetId = provinces[goal].id.clone()
        XCTAssertFalse(reserved(), "已失守的集结地不能继续占位")
    }

    func testRejectedOrderCannotExplainTheNextAcceptedWithdrawal() throws {
        let f = try fixture()
        f.army.status = JS("fighting")
        XCTAssertFalse(try f.send(f.home, reason: "未获准的指令"))
        XCTAssertTrue(f.row.orderReceipts.isNull)
        XCTAssertTrue(f.r.regimes.cmdLock[f.id].isNull)
        f.army.status = JS("idle")
        let reason = "撤回补给地"
        XCTAssertTrue(try f.send(f.home, reason: reason, retreat: true))
        XCTAssertEqual(f.row.orderReceipts.length, 1)
        let receipt = f.row.orderReceipts[0]
        XCTAssertEqual(receipt.action.optionalString, "retreat")
        XCTAssertEqual(receipt.source.optionalString, "retreat")
        XCTAssertEqual(receipt.reason.optionalString, reason)
        XCTAssertEqual(f.row.decision.optionalString, "returning")
        let reading = try f.display()
        XCTAssertEqual(reading.dispatchNote, "回撤 · " + reason)
        XCTAssertNil(reading.duty)
        f.r.voyages.manualArmies = .array([JS(f.id)])
        XCTAssertNil(try f.display().dispatchNote)
    }

    func testCampaignReviewKeepsActualRouteThroughFinalGateWithStalePost() throws {
        let f = try fixture(distance: 0), r = f.r, g = f.bridge.graph
        let nation = f.army.nationId.asString
        let enemy = try XCTUnwrap(ArmyOrders.enemies(r, nation).first).nation
        let provinces = r.world.provinces.asArray
        let start = try XCTUnwrap(g.targetCell(province: f.home))
        let goal = try XCTUnwrap(provinces.indices.first { i in
            guard i != f.home, let end = g.targetCell(province: i), start != end else { return false }
            return g.path(from: start, to: end, allowSea: false, canEnterProvince: { _ in true }) != nil
        })
        // Keep one live war and an open land route, independent of unrelated borders.
        for p in provinces { p.controller = JS(nation); p.legalOwner = JS(nation) }
        provinces[goal].controller = JS(enemy)
        WorldSoA.clearSharedCache()
        let target = provinces[goal].id.asString, reason = "前往本次战役目标。"
        HistoricalEvents.registerCampaignOrder(r, armyId: f.id, targetProvinceId: target,
                                               untilDay: r.world.day.asInt + 14, amphibious: false)
        XCTAssertTrue(try f.send(goal, reason: reason))
        XCTAssertEqual(f.row.targetId.asString, provinces[f.home].id.asString)
        let reading = try f.display()
        XCTAssertEqual(reading.destination, goal)
        XCTAssertEqual(reading.dispatchNote, reason)
        XCTAssertNil(reading.duty)
        let history = f.row.orderReceipts.jsonData()
        let record = r.armyPositions.records[f.id]
        var trip = f.bridge.travel(record)
        XCTAssertGreaterThanOrEqual(trip.nodes.count, 2)
        for inCityCell in [false, true] {
            if inCityCell {
                trip.leg = trip.nodes.count - 2
                let leg = try XCTUnwrap(g.segment(trip))
                trip.offset = (leg.toGate + leg.distance) / 2
                trip.crossed = true
                f.bridge.writeProgress(trip, to: record)
                RunWindow.noteTravelRecordMutation()
                XCTAssertEqual(g.location(trip).cell, g.targetCell(province: goal))
            }
            // Restore an old post at both checkpoints, just before the third failed review.
            f.row.targetId = provinces[f.home].id.clone()
            f.row.decision = JS("guarding")
            r.regimes.campaignOrders[f.id].fails = JS(2)
            ArmyOrders.selection(r, [f.id])
            XCTAssertEqual(r.regimes.campaignOrders[f.id].targetId.optionalString, target)
            XCTAssertEqual(r.regimes.campaignOrders[f.id].fails.safeOptionalInt, 0)
            XCTAssertEqual(f.row.targetId.optionalString, target)
            XCTAssertEqual(f.row.decision.optionalString, "attacking")
            XCTAssertEqual(f.bridge.travel(r.armyPositions.records[f.id]), trip)
            XCTAssertEqual(f.row.orderReceipts.jsonData(), history)
            XCTAssertEqual(try f.display().dispatchNote, reason)
        }
    }
}
