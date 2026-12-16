import Foundation
import XCTest
@testable import LieguojiCore

final class SupplyAndLabelTests: XCTestCase {
    // 一条六州走廊，只有第 0 州属于本国。
    private func corridor() throws -> JS {
        let r = try JS.parse(Data(#"{"id":"relay-six-3943","world":{"nations":[{"id":"a"},{"id":"b"}],"cities":[],"statecraft":{"relations":[]}}}"#.utf8))
        r.world.provinces = .array((0..<6).map { i in
            let p = JS.object()
            p.id = JS("p\(i)")
            p.name = p.id
            p.controller = JS(i == 0 ? "a" : "b")
            p.legalOwner = p.controller
            p.center = .object()
            p.center.x = JS(i)
            p.center.y = JS(0)
            p.neighbors = .array([i - 1, i + 1].filter { (0..<6).contains($0) }.map { JS("p\($0)") })
            return p
        })
        return r
    }

    func testSupplyDependsOnRelayPositionsInEitherQueryOrder() throws {
        let r = try corridor()
        let soa = WorldSoA(r)
        var mask: ContiguousArray<UInt8> = [0, 0, 1, 1, 1, 0]
        let cut = Int16.max
        XCTAssertEqual(soa.supplyField(r, nationIdx: 0).hops, [0, 1, 2, cut, cut, cut])
        let connected = soa.supplyField(r, nationIdx: 0, friendlyOccupiedMask: mask)
        XCTAssertEqual(connected.hops, [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(connected.origin[5], 0)
        mask[3] = 0
        XCTAssertEqual(soa.supplyField(r, nationIdx: 0, friendlyOccupiedMask: mask).hops, [0, 1, 2, 3, cut, cut])
        XCTAssertEqual(soa.supplyField(r, nationIdx: 0).hops[3], cut)
        XCTAssertEqual(connected.hops[5], 5)
        r.world.provinces[4].controller = JS("a")
        soa.sync(from: r)
        XCTAssertEqual(soa.supplyField(r, nationIdx: 0).origin[5], 4)
    }

    func testOnlyLiveNonRetreatingArmiesRelaySupply() throws {
        let r = try corridor()
        let soa = WorldSoA(r)
        let space = ["idle", "idle", "retreating", "destroyed", "idle"].enumerated().map { i, status in
            let a = JS.object()
            a.nationId = JS("a")
            a.status = JS(status)
            a.troops = JS(i == 4 ? 0 : 100)
            return Armies.Located(army: a, travel: .null, province: r.world.provinces[i + 1], cell: i + 1)
        }
        var ctx = ArmyTactics.SupplyContext(r, soa: soa, space: space)
        let field = try XCTUnwrap(ctx.supplyField(r, nation: "a"))
        XCTAssertEqual(field.hops, [0, 1, 2, 3, Int16.max, Int16.max])
        XCTAssertEqual(ctx.friendlyArmyMaskByNation[0], [0, 1, 1, 0, 0, 0])
    }

    func testMapAndArmyDetailsReadIndividualSupplies() throws {
        defer {
            Session.uninstall()
            UnitKinds.enabled = false
            DeclarationEngine.temper = nil
            DeclarationEngine.pact = nil
            DeclarationEngine.stance = nil
            ArmyAutonomy.temper = nil
            ArmyOrders.clearWarPlanCache()
        }
        let dir = NativeCreationTests.dir
        let res = NativeCreationTests.resources
        try NativeEngine.loadCatalogs(traits: Data(contentsOf: res.appendingPathComponent("Catalog/traits.json")),
                                     nobleCultures: Data(contentsOf: res.appendingPathComponent("Catalog/noble-cultures.json")),
                                     cultures: Data(contentsOf: res.appendingPathComponent("World/cultures.json")))
        let engine = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run
        let v = try XCTUnwrap(Armies.space(r).first { $0.army.troops.asInt >= 400 && $0.army.status.asString != "fighting" && ($0.province?.neighbors.length ?? 0) > 0 })
        let a = v.army
        let p = try XCTUnwrap(v.province)
        XCTAssertTrue(engine.splitArmy(a.id.asString).ok)
        let b = try XCTUnwrap(r.world.armies.asArray.last)
        XCTAssertNotEqual(a.id.asString, b.id.asString)
        let neighbor = try XCTUnwrap(r.world.provinces.asArray.first { $0.id.asString == p.neighbors[0].asString })
        let soa = WorldSoA.shared(for: r)
        let other = try XCTUnwrap(soa.nationIds.first { !soa.hasAccess(a.nationId.asString, $0) })
        neighbor.controller = a.nationId
        p.controller = JS(other)
        for (first, second) in [(90, 10), (30, 90)] {
            a.supplies = JS(first)
            b.supplies = JS(second)
            let rows = engine.gameState(includeLabels: false).armies
            for army in [a, b] {
                let id = army.id.asString
                let row = try XCTUnwrap(rows.first { $0.id == id })
                let detail = try JS.parse(XCTUnwrap(engine.armyRecord(id)))
                let expected = army.supplies.asInt < 20 ? "cut" : (army.supplies.asInt < 52 ? "strained" : "full")
                XCTAssertEqual(row.supplyState, expected)
                XCTAssertEqual(detail.supplyState.asString, expected)
            }
        }
    }

    func testSelectedCityStaysInsideViewportAndAvoidsOtherLabels() throws {
        let c = MapLODLayout.CityCandidate(id: 7, screenX: 5, screenY: 9, textWidthPx: 52, textHeightPx: 14,
                                           emblemRadiusPx: 5, tier: .capital, priority: 10, forceShow: true)
        let label = try XCTUnwrap(MapLODLayout.placeLabels(candidates: [c], preoccupied: [], viewportWidth: 220,
                                                          viewportHeight: 160, lod: .l4Tactical).first)
        XCTAssertGreaterThanOrEqual(label.rect.minX, 2)
        XCTAssertGreaterThanOrEqual(label.rect.minY, 2)
        let blocked = MapLODLayout.ScreenRect(minX: 0, maxX: 220, minY: 0, maxY: 160)
        XCTAssertTrue(MapLODLayout.placeLabels(candidates: [c], preoccupied: [blocked], viewportWidth: 220,
                                               viewportHeight: 160, lod: .l4Tactical).isEmpty)
    }

    func testBadgeUsesTextWidthAndNeverDisplacesCity() {
        var cities = MapLODLayout.SpatialGrid()
        cities.insert(.init(minX: 25, maxX: 35, minY: 47, maxY: 62))
        var badges = MapLODLayout.SpatialGrid()
        func place(_ x: Float, _ y: Float) -> Float? {
            MapLODLayout.placeTroopBadge(x: x, y: y, lift: 16, width: 46, height: 15,
                viewportWidth: 300, viewportHeight: 160, cities: cities, badges: &badges)
        }
        XCTAssertEqual(place(58, 40), -16)
        XCTAssertEqual(place(61, 40), 16)
        XCTAssertNil(place(62, 40))
        XCTAssertEqual(place(138, 148), -16)
        XCTAssertNil(place(2, 40))
        XCTAssertNil(place(.nan, 40))
    }

    func testFocusedBadgesNeverHideCitiesOrPullOffscreenUnitsIn() {
        var cities = MapLODLayout.SpatialGrid()
        var badges = MapLODLayout.SpatialGrid()
        cities.insert(.init(minX: 66, maxX: 114, minY: 53, maxY: 107))
        func place(_ priority: Int, y: Float = 80) -> Float? {
            MapLODLayout.placeTroopBadge(x: 90, y: y, lift: 20, width: 46, height: 16,
                viewportWidth: 220, viewportHeight: 160, cities: cities, badges: &badges, extraTiers: priority)
        }
        XCTAssertNil(place(0))
        XCTAssertNil(place(2, y: -1))
        XCTAssertNil(place(2, y: 161))
        XCTAssertNil(place(2, y: .nan))
        XCTAssertEqual(place(1), 40)
        XCTAssertEqual(place(1), -40)
        XCTAssertNil(place(1))
        XCTAssertEqual(place(2), 60)
        XCTAssertEqual(place(2), -60)
        XCTAssertNil(place(.max))
        XCTAssertFalse(badges.overlaps(.init(minX: 66, maxX: 114, minY: 53, maxY: 107)))
    }
}
