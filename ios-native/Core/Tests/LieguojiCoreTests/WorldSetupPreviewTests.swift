import Foundation
import XCTest
@testable import LieguojiCore

/// 直接对照标准架空的真实开局。界面层只负责传入已规范化的档位、种子与参数。
final class WorldSetupPreviewTests: XCTestCase {
    private func loadInputs() throws -> CreationMap.Inputs {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json"))
        )
        try OpeningGovernment.loadResources(Data(contentsOf: resources.appendingPathComponent("Catalog/biome-resources.json")))
        return try MeshCatalog.loadInputs(tier: .standard20K, hotPackRoot: nil,
                                           bundleWorldURL: resources.appendingPathComponent("World")).inputs
    }

    func testOwnerMaskAndElevationMatchNativeOpening() throws {
        let x = try loadInputs()
        let preview = PreviewWorld.Inputs(base: x.base, grid: x.grid, document: x.document)
        XCTAssertEqual(preview.grid.points.count, MapResolutionTier.standard20K.expectedCells)
        let seed = "587420"
        let climate = CreationClimateConfig(precipitationInput: 150)
        let layout = try XCTUnwrap(PreviewWorld.standardPoliticalLayout(
            preview, seed: seed, template: "continents", nations: 8, cities: 80, climate: climate
        ))
        var options = NativeCreation.Options(seed: seed, template: "continents", count: 8, cityCount: 80)
        options.realisticGeography = true
        options.organicBorders = true
        options.precipitation = climate.precipitationInput
        let made = try NativeCreation.generate(options, inputs: x, worldId: seed, runId: "setup-" + seed,
                                                climate: climate, deferStaticsEncoding: true)
        let map = try XCTUnwrap(made.directWorldMap)
        let owners = map.province.map { $0 >= 0 ? map.meta.provinces[Int($0)].nation : -1 }
        XCTAssertEqual(layout.ownerMask.count, owners.count)
        XCTAssertEqual(zip(layout.ownerMask, owners).filter { $0 != $1 }.count, 0)
        let h = PreviewWorld.cachedHeights(preview, seed: seed, template: "continents", citiesHint: 80)
        let clean = Regions.cleanTinyIslets(x.document, elevations: h.map(Int.init), cities: 80)
        XCTAssertEqual(zip(clean, map.elevation.map(Int.init)).filter { $0 != $1 }.count, 0)

        let surface = Climate.surface(x.document, elevations: clean, config: climate)
        let partition = try XCTUnwrap(Regions.partition(x.document, elevations: clean, cities: made.cityCount,
                                                         surface: surface, balanceAreas: true))
        let fromRegions = CreationStatics.cellProvinces(x.document, elevations: clean, regions: partition.regions)
        let fromRun = CreationStatics.cellProvinces(x.document, elevations: clean,
                                                    provinces: made.run.world.provinces.asArray, scale: made.run.scale.asNumber)
        XCTAssertEqual(fromRegions.count, fromRun.count)
        XCTAssertEqual(zip(fromRegions, fromRun).filter { $0 != $1 }.count, 0)
    }

    func testClimateAndRequestIsolation() throws {
        let x = try loadInputs()
        let preview = PreviewWorld.Inputs(base: x.base, grid: x.grid, document: x.document)
        let seed = "587420"
        PreviewWorld.clearPreviewCaches()
        defer { PreviewWorld.clearPreviewCaches() }
        let dry = CreationClimateConfig(precipitationInput: 30)
        let wet = CreationClimateConfig(precipitationInput: 150)
        let first = try XCTUnwrap(PreviewWorld.standardPoliticalPreview(
            preview, seed: seed, template: "continents", nations: 8, cities: 80, width: 192, climate: dry
        ))
        let changed = PreviewWorld.fastPreviewStage1(preview, seed: seed, template: "continents",
                                                    nations: 8, cities: 80, mode: .nations, width: 192, climate: wet)
        XCTAssertFalse(changed.isExactPolitical)
        XCTAssertEqual(PreviewWorld.previewCacheCounts().terrain, 2)
        let again = PreviewWorld.fastPreviewStage1(preview, seed: seed, template: "continents",
                                                  nations: 8, cities: 80, mode: .nations, width: 192, climate: dry)
        XCTAssertTrue(again.isExactPolitical)
        XCTAssertTrue(first.rgba == again.rgba)
        XCTAssertNil(PreviewWorld.standardPoliticalPreview(preview, seed: seed, template: "continents", nations: 0,
                                                          cities: 80, width: 192, climate: wet))
    }
}
