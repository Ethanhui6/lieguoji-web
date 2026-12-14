import XCTest
@testable import LieguojiCore

final class EncounterTests: XCTestCase {
    private func encounterGraph() throws -> TravelGraph {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        return try TravelGraph(data: Data(contentsOf: resources.appendingPathComponent("travel.bin")))
    }

    func testStationedGuardStaysInsideWhileAnOutsideColumnFightsAndBesieges() throws {
        let graph = try encounterGraph(), bridge = ForceBridge(graph: graph)
        let cell = try XCTUnwrap(graph.targetCell(province: 0))
        let center = graph.targets[0], motion = ContactMotion(graph: graph)
        let saved = UnitKinds.enabled, homes = Armies.homeCells
        defer { UnitKinds.enabled = saved; Armies.homeCells = homes }
        UnitKinds.enabled = true
        let r = JS.object(), province = JS.object(), city = JS.object(), owner = JS.object(), invader = JS.object()
        province.id = JS("p0"); province.controller = JS("a"); city.provinceId = province.id
        owner.id = JS("a"); invader.id = JS("b")
        r.regimes = .object(); r.regimes.enabled = JS(true); r.scale = JS(0.625)
        r.world = .object(); r.world.provinces = .array([province]); r.world.cities = .array([city])
        r.world.nations = .array([owner, invader])
        Armies.homeCells["p0"] = Int(graph.ids[cell])
        var rules = bridge.rules(r)
        rules.hasAnyWar = true; rules.enemy = { $0 != $1 && $0 < 2 && $1 < 2 }
        rules.speed = { _, _ in 10 }
        let scale = r.scale.asNumber
        func unit(_ id: String, _ nation: Int, _ dx: Double) -> MovingForce {
            let point = TravelPoint(x: center.x + dx * scale, y: center.y)
            return MovingForce(kind: .army, id: id, nation: nation, withdrawing: false, travel: .stationed(at: point, cell: cell))
        }
        let defender = unit("g", 0, 0), outside = unit("f", 0, 5), attacker = unit("e", 1, 2.5)
        let order = JS.object()
        bridge.write(attacker.travel, to: order)
        XCTAssertTrue(RunWindow.atCity(r, .init(army: .object(), travel: order, province: province, cell: cell), bridge: bridge))
        province.controller = JS("b")
        let old = motion.contacts([defender, attacker], [], rules).contacts
        XCTAssertEqual(old.count, 1)
        province.controller = JS("a")
        // Exercise both the linear and spatial searches, including a stale saved contact.
        for extra in [0, 9] {
            let units = [defender, outside, attacker] + (0..<extra).map { unit("n\($0)", 2, 10) }
            let field = motion.contacts(units, old, rules)
            XCTAssertEqual(field.held, Set([outside.key, attacker.key]))
            XCTAssertEqual(field.contacts.count, 1)
        }
        var units = [defender, attacker]
        units[1].travel.destination = center; units[1].travel.status = .moving
        let released = motion.advance(&units, previous: old, seconds: 1, rules: rules, stopAtEvent: true)
        XCTAssertTrue(released.contacts.isEmpty)
        XCTAssertEqual(released.elapsed, 0)
        XCTAssertEqual(units[0], defender)
        let gate = motion.advance(&units, previous: released.contacts, seconds: released.unused, rules: rules, stopAtEvent: true)
        XCTAssertEqual(gate.contacts.count, 1)
        XCTAssertEqual(gate.elapsed, 0.75 * scale / 10, accuracy: 1e-8)
        XCTAssertEqual(units[0], defender)
        XCTAssertEqual(graph.location(units[1].travel).point.x - center.x, 1.75 * scale, accuracy: 1e-8)
        rules.enemy = { _, _ in false }; rules.hasAnyWar = false
        let peace = motion.advance(&units, previous: gate.contacts, seconds: 0.01, rules: rules, stopAtEvent: false)
        XCTAssertTrue(peace.contacts.isEmpty)
        XCTAssertEqual(units[0], defender)
        XCTAssertEqual(graph.location(units[1].travel).point.x - center.x, 1.75 * scale - 0.1, accuracy: 1e-8)
    }

    func testAttackClockStartsAtActualContactOrReachableCity() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let enabled = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        let originalSea = Naval.sea, originalBridge = Armies.bridge, homes = Armies.homeCells, borders = CombatReader.borders
        defer {
            Session.uninstall()
            Naval.sea = originalSea
            Naval.clearCaches()
            Armies.bridge = originalBridge
            Armies.homeCells = homes
            CombatReader.borders = borders
            UnitKinds.enabled = enabled
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run
        var g = try XCTUnwrap(Armies.bridge?.graph)
        let cities = Set(r.world.cities.asArray.map { $0.provinceId.asString })
        let i = try XCTUnwrap(r.world.provinces.asArray.firstIndex { cities.contains($0.id.asString) })
        let p = r.world.provinces[i], cell = try XCTUnwrap(g.targetCell(province: i)), city = g.targets[i]
        let guardArmy = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString == p.controller.asString })
        let invader = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString != p.controller.asString })
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        let x = Float(city.x + 4), y = Float(city.y)
        let tri: [Float] = [x-1,y-2, x+1,y-2, x,y+2]
        let water = LakeBarrier(map, rivers: tri + tri)
        g.installLakes(water, scale: 1, source: water.encoded)
        let b = ForceBridge(graph: g)
        Armies.bridge = b
        let relation = JS.object()
        relation.a = guardArmy.nationId.clone(); relation.b = invader.nationId.clone(); relation.status = JS("war")
        r.world.statecraft.relations = .array([relation])
        r.world.armies = .array([guardArmy,invader])
        r.navy.fleets = .array()
        r.forceContacts.pairs = .array()
        r.battles.engagements = .array()
        r.scale = JS(1)
        r.forceClock.secondsPerTick = JS(1)
        r.forceClock.deadlines = .object()
        r.frameLoop.ticks = JS(1)
        let start = r.clock.tick.asNumber
        let a = Daily.key("army", invader.id.asString), d = Daily.key("army", guardArmy.id.asString)
        func place(_ army: JS, _ dx: Double) {
            let rec = JS.object()
            rec.version = JS(1); rec.armyId = army.id.clone()
            b.write(.stationed(at: TravelPoint(x: city.x + dx, y: city.y), cell: cell), to: rec)
            r.armyPositions.records[army.id.asString] = rec
            army.status = JS("idle"); army.troops = JS(1000)
            RunWindow.noteTravelRecordMutation()
        }
        func check(_ now: Double, _ expected: Set<String>) {
            let frame = Daily.frame(r)
            Daily.reconcileAttackClock(r, frame.eligible, now: start + now)
            XCTAssertEqual(Set(r.forceClock.deadlines.objectKeys), expected)
        }
        // Entering a hostile province cannot draw even a single empty volley.
        place(guardArmy, -50); place(invader, 50)
        let draws = r.forceClock.draws.asNumber
        XCTAssertTrue(RunWindow.advance(r, ticks: 3).volleys.isEmpty)
        XCTAssertEqual(r.forceClock.draws.asNumber, draws)
        check(4, [])
        let siege = JS.object()
        siege.provinceId = p.id.clone(); siege.controller = guardArmy.nationId.clone()
        siege.attacker = invader.nationId.clone(); siege.resistance = JS(8); siege.maximum = JS(10)
        r.occupation.sieges = .array([siege])
        place(invader, 10) // Close enough by radius, but across the lake.
        XCTAssertTrue(g.crossesLake(city, TravelPoint(x: city.x + 10, y: city.y)))
        check(6, [])
        place(invader, -10)
        check(7, [a])
        XCTAssertEqual(r.forceClock.deadlines[a].optionalNumber, start + 9)
        place(guardArmy, 0)
        check(8, [a,d])
        XCTAssertEqual(r.forceClock.deadlines[a].optionalNumber, start + 9)
        XCTAssertEqual(r.forceClock.deadlines[d].optionalNumber, start + 10)
        place(guardArmy, -50); place(invader, 50)
        check(11, [])
        // A real meeting outside the perimeter still runs both clocks.
        place(guardArmy, 52)
        check(12, [a,d])
        XCTAssertEqual(Daily.frame(r).held, [a,d])
        check(13, [a,d])
        XCTAssertEqual(r.forceClock.deadlines[a].optionalNumber, start + 14)
        XCTAssertEqual(r.forceClock.deadlines[d].optionalNumber, start + 14)
        place(guardArmy, -50)
        check(15, [])
        UnitKinds.enabled = false
        Daily.clearFrameCaches()
        check(16, [a,d])
    }

    func testSiegeRosterUsesTheCityPerimeterAndCurrentAttacker() throws {
        let graph = try encounterGraph(), bridge = ForceBridge(graph: graph)
        let cell = try XCTUnwrap(graph.targetCell(province: 0)), city = graph.targets[0]
        let saved = UnitKinds.enabled, homes = Armies.homeCells
        defer { UnitKinds.enabled = saved; Armies.homeCells = homes }
        UnitKinds.enabled = true
        let r = JS.object(), place = JS.object()
        r.regimes = .object(); r.regimes.enabled = JS(true); r.scale = JS(0.625)
        place.id = JS("p0")
        Armies.homeCells["p0"] = Int(graph.ids[cell])
        let nations = [[1,2],[0],[0]].map {
            GameState.Nation(provinces: 1, cities: 1, population: 8, grain: 6, troops: 1,
                             gold: 1, destiny: 1, enemies: $0, alive: true)
        }
        let siege = GameState.Siege(province: 0, nation: 0, progress: 0.73, attacker: 1)
        let roster = SiegeRoster([siege], owners: [0], nations: nations)
        func read(_ list: SiegeRoster, _ nation: Int, _ dx: Double, _ status: String = "idle") -> String {
            let order = JS.object(), point = TravelPoint(x: city.x + dx * r.scale.asNumber, y: city.y)
            bridge.write(.stationed(at: point, cell: cell), to: order)
            let force = Armies.Located(army: .object(), travel: order, province: place, cell: cell)
            return list.status(status, nation: nation, province: 0, force: force, run: r, bridge: bridge)
        }
        XCTAssertEqual(read(roster, 1, 12), "sieging")
        XCTAssertEqual(read(roster, 1, 52), "idle")
        XCTAssertEqual(read(roster, 0, 0), "idle")
        XCTAssertEqual(read(roster, 2, 0), "idle")
        XCTAssertEqual(read(roster, 1, 0, "fighting"), "fighting")
        XCTAssertEqual(read(roster, 1, 0, "retreating"), "retreating")
        XCTAssertEqual(read(SiegeRoster([siege], owners: [2], nations: nations), 1, 0), "idle")
        XCTAssertEqual(read(SiegeRoster([], owners: [0], nations: nations), 1, 0), "idle")
    }

    func testCityPerimeterAndNavalRangeDoNotStartRemoteMelee() throws {
        let graph = try encounterGraph()
        let bridge = ForceBridge(graph: graph)
        let cell = try XCTUnwrap(graph.targetCell(province: 0))
        let sea = try XCTUnwrap(graph.provinces.firstIndex(where: { $0 < 0 }))
        let city = graph.targets[0]
        let saved = UnitKinds.enabled, homes = Armies.homeCells
        defer { UnitKinds.enabled = saved; Armies.homeCells = homes }
        UnitKinds.enabled = true
        let r = JS.object(), province = JS.object()
        province.id = JS("p0")
        r.regimes = .object(); r.regimes.enabled = JS(true)
        r.world = .object(); r.world.provinces = .array([province])
        r.scale = JS(0.625)
        Armies.homeCells["p0"] = Int(graph.ids[cell])
        var rules = bridge.rules(r)
        rules.hasAnyWar = true
        rules.enemy = { $0 != $1 }
        rules.speed = { _, _ in 10 }
        let scale = r.scale.asNumber
        let point = TravelPoint(x: city.x + 12 * scale, y: city.y)
        let order = JS.object()
        bridge.write(.stationed(at: point, cell: cell), to: order)
        let force = Armies.Located(army: .object(), travel: order, province: province, cell: cell)
        XCTAssertTrue(RunWindow.atCity(r, force, bridge: bridge))
        let motion = ContactMotion(graph: graph)
        let guardUnit = MovingForce(kind: .army, id: "g", nation: 0, withdrawing: false, travel: .stationed(at: city, cell: cell))
        let incoming = MovingForce(kind: .army, id: "i", nation: 1, withdrawing: false, travel: .stationed(at: point, cell: cell))
        var units = [guardUnit, incoming]
        XCTAssertTrue(motion.contacts(units, [], rules).contacts.isEmpty)
        units[1].travel.destination = city
        units[1].travel.status = .moving
        let event = motion.advance(&units, previous: [], seconds: 5, rules: rules, stopAtEvent: true)
        XCTAssertEqual(event.contacts.count, 1)
        XCTAssertEqual(units[0], guardUnit)
        XCTAssertEqual(graph.location(units[1].travel).point.x - city.x, 3.5 * scale, accuracy: 1e-8)
        XCTAssertEqual(event.elapsed, (12 - 3.5) * scale / 10, accuracy: 1e-8)

        // Missing water region IDs must not put a vessel in province zero.
        let flagship = MovingForce(kind: .fleet, id: "f", nation: 0, withdrawing: false, travel: .stationed(at: city, cell: sea))
        let cruiser = MovingForce(kind: .fleet, id: "c", nation: 1, withdrawing: false, travel: .stationed(at: point, cell: sea))
        XCTAssertEqual(motion.contacts([flagship, cruiser], [], rules).contacts.count, 1)
        XCTAssertTrue(motion.contacts([guardUnit, cruiser], [], rules).contacts.isEmpty)
    }

    func testFastArrivalAndShortLegStopAtTheFirstContactInEitherOrder() throws {
        let graph = try encounterGraph()
        let cell = try XCTUnwrap(graph.targetCell(province: 0))
        let center = graph.centers[cell]
        let motion = ContactMotion(graph: graph)
        func point(_ x: Double) -> TravelPoint { .init(x: center.x + x, y: center.y) }
        func force(_ id: String, _ n: Int, _ x: Double, _ dest: Double? = nil) -> MovingForce {
            var t = ArmyTravel.stationed(at: point(x), cell: cell)
            if let dest { t.destination = point(dest); t.status = .moving }
            return MovingForce(kind: .army, id: id, nation: n, withdrawing: false, travel: t)
        }
        var rules = ContactMotion.Rules(enemy: { $0 != $1 && $0 < 2 && $1 < 2 },
                                       canEnter: { _, _ in true }, speed: { _, _ in 1_000_000 },
                                       seaRegion: { $0 }, provinceID: { String($0) })
        rules.physicalContact = true
        rules.reach = 10
        var fast = [force("a", 0, -30, 30), force("b", 1, 0)]
        let hit = motion.advance(&fast, previous: [], seconds: 6, rules: rules, stopAtEvent: true)
        XCTAssertEqual(hit.contacts.count, 1)
        XCTAssertEqual(hit.elapsed, 0.00002, accuracy: 1e-12)
        XCTAssertEqual(graph.location(fast[0].travel).point.x, center.x - 10, accuracy: 1e-8)

        rules.speed = { f, _ in f.nation == 0 ? 10 : 100 }
        for count in [2, 11, 12, 179, 180] {
            var units = [force("a", 0, -20, 30), force("b", 1, 0, 0.2)]
            units += (2..<count).map { force("idle-\($0)", 2, 100 + Double($0)) }
            let start = units
            let event = motion.advance(&units, previous: [], seconds: 6, rules: rules, stopAtEvent: true)
            XCTAssertEqual(event.contacts.count, 1)
            XCTAssertEqual(event.elapsed, 1.02, accuracy: 1e-9)
            XCTAssertEqual(graph.location(units[0].travel).point.x, center.x - 9.8, accuracy: 1e-8)
            XCTAssertEqual(units[1].travel.status, .arrived)
            var split = Array(start.reversed())
            let before = motion.advance(&split, previous: [], seconds: 0.3, rules: rules, stopAtEvent: true)
            XCTAssertTrue(before.contacts.isEmpty)
            let after = motion.advance(&split, previous: [], seconds: 5.7, rules: rules, stopAtEvent: true)
            XCTAssertEqual(before.elapsed + after.elapsed, event.elapsed, accuracy: 1e-9)
            XCTAssertEqual(ContactMotion.identity(after.contacts), ContactMotion.identity(event.contacts))
        }
    }

    func testLateReinforcementJoinsTheSameGateFromItsOwnBank() throws {
        let g = try encounterGraph(), motion = ContactMotion(graph: g)
        var found: (Int, Int, TravelPoint)?
        for a in g.centers.indices where !g.isSea(a) {
            for k in g.linkStart[a]..<g.linkStart[a + 1] {
                let b = g.linkTo[k]
                if !g.isSea(b), g.provinces[a] != g.provinces[b],
                   let back = g.link(from: b, to: a), g.gates[k] == g.gates[back] {
                    found = (a, b, g.gates[k])
                    break
                }
            }
            if found != nil { break }
        }
        let (a, b, gate) = try XCTUnwrap(found)
        var rules = ContactMotion.Rules(enemy: { $0 != $1 && $0 != 2 && $1 != 2 },
                                        canEnter: { _, _ in true }, speed: { _, _ in 1 },
                                        seaRegion: { $0 }, provinceID: { String($0) })
        rules.physicalContact = true
        rules.landReach = 0.25
        func march(_ id: String, _ nation: Int, from cell: Int, distance: Double) -> MovingForce {
            let start = TravelPoint(x: gate.x + (cell == a ? -distance : distance), y: gate.y)
            let t = ArmyTravel(origin: start, nodes: [cell, cell == a ? b : a])
            return MovingForce(kind: .army, id: id, nation: nation, withdrawing: false, travel: t)
        }
        var lead = [march("left", 0, from: a, distance: 1), march("right", 1, from: b, distance: 1)]
        let first = motion.advance(&lead, previous: [], seconds: 4, rules: rules, stopAtEvent: true)
        let gatePair = try XCTUnwrap(first.contacts.first)
        XCTAssertTrue(gatePair.area.hasPrefix("gate/"))
        XCTAssertEqual(first.elapsed, 1, accuracy: 1e-9)
        for side in 0...1 {
            let bank = side == 0 ? a : b
            let extra = march("relief", side, from: bank, distance: 3)
            var group = side == 0 ? lead + [extra] : [extra] + lead.reversed()
            let hit = motion.advance(&group, previous: first.contacts, seconds: 5, rules: rules, stopAtEvent: true)
            XCTAssertEqual(hit.elapsed, 3, accuracy: 1e-9)
            XCTAssertEqual(hit.contacts.count, 2)
            XCTAssertTrue(hit.contacts.allSatisfy { $0.area == gatePair.area })
            let latest = try XCTUnwrap(group.first { $0.key == extra.key })
            XCTAssertEqual(g.location(latest.travel).cell, bank)
            XCTAssertEqual(g.location(latest.travel).point, gate)
            XCTAssertFalse(latest.travel.crossed)
            let again = motion.advance(&group, previous: hit.contacts, seconds: 1, rules: rules, stopAtEvent: true)
            XCTAssertEqual(again.contacts, hit.contacts)
            XCTAssertEqual(again.elapsed, 1)
        }
        for neutral in [true, false] {
            var passer = march("passer", neutral ? 2 : 0, from: a, distance: 3)
            passer.withdrawing = !neutral
            var group = lead + [passer]
            let pass = motion.advance(&group, previous: first.contacts, seconds: 3, rules: rules, stopAtEvent: true)
            XCTAssertEqual(pass.contacts, first.contacts)
            XCTAssertEqual(g.location(group[2].travel).cell, b)
        }
    }

    func testOpposingGarrisonMeetsArrivingColumnAtTheBorderTime() throws {
        let graph = try encounterGraph()
        var crossing: (Int, Int, TravelPoint)?
        for a in graph.centers.indices where !graph.isSea(a) {
            for k in graph.linkStart[a]..<graph.linkStart[a + 1] {
                let b = graph.linkTo[k]
                if !graph.isSea(b), graph.provinces[a] != graph.provinces[b], graph.gates[k] != graph.centers[a] {
                    crossing = (a, b, graph.gates[k])
                    break
                }
            }
            if crossing != nil { break }
        }
        let (a, b, gate) = try XCTUnwrap(crossing)
        let trip = ArmyTravel(origin: graph.centers[a], nodes: [a, b])
        let segment = try XCTUnwrap(graph.segment(trip))
        let defender = MovingForce(kind: .army, id: "g", nation: 0, withdrawing: false, travel: .stationed(at: gate, cell: b))
        var units = [defender, MovingForce(kind: .army, id: "x", nation: 1, withdrawing: false, travel: trip)]
        var rules = ContactMotion.Rules(enemy: { $0 != $1 }, canEnter: { _, _ in true }, speed: { _, _ in 1_000 },
                                        seaRegion: { $0 }, provinceID: { String($0) })
        rules.physicalContact = true
        rules.reach = 1
        let event = ContactMotion(graph: graph).advance(&units, previous: [], seconds: 60, rules: rules, stopAtEvent: true)
        XCTAssertEqual(event.contacts.count, 1)
        XCTAssertEqual(event.elapsed, segment.toGate / 1_000, accuracy: 1e-10)
        XCTAssertEqual(graph.location(units[1].travel).point, gate)
        XCTAssertEqual(units[0], defender)
    }

    func testColumnsAtTheEdgeOfEngagementStillMeetInOneCall() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        let graph = try TravelGraph(data: Data(contentsOf: resources.appendingPathComponent("travel.bin")))
        let cell = try XCTUnwrap(graph.targetCell(province: 0))
        var rules = ContactMotion.Rules(enemy: { $0 != $1 }, canEnter: { _, _ in true }, speed: { _, _ in 10 }, seaRegion: { $0 }, provinceID: { String($0) })
        rules.physicalContact = true
        rules.reach = 10
        for gap in [1e-13, 1e-11, 1e-9, 1e-6] {
            let a = graph.centers[cell], b = TravelPoint(x: a.x + 10 + gap, y: a.y)
            var forces = [MovingForce(kind: .army, id: "a", nation: 0, withdrawing: false, travel: .stationed(at: a, cell: cell)),
                          MovingForce(kind: .army, id: "b", nation: 1, withdrawing: false, travel: .stationed(at: b, cell: cell))]
            forces[0].travel.destination = b; forces[0].travel.status = .moving
            forces[1].travel.destination = a; forces[1].travel.status = .moving
            let result = ContactMotion(graph: graph).advance(&forces, previous: [], seconds: 2, rules: rules, stopAtEvent: false)
            XCTAssertEqual(result.contacts.count, 1, "gap \(gap)")
            XCTAssertEqual(result.unused, 0, "gap \(gap): the call used all its time")
        }
    }
    func testSweptMeetingAndNearMiss() {
        let a = TravelPoint(x: 0, y: 0), b = TravelPoint(x: 20, y: 0)
        let right = TravelPoint(x: 10, y: 0), left = TravelPoint(x: -10, y: 0)
        XCTAssertEqual(EncounterGeometry.meetingTime(a, right, b, left, limit: 2), 1)
        XCTAssertNil(EncounterGeometry.meetingTime(a, right, .init(x: 20, y: 1), left, limit: 2))
        XCTAssertNil(EncounterGeometry.meetingTime(a, right, b, right, limit: 2))
    }
    func testEngagementReachMeetsBeforeTheyCoincide() {
        let a = TravelPoint(x: 0, y: 0), b = TravelPoint(x: 100, y: 0)
        let right = TravelPoint(x: 10, y: 0), left = TravelPoint(x: -10, y: 0)
        // Closing at 20 a second from 100 apart, they engage at 10 apart: after 4.5 seconds.
        XCTAssertEqual(EncounterGeometry.meetingTime(a, right, b, left, limit: 10, reach: 10)!, 4.5, accuracy: 1e-9)
        // Passing 8 apart is within a reach of 10, but not of 5.
        XCTAssertNotNil(EncounterGeometry.meetingTime(a, right, .init(x: 100, y: 8), left, limit: 10, reach: 10))
        XCTAssertNil(EncounterGeometry.meetingTime(a, right, .init(x: 100, y: 8), left, limit: 10, reach: 5))
        XCTAssertTrue(EncounterGeometry.touching(a, .init(x: 6, y: 8), reach: 10))
        XCTAssertFalse(EncounterGeometry.touching(a, .init(x: 6, y: 8), reach: 9.9))
    }
    func testSameProvinceDoesNotStartRemoteBattleOrPreserveOldContact() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        let graph = try TravelGraph(data: Data(contentsOf: resources.appendingPathComponent("travel.bin")))
        let cell = try XCTUnwrap(graph.targetCell(province: 0))
        let a = graph.centers[cell], b = TravelPoint(x: a.x + 10, y: a.y)
        var forces = [MovingForce(kind: .army, id: "a", nation: 0, withdrawing: false, travel: .stationed(at: a, cell: cell)),
                      MovingForce(kind: .army, id: "b", nation: 1, withdrawing: false, travel: .stationed(at: b, cell: cell))]
        var rules = ContactMotion.Rules(enemy: { $0 != $1 }, canEnter: { _, _ in true }, speed: { _, _ in 10 }, seaRegion: { $0 }, provinceID: { String($0) })
        let motion = ContactMotion(graph: graph)
        let legacy = motion.contacts(forces, [], rules)
        XCTAssertEqual(legacy.contacts.count, 1)
        rules.physicalContact = true
        XCTAssertTrue(motion.contacts(forces, legacy.contacts, rules).contacts.isEmpty)
        // Two exact-point journeys within one cell meet halfway during a large step.
        forces[0].travel.destination = b; forces[0].travel.status = .moving
        forces[1].travel.destination = a; forces[1].travel.status = .moving
        let result = motion.advance(&forces, previous: [], seconds: 2, rules: rules, stopAtEvent: false)
        XCTAssertEqual(result.contacts.count, 1)
        XCTAssertEqual(result.held.count, 2)
        XCTAssertEqual(graph.location(forces[0].travel).point.x, a.x + 5, accuracy: 0.00001)
        XCTAssertEqual(graph.location(forces[1].travel).point.x, a.x + 5, accuracy: 0.00001)
    }

    func testMovingReinforcementsMeetHeldTargetWithoutMovingTheOriginalPair() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        let graph = try TravelGraph(data: Data(contentsOf: resources.appendingPathComponent("travel.bin")))
        let cell = try XCTUnwrap(graph.targetCell(province: 0))
        let center = graph.centers[cell]
        let motion = ContactMotion(graph: graph)
        func force(_ id: String, _ nation: Int, _ x: Double, _ y: Double) -> MovingForce {
            let point = TravelPoint(x: center.x + x, y: center.y + y)
            return MovingForce(kind: .army, id: id, nation: nation, withdrawing: false, travel: .stationed(at: point, cell: cell))
        }
        // Only nation 0 is hostile to the rest. The held target still has a
        // pending movement order, but its actual velocity must stay zero.
        var rules = ContactMotion.Rules(enemy: { ($0 == 0) != ($1 == 0) }, canEnter: { _, _ in true },
                                        speed: { _, _ in 10 }, seaRegion: { $0 }, provinceID: { String($0) })
        rules.physicalContact = true
        rules.reach = 10
        for total in [3, 11, 12, 179, 180] {
            for incoming in ["0", "z"] {
                var forces = [force("a", 0, 0, 0), force("b", 1, 0, 4), force(incoming, 2, -30, 0)]
                forces[0].travel.destination = TravelPoint(x: center.x, y: center.y + 40)
                forces[0].travel.status = .moving
                forces[2].travel.destination = TravelPoint(x: center.x + 30, y: center.y)
                forces[2].travel.status = .moving
                if total > 3 {
                    // Add a simultaneous arrival from the opposite direction.
                    forces.append(force("d", 3, 30, 0))
                    forces[3].travel.destination = TravelPoint(x: center.x - 30, y: center.y)
                    forces[3].travel.status = .moving
                    for i in 4..<total { forces.append(force("p\(i)", 4, 100 + Double(i), 40)) }
                }
                let before = forces
                let first = motion.contacts(forces, [], rules)
                XCTAssertEqual(first.contacts.count, 1)
                let step = motion.advance(&forces, previous: first.contacts, seconds: 6, rules: rules, stopAtEvent: true)
                XCTAssertEqual(step.elapsed, 2, accuracy: 1e-8)
                XCTAssertEqual(step.unused, 4, accuracy: 1e-8)
                XCTAssertEqual(forces[0], before[0])
                XCTAssertEqual(forces[1], before[1])
                XCTAssertTrue(step.contacts.contains(first.contacts[0]))
                XCTAssertEqual(step.contacts.count, total == 3 ? 2 : 3)
                XCTAssertTrue(step.contacts.allSatisfy { $0.a == forces[0].key || $0.b == forces[0].key })
                XCTAssertEqual(step.held, Set(forces.prefix(4).map(\.key)))
                XCTAssertEqual(graph.location(forces[2].travel).point.x, center.x - 10, accuracy: 1e-8)
                if total > 3 {
                    XCTAssertEqual(graph.location(forces[3].travel).point.x, center.x + 10, accuracy: 1e-8)
                }
                // Consuming the remainder must not emit a second first-contact event.
                let paused = forces
                let tail = motion.advance(&forces, previous: step.contacts, seconds: step.unused, rules: rules, stopAtEvent: true)
                XCTAssertEqual(tail.contacts, step.contacts)
                XCTAssertEqual(tail.unused, 0)
                XCTAssertEqual(tail.elapsed, step.unused)
                XCTAssertEqual(paused, forces)
            }
        }
    }

    func testLakeSeparatesArmiesUntilTheirPositionsActuallyConnectOnDryLand() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        var graph = try TravelGraph(data: Data(contentsOf: resources.appendingPathComponent("travel.bin")))
        let dry = ContactMotion(graph: graph)
        let cell = try XCTUnwrap(graph.targetCell(province: 0))
        var map = try WorldMap.load(directory: resources)
        map.elevation = [Int16](repeating: 40, count: map.cellCount)
        let t1: [Float] = [99, 80, 101, 80, 101, 120], t2: [Float] = [99, 80, 99, 120, 101, 120]
        let water = LakeBarrier(map, rivers: t1 + t1 + t2 + t2)
        graph.installLakes(water, scale: 1, source: water.encoded)
        let motion = ContactMotion(graph: graph)
        func pos(_ x: Double, _ y: Double) -> TravelPoint { TravelPoint(x: 100 + x, y: 100 + y) }
        func force(_ id: String, _ nation: Int, _ x: Double, _ y: Double) -> MovingForce {
            MovingForce(kind: .army, id: id, nation: nation, withdrawing: false, travel: .stationed(at: pos(x, y), cell: cell))
        }
        var rules = ContactMotion.Rules(enemy: { a, b in a != 3 && b != 3 && ((a == 0) != (b == 0)) },
                                        canEnter: { _, _ in true }, speed: { _, _ in 10 }, seaRegion: { $0 }, provinceID: { String($0) })
        rules.physicalContact = true
        rules.reach = 10
        XCTAssertTrue(graph.crossesLake(pos(-4, 0), pos(4, 0)))
        XCTAssertFalse(graph.crossesLake(pos(-4, 0), pos(-12, 0)))
        for total in [3, 12, 180] {
            let extras = (3..<total).map { force("p\($0)", 3, 60 + Double($0), 60) }
            let still = [force("a", 0, 4, 0), force("b", 1, -4, 0), force("p", 3, 60, 60)] + extras
            let stale = dry.contacts(still, [], rules)
            XCTAssertEqual(stale.contacts.count, 1)
            XCTAssertTrue(motion.contacts(still, [], rules).contacts.isEmpty)
            let restored = motion.contacts(still, stale.contacts, rules)
            XCTAssertTrue(restored.contacts.isEmpty)
            XCTAssertTrue(restored.held.isEmpty)
            // Same distance and velocity on either bank. At y = 21 the
            // line to the incoming column clears the corner at y = 19.4.
            for (x, y, start, stop, count) in [(4.0, 0.0, -30.0, 30.0, 1), (-12, 0, -30, -6, 2),
                                              (4, 21, -30, 19.4, 2), (4, 21, 16, 19.4, 2)] {
                var forces = [force("a", 0, x, y), force("b", 1, x, y + 4), force("c", 2, -4, start)] + extras
                forces[2].travel.destination = pos(-4, 30)
                forces[2].travel.status = .moving
                let before = forces
                let initial = motion.contacts(forces, [], rules)
                XCTAssertEqual(initial.contacts.count, 1)
                let step = motion.advance(&forces, previous: initial.contacts, seconds: 6, rules: rules, stopAtEvent: true)
                XCTAssertEqual(step.contacts.count, count)
                XCTAssertEqual(step.held.contains(forces[2].key), count == 2)
                XCTAssertEqual(forces[0], before[0])
                XCTAssertEqual(forces[1], before[1])
                XCTAssertTrue(step.contacts.allSatisfy { !graph.crossesLake($0.pointA, $0.pointB) })
                let point = graph.location(forces[2].travel).point
                XCTAssertEqual(point.x, 96, accuracy: 1e-7)
                XCTAssertEqual(point.y, 100 + stop, accuracy: 0.0005)
                XCTAssertEqual(step.elapsed, (stop - start) / 10, accuracy: 0.00005)
            }
        }

        // Equal velocity, range 8 throughout. At y = 76...76.25 the entire
        // line is dry for 0.025 seconds, between successive quarter probes.
        func rect(_ y0: Float, _ y1: Float) -> [Float] {
            let a: [Float] = [99, y0, 101, y0, 101, y1]
            let b: [Float] = [99, y0, 99, y1, 101, y1]
            return a + a + b + b
        }
        let banks = LakeBarrier(map, rivers: rect(69, 76) + rect(76.25, 131))
        graph.installLakes(banks, scale: 1, source: banks.encoded)
        let gapMotion = ContactMotion(graph: graph)
        var pair = [force("east", 0, 4, -30), force("west", 1, -4, -30)]
        for (i, x) in [4.0, -4.0].enumerated() {
            pair[i].travel.destination = pos(x, 30)
            pair[i].travel.status = .moving
            XCTAssertFalse(graph.crossesLake(pos(x, -30), pos(x, 30)))
        }
        for y in [-30.0, -15, 0, 15, 30] {
            XCTAssertTrue(graph.crossesLake(pos(-4, y), pos(4, y)))
        }
        XCTAssertFalse(graph.crossesLake(pos(-4, -23.875), pos(4, -23.875)))
        XCTAssertTrue(gapMotion.contacts(pair, [], rules).contacts.isEmpty)
        let hit = gapMotion.advance(&pair, previous: [], seconds: 6, rules: rules, stopAtEvent: true)
        XCTAssertEqual(hit.contacts.count, 1)
        XCTAssertEqual(hit.held, Set(pair.map(\.key)))
        XCTAssertEqual(hit.elapsed, 0.6, accuracy: 1e-5)
        XCTAssertEqual(hit.unused, 5.4, accuracy: 1e-5)
        for (i, x) in [4.0, -4.0].enumerated() {
            let p = graph.location(pair[i].travel).point
            XCTAssertEqual(p.x, 100 + x, accuracy: 1e-7)
            XCTAssertEqual(p.y, 76, accuracy: 1e-4)
        }

        // Different headings rotate the sight line. At x=99 the lower
        // endpoint of its overlap clears y=86 when 14t²+244t-122=0.
        let rotating = LakeBarrier(map, rivers: rect(60, 86) + rect(92, 125))
        let left = TravelPoint(x: 96, y: 70), right = TravelPoint(x: 104, y: 72)
        let leftEnd = TravelPoint(x: 98, y: 100), rightEnd = TravelPoint(x: 107, y: 110)
        let expected = (Double(66368).squareRoot() - 244) / 28
        for reverse in [false, true] {
            let a = reverse ? right : left, b = reverse ? left : right
            let c = reverse ? rightEnd : leftEnd, d = reverse ? leftEnd : rightEnd
            let opening = try XCTUnwrap(rotating.firstClearFraction(from: a, b, to: c, d))
            XCTAssertEqual(opening, expected, accuracy: 1e-9)
            let narrow = LakeBarrier(map, rivers: rect(60, 86) + rect(86.25, 125))
            XCTAssertNil(narrow.firstClearFraction(from: a, b, to: c, d))
        }
    }
}
