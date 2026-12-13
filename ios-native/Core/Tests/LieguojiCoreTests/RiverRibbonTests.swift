import XCTest
@testable import LieguojiCore

final class RiverRibbonTests: XCTestCase {
    typealias Point = SIMD2<Float>

    private func ribbon(_ sections: [(Point, Point)]) -> [Float] {
        var raw = [Float]()
        for (a, b) in zip(sections, sections.dropFirst()) {
            for p in [a.0 + a.1, a.0 - a.1, b.0 + b.1, a.0 - a.1, b.0 - b.1, b.0 + b.1] {
                raw += [p.x, p.y]
            }
        }
        return raw
    }

    private func checkStrip(_ mesh: [Float], centers: [Point], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(mesh.count, 24 * (centers.count - 1), file: file, line: line)
        guard mesh.count == 24 * (centers.count - 1) else { return }
        func p(_ i: Int) -> Point { Point(mesh[i], mesh[i + 1]) }
        for k in 0..<(centers.count - 1) {
            let i = k * 24
            XCTAssertEqual((p(i) + p(i + 4)) * 0.5, centers[k], file: file, line: line)
            XCTAssertEqual((p(i + 8) + p(i + 16)) * 0.5, centers[k + 1], file: file, line: line)
            if i > 0 {
                XCTAssertEqual(Array(mesh[i..<(i + 4)]), Array(mesh[(i - 16)..<(i - 12)]), file: file, line: line)
                XCTAssertEqual(Array(mesh[(i + 4)..<(i + 8)]), Array(mesh[(i - 8)..<(i - 4)]), file: file, line: line)
            }
            for j in [i, i + 12] {
                let u = p(j + 4) - p(j), v = p(j + 8) - p(j)
                XCTAssertGreaterThanOrEqual(u.x * v.y - u.y * v.x, 0, file: file, line: line)
            }
        }
    }

    func testTightBendsShareBanksAndKeepCenterline() {
        let path: [(Point, Point)] = [
            (Point(0, 0), Point(0, 1)), (Point(3, 0), Point(-1, 1)),
            (Point(3, 0.25), Point(-1, -1)), (Point(0, 0.25), Point(0, -1))
        ]
        let mesh = MapLayers.stylizedRiverMesh(from: ribbon(path))
        checkStrip(mesh, centers: path.map { $0.0 })
        XCTAssertEqual(mesh.last, 6.25)
        XCTAssertEqual(mesh, MapLayers.stylizedRiverMesh(from: ribbon(path)))
    }

    func testDuplicateAndReversedSegmentsDoNotFlipOrAdvanceTexture() {
        let a = (Point(0, 0), Point(0, 1)), b = (Point(2, 0), Point(0, 1))
        let c = (Point(1, 0), Point(0, -1))
        let mesh = MapLayers.stylizedRiverMesh(from: ribbon([a, b, b, c]))
        checkStrip(mesh, centers: [a.0, b.0, b.0, c.0])
        XCTAssertEqual(mesh[47], 2)
        XCTAssertEqual(mesh.last, 3)
        let direct = MapLayers.stylizedRiverMesh(from: ribbon([a, b, c]))
        XCTAssertEqual(Array(mesh.suffix(24)), Array(direct.suffix(24)))
    }

    func testNearbyButUnconnectedBanksDoNotInheritAlongOrWidth() {
        let bank = Point(0, 0.5)
        let first = ribbon([(Point(0, 0), bank), (Point(1, 0), bank)])
        let next = ribbon([(Point(1.0625, 0), bank), (Point(4, 0), bank)])
        let both = MapLayers.stylizedRiverMesh(from: first + next)
        XCTAssertEqual(both, MapLayers.stylizedRiverMesh(from: first) + MapLayers.stylizedRiverMesh(from: next))
        XCTAssertEqual(both[27], 0)
    }

    func testTaperedSpringAndGrazingBendsStayDistinctWithoutBreakingCrossings() {
        for sign: Float in [1, -1] {
            let bank = Point(0, 0.28)
            let trunk = ribbon([(Point(-9, sign), bank), (Point(-6, sign * 0.8), bank),
                                (Point(-3, sign * 0.4), bank), (.zero, bank), (Point(3, sign * 0.4), bank)])
            func creek(_ depth: Float, exit: Float) -> [Float] {
                ribbon([(Point(2, -sign * 0.6), Point(0, -0.035)),
                        (Point(1, -sign * 0.4), Point(0, -0.055)),
                        (Point(0, -sign * depth), Point(0, -0.08)),
                        (Point(-1, sign * exit), Point(0, -0.10))])
            }
            let head = creek(0.23, exit: -0.48)
            let body = MapLayers.stylizedRiverMesh(from: trunk)
            let source = MapLayers.stylizedRiverMesh(from: head)
            let paired = MapLayers.stylizedRiverMesh(from: trunk + head)
            XCTAssertGreaterThan(abs(source[1] - source[5]), 0.06)
            XCTAssertEqual(paired.count, body.count + source.count)
            let swapped = MapLayers.stylizedRiverMesh(from: head + trunk)
            XCTAssertEqual(paired, Array(swapped.suffix(body.count)) + Array(swapped.prefix(source.count)))
            // The two outer banks used to cross. Check their separation,
            // both triangle copies and the original water centerlines.
            let main = 3 * 24, spring = body.count + 2 * 24
            for offset in [main, spring] {
                for k in 0..<4 {
                    XCTAssertEqual(paired[offset + k], paired[offset - 16 + k])
                    XCTAssertEqual(paired[offset + k], paired[offset - 4 + k])
                    XCTAssertEqual(paired[offset + 4 + k], paired[offset - 8 + k])
                    XCTAssertEqual(paired[offset + 4 + k], paired[offset + 12 + k])
                }
                let y = offset == main ? 0 : -sign * 0.23
                XCTAssertLessThan((paired[offset + 1] - y) * (paired[offset + 5] - y), 0)
            }
            let side = sign > 0 ? 5 : 1
            // The river shader finishes the water blend at |uv.x| ≈ 0.72.
            // Leave room for smoothing. The translucent banks may still touch.
            func wetEdge(_ offset: Int) -> Float {
                paired[offset + side] * 0.9 + paired[offset + 6 - side] * 0.1
            }
            XCTAssertGreaterThan(sign * (wetEdge(main) - wetEdge(spring)), 0)
            for connected in [creek(0, exit: -0.48), creek(0.23, exit: 0.3)] {
                XCTAssertEqual(MapLayers.stylizedRiverMesh(from: trunk + connected),
                               body + MapLayers.stylizedRiverMesh(from: connected))
            }
        }
    }

    func testLakeFanAndClosedShoreDoNotBorrowRiverTaperOrDirection() {
        let lake: [Float] = [0, 0, 1, 0, 1, 1, 0, 0, 1, 0, 1, 1]
        let a = (Point(0, 0), Point(0.5, 0.5)), b = (Point(4, 0), Point(-0.5, 0.5))
        let c = (Point(4, 4), Point(-0.5, -0.5)), d = (Point(0, 4), Point(0.5, -0.5))
        let raw = lake + [Float](repeating: -99_999, count: 12) + ribbon([a, b, c, d, a])
        let mesh = MapLayers.stylizedRiverMesh(from: raw)
        XCTAssertEqual(Array(mesh.prefix(12)), [0, 0, 0, 0, 1, 0, 0, 0, 1, 1, 0, 0])
        let shore = Array(mesh.dropFirst(12))
        checkStrip(shore, centers: [a.0, b.0, c.0, d.0, a.0])
        XCTAssertEqual(shore[0], 0.71, accuracy: 0.0001)
        XCTAssertEqual(shore[0], shore[shore.count - 16])
        XCTAssertEqual(shore[1], shore[shore.count - 15])
        XCTAssertTrue(stride(from: 3, to: shore.count, by: 4).allSatisfy { shore[$0] == 0 })
    }
}
