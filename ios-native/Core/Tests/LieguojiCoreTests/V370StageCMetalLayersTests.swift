import XCTest
import Foundation
@testable import LieguojiCore

private func v370WorldDirectory() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Resources/World")
}

final class V370StageCMetalLayersTests: XCTestCase {
    static let baseMap: WorldMap = try! WorldMap.load(directory: v370WorldDirectory())

    private func fullShadedPoliticalLand(
        map: WorldMap,
        nationColors: [RGB],
        terrainBase: [Float],
        shade: [Float],
        density: Float
    ) -> [Float] {
        var c = CellMesh.colors(map: map, mode: .political, nationColors: nationColors)
        if density < 1 {
            let k = max(Float(0), density)
            for j in 0..<min(c.count, terrainBase.count) where j % 4 != 3 {
                c[j] = terrainBase[j] + (c[j] - terrainBase[j]) * k
            }
        }
        let vCount = min(shade.count, c.count / 4)
        for v in 0..<vCount {
            let k = shade[v], o = v * 4
            c[o] = min(1, c[o] * k)
            c[o + 1] = min(1, c[o + 1] * k)
            c[o + 2] = min(1, c[o + 2] * k)
        }
        return c
    }

    func testPatchPoliticalColorsMatchesFullRecolorAtFullAndBlendedDensity() {
        let map0 = Self.baseMap
        let nationColors = map0.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        let terrainBase = CellMesh.colors(map: map0, mode: .terrain, nationColors: nationColors)
        let shade = MapLayers.vertexHillshade(map0)
        let provCells = CellMesh.provinceCellsIndex(map: map0)

        XCTAssertEqual(provCells.count, map0.meta.provinces.count)
        let indexedLandCells = provCells.reduce(0) { $0 + $1.count }
        XCTAssertGreaterThan(indexedLandCells, 8000)

        var map1 = map0
        let changed = [0, 5, 17, 42].filter { $0 < map1.meta.provinces.count }
        XCTAssertEqual(changed.count, 4)
        let nationCount = max(2, map1.meta.nations.count)
        for (idx, p) in changed.enumerated() {
            if idx == 3 {
                map1.meta.provinces[p].nation = -1 // 变回无主之地
            } else {
                let prev = map1.meta.provinces[p].nation
                map1.meta.provinces[p].nation = (max(0, prev) + 1) % nationCount
            }
        }

        for density: Float in [1.0, 0.65] {
            var patched = fullShadedPoliticalLand(
                map: map0,
                nationColors: nationColors,
                terrainBase: terrainBase,
                shade: shade,
                density: density
            )
            CellMesh.patchPoliticalColors(
                land: &patched,
                terrainBase: terrainBase,
                shade: shade,
                map: map1,
                provinceCells: provCells,
                changedProvinces: changed,
                nationColors: nationColors,
                density: density
            )
            let expected = fullShadedPoliticalLand(
                map: map1,
                nationColors: nationColors,
                terrainBase: terrainBase,
                shade: shade,
                density: density
            )
            XCTAssertEqual(patched.count, expected.count)
            var maxDiff: Float = 0
            for i in 0..<expected.count {
                let d = abs(patched[i] - expected[i])
                if d > maxDiff { maxDiff = d }
            }
            XCTAssertLessThanOrEqual(maxDiff, 1e-6, "增量局部染色与全量重算最大误差超限 (density=\(density)): \(maxDiff)")
        }
    }

    func testSdfCoastOutlinesInvariantAndFrontierOutlinesDynamic() {
        let map0 = Self.baseMap
        let coasts0 = MapLayers.sdfCoastOutlines(map0)
        let frontiers0 = MapLayers.sdfFrontierOutlines(map0)
        let frontiersWide = MapLayers.sdfFrontierOutlines(map0, wide: [0])

        XCTAssertGreaterThan(coasts0.vertices.count, 48 * 1000)
        XCTAssertGreaterThan(frontiers0.vertices.count, 48 * 200)
        XCTAssertGreaterThan(frontiersWide.vertices.count, frontiers0.vertices.count)

        var map1 = map0
        let nationCount = max(2, map1.meta.nations.count)
        for p in [0, 1, 2] where p < map1.meta.provinces.count {
            map1.meta.provinces[p].nation = (max(0, map1.meta.provinces[p].nation) + 1) % nationCount
        }
        let coasts1 = MapLayers.sdfCoastOutlines(map1)
        let frontiers1 = MapLayers.sdfFrontierOutlines(map1)

        // 静态海岸线在领土易手后必须逐位一致（0 重建）
        XCTAssertEqual(coasts0.vertices, coasts1.vertices)
        // 动态国界必须准确反映领土易手
        XCTAssertNotEqual(frontiers0.vertices, frontiers1.vertices)
        // 动静剥离后，单次动态国界顶点规模显著小于全量（海岸 + 国界）
        let combined = coasts0.vertices.count + frontiers0.vertices.count
        XCTAssertLessThan(Double(frontiers0.vertices.count) / Double(combined), 0.72)
    }

    func testChangedCoastalCellAndSameSizeWorldInvalidateGeometry() throws {
        let map = Self.baseMap
        defer { MapLayers.clearStaticCaches() }
        let edgeID = try XCTUnwrap(map.edges.firstIndex { e in
            e.a >= 0 && e.b >= 0 && e.a % 7 != 0 &&
            map.isLand(Int(e.a)) && map.province[Int(e.a)] >= 0 && !map.isLand(Int(e.b))
        })
        let old = MapLayers.sdfCoastOutlines(map).vertices
        var edited = map
        edited.elevation[Int(map.edges[edgeID].a)] = WorldMap.seaLevel - 1
        let warm = MapLayers.sdfCoastOutlines(edited).vertices
        XCTAssertFalse(old == warm)
        MapLayers.clearStaticCaches()
        XCTAssertTrue(warm == MapLayers.sdfCoastOutlines(edited).vertices)

        // 两张图的格数、边数和归属均相同，只平移同一条边的起点。
        var data = try Data(contentsOf: v370WorldDirectory().appendingPathComponent("world.bin"))
        func aligned(_ n: Int) -> Int { (n + 3) & ~3 }
        let attrs = 28 + map.offsets.count * 4 + map.vertices.count * 4
        let firstEdge = aligned(aligned(attrs + map.cellCount * 3) + map.cellCount * 7)
        let offset = firstEdge + edgeID * 24 + 8
        var x = (map.edges[edgeID].x1 + 0.375).bitPattern.littleEndian
        withUnsafeBytes(of: &x) { data.replaceSubrange(offset..<(offset + 4), with: $0) }
        let moved = try WorldMap(binary: data, meta: map.meta)
        XCTAssertNotEqual(moved.edges[edgeID].x1, map.edges[edgeID].x1)
        let first = MapLayers.boundaries(map).map(\.lines)
        let next = MapLayers.boundaries(moved).map(\.lines)
        XCTAssertFalse(first == next)
        MapLayers.clearStaticCaches()
        XCTAssertTrue(next == MapLayers.boundaries(moved).map(\.lines))
    }

    func testFineFrameStaysOutsideMap() {
        let frame = MapLayers.scrollFrame(width: 1500, height: 900)
        XCTAssertEqual(frame.vertexCount, 144)
        for i in stride(from: 0, to: frame.vertices.count, by: 6) {
            let x = frame.vertices[i], y = frame.vertices[i+1]
            XCTAssertTrue(x <= 0 || x >= 1500 || y <= 0 || y >= 900)
            XCTAssertTrue((0...1).contains(frame.vertices[i + 5]))
        }
        XCTAssertTrue(MapLayers.scrollFrame(width: 0, height: 1).vertices.isEmpty)
    }

    func testBorderRibbonMeshLayoutAndInvariants() {
        let map = Self.baseMap
        for (layer, verts) in [MapLayers.sdfCoastOutlines(map).vertices,
                               MapLayers.sdfFrontierOutlines(map, wide: [0]).vertices].enumerated() {
            XCTAssertEqual(verts.count % 48, 0, "BorderRibbonMesh 每段应为 6 顶点 × 8 Float = 48 Float")
            for v in stride(from: 0, to: verts.count, by: 8) {
                let x = verts[v], y = verts[v + 1]
                let across = verts[v + 2], mode = verts[v + 3]
                let r = verts[v + 4], g = verts[v + 5], b = verts[v + 6], a = verts[v + 7]
                XCTAssertTrue(x.isFinite && y.isFinite && across.isFinite && mode.isFinite)
                XCTAssertTrue(r.isFinite && g.isFinite && b.isFinite && a.isFinite)
                XCTAssertTrue(mode == 0 || mode == 1 || (layer == 0 && mode == 2), "只有湖岸使用独立的描边标记")
                if mode != 1 {
                    XCTAssertTrue(across == -1 || across == 1, "描边 across 必须为 ±1")
                } else {
                    XCTAssertTrue(across == 0 || across == 1, "内晕带 across 必须为 0 或 1")
                }
                XCTAssertGreaterThanOrEqual(a, 0)
                XCTAssertLessThanOrEqual(a, 1)
            }
        }
    }

    func testPreparedBuildsSdfCoastAndFrontierLayers() {
        let map = Self.baseMap
        let prepared = MapLayers.prepare(map)
        XCTAssertEqual(prepared.sdfCoasts, MapLayers.sdfCoastOutlines(map).vertices)
        XCTAssertEqual(prepared.sdfFrontiers, MapLayers.sdfFrontierOutlines(map).vertices)
        XCTAssertTrue(prepared.outlines.isEmpty, "v37.0.0 应跳过旧版合批 outlines CPU 构建，仅产出动静分离 SDF 缓冲")
    }
}
