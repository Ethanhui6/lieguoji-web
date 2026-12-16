import Foundation
import XCTest
@testable import LieguojiCore

final class BattleNoticeTests: XCTestCase {
    private func noticeRun(day: Int = 10) -> JS {
        let r = JS.object()
        r.world = .object()
        r.world.day = JS(day)
        r.regimes = .object()
        r.regimes.enabled = JS(true)
        return r
    }

    func testJournalDoesNotChangeSaveOrCrossWorldBoundaries() throws {
        let old = UnitKinds.enabled
        defer { UnitKinds.enabled = old }
        let r = noticeRun(), other = noticeRun()
        let original = r.json
        let places = ["city": 3]
        UnitKinds.enabled = false
        BattleNoticeJournal.record(r, .siege, province: "city")
        XCTAssertNil(BattleNoticeJournal.snapshot(r, provinces: places))
        UnitKinds.enabled = true
        r.regimes.enabled = JS(false)
        BattleNoticeJournal.record(r, .siege, province: "city")
        XCTAssertNil(BattleNoticeJournal.snapshot(r, provinces: places))
        r.regimes.enabled = JS(true)
        BattleNoticeJournal.record(r, .siege, province: "city")
        BattleNoticeJournal.record(r, .siege, province: "city")
        BattleNoticeJournal.record(r, .retreat, province: "", army: "sea")
        XCTAssertEqual(r.json, original)
        XCTAssertNil(BattleNoticeJournal.snapshot(other, provinces: places))
        XCTAssertNil(BattleNoticeJournal.snapshot(r.clone(), provinces: places))
        XCTAssertNil(BattleNoticeJournal.snapshot(r, provinces: [:]))
        XCTAssertEqual(BattleNoticeJournal.snapshot(r, provinces: places), [.init(.siege, day: 10, province: 3)])
        r.world.day = JS(9)
        XCTAssertNil(BattleNoticeJournal.snapshot(r, provinces: places))
        r.world.day = JS(10)
        XCTAssertNil(BattleNoticeJournal.snapshot(r, provinces: places))
    }

    func testOptionalWindowKeepsContactCooldownWithoutTouchingLiveRun() throws {
        let old = UnitKinds.enabled
        defer { UnitKinds.enabled = old }
        UnitKinds.enabled = true
        let source = noticeRun()
        let live = source.jsonData()
        let places = ["p": 3]
        XCTAssertEqual(BattleNoticeJournal.archived(source).jsonData(), live)
        BattleNoticeJournal.record(source, .contact, province: "p")
        BattleNoticeJournal.record(source, .retreat, province: "p", army: "army-5")
        let bytes = BattleNoticeJournal.archived(source).jsonData()
        XCTAssertEqual(source.jsonData(), live)
        let loaded = try JS.parse(bytes)
        BattleNoticeJournal.restore(loaded)
        XCTAssertEqual(loaded.jsonData(), live)
        XCTAssertEqual(BattleNoticeJournal.archived(loaded).jsonData(), bytes)
        XCTAssertEqual(BattleNoticeJournal.snapshot(loaded, provinces: places),
                       BattleNoticeJournal.snapshot(source, provinces: places))
        for engine in [loaded, source] {
            engine.world.day = JS(16)
            BattleNoticeJournal.record(engine, .contact, province: "p")
            XCTAssertEqual(BattleNoticeJournal.snapshot(engine, provinces: places)?.count, 2)
            engine.world.day = JS(24)
            BattleNoticeJournal.record(engine, .contact, province: "p")
            XCTAssertEqual(BattleNoticeJournal.snapshot(engine, provinces: places)?.count, 3)
            engine.world.day = JS(100)
            XCTAssertEqual(BattleNoticeJournal.archived(engine).jsonData(), engine.jsonData())
        }
        // A mismatched day or malformed optional presentation field cannot inject a report.
        let stale = try JS.parse(bytes)
        stale.world.day = JS(11)
        BattleNoticeJournal.restore(stale)
        XCTAssertNil(BattleNoticeJournal.snapshot(stale, provinces: places))
        let damaged = try JS.parse(bytes)
        damaged["_lgjBattleWindowV1"][1][0][0] = JS("invented")
        BattleNoticeJournal.restore(damaged)
        XCTAssertNil(BattleNoticeJournal.snapshot(damaged, provinces: places))
        XCTAssertEqual(damaged.jsonData(), live)
    }

    func testBattleWindowTravelsWithLocalAndComputeArchives() throws {
        let old = UnitKinds.enabled
        defer { Session.uninstall(); UnitKinds.enabled = old }
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let data = try Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json"))
        let engine = try NativeEngine(world: data)
        let r = engine.run
        UnitKinds.enabled = true
        if r.regimes.isNull { r.regimes = .object() }
        r.regimes.enabled = JS(true)
        let id = try XCTUnwrap(r.world.provinces[0].id.optionalString)
        let places = [id: 0]
        BattleNoticeJournal.record(r, .contact, province: id)
        let expected = try XCTUnwrap(BattleNoticeJournal.snapshot(r, provinces: places))
        let archives = [engine.save(), engine.saveCompressed(), engine.saveForCompute(),
                        try engine.saveV4(embedStatics: true).archive]
        let remote = engine.saveRunOnlyForCompute()
        for data in archives {
            let copy = try NativeEngine(world: data)
            XCTAssertEqual(BattleNoticeJournal.snapshot(copy.run, provinces: places), expected)
            XCTAssertTrue(copy.run["_lgjBattleWindowV1"].isNull)
        }
        let peer = try NativeEngine(world: data)
        try peer.replaceRun(fromRemoteSave: remote)
        XCTAssertEqual(BattleNoticeJournal.snapshot(peer.run, provinces: places), expected)
        XCTAssertTrue(peer.run["_lgjBattleWindowV1"].isNull)
    }

    func testMultiDaySameDayRepeatedFrameAndContactSuppression() throws {
        let old = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = old }
        let r = noticeRun()
        let places = ["p": 5]
        BattleNoticeJournal.record(r, .contact, province: "p")
        let first = try XCTUnwrap(BattleNoticeJournal.snapshot(r, provinces: places))
        BattleNoticeJournal.record(r, .siege, province: "p")
        for d in 11...17 {
            r.world.day = JS(d)
            BattleNoticeJournal.record(r, .contact, province: "p")
            if d == 12 { BattleNoticeJournal.record(r, .retreat, province: "p", army: "a") }
            if d == 13 { BattleNoticeJournal.record(r, .breakthrough, province: "p") }
            if d == 15 { BattleNoticeJournal.record(r, .encircled, province: "p", army: "b") }
        }
        let full = try XCTUnwrap(BattleNoticeJournal.snapshot(r, provinces: places))
        XCTAssertEqual(full.filter { $0.kind == .contact }.count, 1)
        let delta = BattleNotice.additions(first, through: 10, full, day: 17)
        XCTAssertEqual(delta.map(\.kind), [.siege, .retreat, .breakthrough, .encircled])
        XCTAssertEqual(BattleNotice.additions(first, through: 10, full, day: 10).map(\.kind), [.siege])
        XCTAssertTrue(BattleNotice.additions(full, through: 17, full, day: 17).isEmpty)
        XCTAssertTrue(BattleNotice.additions(nil, through: 17, full, day: 10).isEmpty)
        XCTAssertTrue(BattleNotice.additions(first, through: 10, nil, day: 17).isEmpty)
        r.world.day = JS(26)
        BattleNoticeJournal.record(r, .contact, province: "p")
        XCTAssertEqual(BattleNoticeJournal.snapshot(r, provinces: places)?.filter { $0.kind == .contact }.count, 2)
    }

    func testBoundedWindowAndOptionalOldJSON() throws {
        let old = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = old }
        let r = noticeRun()
        for i in 0...BattleNoticeJournal.limit {
            BattleNoticeJournal.record(r, .retreat, province: "place", army: String(i))
        }
        let recent = try XCTUnwrap(BattleNoticeJournal.snapshot(r, provinces: ["place": 2]))
        XCTAssertEqual(recent.count, BattleNoticeJournal.limit)
        XCTAssertEqual(recent.first?.army, "1")
        r.world.day = JS(75)
        XCTAssertNil(BattleNoticeJournal.snapshot(r, provinces: ["place": 2]))
        var frame = GameState(day: 10, date: .init(year: 755, month: 12, day: 16), owners: [],
                              labels: nil, nations: [], armies: [], wars: [], sieges: [], events: [])
        let legacy = try JSONEncoder().encode(frame)
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("battleNotices"))
        XCTAssertNil(try JSONDecoder().decode(GameState.self, from: legacy).battleNotices)
        frame.battleNotices = recent
        XCTAssertEqual(try JSONDecoder().decode(GameState.self, from: JSONEncoder().encode(frame)), frame)
    }

    func testAcceptedRetreatOnlyOnce() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = here.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ name: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(name)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let old = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = old
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: here.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run
        let provinces = r.world.provinces.asArray
        let indices = Dictionary(uniqueKeysWithValues: provinces.enumerated().map { ($0.element.id.asString, $0.offset) })
        var accepted = false
        for unit in r.world.armies.asArray where unit.troops.asInt > 0 && unit.status.asString != "retreating" {
            let id = unit.id.asString
            let origin = Daily.battleProvince(r, id: id, legacy: "")
            guard let from = indices[origin] else { continue }
            let candidates = provinces.indices.filter { $0 != from && provinces[$0].controller.asString == unit.nationId.asString }
            for destination in candidates {
                let move = ArmyOrders.Action.move(province: destination, retreat: true)
                guard ArmyOrders.issue(r, id, move, player: true), unit.status.asString == "retreating" else { continue }
                let records = try XCTUnwrap(BattleNoticeJournal.snapshot(r, provinces: indices))
                XCTAssertEqual(records, [.init(.retreat, day: r.world.day.asInt, province: from, army: id)])
                r.world.day = JS(r.world.day.asInt + 1)
                _ = ArmyOrders.issue(r, id, move, player: true)
                XCTAssertEqual(BattleNoticeJournal.snapshot(r, provinces: indices), records)
                accepted = true
                break
            }
            if accepted { break }
        }
        XCTAssertTrue(accepted)
    }

    func testRealSiegeBreachAndDepartureEvidence() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = here.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ name: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(name)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let old = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = old
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: here.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run, bridge = try XCTUnwrap(Armies.bridge)
        let sites = Set(r.world.cities.asArray.map { $0.provinceId.asString })
        let i = try XCTUnwrap(r.world.provinces.asArray.firstIndex { sites.contains($0.id.asString) })
        let city = r.world.provinces[i], pid = city.id.asString
        let invader = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString != city.controller.asString })
        let armyID = invader.id.asString
        let rel = JS.object()
        rel.a = city.controller.clone(); rel.b = invader.nationId.clone(); rel.status = JS("war")
        r.world.statecraft.relations = .array([rel])
        r.world.armies = .array([invader])
        r.alliances.records = .array()
        r.vassals.records = .array()
        let t = JS.object()
        t.version = JS(1); t.armyId = invader.id.clone()
        let cell = try XCTUnwrap(bridge.graph.targetCell(province: i))
        bridge.write(.stationed(at: bridge.graph.targets[i], cell: cell), to: t)
        r.armyPositions.records[armyID] = t
        invader.status = JS("idle"); invader.troops = JS(12_000)
        r.occupation.sieges = .array()
        let garrison = SiegeGarrisonEngine.ensureGarrison(r, province: city, provinceId: pid, day: r.world.day.asInt)
        garrison.troops = JS(130)
        _ = RunWindow.occupy(r, now: 0, due: [])
        let siege = try XCTUnwrap(r.occupation.sieges.asArray.first { $0.provinceId.asString == pid })
        siege.resistance = JS(0.00001)
        _ = RunWindow.occupy(r, now: 1, due: [Daily.key("army", armyID)])
        let snap = engine.gameState(includeLabels: false, slim: true)
        let notices = try XCTUnwrap(snap.battleNotices)
        XCTAssertEqual(notices.map(\.kind), [.siege, .breakthrough])
        XCTAssertTrue(notices.allSatisfy { $0.province == i })
        XCTAssertTrue(snap.sieges.isEmpty)
        // Only an actual elimination may become a wipeout. Ordinary transfers and the retirement
        // cleanup of an already destroyed unit do not provide that evidence.
        for reason in ["merged", "disbanded", "starved", "combat"] {
            let unit = invader.clone()
            unit.id = JS("case-" + reason)
            unit.provinceId = JS(pid)
            unit.status = JS("destroyed")
            unit.troops = JS(0)
            Daily.recordArmyRemoval(r, army: unit, reason: reason)
        }
        XCTAssertEqual(BattleNoticeJournal.snapshot(r, provinces: [pid:i]), notices)
        invader.troops = JS(0)
        Daily.recordArmyRemoval(r, army: invader, reason: "combat")
        let final = try XCTUnwrap(BattleNoticeJournal.snapshot(r, provinces: [pid:i]))
        XCTAssertEqual(final.last, BattleNotice(.eliminated, day: r.world.day.asInt, province: i, army: armyID))
    }
}
