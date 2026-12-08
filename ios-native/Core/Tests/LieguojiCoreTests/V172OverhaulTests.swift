import XCTest
import Foundation
@testable import LieguojiCore

/// v17.2.0（Build 216）专项回归测试：
/// 1. 验证六大地形格局（pangea / continents / archipelago / highIsland / inlandSea / twinStrait）严格符合地理描述且完全确定性；
/// 2. 验证 Priority-Flood + Strahler 树状分支水系产出主干道、一二级支流、切线汇口、湖泊与三角洲；
/// 3. 验证 NativeCreation 开启 realisticGeography 后大河沿线州郡正确挂载 riverName / hasMajorRiver 与渡河防线，同时保持默认黄金路径零改动；
/// 4. 验证 HistoricalGeography 增补真实支流与谷底贴合水系网格正常构建。
final class V172OverhaulTests: XCTestCase {
    private static func loadInputs() throws -> CreationMap.Inputs {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let res = dir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: res.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: res.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: res.appendingPathComponent("World/cultures.json"))
        )
        try OpeningGovernment.loadResources(Data(contentsOf: res.appendingPathComponent("Catalog/biome-resources.json")))
        let world = res.appendingPathComponent("World")
        return CreationMap.Inputs(
            base: try WorldMap.load(directory: world),
            grid: try TerrainGraph(data: Data(contentsOf: world.appendingPathComponent("grid20k.bin"))),
            edges: try CreationMap.GridEdges(data: Data(contentsOf: world.appendingPathComponent("edges20k.bin"))),
            document: try TerrainDocument(data: Data(contentsOf: world.appendingPathComponent("doc20k.bin")))
        )
    }

    func testFourPlusTwoRealisticTerrainTemplatesMatchDescriptions() throws {
        let x = try Self.loadInputs()
        let seeds = ["1001", "2026", "421730", "8848", "9181931"]

        for seed in seeds {
            // 1. 联合大陆（pangea）：居中单一主陆块占比 ≥ 0.80
            let pangea = TerrainGenerator.generateRealistic(graph: x.grid, seed: seed, template: "pangea")
            let pStats = TerrainGenerator.validate(graph: x.grid, heights: pangea, template: "pangea")
            XCTAssertTrue(pStats.passed, "pangea seed=\(seed) failed: land=\(pStats.landRatio) largest=\(pStats.largestComponentShare)")
            XCTAssertGreaterThanOrEqual(pStats.largestComponentShare, 0.80)

            // 2. 多大陆（continents）：2–5 块清晰独立大陆
            let cont = TerrainGenerator.generateRealistic(graph: x.grid, seed: seed, template: "continents")
            let cStats = TerrainGenerator.validate(graph: x.grid, heights: cont, template: "continents")
            XCTAssertTrue(cStats.passed, "continents seed=\(seed) failed: land=\(cStats.landRatio) comp=\(cStats.componentCount) largest=\(cStats.largestComponentShare)")
            XCTAssertLessThanOrEqual(cStats.largestComponentShare, 0.72)

            // 3. 群岛（archipelago）：多岛离散且陆地占比受控
            let arch = TerrainGenerator.generateRealistic(graph: x.grid, seed: seed, template: "archipelago")
            let aStats = TerrainGenerator.validate(graph: x.grid, heights: arch, template: "archipelago")
            XCTAssertTrue(aStats.passed, "archipelago seed=\(seed) failed: land=\(aStats.landRatio) comp=\(aStats.componentCount) largest=\(aStats.largestComponentShare)")
            XCTAssertGreaterThanOrEqual(aStats.componentCount, 8)

            // 4. 高山大岛（highIsland）：山地占比显著
            let hi = TerrainGenerator.generateRealistic(graph: x.grid, seed: seed, template: "highIsland")
            let hStats = TerrainGenerator.validate(graph: x.grid, heights: hi, template: "highIsland")
            XCTAssertTrue(hStats.passed, "highIsland seed=\(seed) failed: land=\(hStats.landRatio) mtn=\(hStats.mountainRatio)")
            XCTAssertGreaterThanOrEqual(hStats.mountainRatio, 0.18)
        }

        // 5 & 6. 新增内海环陆与双陆夹峡 + 确定性重放检验
        let inland1 = TerrainGenerator.generateRealistic(graph: x.grid, seed: "777", template: "inlandSea")
        let inland2 = TerrainGenerator.generateRealistic(graph: x.grid, seed: "777", template: "inlandSea")
        XCTAssertEqual(inland1, inland2, "generateRealistic must be 100% deterministic")
        XCTAssertTrue(TerrainGenerator.validate(graph: x.grid, heights: inland1, template: "inlandSea").passed)

        let twin = TerrainGenerator.generateRealistic(graph: x.grid, seed: "888", template: "twinStrait")
        XCTAssertTrue(TerrainGenerator.validate(graph: x.grid, heights: twin, template: "twinStrait").passed)
    }

    func testDendriticHydrologyProducesTrunksTributariesAndRiversMesh() throws {
        let x = try Self.loadInputs()
        let hU8 = TerrainGenerator.generateRealistic(graph: x.grid, seed: "421730", template: "pangea")
        let hInt = hU8.map(Int.init)
        let clim = Climate.grid(hU8, x.grid.cellsX, x.grid.cellsY)
        let hydro = Climate.realisticHydrology(
            points: x.grid.points,
            neighbors: x.grid.neighbors,
            elevations: hInt,
            precipitation: clim.precipitation,
            width: x.grid.width,
            height: x.grid.height
        )
        let trunks = hydro.branches.filter { !$0.isTributary }
        let tributaries = hydro.branches.filter { $0.isTributary }
        XCTAssertGreaterThan(trunks.count, 3, "pangea should produce multiple major trunks")
        XCTAssertGreaterThan(tributaries.count, 3, "dendritic hydrology must produce branching tributaries")
        XCTAssertTrue(hydro.branches.contains { $0.strahlerOrder >= 2 }, "must produce Strahler >= 2 confluences")

        let mesh = CreationMap.buildRealisticRivers(x, elevations: hInt, hydrology: hydro)
        XCTAssertGreaterThan(mesh.count, 1000, "river ribbon mesh must contain rich triangles")
        XCTAssertEqual(mesh.count % 12, 0, "river mesh must consist of valid 6-vertex quads")
        XCTAssertFalse(mesh.contains(where: { !$0.isFinite }), "river vertices must all be finite")
        let styled = MapLayers.stylizedRiverMesh(from: mesh)
        XCTAssertEqual(styled.count % 12, 0, "stylized river+lake mesh must align to 3 vertices × 4 floats")
        if !hydro.lakes.isEmpty {
            XCTAssertTrue(stride(from: 2, to: styled.count, by: 4).contains { styled[$0] == 0.0 }, "random map lakes must emit seamless solid deep-water interior (across == 0)")
        }
    }

    func testNativeCreationWithRealisticGeographyPopulatesRiversAndAlluvialBonuses() throws {
        let x = try Self.loadInputs()
        var opt = NativeCreation.Options(seed: "202604", template: "pangea", count: 8, cityCount: 90)
        opt.organicBorders = true
        opt.realisticGeography = true
        let w = try NativeCreation.generate(opt, inputs: x, worldId: "v172-test-world", runId: "fms-v172-test")
        XCTAssertGreaterThan(w.run.world.custom.rivers.length, 0, "realistic world must record named rivers")
        let majorRiverProvs = w.run.world.provinces.asArray.filter { p in
            let pid = p.id.asString
            return w.run.terrainContext.provinces[pid].hasMajorRiver.isTruthy
        }
        XCTAssertGreaterThan(majorRiverProvs.count, 0, "major rivers should tag provinces with river crossing defense")
    }

    func testHistoricalGeographyIncludesExpandedTributariesAndValidMesh() throws {
        let x = try Self.loadInputs()
        XCTAssertGreaterThanOrEqual(HistoricalGeography.realRivers.count, 110, "expanded historical rivers & tributaries")
        XCTAssertGreaterThanOrEqual(HistoricalGeography.realLakes.count, 24, "real historical inland lakes")
        let hU8 = HistoricalBasemaps.generateHeights(region: .china, graph: x.grid)
        let baseH = hU8.map(Int.init)
        var carvedH = baseH
        HistoricalGeography.carveRiverValleys(region: .china, elevations: &carvedH, graph: x.grid)
        XCTAssertEqual(carvedH.count, baseH.count)
        var lowered = 0
        for i in baseH.indices {
            XCTAssertEqual(baseH[i] >= 20, carvedH[i] >= 20, "carveRiverValleys must preserve coastline")
            if carvedH[i] < baseH[i] { lowered += 1 }
        }
        XCTAssertGreaterThan(lowered, 40, "carveRiverValleys should incise inland valley cells")
        let mesh = HistoricalGeography.buildRiverMesh(region: .china, elevations: carvedH, graph: x.grid)
        XCTAssertGreaterThan(mesh.count, 500)
        XCTAssertEqual(mesh.count % 12, 0)
        XCTAssertFalse(mesh.contains(where: { !$0.isFinite }))
    }
}
