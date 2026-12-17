import Foundation

/// 43.4.6 (Build 745) 标注布局、同帧军标投影复用、指令条飘字避让与竖屏留白回归探针。
@main
enum MapAnnotation745Probe {
    typealias Box = MapLODLayout.ScreenRect

    static func main() {
        var assertions = 0
        testDynamicCommandBannerFloatAvoidance(assertions: &assertions)
        testSameFrameTroopProjectionLockstep(assertions: &assertions)
        testDenseMountainAndMilitaryClustering(assertions: &assertions)
        testPortraitFolioFramingAndAspectPreservation(assertions: &assertions)
        testCleanMapAndLandscapeRegression(assertions: &assertions)
        print("MapAnnotation745Probe PASSED: \(assertions) assertions verified across banner avoidance, 240-frame lockstep, mountain clusters & portrait framing.")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        assertions: inout Int,
        line: UInt = #line
    ) {
        assertions += 1
        if !condition() {
            fatalError("MapAnnotation745Probe FAILED (line \(line)): \(message())")
        }
    }

    /// 验证：新出现的顶部指令条（如行军/选目标/编辑提示使 top 从 48 增至 108）或底部栏升高时，
    /// 飘字立即被拦截；指令条收起后恢复可用；自身军标占位不误杀本方飘字。
    private static func testDynamicCommandBannerFloatAvoidance(assertions: inout Int) {
        let portrait = CGSize(width: 390, height: 844)
        var layout = MapAnnotationLayout()

        // 1. 常态顶栏（48pt）+ 底栏（82pt），并在 (195, 92) 处放置一支部队标记
        layout.begin()
        layout.marker(x: 195, y: 92, size: 22, viewport: portrait, badge: true)
        let changed1 = layout.finish(viewport: portrait, chrome: MapHUDLayout(mode: .visible, top: 48, bottom: 82))
        expect(changed1, "initial layout finish should report changed", assertions: &assertions)

        // 位于 y=66..96 的飘字在常态顶栏（48pt）下方应允许显示（且不被 troop marker 自身占位误杀）
        let upperFloat = CGRect(x: 145, y: 66, width: 100, height: 30)
        expect(layout.allowsFloat(upperFloat), "float below standard top bar should be allowed", assertions: &assertions)

        // 2. 新指令条弹出：top 升至 108pt
        layout.begin()
        layout.marker(x: 195, y: 92, size: 22, viewport: portrait, badge: true)
        let changed2 = layout.finish(viewport: portrait, chrome: MapHUDLayout(mode: .visible, top: 108, bottom: 82))
        expect(changed2, "raising command banner height must invalidate layout", assertions: &assertions)
        expect(!layout.allowsFloat(upperFloat), "float colliding with newly appeared command banner must be rejected", assertions: &assertions)

        // 位于指令条下方的安全飘字仍允许
        let safeFloat = CGRect(x: 145, y: 120, width: 100, height: 30)
        expect(layout.allowsFloat(safeFloat), "float below command banner should remain allowed", assertions: &assertions)

        // 底部栏升高（例如展开额外工具条至 144pt）时，底部附近飘字必须被拦下
        let nearBottomFloat = CGRect(x: 145, y: 688, width: 100, height: 30)
        expect(layout.allowsFloat(nearBottomFloat), "float above 82pt dock should pass", assertions: &assertions)
        layout.begin()
        _ = layout.finish(viewport: portrait, chrome: MapHUDLayout(mode: .visible, top: 108, bottom: 144))
        expect(!layout.allowsFloat(nearBottomFloat), "float colliding with raised bottom bar must be rejected", assertions: &assertions)

        // 3. 净图 expandOnly 模式：仅右上角展开芯片（x >= w-94, y <= 54）避让，顶部左侧飘字放行
        layout.begin()
        _ = layout.finish(viewport: portrait, chrome: MapHUDLayout(mode: .expandOnly, top: 0, bottom: 0))
        expect(!layout.allowsFloat(CGRect(x: 310, y: 12, width: 64, height: 26)), "expand chip must reject float in expandOnly mode", assertions: &assertions)
        expect(layout.allowsFloat(CGRect(x: 40, y: 16, width: 90, height: 26)), "top-left float should pass in expandOnly mode", assertions: &assertions)

        // 4. 非法矩形保护
        expect(!layout.allowsFloat(.null), "null rect rejected", assertions: &assertions)
        expect(!layout.allowsFloat(.zero), "empty rect rejected", assertions: &assertions)
        expect(!layout.allowsFloat(CGRect(x: CGFloat.nan, y: 200, width: 60, height: 24)), "NaN rect rejected", assertions: &assertions)
    }

    /// 验证：连续 240 帧平移、缩放、旋转、俯仰中，同帧军标投影与独立 camera.screenDelta 完全逐像素一致（0px 漂移）。
    private static func testSameFrameTroopProjectionLockstep(assertions: inout Int) {
        let viewport = CGSize(width: 390, height: 844)
        let armies: [(id: Int, wx: Float, wy: Float, sx: Float, sy: Float, sel: Bool)] = (0..<24).map { i in
            (i, 620 + Float(i % 6) * 18, 410 + Float(i / 6) * 14, Float((i % 3) - 1) * 0.25, Float((i % 2)) * -0.18, i == 0)
        }

        for frame in 0..<240 {
            let t = Double(frame) / 240.0
            let scale = 1.2 + t * 8.5
            let heading = sin(t * .pi * 2) * 0.45
            let pitch = MapCamera.tabletopPitch(at: scale)
            let cam = MapCamera(centerX: 660 + cos(t * 6) * 28, centerY: 430 + sin(t * 5) * 20, scale: scale)
                .oriented(heading: heading, pitch: pitch)
            let icon: Float = 20

            var layout = MapAnnotationLayout()
            layout.begin()
            var projected = [MapAnnotationLayout.ProjectedTroop]()
            projected.reserveCapacity(armies.count)
            for a in armies {
                let sz = a.sel ? icon * 1.3 : icon
                guard let p = MapAnnotationLayout.projectTroop(
                    spriteIdx: a.id, worldX: a.wx, worldY: a.wy,
                    spreadX: a.sx, spreadY: a.sy, markerSize: sz,
                    camera: cam, viewport: viewport
                ) else {
                    fatalError("valid troop projection failed at frame \(frame)")
                }
                projected.append(p)
                if p.inViewport {
                    layout.marker(x: p.sx, y: p.sy, size: p.markerSize, viewport: viewport, badge: a.sel)
                }
                // 与直接数学投影逐点核对，确保标注占位和军牌坐标 0px 漂移
                let direct = cam.screenDelta(Double(a.wx) - cam.centerX, Double(a.wy) - cam.centerY)
                let ex = Float(viewport.width) * 0.5 + Float(direct.x) + a.sx * sz
                let ey = Float(viewport.height) * 0.5 + Float(direct.y) + a.sy * sz
                expect(abs(p.sx - ex) < 1e-4 && abs(p.sy - ey) < 1e-4, "projection drift at frame \(frame) army \(a.id)", assertions: &assertions)
            }
            _ = layout.finish(viewport: viewport, chrome: MapHUDLayout(mode: .visible, top: 54, bottom: 84))
            expect(projected.count == armies.count, "all armies projected at frame \(frame)", assertions: &assertions)
        }
    }

    /// 验证：密集山地军标（20a）和军事视图（20e）的聚类半径与退让间距随拥挤度平滑增长，且绝不削弱选中单位优先级。
    private static func testDenseMountainAndMilitaryClustering(assertions: inout Int) {
        let sparseNormal = MapAnnotationLayout.denseClusterRadius(scale: 2.0, military: false, visibleUnits: 6)
        let denseNormal = MapAnnotationLayout.denseClusterRadius(scale: 2.0, military: false, visibleUnits: 44)
        expect(denseNormal > sparseNormal + 10, "dense mountain cluster should widen normal merge radius", assertions: &assertions)

        let sparseMil = MapAnnotationLayout.denseClusterRadius(scale: 2.0, military: true, visibleUnits: 6)
        let denseMil = MapAnnotationLayout.denseClusterRadius(scale: 2.0, military: true, visibleUnits: 44)
        expect(denseMil > sparseMil + 8, "dense mountain cluster should widen military merge radius", assertions: &assertions)

        let closeMil = MapAnnotationLayout.denseClusterRadius(scale: 8.0, military: true, visibleUnits: 44)
        expect(closeMil < denseMil, "zooming in close should relax cluster radius so units separate cleanly", assertions: &assertions)

        // 选中单位始终保持最小退让（优先显示），密集普通牌加大间距减少重叠
        expect(MapAnnotationLayout.mountainBadgePadding(visibleUnits: 40, military: false, priority: 2) == 1, "selected badge keeps tightest priority", assertions: &assertions)
        expect(MapAnnotationLayout.mountainBadgePadding(visibleUnits: 40, military: false, priority: 0) >= 6, "dense normal badges widen clearance", assertions: &assertions)
        expect(MapAnnotationLayout.mountainBadgePadding(visibleUnits: 40, military: true, priority: 0) >= 5, "dense military badges widen clearance", assertions: &assertions)
        expect(MapAnnotationLayout.mountainBadgePadding(visibleUnits: 6, military: true, priority: 0) == 3, "sparse badges keep default clearance", assertions: &assertions)
    }

    /// 验证：竖屏全图（04d，390x844 与 430x932 看 1600x900 横向地图）保留原地图比例，
    /// 裁剪过大上下空白纸边，且标题安全区位于顶栏与底栏之间。
    private static func testPortraitFolioFramingAndAspectPreservation(assertions: inout Int) {
        for vp in [CGSize(width: 390, height: 844), CGSize(width: 430, height: 932)] {
            let mapW: Float = 1600, mapH: Float = 900
            let fit = MapCamera.fit(map: (Double(mapW), Double(mapH)), viewport: (Double(vp.width), Double(vp.height)))
            let scale = Float(fit.scale)
            // 模拟原始 ScrollMountLayout.bands 计算得到的竖屏全图巨大上下留白（~317pt）
            let chartW = mapW * scale, chartH = mapH * scale
            let rawX = max(10, (Float(vp.width) - chartW) * 0.5 - 5.5)
            let rawY = max(10, (Float(vp.height) - chartH) * 0.5 - 5.5)
            let rawBands = SIMD4<Float>(rawX, rawY, 1, 1)

            // 确认原始横向比例保持不变
            expect(abs((chartW / chartH) - (mapW / mapH)) < 1e-4, "map aspect ratio must stay exact", assertions: &assertions)
            expect(rawY > 250, "raw portrait top/bottom paper slab should indeed be oversized (>250pt)", assertions: &assertions)

            let chrome = MapHUDLayout(mode: .visible, top: 96, bottom: 92)
            let framed = MapAnnotationLayout.portraitFraming(
                rawBands: rawBands, mapWidth: mapW, mapHeight: mapH,
                scale: scale, viewport: vp, chrome: chrome
            )
            expect(framed.bands.x == rawBands.x, "horizontal paper width preserved", assertions: &assertions)
            expect(framed.bands.y < rawBands.y * 0.35, "oversized portrait vertical paper band trimmed cleanly, got \(framed.bands.y) vs \(rawBands.y)", assertions: &assertions)
            expect(framed.bands.y >= 18, "portrait vertical paper keeps visible folio rim", assertions: &assertions)
            expect(framed.bands.z == 1 && framed.bands.w == 1, "folio ruling and reveal preserved", assertions: &assertions)
            expect(framed.titleSafeTop >= 100, "title safe top clears top HUD", assertions: &assertions)
            expect(framed.titleSafeBottom <= Float(vp.height) - 96, "title safe bottom clears dock", assertions: &assertions)
            expect(framed.opticalCenterY > framed.titleSafeTop && framed.opticalCenterY < framed.titleSafeBottom, "optical center inside safe zone", assertions: &assertions)
        }

        // 横屏不裁剪原有纸边
        let landscape = CGSize(width: 844, height: 390)
        let rawWide = SIMD4<Float>(24, 18, 1, 1)
        let wideFramed = MapAnnotationLayout.portraitFraming(
            rawBands: rawWide, mapWidth: 1600, mapHeight: 900,
            scale: 0.39, viewport: landscape, chrome: MapHUDLayout(mode: .visible, top: 47, bottom: 0)
        )
        expect(wideFramed.bands == rawWide, "landscape bands untouched", assertions: &assertions)
    }

    /// 验证横屏侧栏和无 HUD 净图下的既有避让规则零回归。
    private static func testCleanMapAndLandscapeRegression(assertions: inout Int) {
        let wide = CGSize(width: 844, height: 390)
        var layout = MapAnnotationLayout()
        layout.begin()
        _ = layout.finish(viewport: wide, chrome: MapHUDLayout(mode: .visible, top: 47, bottom: 0))
        expect(!layout.allowsFloat(CGRect(x: 10, y: 120, width: 60, height: 24)), "landscape left rail must reject floats", assertions: &assertions)
        expect(layout.allowsFloat(CGRect(x: 80, y: 120, width: 80, height: 24)), "landscape interior accepts floats", assertions: &assertions)

        layout.begin()
        _ = layout.finish(viewport: wide, chrome: MapHUDLayout(mode: .hidden, top: 0, bottom: 0))
        expect(layout.allowsFloat(CGRect(x: 10, y: 12, width: 80, height: 24)), "hidden HUD allows edge floats", assertions: &assertions)
    }
}
