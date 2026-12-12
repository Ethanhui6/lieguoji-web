import XCTest
@testable import LieguojiCore

final class RouteGeometryTests: XCTestCase {
    func testNearestFourRespectEachOriginalTieRule() {
        for n in [0, 1, 2, 3, 4, 5, 9, 33, 128, 257, 1024] {
            for seed in 0..<31 {
                let owned = Array((0..<n).reversed())
                func distance(_ p: Int) -> Double {
                    jsHypot(Double((p * 271 + seed) % 37) - 18, Double((p * 17 + seed) % 23) - 11)
                }
                for stable in [false, true] {
                    let expected = owned.enumerated().sorted { a, b in
                        let x = distance(a.element), y = distance(b.element)
                        if x != y { return x < y }
                        return stable ? a.offset < b.offset : a.element < b.element
                    }.prefix(4).map(\.element)
                    var calls = 0
                    let actual = ArmyOrders.nearestHomes(owned, preserveOrder: stable) { p in
                        calls += 1
                        return distance(p)
                    }
                    XCTAssertEqual(actual, expected)
                    XCTAssertEqual(calls, n)
                }
            }
        }
    }

    func testSameEndpointsRerouteSpeedAndLeg() {
        var cache = RouteGeometryCache()
        let centers = (0..<9).map { TravelPoint(x: Double($0), y: Double($0 * $0)) }
        var trip = ArmyTravel(origin: centers[0], nodes: [0, 1, 2, 3, 4])
        func read(_ v: Float, _ scale: Double = 1, _ smooth: Bool = false) -> (hash: UInt32, speed: Float, points: [Float]) {
            cache.contract(.army("1"), travel: trip, centers: centers, safeScale: scale, unitsPerDay: v, smooth: smooth)
        }
        let a = read(2.001)
        trip.offset = 0.1
        let b = read(2.002)
        XCTAssertEqual(a.hash, b.hash)
        XCTAssertEqual(a.points, b.points)
        XCTAssertEqual(b.speed, 2.002)
        trip.nodes[1] = 6
        let c = read(2.002)
        XCTAssertNotEqual(a.hash, c.hash)
        XCTAssertEqual(Array(c.points.prefix(2)), [6, 36])
        trip.leg = 1
        let d = read(2.002)
        XCTAssertEqual(c.hash, d.hash)
        XCTAssertEqual(Array(d.points.prefix(2)), [2, 4])
        trip.destination = TravelPoint(x: 4.01, y: 16.02)
        let e = read(2.002)
        XCTAssertNotEqual(e.hash, d.hash)
        XCTAssertEqual(Array(e.points.suffix(2)), [4.01, 16.02])
        let scaled = read(2.002, 2)
        XCTAssertNotEqual(scaled.hash, e.hash)
        XCTAssertEqual(Array(scaled.points.prefix(2)), [1, 2])
        let smooth = read(888, 2, true)
        XCTAssertNotEqual(smooth.hash, scaled.hash)
        XCTAssertEqual(smooth.speed, 400)
        XCTAssertGreaterThan(smooth.points.count, scaled.points.count)
        let fleet = cache.contract(.fleet("1"), travel: trip, centers: centers, safeScale: 1, unitsPerDay: 10, smooth: false)
        XCTAssertEqual(fleet.hash, e.hash)
        XCTAssertEqual(cache.count, 2)
        trip.nodes = []
        XCTAssertEqual(read(1).hash, 0)
    }

    func testContractMemoryBound() {
        var cache = RouteGeometryCache()
        let start = TravelPoint(x: 0, y: 1)
        var trip = ArmyTravel(origin: start, nodes: [0, 0])
        for i in 0...2100 {
            _ = cache.contract(.army(String(i)), travel: trip, centers: [start], safeScale: 1, unitsPerDay: 1, smooth: false)
            XCTAssertLessThanOrEqual(cache.count, 2048)
        }
        trip.nodes = Array(repeating: 0, count: 4096)
        let n = cache.count
        let result = cache.contract(.fleet("long"), travel: trip, centers: [start], safeScale: 1, unitsPerDay: 1, smooth: true)
        XCTAssertFalse(result.points.isEmpty)
        XCTAssertEqual(cache.count, n)
    }
}
