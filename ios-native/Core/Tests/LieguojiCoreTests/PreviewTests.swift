import XCTest
import Foundation
@testable import LieguojiCore

/// The device-built preview world: the ported generators laid onto the bundled grid geometry.
final class PreviewTests: XCTestCase {
    func testPreviewWorldHasTheRequestedProvincesAndCapitals() throws {
        let world = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        let inputs = PreviewWorld.Inputs(base: try WorldMap.load(directory: world), grid: try TerrainGraph(data: Data(contentsOf: world.appendingPathComponent("grid20k.bin"))),
                                         document: try TerrainDocument(data: Data(contentsOf: world.appendingPathComponent("doc20k.bin"))))
        let started = Date()
        let map = PreviewWorld.build(inputs, seed: "421730", template: "continents", nations: 8, cities: 80)
        print("preview built in", Date().timeIntervalSince(started), "s")
        XCTAssertEqual(map.meta.provinces.count, 80)
        XCTAssertEqual(map.meta.nations.count, 8)
        XCTAssertEqual(map.meta.cities.count, 8)
        XCTAssertEqual(map.seaRGBA.count, map.seaWidth * map.seaHeight * 4)
        let land = map.elevation.filter { $0 >= 20 }.count
        XCTAssertGreaterThan(land, 1000)
        XCTAssertEqual(map.province.indices.filter { map.elevation[$0] >= 20 && map.province[$0] < 0 }.count, 0, "every land cell has a province")
        XCTAssertNil(map.meta.economy, "the bundled map's armies do not carry over to a generated land")
    }

    func testTooFewProvincesRiseUntilTheLandFits() throws {
        let world = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        let inputs = PreviewWorld.Inputs(base: try WorldMap.load(directory: world), grid: try TerrainGraph(data: Data(contentsOf: world.appendingPathComponent("grid20k.bin"))),
                                         document: try TerrainDocument(data: Data(contentsOf: world.appendingPathComponent("doc20k.bin"))))
        // The web engine could not divide these lands into so few provinces (settlement error).
        let islands = PreviewWorld.build(inputs, seed: "111866", template: "archipelago", nations: 3, cities: 12)
        XCTAssertGreaterThan(islands.meta.provinces.count, 12)
        XCTAssertEqual(islands.meta.nations.count, 3)
        let shot = PreviewWorld.thumbnail(inputs, heights: TerrainGenerator.generate(graph: inputs.grid, seed: "421730", template: "continents"), width: 160)
        XCTAssertEqual(shot.rgba.count, shot.width * shot.height * 4)
        XCTAssertEqual(PreviewWorld.raisedCities(12), 14)
        XCTAssertEqual(PreviewWorld.raisedCities(480), 480)
    }

    func testTectonicTemplateHistoricalNE10mThumbnailAndExpansionWastelands() throws {
        let res = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
        let world = res.appendingPathComponent("World")
        let atlas = res.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)

        let inputs = PreviewWorld.Inputs(
            base: try WorldMap.load(directory: world),
            grid: try TerrainGraph(data: Data(contentsOf: world.appendingPathComponent("grid20k.bin"))),
            document: try TerrainDocument(data: Data(contentsOf: world.appendingPathComponent("doc20k.bin")))
        )

        // 1. 「板块造山」确定性与健康海陆/山地比例
        let t1 = TerrainGenerator.generateRealistic(graph: inputs.grid, seed: "v3889-tec", template: "tectonic")
        let t2 = TerrainGenerator.generate(graph: inputs.grid, seed: "v3889-tec", template: "tectonic")
        XCTAssertEqual(t1.count, inputs.grid.points.count)
        XCTAssertEqual(t1, t2, "tectonic 模板必须完全确定性可重放")
        let landCount = t1.filter { $0 >= 20 }.count
        let landRatio = Double(landCount) / Double(max(1, t1.count))
        XCTAssertGreaterThanOrEqual(landRatio, 0.18)
        XCTAssertLessThanOrEqual(landRatio, 0.72)
        XCTAssertGreaterThan(t1.filter { $0 >= 55 }.count, 100, "tectonic 模板应形成明显山脊隆起")

        // 2. 历史缩略图直接采用 Natural Earth 1:10M 真实河流与湖泊
        let neChina = HistoricalGeography.ne10mFeatures(for: .china, forThumbnail: true)
        XCTAssertGreaterThan(neChina.rivers.count, 40)
        let chinaRaw = HistoricalBasemaps.generateHeights(region: .china, graph: inputs.grid)
        var carved = chinaRaw.map(Int.init)
        HistoricalGeography.carveRiverValleys(region: .china, elevations: &carved, graph: inputs.grid)
        let shot = PreviewWorld.thumbnail(
            inputs,
            heights: carved.map { UInt8(max(0, min(100, $0))) },
            width: 240,
            seed: "v3889-china",
            historicalRegion: .china
        )
        XCTAssertEqual(shot.rgba.count, shot.width * shot.height * 4)
        XCTAssertEqual(shot.stats.riverCount, neChina.rivers.count, "历史缩略图 riverCount 应来自 1:10M 实测水系而非随机假河")

        // 3. 12 部扩展剧本均具备真实无人区 (-2) 且无失地国家
        let expansionIds = [
            "rome_218bce", "crusades_1187", "ming_qing_1644", "europe_1870",
            "chunqiu_632bce", "hanwu_133bce", "wudai_936", "opium_1840",
            "jiawu_1894", "beifa_1927", "liberation_1946", "cuban_1962",
        ]
        for sid in expansionIds {
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: sid), "缺少扩展剧本 \(sid)")
            let gis = try XCTUnwrap(HistoricalBasemaps.bakedScenarioGIS(id: sid, expectedCount: inputs.grid.points.count), "缺少烘焙 GIS \(sid)")
            XCTAssertEqual(gis.nationCount, sc.nations.count)
            var waste = 0
            var counts = [Int](repeating: 0, count: sc.nations.count)
            for o in gis.ownerMask {
                if o == -2 { waste += 1 }
                else if o >= 0 && Int(o) < counts.count { counts[Int(o)] += 1 }
            }
            XCTAssertGreaterThan(waste, 100, "扩展剧本 \(sid) 应保留史实无人区留白 (-2)，实际 \(waste)")
            XCTAssertGreaterThanOrEqual(counts.min() ?? 0, 8, "扩展剧本 \(sid) 存在过小国家")
        }
    }
}
