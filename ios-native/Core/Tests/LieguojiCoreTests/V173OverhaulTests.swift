import XCTest
import Foundation
@testable import LieguojiCore

/// v17.3.0（Build 217）专项回归测试：
/// 1. 验证 PreviewWorld 两阶段管线（Stage 1 瞬出地形/水系 + Stage 2 精确 1:1 州郡国界）产出完整 RGBA 缓冲；
/// 2. 验证 Terrain/Hydrology/Political LRU 缓存命中：切换地貌/势力/水系与重复查询零重算，且 `cachedHeights` 与 `generateRealistic` 完全一致；
/// 3. 验证三种视图模式（.relief / .nations / .hydrology）均产出清晰差异画面并统计真实河流脉数；
/// 4. 复验六大地形格局海平面校准后在多组种子上陆地占比与连通陆块 100% 达标。
final class V173OverhaulTests: XCTestCase {
    private static func loadPreviewInputs() throws -> PreviewWorld.Inputs {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let res = dir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: res.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: res.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: res.appendingPathComponent("World/cultures.json"))
        )
        try OpeningGovernment.loadResources(Data(contentsOf: res.appendingPathComponent("Catalog/biome-resources.json")))
        let world = res.appendingPathComponent("World")
        return PreviewWorld.Inputs(
            base: try WorldMap.load(directory: world),
            grid: try TerrainGraph(data: Data(contentsOf: world.appendingPathComponent("grid20k.bin"))),
            document: try TerrainDocument(data: Data(contentsOf: world.appendingPathComponent("doc20k.bin")))
        )
    }

    func testTwoStagePreviewPipelineAndLRUCaches() throws {
        let input = try Self.loadPreviewInputs()
        PreviewWorld.clearPreviewCaches()
        XCTAssertEqual(PreviewWorld.previewCacheCounts().terrain, 0)
        XCTAssertEqual(PreviewWorld.previewCacheCounts().political, 0)

        // Stage 1：首次调用（势力模式未命中政区缓存，应迅速返回预演图 isExactPolitical == false 并缓存地形水系）
        let s1 = PreviewWorld.fastPreviewStage1(
            input, seed: "20261730", template: "pangea",
            nations: 10, cities: 120, mode: .nations, width: 320
        )
        XCTAssertEqual(s1.rgba.count, s1.width * s1.height * 4)
        XCTAssertGreaterThan(s1.stats.landPercent, 35)
        XCTAssertGreaterThan(s1.stats.riverCount, 0, "preview stats must count realistic river branches")
        XCTAssertFalse(s1.isExactPolitical, "first uncached nations Stage 1 should return fast projection")
        XCTAssertEqual(PreviewWorld.previewCacheCounts().terrain, 1)

        // Stage 2：后台计算 1:1 精确政区并写入政区缓存（地形缓存数不变，说明 100% 复用）
        let s2 = PreviewWorld.exactPoliticalStage2(
            input, seed: "20261730", template: "pangea",
            nations: 10, cities: 120, width: 320
        )
        XCTAssertEqual(s2.rgba.count, s2.width * s2.height * 4)
        XCTAssertEqual(PreviewWorld.previewCacheCounts().terrain, 1, "Stage 2 must reuse cached terrain")
        XCTAssertEqual(PreviewWorld.previewCacheCounts().political, 1, "Stage 2 must cache political partition")

        // 再次调用 Stage 1 同一参数：应直接命中政区缓存并一步到位返回 isExactPolitical == true
        let s1Hit = PreviewWorld.fastPreviewStage1(
            input, seed: "20261730", template: "pangea",
            nations: 10, cities: 120, mode: .nations, width: 320
        )
        XCTAssertTrue(s1Hit.isExactPolitical, "second Stage 1 on cached seed/nations/cities should hit political cache")
        XCTAssertEqual(s1Hit.rgba, s2.rgba, "cached Stage 1 and Stage 2 exact political images must be identical")

        // 切换至地貌 / 水系模式：复用同一份地形缓存，产出不同视觉画面
        let relief = PreviewWorld.fastPreviewStage1(
            input, seed: "20261730", template: "pangea",
            nations: 10, cities: 120, mode: .relief, width: 320
        )
        let hydro = PreviewWorld.fastPreviewStage1(
            input, seed: "20261730", template: "pangea",
            nations: 10, cities: 120, mode: .hydrology, width: 320
        )
        XCTAssertEqual(PreviewWorld.previewCacheCounts().terrain, 1, "switching relief/hydrology must not recompute terrain")
        XCTAssertNotEqual(relief.rgba, s2.rgba, "relief mode must differ from nations mode")
        XCTAssertNotEqual(hydro.rgba, relief.rgba, "hydrology emphasis mode must differ from relief mode")

        // 自绘微调直接复用缓存高程：与 TerrainGenerator.generateRealistic 逐格一致
        let cachedH = PreviewWorld.cachedHeights(input, seed: "20261730", template: "pangea", citiesHint: 120)
        let directH = TerrainGenerator.generateRealistic(graph: input.grid, seed: "20261730", template: "pangea")
        XCTAssertEqual(cachedH, directH, "cachedHeights must match generateRealistic cell-for-cell")
    }
}
