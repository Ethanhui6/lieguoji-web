import Foundation
import XCTest
@testable import LieguojiCore

final class ProvinceBattleSnapshotTests: XCTestCase {
    private func army(_ id: String, _ nation: Int, _ troops: Int, at: Int = 0,
                      status: String = "idle", destination: Int? = nil) -> GameState.Army {
        GameState.Army(id: id, name: "第\(id)军", nation: nation, troops: troops, unit: "Infantry",
                       status: status, travel: destination == nil ? "arrived" : "moving", province: at,
                       supplies: 71, morale: 63, x: 4, y: 5, manual: false, destination: destination, mission: nil)
    }

    private func fixture(_ armies: [GameState.Army], owner: Int = 0, wars: [GameState.War] = [],
                         sieges: [GameState.Siege] = [], contacts: [[Int]] = []) -> GameState {
        let nations = [[1], [0, 2], [1], [4], [3]].map {
            GameState.Nation(provinces: 1, cities: 1, population: 8, grain: 6, troops: 1,
                             gold: 1, destiny: 1, enemies: $0, alive: true)
        }
        return GameState(day: 239, date: .init(year: 1, month: 8, day: 30), owners: [owner, 2],
                         labels: nil, nations: nations, armies: armies, wars: wars, sieges: sieges, contacts: contacts, events: [])
    }

    private var war: GameState.War {
        .init(id: 2, attacker: 1, defender: 0, casusBelli: "", goal: "", startDay: 12,
              participants: [.init(nation: 1, side: 0), .init(nation: 0, side: 1), .init(nation: 2, side: 1)])
    }

    func testBattleFactorsRespectContactIdentityOwnershipAndOlderFrames() throws {
        var a = army("a", 0, 800), b = army("b", 1, 960), c = army("c", 1, 500)
        var leaving = army("d", 1, 120, status: "retreating")
        let legacy = try JSONEncoder().encode(a)
        XCTAssertNil(try JSONDecoder().decode(GameState.Army.self, from: legacy).battleFactors)
        let now = 239.0 * 120
        func record(_ tick: Double, target: String = "a") -> BattleFactors {
            BattleFactors(attackerID: "b", opponentID: target, attackerNation: 1, opponentNation: 0,
                          province: 0, holder: 0, tick: tick, terrain: "mountain", terrainFit: 0.84, frontage: 1,
                          local: .init(river: 0.805, isolation: 0.85, seaSupply: 1, supply: 0.94, supplyCut: false))
        }
        let item = record(now)
        XCTAssertEqual(item.notes, ["山地适应 −16%", "渡河进攻 −19.5%", "补给吃紧 −6%", "合围受困 −15%"])
        a.seaSupplyCut = true
        b.encircled = true
        b.supplyState = "strained"
        c.supplyState = "cut"
        leaving.supplyState = "cut"
        leaving.encircled = true
        b.battleFactors = [item, record(now - 1), record(now, target: "other")]
        let roundTrip = try JSONDecoder().decode(GameState.Army.self, from: JSONEncoder().encode(b))
        let units = [a, roundTrip, c, leaving]
        func line(_ rows: [GameState.Army], _ pairs: [[Int]], owner: Int = 0) throws -> ProvinceBattleSnapshot.Front {
            let state = fixture(rows, owner: owner, wars: [war], contacts: pairs)
            return try XCTUnwrap(ProvinceBattleSnapshot(state: state, province: 0).fronts.first)
        }
        let current = try line(units, [[0,1], [1,0], [0,3]])
        XCTAssertEqual(current.combatFactors, [item])
        XCTAssertEqual(current.left.cutSupplyCount, 0)
        XCTAssertEqual(current.right.cutSupplyCount, 1)
        XCTAssertEqual(current.right.encircledCount, 1)
        XCTAssertEqual(try line([b,c,a], [[2,0]]).combatFactors, [item])
        XCTAssertTrue(try line(units, [[0,2]]).combatFactors.isEmpty)
        XCTAssertTrue(try line(units, [[0,1]], owner: 1).combatFactors.isEmpty)
        b.battleFactors = [record(now - 121)]
        XCTAssertTrue(try line([a,b], [[0,1]]).combatFactors.isEmpty)
        b.battleFactors = [record(now + 120)]
        XCTAssertTrue(try line([a,b], [[0,1]]).combatFactors.isEmpty)
    }

    func testBattleFactorsExpireAndNeutralHitsReplaceEarlierOnes() {
        let book = BattleFactorLedger()
        let run = JS.object()
        run.world = .object()
        run.clock = .object()
        run.world.day = JS(239)
        let tick = 239.0 * 120
        run.clock.tick = JS(tick)
        let item = BattleFactors(attackerID: "a", opponentID: "b", attackerNation: 0, opponentNation: 1,
                                 province: 0, holder: 0, tick: tick, terrain: "forest", terrainFit: 1.08,
                                 frontage: 1, local: .init())
        let ids = ["aa": "a", "bb": "b"]
        let hits = [Volley.Hit(attacker: "aa", victim: "bb", damage: 7)]
        func read(_ world: JS) -> [BattleFactors]? {
            var rows = [army("b", 1, 250), army("a", 0, 750)]
            book.attach(world, to: &rows, contacts: [[0,1], [1,0]], owners: [0])
            return rows[1].battleFactors
        }
        book.accept(run, at: tick, hits: [], armyIDs: ids, observed: [item.id: item])
        XCTAssertNil(read(run))
        book.accept(run, at: tick, hits: hits, armyIDs: ids, observed: [item.id: item])
        XCTAssertEqual(read(run), [item])
        XCTAssertNil(read(run.clone()))
        run.clock.tick = JS(tick + 121)
        XCTAssertNil(read(run))
        run.clock.tick = JS(tick + 3)
        book.accept(run, at: tick + 3, hits: hits, armyIDs: ids, observed: [:])
        XCTAssertNil(read(run))
    }

    func testActualVolleyPublishesOnlyTheAppliedDirectionAndNoSyntheticReplay() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = tests.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let oldUnits = UnitKinds.enabled, oldTemper = DeclarationEngine.temper, oldPact = DeclarationEngine.pact
        let oldStance = DeclarationEngine.stance, oldAutonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = oldUnits
            DeclarationEngine.temper = oldTemper
            DeclarationEngine.pact = oldPact
            DeclarationEngine.stance = oldStance
            ArmyAutonomy.temper = oldAutonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: tests.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let run = engine.run, bridge = try XCTUnwrap(Armies.bridge), p = run.world.provinces[0]
        let cell = try XCTUnwrap(bridge.graph.targetCell(province: 0))
        let point = bridge.graph.targets[0], cellID = Int(bridge.graph.ids[cell])
        let a = try XCTUnwrap(run.world.armies.asArray.first { $0.nationId.asString != p.controller.asString })
        let b = try XCTUnwrap(run.world.armies.asArray.first { $0.nationId.asString == p.controller.asString })
        for unit in [a,b] {
            unit.troops = JS(20000)
            unit.morale = JS(95)
            unit.status = JS("fighting")
            let travel = JS.object()
            travel.version = JS(1)
            travel.armyId = unit.id.clone()
            bridge.write(.stationed(at: point, cell: cell), to: travel)
            run.armyPositions.records[unit.id.asString] = travel
        }
        let war = JS.object()
        war.a = a.nationId.clone()
        war.b = b.nationId.clone()
        war.status = JS("war")
        run.world.statecraft.relations = .array([war])
        p.hasRiver = JS(true)
        run.terrainContext.provinces[p.id.asString].mountain = JS(true)
        run.units[a.id.asString] = JS("Infantry")
        let key = Daily.key("army", a.id.asString)
        let pair = ForceContact(a: key, b: Daily.key("army", b.id.asString), cellA: cellID, cellB: cellID,
                                pointA: point, pointB: point, area: "land/" + p.id.asString)
        run.forceContacts.pairs = .array([ForceBridge.json(pair)])
        bridge.invalidateForcesCache()
        XCTAssertEqual(RunWindow.volley(run, due: [key]).hits, 1)
        let state = engine.gameState(includeLabels: false)
        let entry = try XCTUnwrap(state.armies.first { $0.id == a.id.asString }?.battleFactors?.first)
        XCTAssertEqual(entry.attackerID, a.id.asString)
        XCTAssertEqual(entry.opponentID, b.id.asString)
        XCTAssertEqual(entry.terrainFit, HistoricalDepthV176.terrainUnitAdaptation(unitKey: "Infantry", terrain: "mountain"))
        XCTAssertLessThan(entry.local.river, 1)
        XCTAssertNil(state.armies.first { $0.id == b.id.asString }?.battleFactors)
        run.forceContacts.pairs = .array()
        XCTAssertTrue(engine.gameState(includeLabels: false).armies.allSatisfy { $0.battleFactors == nil })
        let restored = try NativeEngine(world: engine.save())
        XCTAssertTrue(restored.gameState(includeLabels: false).armies.allSatisfy { $0.battleFactors == nil })
    }

    func testArmyFocusFindsRealOpponentWhenCountryFightsOnTwoFronts() {
        let extra = GameState.War(id: 4, attacker: 3, defender: 0, casusBelli: "", goal: "",
                                  startDay: 15, participants: [])
        let rows = [army("local", 0, 100), army("foe", 1, 100), army("peer", 0, 200),
                    army("other", 3, 140), army("gate", 3, 130, at: 1), army("reserve", 0, 150)]
        let state = fixture(rows, wars: [extra, war], contacts: [[2,3],[0,1],[4,0]])
        let reading = ProvinceBattleSnapshot(state: state, province: 0, focusNation: 0)
        XCTAssertEqual(reading.opponentID(for: rows[0]), "foe")
        XCTAssertEqual(reading.opponentID(for: rows[2]), "other")
        XCTAssertNil(reading.opponentID(for: rows[5]))
        XCTAssertNil(reading.opponentID(for: army("local", 1, 100)))
        let moved = fixture(rows, wars: [extra, war], contacts: [[0,4],[2,3]])
        XCTAssertEqual(ProvinceBattleSnapshot(state: moved, province: 0).opponentID(for: rows[0]), "gate")
        XCTAssertEqual(ProvinceBattleSnapshot(state: moved, province: 1).opponentID(for: rows[4]), "local")
        let ended = fixture(rows, wars: [extra, war], contacts: [[2,3]])
        XCTAssertNil(ProvinceBattleSnapshot(state: ended, province: 0).opponentID(for: rows[0]))
    }

    func testBorderContactsAreSharedWithoutImportingNeighbourTroops() {
        var passenger = army("passenger", 1, 5000, at: 1)
        passenger.embarked = true
        let units = [army("a", 0, 100), army("b", 1, 200, at: 1), army("c", 1, 300, at: 1),
                     army("away", 1, 400, at: 1, status: "retreating"), passenger,
                     army("near", 1, 50), army("ally", 0, 600, at: 1), army("dead", 1, 0, at: 1)]
        let pairs = [[0,2],[0,1],[1,0],[0,3],[0,4],[0,5],[6,0],[0,7],[0,9],[0,-1],[0,0]]
        let state = fixture(units, wars: [war], contacts: pairs)
        let west = ProvinceBattleSnapshot(state: state, province: 0)
        let east = ProvinceBattleSnapshot(state: state, province: 1)
        XCTAssertEqual(west.borderContacts.map(\.there.id), ["b","c"])
        XCTAssertEqual(east.borderContacts.map(\.here.id), ["b","c"])
        XCTAssertTrue(east.borderContacts.first?.involves("a","b") == true)
        XCTAssertEqual(west.local.map(\.id), ["a","near"])
        XCTAssertEqual(west.fronts.first?.contactCount, 1)
        XCTAssertEqual(west.fronts.first?.right.engagedTroops, 50)
        XCTAssertEqual(west.fronts.first?.left.engagedTroops, 100)
        let ended = ProvinceBattleSnapshot(state: fixture(units, wars: [war]), province: 0)
        XCTAssertTrue(ended.borderContacts.isEmpty)
    }

    private func ship(_ id: String, _ nation: Int, x: Float, lost: Bool = false) -> GameState.Fleet {
        .init(id: id, name: id, nation: nation, ships: lost ? 0 : 2, crew: 12, food: 5, hull: 1,
              status: lost ? "lost" : "sailing", travel: "moving", x: x, y: 5,
              decision: "", reason: "", port: 0, manual: false, patrol: true)
    }

    func testSeaBoardAndMapShareAFrontAndFollowTheSamePairAfterReordering() throws {
        // The embarked army and the first fleet actually have the same ID.
        var initial = fixture([army("a", 0, 900)])
        initial.fleets = [ship("a", 1, x: 4), ship("b", 1, x: 6), ship("c", 2, x: 4)]
        let left: [Double] = [4,5,0,1,900,300,4,5,4,5,0,1]
        let right: [Double] = [5,5,1,0,240,900,6,5,4,5,2,0]
        let other: [Double] = [4,5,0,2,900,110,4,5,4,5,0,3]
        initial.seaBattles = [other, right, left, [4,5,1,0,300,900,4,5,4,5,1,0]]
        let fronts = GameState.NavalFront.read(in: initial)
        XCTAssertEqual(fronts.map(\.id), ["s0:0:0:1","s0:0:0:2"])
        let selected = try XCTUnwrap(fronts.first)
        XCTAssertEqual(selected.count, 2)
        XCTAssertEqual(selected.x, 4.5)
        XCTAssertEqual(selected.ends?.0, 4)
        XCTAssertEqual(selected.ends?.2, 6)
        XCTAssertEqual(selected.strength.left, 900)
        XCTAssertEqual(selected.strength.right, 540)
        XCTAssertEqual(fronts.last?.strength.right, 110)
        var next = fixture([army("extra", 0, 100), army("a", 0, 800)])
        next.fleets = [ship("b", 1, x: 12), ship("a", 1, x: 10)]
        next.seaBattles = [[7,5,1,0,100,800,10,5,4,5,3,1]]
        let follow = try XCTUnwrap(selected.live(in: next))
        XCTAssertEqual(follow.x, 7)
        XCTAssertEqual(follow.strength.left, 800)
        next.fleets?[1] = ship("a", 1, x: 10, lost: true)
        XCTAssertNil(selected.live(in: next))
        next.fleets = [ship("unrelated", 1, x: 4)]
        next.seaBattles = [[4,5,0,1,800,240,4,5,4,5,1,2]]
        XCTAssertNil(selected.live(in: next)) // same place and flags, different fleet
        next.seaBattles = []
        XCTAssertNil(selected.live(in: next))
    }

    func testOldSeaRecordsKeepOnlyKnownFactsAndInvalidRowsCannotHijackWatch() throws {
        var frame = fixture([])
        let old: [Double] = [4,5,1,0,120,100]
        frame.seaBattles = [[], [Double.infinity, 5], [0, 0, 1, Double.nan], old,
                            [4,5,1,1,9,9], [4,5,7,0,9,9], [24,5],
                            [4,5,0,1,100,120,4,5,4,5,0,0]]
        let groups = GameState.NavalFront.read(in: frame)
        XCTAssertEqual(groups.count, 2)
        let known = try XCTUnwrap(groups.first)
        XCTAssertEqual(known.strength.left, 100)
        XCTAssertEqual(known.strength.right, 120)
        XCTAssertNil(known.ends)
        XCTAssertEqual(known.live(in: frame)?.x, 4)
        XCTAssertEqual(groups.last?.first, -1)
        XCTAssertEqual(groups.last?.strength.left, 0)
        frame.seaBattles = [[4,5,1,0,121,100]]
        XCTAssertNil(known.live(in: frame))
    }

    func testNavalFrontCountsEachForceOnceEvenWhenOrderReverses() {
        let first: [Double] = [4, 5, 0, 1, 900, 300, 3, 5, 5, 5, 0, 1]
        let second: [Double] = [4, 5, 1, 0, 300, 900, 5, 5, 3, 5, 2, 0]
        var front = GameState.SeaBattleStrength()
        for row in [first, second, first] { front.add(row) }
        XCTAssertEqual(front.left, 900)
        XCTAssertEqual(front.right, 600) // Two distinct ships at the same point.
        var other = GameState.SeaBattleStrength()
        other.add([4, 5, 0, 2, 900, 110, 3, 5, 5, 5, 0, 3])
        XCTAssertEqual(other.left, 900)
        XCTAssertEqual(other.right, 110)
        var legacy = GameState.SeaBattleStrength()
        legacy.add(Array(first.prefix(10)))
        legacy.add(Array(second.prefix(10)))
        XCTAssertEqual(legacy.left, 1800)
        XCTAssertEqual(legacy.right, 600)
    }

    func testMarkedProvinceCountsArePeopleNotPredictions() throws {
        let left = [3000, 994, 1500, 1900].enumerated().map { army("d\($0.offset)", 0, $0.element) }
        let right = [1196, 2200, 2200, 3084].enumerated().map { army("a\($0.offset)", 1, $0.element) }
        let frame = fixture(left + right + [left[0], army("neutral", 3, 500)], wars: [war])
        let view = ProvinceBattleSnapshot(state: frame, province: 0)
        XCTAssertEqual(view.local.count, 9)
        XCTAssertEqual(view.fronts.count, 1)
        let front = try XCTUnwrap(view.fronts.first)
        XCTAssertEqual(front.left.troops, 7394)
        XCTAssertEqual(front.right.troops, 8680)
        XCTAssertEqual((try XCTUnwrap(front.leftShare) * 100).rounded(), 46)
        XCTAssertEqual(front.phase, .standoff)
        XCTAssertEqual(front.left.engagedTroops, 0)
    }

    func testElapsedDaysBelongToTheSameFrontSnapshotAsTheRoster() throws {
        let pair = [army("a", 0, 123), army("b", 1, 456)]
        func read(_ start: Int?) throws -> ProvinceBattleSnapshot.Front {
            let conflicts = start.map {
                [GameState.War(id: war.id, attacker: war.attacker, defender: war.defender,
                               casusBelli: "", goal: "", startDay: $0, participants: war.participants)]
            } ?? []
            let snapshot = ProvinceBattleSnapshot(state: fixture(pair, wars: conflicts), province: 0)
            return try XCTUnwrap(snapshot.fronts.first)
        }
        let first = try read(12)
        XCTAssertEqual(try read(239).elapsedWarDays, 0)
        XCTAssertNil(try read(240).elapsedWarDays)
        XCTAssertNil(try read(Int.min).elapsedWarDays)
        XCTAssertNil(try read(nil).elapsedWarDays)
        XCTAssertEqual(first.elapsedWarDays, 227)
    }

    func testOnlyPresentUnitsCountAndOnlyConfirmedContactPairsEngage() throws {
        let armies = [army("a", 0, 170), army("b", 1, 260), army("c", 2, 490),
                      army("d", 0, 320, status: "retreating"), army("e", 1, 99, at: 1, destination: 0),
                      army("f", 1, 400, status: "destroyed"), army("g", 1, 0)]
        var frame = fixture(armies, wars: [war], contacts: [[0, 1], [1, 0], [0, 2], [-1, 7], [2], [0, 4], [1, 3]])
        let first = try XCTUnwrap(ProvinceBattleSnapshot(state: frame, province: 0).fronts.first)
        XCTAssertEqual(first.phase, .engaged)
        XCTAssertEqual(first.contactCount, 1)
        XCTAssertEqual(first.left.troops, 660)
        XCTAssertEqual(first.left.engagedTroops, 170)
        XCTAssertEqual(first.right.troops, 260)
        XCTAssertEqual(first.right.incoming.map(\.id), ["e"])
        XCTAssertEqual(first.left.withdrawing.map(\.id), ["d"])
        frame.armies[4] = army("e", 1, 99)
        frame.armies[0].troops -= 41
        let next = try XCTUnwrap(ProvinceBattleSnapshot(state: frame, province: 0).fronts.first)
        XCTAssertEqual(next.right.troops, 359)
        XCTAssertTrue(next.right.incoming.isEmpty)
        XCTAssertEqual(next.left.troops, 619)
        XCTAssertEqual(first.left.troops, 660)
    }

    func testNoInventedAlliancesReversedRolesAndIndependentWars() throws {
        let armies = (0...4).map { army("legion-\($0)", $0, 100 + $0) }
        let fallback = ProvinceBattleSnapshot(state: fixture(armies), province: 0, focusNation: 4)
        XCTAssertEqual(fallback.fronts.count, 3)
        XCTAssertEqual(fallback.fronts.first?.right.nations, [4])
        XCTAssertTrue(fallback.fronts.allSatisfy { $0.left.nations.count == 1 && $0.right.nations.count == 1 })
        let reversed = ProvinceBattleSnapshot(state: fixture(armies, owner: 1, wars: [war]), province: 0)
        XCTAssertEqual(reversed.fronts.count, 2)
        let first = try XCTUnwrap(reversed.fronts.first)
        XCTAssertEqual(first.left.nations, [1])
        XCTAssertEqual(first.right.nations, [0, 2])
        XCTAssertEqual(first.right.troops, 202)
    }

    func testActualOpponentsAndSharesAreScopedToEachFront() throws {
        let units = [army("a", 0, 100), army("b", 1, 300), army("ally", 2, 600),
                     army("c", 1, 100), army("idle", 0, 900), army("other", 3, 500),
                     army("b", 1, 999, at: 1), army("away", 0, 140, status: "retreating")]
        let second = GameState.War(id: 8, attacker: 3, defender: 0, casusBelli: "", goal: "", startDay: 4,
                                   participants: [])
        let contacts = [[3, 0], [0, 1], [1, 0], [0, 5], [4, 6], [7, 1]]
        let state = fixture(units, wars: [war, second], contacts: contacts)
        let view = ProvinceBattleSnapshot(state: state, province: 0)
        let front = try XCTUnwrap(view.fronts.first { $0.war?.id == war.id })
        XCTAssertEqual(front.contactCount, 2)
        XCTAssertEqual(front.left.troops, 1600)
        XCTAssertEqual(front.leftShare, 0.8)
        XCTAssertEqual(front.engagedShare, 0.2)
        XCTAssertEqual(front.opponents["a"]?.map(\.id), ["b", "c"])
        XCTAssertEqual(front.opponents["c"]?.map(\.id), ["a"])
        XCTAssertEqual(front.left.roster(engagedOnly: true).map(\.id), ["a"])
        XCTAssertEqual(front.left.roster(engagedOnly: false).count, 3)
        let other = try XCTUnwrap(view.fronts.first { $0.war?.id == second.id })
        XCTAssertEqual(other.opponents["a"]?.map(\.id), ["other"])
        XCTAssertNil(other.opponents["b"])
        XCTAssertNil(ProvinceBattleSnapshot(state: fixture(units, wars: [war]), province: 0).fronts.first?.engagedShare)
    }

    func testWarFrontChecksBothCountriesAndCurrentHolder() throws {
        let sides = WarParticipants(war, nationCount: 5)
        let frame = fixture([], wars: [war], sieges: [
            .init(province: 0, nation: 0, progress: 0.24, attacker: 3),
            .init(province: 1, nation: 0, progress: 0.34, attacker: 1),
            .init(province: 0, nation: 0, progress: 0.4),
            .init(province: 1, nation: 2, progress: 75, attacker: 1)
        ])
        let matches = sides.sieges(in: frame)
        XCTAssertEqual(matches.map(\.province), [1])
        XCTAssertEqual(matches.first?.progress, 0.75)
        XCTAssertTrue(sides.opposed(1, 2))
        XCTAssertFalse(sides.opposed(2, 0))
        XCTAssertFalse(sides.opposed(3, 0))
        let payload = try JSONEncoder().encode(frame.sieges)
        XCTAssertEqual(try JSONDecoder().decode([GameState.Siege].self, from: payload), frame.sieges)
        let legacy = try JSONDecoder().decode(GameState.Siege.self, from: Data(#"{"province":0,"nation":0,"progress":0.6}"#.utf8))
        XCTAssertNil(legacy.attacker)
        XCTAssertEqual(legacy.current(in: frame)?.progress, 0.6)
    }

    func testContestedCityUsesTheCurrentAttackerAndDoesNotLabelEveryWar() throws {
        let second = GameState.War(id: 4, attacker: 3, defender: 0, casusBelli: "", goal: "", startDay: 8, participants: [])
        let armies = [army("defender", 0, 150), army("visitor", 1, 80), army("besieger", 3, 270)]
        let records: [GameState.Siege] = [
            .init(province: 0, nation: 1, progress: 0.03, attacker: 0),
            .init(province: 0, nation: 0, progress: .nan, attacker: 1),
            .init(province: 0, nation: 0, progress: 64, attacker: 3)
        ]
        let frame = fixture(armies, wars: [war, second], sieges: records, contacts: [[0, 2]])
        let view = ProvinceBattleSnapshot(state: frame, province: 0)
        XCTAssertEqual(view.siege?.progress, 0.64)
        XCTAssertEqual(view.fronts.filter(\.isSiege).count, 1)
        XCTAssertEqual(view.fronts.first(where: \.isSiege)?.war?.id, second.id)
        XCTAssertEqual(view.fronts.first(where: \.isSiege)?.phase, .engaged)
        XCTAssertEqual(view.fronts.first(where: { $0.war?.id == war.id })?.phase, .standoff)
        let captured = fixture(armies, owner: 2, wars: [war, second], sieges: records)
        XCTAssertNil(ProvinceBattleSnapshot(state: captured, province: 0).siege)
        let compact = fixture(armies, wars: [war, second], sieges: [.init(province: 0, nation: -1, progress: 0.8)])
        XCTAssertFalse(ProvinceBattleSnapshot(state: compact, province: 0).fronts.contains(where: \.isSiege))
        let restored = ProvinceBattleSnapshot(state: compact, province: 0, reportedAttacker: 3)
        XCTAssertEqual(restored.fronts.first(where: \.isSiege)?.war?.id, second.id)
        XCTAssertEqual(restored.fronts.first(where: \.isSiege)?.phase, .besieged)
        let lifted = fixture(armies, wars: [war, second])
        XCTAssertNil(ProvinceBattleSnapshot(state: lifted, province: 0, reportedAttacker: 3).siege)
    }

    func testSiegeRetreatNoBattleAndRecordScoping() throws {
        let onlyEnemy = [army("a", 1, 12)]
        let siege = GameState.Siege(province: 0, nation: 0, progress: 0.81)
        XCTAssertEqual(ProvinceBattleSnapshot(state: fixture(onlyEnemy), province: 0).fronts.first?.phase, .incursion)
        let besieged = ProvinceBattleSnapshot(state: fixture(onlyEnemy, sieges: [siege]), province: 0)
        XCTAssertEqual(besieged.fronts.first?.phase, .besieged)
        XCTAssertEqual(besieged.fronts.first?.leftShare, 0)
        let leaving = fixture([army("a", 1, 12, status: "retreating")])
        let quiet = try XCTUnwrap(ProvinceBattleSnapshot(state: leaving, province: 0).fronts.first)
        XCTAssertEqual(quiet.phase, .withdrawal)
        XCTAssertNil(quiet.leftShare)
        var frame = fixture([])
        frame.events = [.init(day: 90, text: "占领", kind: "occupation", province: 0),
                        .init(day: 99, text: "他处", kind: "battle", province: 1),
                        .init(day: 1000, text: "未来", kind: "battle", province: 0)]
        frame.removedArmies = [.init(id: "z", name: "战殁军", nation: 1, unit: "Infantry", province: 0, day: 230, reason: "combat"),
                               .init(id: "x", name: "合编军", nation: 1, unit: "Infantry", province: 0, day: 231, reason: "merged")]
        let history = ProvinceBattleSnapshot(state: frame, province: 0)
        XCTAssertTrue(history.fronts.isEmpty)
        XCTAssertEqual(history.events.map(\.text), ["占领"])
        XCTAssertEqual(history.removals.map(\.id), ["z"])
        XCTAssertTrue(ProvinceBattleSnapshot(state: fixture([]), province: 0).events.isEmpty)
        XCTAssertTrue(ProvinceBattleSnapshot(state: frame, province: -1).fronts.isEmpty)
    }

    func testDirectOpponentsAndActualPursuitLossesSurviveCampaignSave() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = tests.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
                                      nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
                                      cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json")))
        let oldUnits = UnitKinds.enabled, oldTemper = DeclarationEngine.temper, oldPact = DeclarationEngine.pact
        let oldStance = DeclarationEngine.stance, oldAutonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = oldUnits
            DeclarationEngine.temper = oldTemper
            DeclarationEngine.pact = oldPact
            DeclarationEngine.stance = oldStance
            ArmyAutonomy.temper = oldAutonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: tests.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run, bridge = try XCTUnwrap(Armies.bridge), p = r.world.provinces[0]
        let cell = try XCTUnwrap(bridge.graph.targetCell(province: 0))
        let point = bridge.graph.targets[0], cellID = Int(bridge.graph.ids[cell])
        var nations = Set<String>()
        let roster = Array(r.world.armies.asArray.filter { nations.insert($0.nationId.asString).inserted }.prefix(4))
        guard roster.count == 4 else { return XCTFail("Need four distinct armies") }
        for (i, army) in roster.enumerated() {
            army.name = JS(["甲军", "乙军", "丙军", "未到军"][i])
            army.troops = JS(2000); army.status = JS("fighting")
            let record = JS.object()
            record.version = JS(1); record.armyId = army.id.clone()
            bridge.write(.stationed(at: point, cell: cell), to: record)
            r.armyPositions.records[army.id.asString] = record
        }
        roster[0].morale = JS(5)
        bridge.invalidateForcesCache()
        let ids = roster.map { $0.id.asString }, keys = ids.map { Daily.key("army", $0) }
        func contact(_ i: Int) -> ForceContact {
            ForceContact(a: keys[0], b: keys[i], cellA: cellID, cellB: cellID,
                         pointA: point, pointB: point, area: "land/" + p.id.asString)
        }
        for i in 1...2 {
            let a = roster[0].nationId.asString, b = roster[i].nationId.asString
            if let relation = Wars.relation(r, a, b) { relation.status = JS("war") }
            else {
                let relation = JS.object(); relation.a = JS(a); relation.b = JS(b); relation.status = JS("war")
                r.world.statecraft.relations.push(relation)
            }
        }
        func frame(_ pairs: [ForceContact]) {
            r.forceContacts.pairs = .array(pairs.map(ForceBridge.json))
            ArmyLedger.campaigns(r, Armies.space(r), contacts: pairs)
        }
        frame([contact(1)])
        let campaign = try XCTUnwrap(r.regimes.campaigns.list.asArray.last)
        XCTAssertEqual(campaign.armies.length, 2)
        roster[3].status = JS("retreating")
        frame([contact(2), contact(1), contact(3), contact(2)])
        XCTAssertEqual(campaign.armies.length, 3)
        XCTAssertEqual(campaign.peak.asInt, 6000)
        frame([contact(2), contact(1)])
        let before = r.regimes.record[ids[0]].losses.optionalNumber ?? 0
        let result = RunWindow.volley(r, due: [keys[1], keys[2]])
        let actual = 2000 - roster[0].troops.asInt
        XCTAssertEqual(result.hits, 2)
        XCTAssertGreaterThan(actual, 0)
        XCTAssertEqual(result.losses, actual)
        XCTAssertEqual(r.regimes.record[ids[0]].losses.asNumber - before, Double(actual))
        r.world.day = JS(r.world.day.asInt + 3)
        frame([])
        XCTAssertFalse(campaign.end.isNull)
        roster[0].name = JS("现役改名")
        let restored = try NativeEngine(world: engine.save())
        let report = try JS.parse(XCTUnwrap(restored.province(0))).recentCampaigns[0]
        let rows = report.participants.asArray
        func row(_ i: Int) throws -> JS { try XCTUnwrap(rows.first { $0.id.asString == ids[i] }) }
        let a = try row(0), b = try row(1), c = try row(2)
        XCTAssertEqual(a.name.asString, "甲军")
        XCTAssertEqual(Set(a.duels.asArray.map { $0.id.asString }), Set([ids[1], ids[2]]))
        XCTAssertEqual(b.duels.asArray.map { $0.id.asString }, [ids[0]])
        XCTAssertEqual(c.duels.asArray.map { $0.id.asString }, [ids[0]])
        XCTAssertEqual(b.duels[0].name.asString, "甲军")
        XCTAssertEqual(a.duels.asArray.reduce(0) { $0 + $1.losses.asInt }, actual)
        XCTAssertEqual(b.duels[0].inflicted.asInt + c.duels[0].inflicted.asInt, actual)
        XCTAssertEqual(ArmyLedger.shares(5, by: ["c": 1, "b": 1]).first?.key, "b")
        XCTAssertEqual(ArmyLedger.shares(5, by: ["b": 1, "c": 1]).map { $0.count }, [3, 2])
    }

    func testGateAndProvinceDuelsRemainSeparateAcrossSave() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = tests.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
                                      nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
                                      cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json")))
        let oldUnits = UnitKinds.enabled, oldTemper = DeclarationEngine.temper, oldPact = DeclarationEngine.pact
        let oldStance = DeclarationEngine.stance, oldAutonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = oldUnits
            DeclarationEngine.temper = oldTemper
            DeclarationEngine.pact = oldPact
            DeclarationEngine.stance = oldStance
            ArmyAutonomy.temper = oldAutonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: tests.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run, bridge = try XCTUnwrap(Armies.bridge)
        let g = bridge.graph
        func boundary() -> (Int, Int)? {
            for a in g.ids.indices where !g.isSea(a) {
                for edge in g.linkStart[a]..<g.linkStart[a + 1] {
                    let b = g.linkTo[edge]
                    if !g.isSea(b), g.provinces[a] != g.provinces[b],
                       let back = g.link(from: b, to: a), g.gates[back] == g.gates[edge] { return (a, b) }
                }
            }
            return nil
        }
        let (a, b) = try XCTUnwrap(boundary())
        let ia = Int(g.provinces[a]), ib = Int(g.provinces[b])
        let ca = Int(g.ids[a]), cb = Int(g.ids[b])
        let gate = "gate/\(min(ca, cb))/\(max(ca, cb))", local = r.world.provinces[ia].id.asString
        let point = g.gates[try XCTUnwrap(g.link(from: a, to: b))]
        var seen = Set<String>()
        let armies = Array(r.world.armies.asArray.filter { seen.insert($0.nationId.asString).inserted }.prefix(4))
        guard armies.count == 4 else { return XCTFail("Need four distinct armies") }
        let ids = armies.map { $0.id.asString }, keys = ids.map { Daily.key("army", $0) }
        for (i, army) in armies.enumerated() {
            army.troops = JS(4500); army.morale = JS(95); army.status = JS("fighting")
            let cell = i.isMultiple(of: 2) ? a : b
            var travel = ArmyTravel.stationed(at: point, cell: cell)
            if i < 2 {
                travel = ArmyTravel(origin: g.centers[cell], nodes: [cell, cell == a ? b : a])
                travel.offset = try XCTUnwrap(g.segment(travel)).toGate
            }
            let record = JS.object()
            record.version = JS(1); record.armyId = army.id.clone()
            bridge.write(travel, to: record); r.armyPositions.records[ids[i]] = record
            if i > 0 {
                let n = armies[0].nationId.asString, m = army.nationId.asString
                if let rel = Wars.relation(r, n, m) { rel.status = JS("war") }
                else {
                    let rel = JS.object(); rel.a = JS(n); rel.b = JS(m); rel.status = JS("war")
                    r.world.statecraft.relations.push(rel)
                }
            }
        }
        bridge.invalidateForcesCache()
        func frame(_ pairs: [ForceContact]) {
            r.forceContacts.pairs = .array(pairs.map(ForceBridge.json))
            ArmyLedger.campaigns(r, Armies.space(r), contacts: pairs)
        }
        let crossing = ForceContact(a: keys[1], b: keys[0], cellA: cb, cellB: ca, pointA: point, pointB: point, area: gate)
        let ashore = ForceContact(a: keys[0], b: keys[2], cellA: ca, cellB: ca, pointA: point, pointB: point, area: "land/" + local)
        let stale = ForceContact(a: keys[0], b: keys[3], cellA: ca, cellB: cb, pointA: point, pointB: point, area: gate)
        frame([stale])
        let book = r.regimes.campaigns
        XCTAssertTrue(book.active[gate].isNull)
        frame([crossing, ashore])
        let pass = book.list[try XCTUnwrap(book.active[gate].safeOptionalInt)]
        let field = book.list[try XCTUnwrap(book.active[local].safeOptionalInt)]
        XCTAssertEqual(Set(pass.armies.asArray.map(\.asString)), Set([ids[0], ids[1]]))
        XCTAssertEqual(Set(field.armies.asArray.map(\.asString)), Set([ids[0], ids[2]]))
        XCTAssertEqual(pass.peak.asInt, 9000)
        let volley = RunWindow.volley(r, due: Array(keys.prefix(3)))
        XCTAssertEqual(volley.hits, 4)
        let x = pass.participants[ids[0]].duels[ids[1]], y = field.participants[ids[0]].duels[ids[2]]
        XCTAssertGreaterThan(x.losses.asInt, 0)
        XCTAssertGreaterThan(x.inflicted.asInt, 0)
        XCTAssertEqual(x.losses.asInt, pass.participants[ids[1]].duels[ids[0]].inflicted.asInt)
        XCTAssertEqual(x.losses.asInt + x.inflicted.asInt + y.losses.asInt + y.inflicted.asInt, volley.losses)
        r.world.day = JS(r.world.day.asInt + 3)
        frame([])
        XCTAssertFalse(pass.end.isNull)
        let restored = try NativeEngine(world: engine.save())
        for province in [ia, ib] {
            let result = try JS.parse(XCTUnwrap(restored.province(province))).recentCampaigns.asArray
            let reports = result.filter { $0.title.optionalString == pass.name.asString }
            XCTAssertEqual(reports.count, 1)
            let rows = try XCTUnwrap(reports.first).participants.asArray
            XCTAssertEqual(Set(rows.map(\.id.asString)), Set([ids[0], ids[1]]))
            XCTAssertEqual(Set(rows.compactMap { $0.journey[0].province.safeOptionalInt }), Set([ia, ib]))
            let lhs = try XCTUnwrap(rows.first { $0.id.asString == ids[0] })
            XCTAssertEqual(lhs.duels[0].losses.asInt, x.losses.asInt)
            XCTAssertEqual(lhs.duels[0].inflicted.asInt, x.inflicted.asInt)
        }
    }

    func testArchivedCampaignComesFromSaveNotLivingUnits() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = tests.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
                                      nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
                                      cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json")))
        defer { Session.uninstall() }
        let engine = try NativeEngine(world: Data(contentsOf: tests.appendingPathComponent("Golden/bridge-world.json")))
        let world = engine.run.world, place = world.provinces[0].id
        let baseline = try JS.parse(XCTUnwrap(engine.province(0)))
        XCTAssertTrue(baseline.recentCampaigns.isNull)
        if engine.run.regimes.isNull { engine.run.regimes = .object() }
        let book = JS.object(), ended = JS.object()
        ended.province = place.clone(); ended.name = JS("已结束的会战"); ended.peak = JS(16074)
        ended.start = JS(0); ended.end = JS(world.day.asInt); ended.armies = .array([JS("A"), JS("B")])
        let active = ended.clone(); active.end = .null
        book.list = .array([ended, active]); book.count = .object(); book.active = .object()
        engine.run.regimes.campaigns = book
        let restored = try NativeEngine(world: engine.save())
        let report = try JS.parse(XCTUnwrap(restored.province(0)))
        XCTAssertEqual(report.recentCampaigns.length, 1)
        XCTAssertEqual(report.recentCampaigns[0].peak.asInt, 16074)
        XCTAssertEqual(report.recentCampaigns[0].armies.asInt, 2)
        XCTAssertEqual(report.reportDay.asInt, world.day.asInt)
        XCTAssertTrue(try JS.parse(XCTUnwrap(restored.province(1))).recentCampaigns.isNull)
    }
}
