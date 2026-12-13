import XCTest
@testable import LieguojiCore

final class EncounterTests: XCTestCase {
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
