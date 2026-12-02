import XCTest
@testable import LieguojiCore

/// v17.7.0（Build 221）舆图美学复兴 × 4 级缩放 LOD × 自适应微章 × 8 方位零重叠城名排布单测（#177 ～ #209）。
final class V177OverhaulTests: XCTestCase {

    /// 1. 核验宋韵暖宣碧海及 3 套新增古籍海色预设（#177）。
    func testAntiqueOceanPresetsAndWarmDefault() {
        XCTAssertEqual(MapPalette.ocean("warm"), .warmPaper)
        XCTAssertEqual(MapPalette.ocean("unknown_fallback"), .warmPaper)
        XCTAssertEqual(MapPalette.ocean("original"), .original)
        XCTAssertEqual(MapPalette.ocean("qinglv"), .qinglv)
        XCTAssertEqual(MapPalette.ocean("parchment"), .parchment)
        XCTAssertEqual(MapPalette.ocean("inkSea"), .inkSea)
        let distinct = Set([
            MapPalette.Ocean.warmPaper.deep.r,
            MapPalette.Ocean.qinglv.deep.r,
            MapPalette.Ocean.parchment.deep.r,
            MapPalette.Ocean.inkSea.deep.r,
            MapPalette.Ocean.original.deep.r,
        ])
        XCTAssertEqual(distinct.count, 5, "5 套海面预设应具有清晰区隔的深海色调")
    }

    /// 2. 核验 4 级缩放 LOD、滞回带防闪烁与 L3/L4 国名底纹退让上限（#187 / #191 / #201）。
    func testFourLevelZoomLODAndHysteresis() {
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 0.60), .l1Global)
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 1.25), .l2Regional)
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 2.40), .l3Theater)
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 4.00), .l4Tactical)

        // 滞回区间防抖：从 L1 略过 0.95 到 0.99 仍保持 L1，直到 1.05 才稳定切入 L2
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 0.99, previous: .l1Global), .l1Global)
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 1.06, previous: .l1Global), .l2Regional)
        // 从 L2 略退至 0.90 仍保持 L2，避免双指微颤引发文字闪现
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 0.90, previous: .l2Regional), .l2Regional)
        XCTAssertEqual(MapLODLayout.ZoomLOD.resolve(scale: 0.84, previous: .l2Regional), .l1Global)

        // L3/L4 国名退居宣纸底纹
        XCTAssertLessThanOrEqual(MapLODLayout.ZoomLOD.l3Theater.nationWatermarkAlphaCap, 0.35)
        XCTAssertLessThanOrEqual(MapLODLayout.ZoomLOD.l4Tactical.nationWatermarkAlphaCap, 0.25)
    }

    /// 3. 核验屏幕空间自适应城池微章半径：远近任意倍率皆精致克制，绝不放大成巨大圆盘（#183）。
    func testAdaptiveEmblemRadiusBoundedAcrossExtremeZoom() {
        for scale: Float in [0.35, 0.9, 1.8, 3.5, 8.0] {
            let capR = MapLODLayout.adaptiveEmblemRadiusPx(tier: .capital, scale: scale)
            let seatR = MapLODLayout.adaptiveEmblemRadiusPx(tier: .provinceSeat, scale: scale)
            let townR = MapLODLayout.adaptiveEmblemRadiusPx(tier: .county, scale: scale)
            XCTAssertGreaterThan(capR, seatR)
            XCTAssertGreaterThan(seatR, townR)
            XCTAssertLessThanOrEqual(capR, 10.0, "高倍放大下帝都微章半径必须封顶 ≤10pt（实际 \(capR)pt），彻底告别巨大圆饼")
            XCTAssertGreaterThanOrEqual(townR, 2.5)
        }
    }

    /// 4. 核验 O(1) 动态网格 + 8 方位城名避让：120 座密集城池排布严格零文字重叠、与国名预占盒零冲突，且支持三档图例密度（#188 / #192 / #198）。
    func testEightDirectionSmartLayoutZeroOverlapAndDensityTiers() {
        var candidates = [MapLODLayout.CityCandidate]()
        for i in 0..<120 {
            let col = Float(i % 12)
            let row = Float(i / 12)
            let sx = 42.0 + col * 32.0 + (row.truncatingRemainder(dividingBy: 2) * 14.0)
            let sy = 56.0 + row * 38.0
            let tier: MapLODLayout.CityTier = (i % 15 == 0) ? .capital : ((i % 4 == 0) ? .provinceSeat : .county)
            let r = MapLODLayout.adaptiveEmblemRadiusPx(tier: tier, scale: 3.6)
            candidates.append(MapLODLayout.CityCandidate(
                id: i,
                screenX: sx,
                screenY: sy,
                textWidthPx: tier == .capital ? 42.0 : 32.0,
                textHeightPx: tier == .capital ? 12.5 : 10.5,
                emblemRadiusPx: r,
                tier: tier,
                priority: Float(1000 - i),
                forceShow: false
            ))
        }
        let nationRect = MapLODLayout.ScreenRect(minX: 160, maxX: 280, minY: 160, maxY: 200)

        let placedStd = MapLODLayout.placeLabels(
            candidates: candidates,
            preoccupied: [nationRect],
            viewportWidth: 430,
            viewportHeight: 932,
            lod: .l4Tactical,
            density: .standard,
            clearancePx: 4.0
        )
        XCTAssertGreaterThan(placedStd.count, 20, "L4 特写下应合理排布丰富且无重叠的城名")

        // 严格两两零重叠 & 与预占国名盒零冲突
        for i in 0..<placedStd.count {
            XCTAssertFalse(placedStd[i].rect.intersects(nationRect), "城名不得压盖预占国名盒")
            for j in (i + 1)..<placedStd.count {
                XCTAssertFalse(
                    placedStd[i].rect.intersects(placedStd[j].rect),
                    "检测到两城名重叠：\(placedStd[i].id) vs \(placedStd[j].id)"
                )
            }
        }
        // 验证确实使用了多方位避让（不仅限于正北 0）
        let distinctAnchors = Set(placedStd.map(\.anchorIndex))
        XCTAssertGreaterThan(distinctAnchors.count, 1, "密集城群应自动启用八方位智能错峰锚点")

        // 三档图例密度递增验证
        let placedMin = MapLODLayout.placeLabels(candidates: candidates, preoccupied: [nationRect], viewportWidth: 430, viewportHeight: 932, lod: .l3Theater, density: .minimal)
        let placedDet = MapLODLayout.placeLabels(candidates: candidates, preoccupied: [nationRect], viewportWidth: 430, viewportHeight: 932, lod: .l3Theater, density: .detailed)
        XCTAssertLessThanOrEqual(placedMin.count, placedDet.count, "极简赏图城名数应少于或等于详尽战略")
    }
}
