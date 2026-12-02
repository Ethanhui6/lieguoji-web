import XCTest
import Foundation
@testable import LieguojiCore

/// v17.9.0（Build 223）MapChart 随时接入工具链 × PNG 去水印颜色聚类矢量化 × GeoJSON/SVG × 分时代自动补全单测（#235 ～ #260）。
final class V179OverhaulTests: XCTestCase {

    /// 1. 核验 MapChart `.txt`/JSON 解析、ISO 中文锚点识别、区域推断与双向导出往返一致（#235 / #255 / #256）。
    func testMapChartConfigParseAndRoundTripExport() throws {
        let sample = #"""
        {
          "title": "欧亚五强测试图",
          "groups": {
            "#c6444b": { "label": "东亚核心", "paths": ["CN", "CN-BJ", "CN-SH"] },
            "#2d6fb2": { "label": "西欧列强", "paths": ["FR", "BE"] },
            "#444d56": { "label": "中欧工业带", "paths": ["DE", "AT"] },
            "#a83226": { "label": "北方巨熊", "paths": ["RU"] }
          }
        }
        """#
        let parsed = try MapChartImporter.parseMapChartConfig(sample).get()
        XCTAssertEqual(parsed.title, "欧亚五强测试图")
        XCTAssertEqual(parsed.format, .mapChartJSON)
        XCTAssertEqual(parsed.regions.count, 4)
        XCTAssertEqual(parsed.region, .world, "横跨东亚与欧洲应自动推断为世界底图")
        XCTAssertFalse(parsed.contentHash.isEmpty)

        // 确定性哈希
        let parsed2 = try MapChartImporter.parseMapChartConfig(sample).get()
        XCTAssertEqual(parsed.contentHash, parsed2.contentHash, "同一 MapChart 配置应产生确定性 FNV64 校验和")

        // 双向导出 .txt 再导入往返一致
        let exported = MapChartImporter.exportMapChartConfig(parsed)
        let reparsed = try MapChartImporter.parseMapChartConfig(exported).get()
        XCTAssertEqual(reparsed.regions.count, parsed.regions.count)
        XCTAssertEqual(Set(reparsed.regions.map(\.colorHex)), Set(parsed.regions.map(\.colorHex)))
    }

    /// 2. 核验内置 8 套精选离线 MapChart 模板全部可无损解析且带真实经纬度锚点（#236）。
    func testEightBuiltInOfflineTemplatesValid() {
        XCTAssertEqual(MapChartImporter.offlineTemplates.count, 8, "应内置 8 套离线精选 MapChart 模板")
        for tpl in MapChartImporter.offlineTemplates {
            let bp = MapChartImporter.loadOfflineTemplate(id: tpl.id)
            XCTAssertNotNil(bp, "离线模板 \(tpl.id) 加载失败")
            XCTAssertGreaterThanOrEqual(bp?.regions.count ?? 0, 6, "模板 \(tpl.id) 至少包含 6 个可玩政区")
            XCTAssertEqual(bp?.format, .offlineTemplate)
            for r in bp?.regions ?? [] {
                XCTAssertNotNil(r.anchorLon, "模板 \(tpl.id) 政区 \(r.code) 缺少经度锚点")
                XCTAssertNotNil(r.anchorLat, "模板 \(tpl.id) 政区 \(r.code) 缺少纬度锚点")
            }
        }
    }

    /// 3. 核验 PNG RGBA 分色成图自动裁除底部「Created with MapChart」水印带、提取独立色块与 3×3 孤点自愈（#237 / #239）。
    func testPNGVectorizationStripsBottomWatermarkAndHealsNoise() throws {
        let w = 120, h = 80
        // 底色：MapChart 浅蓝海洋 RGB(165, 205, 225)
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        func setPx(_ x: Int, _ y: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8) {
            let off = (y * w + x) * 4
            rgba[off] = r; rgba[off + 1] = g; rgba[off + 2] = b; rgba[off + 3] = 255
        }
        for y in 0..<h {
            for x in 0..<w { setPx(x, y, 165, 205, 225) }
        }
        // 大陆 A（朱红）
        for y in 12..<38 { for x in 14..<48 { setPx(x, y, 198, 68, 75) } }
        // 大陆 B（普蓝）
        for y in 18..<52 { for x in 64..<102 { setPx(x, y, 45, 111, 178) } }
        // 故意在底部 7.5% 水印区（y = 75..79）涂亮绿色「Created with MapChart」水印条！
        for y in 74..<80 { for x in 20..<100 { setPx(x, y, 30, 210, 80) } }

        let bp = try MapChartImporter.vectorizeRGBAImage(
            rgba: rgba,
            width: w,
            height: h,
            region: .world,
            title: "合成水印测试图",
            stripWatermark: true,
            targetGridW: 60,
            targetGridH: 40
        ).get()

        XCTAssertEqual(bp.format, .pngColorMap)
        XCTAssertEqual(bp.regions.count, 2, "底部绿色水印带应被完全剥离，仅精确提取 2 块大陆领土（实际 \(bp.regions.count)）")
        XCTAssertEqual(bp.ownerGrid.count, 60 * 40)

        // 单独验证 3×3 拓扑自愈：单像素孤点与 1 像素抗锯齿缝隙应自动修复
        var noisy = [Int16](repeating: 0, count: 25)
        noisy[12] = -1 // 中心 1 像素被 4 个 0 包围的细缝
        let healed = MapChartImporter.healOwnerGrid(noisy, width: 5, height: 5)
        XCTAssertEqual(healed[12], 0, "1 像素抗锯齿细界缝应被邻域众数自愈填平")
    }

    /// 4. 核验通用 GeoJSON 与 SVG `<path>` 政区直接导入（#238）。
    func testGeoJSONAndSVGImport() throws {
        let geoJSON = #"""
        {
          "type": "FeatureCollection",
          "features": [
            { "type": "Feature", "properties": { "ISO_A2": "CN", "name": "China" }, "geometry": { "type": "Polygon", "coordinates": [[[100, 30], [120, 30], [120, 40], [100, 40]]] } },
            { "type": "Feature", "properties": { "ISO_A2": "JP", "name": "Japan" }, "geometry": { "type": "Polygon", "coordinates": [[[135, 34], [141, 34], [141, 38], [135, 38]]] } }
          ]
        }
        """#
        let geoBP = try MapChartImporter.parseGeoJSON(geoJSON).get()
        XCTAssertEqual(geoBP.regions.count, 2)
        XCTAssertEqual(geoBP.regions[0].code, "CN")
        XCTAssertEqual(geoBP.regions[0].label, "中国")

        let svg = #"""
        <svg viewBox="0 0 800 500">
          <path id="FR" fill="#2d6fb2" d="M10 10 L20 20 Z" />
          <path id="DE" fill="#444d56" d="M30 10 L40 20 Z" />
          <path id="BG" fill="none" d="M0 0 L800 500 Z" />
        </svg>
        """#
        let svgBP = try MapChartImporter.parseSVGPaths(svg, region: .europe).get()
        XCTAssertEqual(svgBP.regions.count, 2)
        XCTAssertEqual(svgBP.region, .europe)
    }

    /// 5. 核验分时代智能补全（`EraAutoCompleter`）：同一底图在不同时代自动补全真实国号、政体、宗教、都城、大战略并生成可执行 `HistoricalScenario`（#242–#246）。
    func testEraAutoCompleterAuthenticityAcrossEras() throws {
        let bp = try XCTUnwrap(MapChartImporter.loadOfflineTemplate(id: "mc_world_classic"))

        let preQin = EraAutoCompleter.complete(blueprint: bp, era: .preQin)
        let ww2 = EraAutoCompleter.complete(blueprint: bp, era: .ww2)
        let modern = EraAutoCompleter.complete(blueprint: bp, era: .modern)

        XCTAssertEqual(preQin.nations.first(where: { $0.sourceCode == "CN" })?.name, "大秦帝国")
        XCTAssertEqual(ww2.nations.first(where: { $0.sourceCode == "CN" })?.name, "中华民国")
        XCTAssertEqual(modern.nations.first(where: { $0.sourceCode == "CN" })?.name, "中华人民共和国")

        XCTAssertEqual(ww2.nations.first(where: { $0.sourceCode == "DE" })?.name, "德意志第三帝国")
        XCTAssertEqual(modern.nations.first(where: { $0.sourceCode == "DE" })?.name, "德意志联邦共和国")
        XCTAssertEqual(ww2.nations.first(where: { $0.sourceCode == "RU" })?.name, "苏维埃联盟")
        XCTAssertEqual(modern.nations.first(where: { $0.sourceCode == "RU" })?.name, "俄罗斯联邦")

        // 可直接编译为引擎可执行剧本与 .lieguoji 分享包
        let sc = EraAutoCompleter.buildExecutableScenario(from: ww2)
        XCTAssertEqual(sc.year, 1939)
        XCTAssertEqual(sc.eraOverride, HistoricalEra.ww2.rawValue)
        XCTAssertGreaterThanOrEqual(sc.nations.count, 10)
        XCTAssertNotNil(EraAutoCompleter.exportLieguojiScenarioPack(ww2))
    }

    /// 6. 核验全部 12 大官方剧本均可无损导出标准 MapChart `.txt` 并拥有真实水系覆盖（#250–#253 / #259）。
    func testAllTwelveOfficialScenariosExportMapChartAndHaveRivers() throws {
        XCTAssertEqual(HistoricalScenarios.officialScenarios.count, 12)
        XCTAssertGreaterThanOrEqual(HistoricalGeography.realRivers.count, 85)
        for sc in HistoricalScenarios.officialScenarios {
            let exported = MapChartImporter.exportScenarioAsMapChart(sc)
            let reparsed = try MapChartImporter.parseMapChartConfig(exported).get()
            XCTAssertGreaterThanOrEqual(reparsed.regions.count, min(sc.nations.count, 4), "剧本 \(sc.id) 导出 MapChart 后势力数量异常")
        }
    }
}
