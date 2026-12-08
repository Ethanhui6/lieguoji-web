import XCTest
@testable import LieguojiCore

final class V3892CreationStopgapTests: XCTestCase {
    func testUniformGrid2DExactNearestParityIncludingTiesAndMultiRing() {
        var pts: [(Double, Double)] = []
        // 包含故意构造的等距平手点与稀疏跨圈点
        pts.append((100, 100))
        pts.append((120, 100))
        pts.append((80, 100))
        pts.append((100, 120))
        pts.append((100, 80))
        pts.append((100, 100)) // 完全重合平手，必须返回较小 index
        var rng = UInt64(0x9E37_79B9_7F4A_7C15)
        func nextUnit() -> Double {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Double((rng >> 33) & 0xFFFF_FFFF) / Double(UInt32.max)
        }
        for _ in 0..<240 {
            pts.append((nextUnit() * 1600.0, nextUnit() * 900.0))
        }
        // 包含越界点验证边界钳位无漏检
        pts.append((-12.0, 450.0))
        pts.append((1618.0, 912.0))

        let grid = UniformGrid2D(points: pts, minX: 0, minY: 0, maxX: 1600, maxY: 900, targetCellCount: 256)

        var queries: [(Double, Double, Double)] = [
            (100, 100, .infinity),
            (100, 100, 500),
            (100, 100, 1),
            (-15, 450, .infinity),
            (1620, 915, .infinity),
            (800, 450, 2500),
        ]
        for _ in 0..<120 {
            queries.append((nextUnit() * 1640.0 - 20.0, nextUnit() * 940.0 - 20.0, nextUnit() < 0.35 ? 18_000.0 : .infinity))
        }

        for (qi, q) in queries.enumerated() {
            // 仅保留偶数下标，验证过滤 + 跨多圈早停正确性
            let filter: (Int) -> Bool = { $0 % 2 == 0 }
            var expected: Int? = nil
            var bestD2 = q.2
            for i in pts.indices where filter(i) {
                let dx = pts[i].0 - q.0, dy = pts[i].1 - q.1
                let d2 = dx * dx + dy * dy
                if d2 < bestD2 {
                    bestD2 = d2
                    expected = i
                }
            }
            let actual = grid.nearest(toX: q.0, y: q.1, maxDistSq: q.2, filter: filter) { i in
                let dx = pts[i].0 - q.0, dy = pts[i].1 - q.1
                return dx * dx + dy * dy
            }
            XCTAssertEqual(actual, expected, "query #\(qi) mismatch at (\(q.0), \(q.1)) maxD2=\(q.2)")
        }
    }

    func testUniformGrid2DBoxQueryCoversOverlappingBoxes() {
        let boxes: [(minX: Double, minY: Double, maxX: Double, maxY: Double)] = [
            (0, 0, 10, 10),
            (45, 45, 55, 55),
            (10, 80, 90, 85),
            (95, 0, 105, 100),
        ]
        let grid = UniformGrid2D(boxes: boxes, minX: 0, minY: 0, maxX: 100, maxY: 100, targetCellCount: 256)
        var hits = Set<Int>()
        grid.forEachInCell(x: 50, y: 82) { hits.insert($0) }
        XCTAssertTrue(hits.contains(2))
        XCTAssertFalse(hits.contains(0))

        var boxHits = Set<Int>()
        grid.forEachInBox(minX: 48, minY: 48, maxX: 98, maxY: 84) { boxHits.insert($0) }
        XCTAssertEqual(boxHits, Set([1, 2, 3]))
    }

    func testRegionsVertexIdKeyAndEdgeIdEquivalence() {
        let vp = Regions.Vertex(id: Regions.Vertex.pointId(12345), x: 1, y: 2)
        XCTAssertEqual(vp.key, "p12345")
        let vpFromKey = Regions.Vertex(key: "p12345", x: 1, y: 2)
        XCTAssertEqual(vpFromKey.id, vp.id)

        let ve = Regions.Vertex(id: Regions.Vertex.crossingId(42, 119_888), x: 3, y: 4)
        XCTAssertEqual(ve.key, "e42:119888")
        let veFromKey = Regions.Vertex(key: "e119888:42", x: 3, y: 4)
        XCTAssertEqual(veFromKey.id, ve.id)

        XCTAssertEqual(Regions.EdgeID(vp.id, ve.id), Regions.EdgeID(ve.id, vp.id))
        XCTAssertNotEqual(Regions.EdgeID(vp.id, ve.id), Regions.EdgeID(vp.id, Regions.Vertex.pointId(99)))
    }

    func testRegionsAdjacencyPreservesInsertionOrderAcrossCompaction() {
        var adj = Regions.Adjacency()
        var refOrder: [Int] = []
        var refVals: [Int: Double] = [:]

        func set(_ k: Int, _ len: Double) {
            adj.set(k, Regions.Border(length: len, resistance: 1, edges: 1))
            if refVals[k] == nil { refOrder.append(k) }
            refVals[k] = len
        }
        func del(_ k: Int) {
            adj.delete(k)
            if refVals.removeValue(forKey: k) != nil {
                refOrder.removeAll { $0 == k }
            }
        }

        for k in 0..<25 { set(k, Double(k)) }
        // 触发多次墓碑与过半压缩
        for k in stride(from: 0, to: 24, by: 2) { del(k) }
        XCTAssertEqual(adj.keys, refOrder)
        // 删除后重新插入必须追加到末尾（JS Map 语义）
        set(4, 400)
        set(0, 100)
        // 更新既有键不得改变顺序
        set(3, 300)
        XCTAssertEqual(adj.keys, refOrder)
        var visited: [Int] = []
        adj.forEachKey { visited.append($0) }
        XCTAssertEqual(visited, refOrder)
        for k in refOrder {
            XCTAssertEqual(adj[k]?.length, refVals[k])
        }
        // 继续删空大部分以触发第二次压缩
        for k in [1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21] { del(k) }
        XCTAssertEqual(adj.keys, refOrder)
    }

    func testCancellationFlagAndProgressContract() {
        let flag = CancellationFlag()
        XCTAssertFalse(flag.isCancelled)
        XCTAssertNoThrow(try flag.throwIfCancelled())

        flag.cancel()
        XCTAssertTrue(flag.isCancelled)
        XCTAssertThrowsError(try flag.throwIfCancelled()) { err in
            XCTAssertTrue(err is CancellationError)
        }

        let stages: [CreationProgress] = [.loadInputs, .terrain, .partition, .travel, .forces, .layers]
        XCTAssertEqual(stages.map(\.stageIndex), [0, 1, 2, 3, 4, 5])
        XCTAssertTrue(stages.allSatisfy { $0.stageTotal == 6 && !$0.note.isEmpty })
    }

    func testCreationClimateConfigDoesNotPolluteGlobals() {
        let origN = Climate.north
        let origS = Climate.south
        let origP = Climate.precipitationInput
        let origT = Climate.temperatureOffset
        defer {
            Climate.north = origN; Climate.south = origS
            Climate.precipitationInput = origP; Climate.temperatureOffset = origT
        }

        Climate.north = 0.9
        Climate.south = -0.9
        Climate.precipitationInput = 80
        Climate.temperatureOffset = 0

        let custom = CreationClimateConfig(north: 0.45, south: -0.25, precipitationInput: 140, temperatureOffset: 6)
        let heights = [UInt8](repeating: 35, count: 16 * 9)
        let rCustom = Climate.grid(heights, 16, 9, config: custom)
        let rDefault = Climate.grid(heights, 16, 9)

        XCTAssertEqual(Climate.north, 0.9)
        XCTAssertEqual(Climate.south, -0.9)
        XCTAssertEqual(Climate.precipitationInput, 80)
        XCTAssertEqual(Climate.temperatureOffset, 0)
        XCTAssertNotEqual(rCustom.temperature, rDefault.temperature)
    }

    func testTravelBuildFailureAndWave2TopologyStub() {
        XCTAssertEqual(CreationGeography.TravelBuildFailure.unassignedFace.rawValue, "unassignedFace")
        XCTAssertEqual(CreationGeography.TravelBuildFailure.cancelled.rawValue, "cancelled")

        let provider: any ScenarioTopologyProvider = EmptyScenarioTopologyProvider()
        XCTAssertNil(provider.cellAssignment(for: "china_1931", cellCount: 120_000))
    }
}
