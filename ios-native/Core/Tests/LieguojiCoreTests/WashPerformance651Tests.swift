import Foundation
import XCTest
@testable import LieguojiCore

final class WashPerformance651Tests: XCTestCase {
    /// 小规模、分桶阈值两侧、200 支混合阵营。含负坐标、边界兵力和恰好一个半径的相邻军。
    func testNearbyStrengthKeepsInputOrderAndStrictBoundary() {
        for count in [0, 1, 16, 31, 32, 200] {
            var inputs = [WashInput]()
            for i in 0..<count {
                let x = Float((i * 7) % 13 - 6) * 0.25
                let y = Float((i * 3) % 11 - 5) * 0.25
                let at = SIMD2<Float>(x, y)
                let strength = i % 5 == 0 ? Float(4000) : Float(i + 1) / 53
                inputs.append(.init(province: i % 3, attacker: i % 2, kind: .march,
                                    day: 1, armies: [at, at], troops: strength))
            }
            for r: Float in [0.25, 0.5, 1, 1.1, 3.25] {
                var expected = inputs.map(\.troops)
                for i in inputs.indices {
                    for j in inputs.indices where i != j && inputs[i].attacker == inputs[j].attacker {
                        let delta = inputs[i].armies[1] - inputs[j].armies[1]
                        if delta.x * delta.x + delta.y * delta.y < r * r { expected[i] += inputs[j].troops }
                    }
                }
                XCTAssertEqual(InkCells.marchStrengths(inputs, radius: r).map(\.bitPattern), expected.map(\.bitPattern))
            }
        }
    }

    /// 海岸外找不到邻格时可向外再找两圈。等距点按原有的圈、行、列、格号先后选取。
    func testLandSearchKeepsRingLimitsAndTieOrder() {
        let t = ConquestWashTests.grid(24, 12) { x, y in
            if (6...16).contains(x) && y < 9 { return -1 }
            return x < 12 ? 0 : 1
        }
        let ink = InkCells(topology: t)
        let size = max(0.05, t.scale * 0.4)
        let origin = t.site[0]
        func bucket(_ p: SIMD2<Float>) -> SIMD2<Int> {
            SIMD2(Int((p.x - origin.x) / size), Int((p.y - origin.y) / size))
        }
        var cells = [SIMD2<Int>: [Int]]()
        for i in t.site.indices where t.land[i] { cells[bucket(t.site[i]), default: []].append(i) }
        func legacy(_ p: SIMD2<Float>) -> Int? {
            let center = bucket(p)
            var picked: Int?, best = Float.infinity
            for ring in 0...3 {
                for dy in -ring...ring {
                    for dx in -ring...ring where max(abs(dx), abs(dy)) == ring {
                        for c in cells[SIMD2(center.x + dx, center.y + dy)] ?? [] {
                            let delta = t.site[c] - p
                            let d = delta.x * delta.x + delta.y * delta.y
                            if d < best { best = d; picked = c }
                        }
                    }
                }
                if ring >= 1 && picked != nil { break }
            }
            return picked
        }
        for y in -6...32 {
            for x in -12...65 {
                let point = SIMD2<Float>(Float(x) / 2, Float(y) / 2)
                XCTAssertEqual(ink.cell(at: point), legacy(point), "x=\(point.x), y=\(point.y)")
            }
        }
        XCTAssertNil(ink.cell(at: .init(.nan, 1)))
        XCTAssertNil(ink.cell(at: .init(1, .infinity)))
        XCTAssertNil(ink.cell(at: .init(.greatestFiniteMagnitude, 1)))
    }

    func testSparseAndDenseSweepsKeepSortedDistinctCellsAndArrivalTimes() {
        let t = ConquestWashTests.grid(20, 20) { x, y in Int32((x + y * 20) % 40) }
        let sweep = FlipSweep(topology: t)
        let seed = SIMD2<Float>(2, 3)
        let sparse = sweep.start([([2], [seed])], recolour: true, now: 0)
        XCTAssertEqual(sparse, [2])
        XCTAssertEqual(sweep.active, t.provinceCells[2])
        let taken = sweep.start([([4, 1, 4, 5, 10, -1, 100], [seed])], recolour: true, now: 1)
        XCTAssertEqual(taken, [4, 1, 4, 5, 10])
        let all = [1, 2, 4, 5, 10].flatMap { t.provinceCells[$0] }.sorted()
        XCTAssertEqual(sweep.active, all)
        let vertices = [1, 4, 5, 10].flatMap { t.provinceCells[$0] }.flatMap { t.vertexRange(Int($0)) }
        let distances = vertices.map { v -> Float in
            let d = t.position(v) - seed
            return (d.x * d.x + d.y * d.y).squareRoot()
        }
        let lo = distances.min()!, hi = distances.max()!
        let speed = max(sweep.speed, (hi - lo) / FlipSweep.maxSeconds)
        for (index, v) in vertices.enumerated() {
            XCTAssertEqual(sweep.arrive[v].bitPattern, (1 + (distances[index] - lo) / speed).bitPattern)
        }
        sweep.tick(10)
        XCTAssertTrue(sweep.active.isEmpty)
        XCTAssertTrue(sweep.ends.isEmpty)
    }
}
