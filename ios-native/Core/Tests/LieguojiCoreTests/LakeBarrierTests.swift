import Foundation
import XCTest
@testable import LieguojiCore

final class LakeBarrierTests: XCTestCase {
    private func point(_ x: Double, _ y: Double) -> TravelPoint { TravelPoint(x: x, y: y) }

    private static let dry: WorldMap = {
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        map.rivers = []
        return map
    }()

    private func triangle(_ coords: [Float]) -> [Float] { coords + coords }

    private func rect(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> [Float] {
        // Deliberately reverse one triangle. Shared edges must remain wet.
        triangle([x,y, x+w,y, x+w,y+h]) + triangle([x,y, x,y+h, x+w,y+h])
    }

    func testBankTurnSurvivesTheRoutePreviewAndCrossedGateIsNotReplayed() throws {
        let resource = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World/travel.bin")
        var g = try TravelGraph(data: Data(contentsOf: resource))
        for a in g.centers.indices where !g.isSea(a) {
            for k in g.linkStart[a]..<g.linkStart[a+1] where !g.isSea(g.linkTo[k]) {
                let gate = g.gates[k]
                guard gate.x > 5, gate.x < 1590, gate.y > 5, gate.y < 890 else { continue }
                let start = point(gate.x - 4, gate.y), end = point(gate.x, gate.y + 4)
                let lake = LakeBarrier(Self.dry, rivers: rect(Float(gate.x)-3, Float(gate.y)+1, 2, 2))
                XCTAssertTrue(lake.blocks(start, end))
                XCTAssertFalse(lake.blocks(start, gate))
                XCTAssertFalse(lake.blocks(gate, end))
                g.installLakes(lake, scale: 1, source: "test-turn")
                var trip = ArmyTravel(origin: start, nodes: [a, g.linkTo[k]])
                trip.destination = end
                var cache = RouteGeometryCache()
                let before = cache.contract(.army("bank"), travel: trip, centers: g.centers, safeScale: 1,
                                            unitsPerDay: 1, smooth: true, land: g)
                XCTAssertEqual(before.points, [Float(gate.x), Float(gate.y), Float(end.x), Float(end.y)])
                trip.offset = 5
                trip.crossed = true
                let after = cache.contract(.army("bank"), travel: trip, centers: g.centers, safeScale: 1,
                                           unitsPerDay: 1, smooth: true, land: g)
                XCTAssertNotEqual(before.hash, after.hash)
                XCTAssertEqual(after.points, [Float(end.x), Float(end.y)])
                return
            }
        }
        XCTFail("Expected a dry inland link")
    }

    func testSolidLakeOnlyAndClosedPlacement() {
        let ribbon: [Float] = [1,1, 2,1, 2,2, 2,2, 1,2, 1,1]
        let ignored = ribbon + [Float](repeating: -99_999, count: 12) + triangle([3,3, 4,4, 5,5])
        let dry = LakeBarrier(Self.dry, rivers: ignored)
        XCTAssertTrue(dry.isEmpty)
        XCTAssertNil(dry.encoded)
        let barrier = LakeBarrier(Self.dry, rivers: ignored + rect(10,10,10,10))
        XCTAssertFalse(barrier.contains(point(1.5,1.5)))
        XCTAssertFalse(barrier.contains(point(4,4)))
        XCTAssertTrue(barrier.contains(point(15,15)))
        XCTAssertTrue(barrier.contains(point(20,20)))
        XCTAssertFalse(barrier.blocks(point(0,10),point(25,10)))  // follows bank
        XCTAssertFalse(barrier.blocks(point(10,10),point(10,10)))
        XCTAssertFalse(barrier.blocks(point(0,20),point(20,0)))   // tangent to one corner
        XCTAssertFalse(barrier.blocks(point(0,15),point(10,15)))  // endpoint only
        XCTAssertTrue(barrier.blocks(point(0,15),point(11,15)))
        XCTAssertTrue(barrier.blocks(point(11,15),point(0,15)))
        XCTAssertTrue(barrier.blocks(point(5,5),point(25,25)))    // internal diagonal
        XCTAssertTrue(barrier.blocks(point(19,14),point(12,15)))  // wholly inside
    }

    func testSplitSeamAndIslandAndNarrowNeck() {
        let lower = rect(10,10,10,10)
        let upper = rect(10,20,5,5) + rect(15,20,5,5)
        let seam = LakeBarrier(Self.dry, rivers: lower + upper)
        XCTAssertTrue(seam.blocks(point(8,20),point(22,20)))
        XCTAssertTrue(seam.blocks(point(18,20),point(12,20)))
        XCTAssertFalse(seam.blocks(point(8,25),point(22,25)))
        let frame = rect(0,0,10,2) + rect(0,8,10,2) + rect(0,2,2,6) + rect(8,2,2,6)
        let neck = rect(20,0,10,4.999) + rect(20,5.001,10,5)
        let barrier = LakeBarrier(Self.dry, rivers: frame + neck)
        XCTAssertFalse(barrier.contains(point(5,5)))
        XCTAssertFalse(barrier.blocks(point(3,5),point(7,5)))
        XCTAssertTrue(barrier.blocks(point(3,5),point(11,5)))
        XCTAssertFalse(barrier.blocks(point(19,5),point(31,5)))
        XCTAssertTrue(barrier.blocks(point(19,5.01),point(31,5.01)))
    }

    func testEnclosedCellVersusOpenSea() throws {
        var map = Self.dry
        let cell = try XCTUnwrap(map.elevation.indices.first {
            let x = map.sites[2*$0], y = map.sites[2*$0+1]
            return x > 300 && x < 600 && y > 300 && y < 600
        })
        map.elevation[cell] = 0
        let center = point(Double(map.sites[2*cell]), Double(map.sites[2*cell+1]))
        let water = LakeBarrier(map)
        XCTAssertTrue(water.contains(center))
        XCTAssertTrue(water.blocks(point(0,center.y),point(1600,center.y)))
        map.elevation = [Int16](repeating: 0, count: map.cellCount)
        XCTAssertTrue(LakeBarrier(map).isEmpty)
    }

    func testServerRoundTripAndRejectCorruptGeometry() throws {
        let mesh = (0..<12).flatMap { rect(Float($0 * 10),10,5,10) }
        let original = LakeBarrier(Self.dry, rivers: mesh)
        let encoded = try XCTUnwrap(original.encoded)
        let restored = try LakeBarrier(encoded: encoded)
        XCTAssertEqual(restored.encoded, encoded)
        for x in 0...125 {
            let p = point(Double(x),15)
            XCTAssertEqual(original.contains(p), restored.contains(p))
            XCTAssertEqual(original.blocks(p,point(p.x+3,15)), restored.blocks(p,point(p.x+3,15)))
        }
        let bytes = try XCTUnwrap(Data(base64Encoded: encoded))
        XCTAssertThrowsError(try LakeBarrier(encoded: "not base64"))
        XCTAssertThrowsError(try LakeBarrier(encoded: bytes.dropLast().base64EncodedString()))
        for bad in [Float.infinity, Float.nan, -1, 10_000] {
            var invalid = bytes
            withUnsafeBytes(of: bad.bitPattern.littleEndian) { invalid.replaceSubrange(12..<16, with: $0) }
            XCTAssertThrowsError(try LakeBarrier(encoded: invalid.base64EncodedString()))
        }
        var degenerate = bytes
        degenerate.replaceSubrange(12..<36, with: [UInt8](repeating: 0, count: 24))
        XCTAssertThrowsError(try LakeBarrier(encoded: degenerate.base64EncodedString()))
    }
}
