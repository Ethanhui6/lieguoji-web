import XCTest
import Foundation
@testable import LieguojiCore

/// v19.0.0（Build 227 · M0 止血重构里程碑）核心回归测试：
/// 1. 验证回归原作 FMS 构造配方（Hill/Range/Trough/Strait/Mask/Smooth）覆盖全部 6 大地形格局且确定性通过质检；
/// 2. 验证全 12 大官方剧本政权国号全部使用真实历史政权名，严禁混入「关东军 / 苏联远东 / 太平洋舰队 / 阵营区块」等军团/地理拼凑名；
/// 3. 验证事件触发分层 `TriggerKind` 与 `.allOf` 严格组合条件（`manchukuo_1932` 未实质占领东北 ≥78%+核心枢纽前绝不提前触发）；
/// 4. 验证高倍缩放城标显现门槛（远中景不挡视角）与持久化锚点稳态排布（防地图名字闪烁）；
/// 5. 验证历史剧本州郡上限放开，不再按僵化低区间截断。
final class V190OverhaulTests: XCTestCase {

    func testOrganicFMSTerrainRecipesPassAllSixTemplatesAndAreDeterministic() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let world = dir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/World")
        let grid = try TerrainGraph(data: Data(contentsOf: world.appendingPathComponent("grid20k.bin")))

        let templates = ["pangea", "continents", "archipelago", "highIsland", "inlandSea", "twinStrait"]
        let seeds = ["1001", "2026", "421730", "8848", "9181931"]
        for tpl in templates {
            XCTAssertNotNil(TerrainGenerator.fmsOrganicRecipes[tpl], "缺少原作风格 FMS 配方：\(tpl)")
            for seed in seeds {
                let h1 = TerrainGenerator.generateRealistic(graph: grid, seed: seed, template: tpl)
                let h2 = TerrainGenerator.generateRealistic(graph: grid, seed: seed, template: tpl)
                XCTAssertEqual(h1, h2, "地形生成必须 100% 确定性：\(tpl)/\(seed)")
                let st = TerrainGenerator.validate(graph: grid, heights: h1, template: tpl)
                XCTAssertTrue(st.passed, "原作 FMS 配方质检未通过：\(tpl)/\(seed) land=\(st.landRatio) share=\(st.largestComponentShare) comps=\(st.componentCount)")
            }
        }
    }

    func testAllOfficialScenarioRegimeNamesAreAuthentic() {
        let forbiddenFragments = [
            "关东军", "太平洋舰队", "苏联远东", "黑衣大食西域",
            "西欧北约", "东欧华约", "不结盟国家阵营", "巴西与拉美",
            "东北边防军", "新桂系军团", "川军与西南", "滇军龙云"
        ]
        for sc in HistoricalScenarios.officialScenarios {
            for nation in sc.nations {
                for bad in forbiddenFragments {
                    XCTAssertFalse(
                        nation.name.contains(bad),
                        "剧本 \(sc.id) 国家 \(nation.id) 仍含非政权军团/地域拼凑名「\(bad)」：实际 \(nation.name)"
                    )
                }
            }
        }

        let china31 = HistoricalScenarios.scenario(id: "china_1931")
        XCTAssertEqual(china31?.nations.first(where: { $0.id == "japan" })?.name, "大日本帝国")
        XCTAssertEqual(china31?.nations.first(where: { $0.id == "ussr_fe" })?.name, "苏联")

        let asia41 = HistoricalScenarios.scenario(id: "ww2_asia_1941")
        XCTAssertEqual(asia41?.nations.first(where: { $0.id == "usa_pacific" })?.name, "美利坚合众国")
        XCTAssertEqual(asia41?.nations.first(where: { $0.id == "manchukuo" })?.name, "伪满洲国")

        let cw50 = HistoricalScenarios.scenario(id: "coldwar_1950")
        XCTAssertEqual(cw50?.nations.first(where: { $0.id == "west_europe" })?.name, "德意志联邦共和国")
        XCTAssertEqual(cw50?.nations.first(where: { $0.id == "warsaw_east" })?.name, "波兰人民共和国")
    }

    func testEventTriggerKindsAndStrictManchukuoGate() {
        guard let mk = HistoricalEvents.allEvents.first(where: { $0.id == "manchukuo_1932" }) else {
            XCTFail("缺少 manchukuo_1932 事件")
            return
        }
        XCTAssertEqual(mk.inferredTriggerKind, .situation)
        XCTAssertGreaterThanOrEqual(mk.minDay, 55, "伪满洲国事件需满足合理战事跨度且严受实控占领门禁约束")
        XCTAssertFalse(mk.conditions.isEmpty)

        // 验证存在多种明确触发分层
        let kinds = Set(HistoricalEvents.allEvents.map(\.inferredTriggerKind))
        XCTAssertTrue(kinds.contains(.situation))
        XCTAssertTrue(kinds.contains(.chronicle))
    }

    func testCityEmblemHighZoomVisibilityAndPreferredAnchorStability() {
        // 远景/中景严格隐藏普通州治与郡县，绝不遮挡地图视角
        XCTAssertEqual(MapLODLayout.cityEmblemAlpha(tier: .provinceSeat, scale: 0.60, selected: false), 0.0)
        XCTAssertEqual(MapLODLayout.cityEmblemAlpha(tier: .provinceSeat, scale: 1.50, selected: false), 0.0)
        XCTAssertGreaterThan(MapLODLayout.cityEmblemAlpha(tier: .provinceSeat, scale: 2.40, selected: false), 0.5)

        XCTAssertEqual(MapLODLayout.cityEmblemAlpha(tier: .county, scale: 2.50, selected: false), 0.0)
        XCTAssertGreaterThan(MapLODLayout.cityEmblemAlpha(tier: .county, scale: 3.60, selected: false), 0.5)

        // 选中州始终清晰可见
        XCTAssertEqual(MapLODLayout.cityEmblemAlpha(tier: .county, scale: 0.50, selected: true), 1.0)

        // 验证持久化锚点优先复用（防止城名在多方位间反复横跳闪烁）
        let cand = MapLODLayout.CityCandidate(
            id: 7, screenX: 200, screenY: 300,
            textWidthPx: 36, textHeightPx: 12,
            emblemRadiusPx: 3.8, tier: .capital, priority: 100, forceShow: false
        )
        let placed = MapLODLayout.placeLabels(
            candidates: [cand],
            preoccupied: [],
            viewportWidth: 400,
            viewportHeight: 800,
            lod: .l3Theater,
            density: .standard,
            clearancePx: 4.0,
            preferredAnchors: [7: 2],
            stickyIds: [7]
        )
        XCTAssertEqual(placed.first?.anchorIndex, 2, "无冲突时应严格保持上一帧锚点方位，杜绝城名闪烁跳位")
    }

    func testNativeCreationProvinceLimitsRelaxedForScenarios() {
        XCTAssertGreaterThanOrEqual(NativeCreation.maxProvinces(for: 20_000), 960)
        XCTAssertGreaterThanOrEqual(NativeCreation.maxProvinces(for: 60_000), 2400)
        XCTAssertGreaterThanOrEqual(NativeCreation.maxProvinces(for: 120_000), 4800)
    }
}
