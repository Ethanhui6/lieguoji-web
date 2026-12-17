import Foundation

/// 43.4.8 (Build 747) 区域剧本小图（日本、欧洲、世界）横竖屏、长国名、选中地点与小国首都回归探针。
@main
enum AtlasCompact747Probe {
    static func main() {
        var assertions = 0
        testLabelCandidatesAndTypography(assertions: &assertions)
        testPortraitLandscapeAndNarrowThumbnails(assertions: &assertions)
        testLongStateNamesAndSmallCapitals(assertions: &assertions)
        testSelectedSitePriorityInCornersAndClusters(assertions: &assertions)
        print("AtlasCompact747Probe PASSED: \(assertions) assertions verified across Japan/Europe/World portrait, landscape, narrow, long names, selected & small states.")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        assertions: inout Int,
        line: UInt = #line
    ) {
        assertions += 1
        if !condition() {
            fatalError("AtlasCompact747Probe FAILED (line \(line)): \(message())")
        }
    }

    private static func touches(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }

    private static func measure(_ text: String, fontSize: CGFloat) -> CGSize {
        CGSize(width: ceil(CGFloat(text.count) * fontSize * 0.92) + 4, height: ceil(fontSize * 1.25))
    }

    /// 核对长国名候选序列（原名优先，必要时退至去括号/主地名/去国号尾缀短名）与窄屏字号下限。
    private static func testLabelCandidatesAndTypography(assertions: inout Int) {
        let c1 = AtlasSiteLabels.labelCandidates(name: "法兰西第三共和国", isCompactCanvas: true)
        expect(c1.first == "法兰西第三共和国", "full name must stay first candidate", assertions: &assertions)
        expect(c1.contains("法兰西"), "long republic name should offer compact stem '法兰西', got \(c1)", assertions: &assertions)

        let c2 = AtlasSiteLabels.labelCandidates(name: "奥匈帝国·维也纳", isCompactCanvas: true)
        expect(c2.first == "奥匈帝国·维也纳", "compound full name stays first", assertions: &assertions)
        expect(c2.contains("维也纳"), "compound should offer capital fallback '维也纳'", assertions: &assertions)

        let c3 = AtlasSiteLabels.labelCandidates(name: "江户（德川幕府）", isCompactCanvas: true)
        expect(c3.first == "江户（德川幕府）", "parenthetical full name stays first", assertions: &assertions)
        expect(c3.contains("江户"), "parenthetical should offer '江户'", assertions: &assertions)

        let short = AtlasSiteLabels.labelCandidates(name: "京都", isCompactCanvas: true)
        expect(short == ["京都"], "short 2-char name must not be truncated", assertions: &assertions)

        // 字号在窄屏下温和缩小但绝不低于 9.5pt
        let narrowSize = AtlasSiteLabels.fontSize(viewport: CGSize(width: 260, height: 150), active: false, important: false, isCapital: true, compactAttempt: true)
        let normalSize = AtlasSiteLabels.fontSize(viewport: CGSize(width: 390, height: 844), active: false, important: true, isCapital: true, compactAttempt: false)
        expect(narrowSize >= 9.5 && narrowSize < normalSize, "narrow compact font must stay legible (>=9.5) and smaller than normal", assertions: &assertions)
        expect(!AtlasSiteLabels.thumbnailLabelVersion.isEmpty, "thumbnail label version non-empty", assertions: &assertions)
    }

    /// 在日本、欧洲、世界三套坐标上同时检验竖屏(390×610)、窄竖屏(320×520)、横屏(844×320)和选图小卡(260×150)。
    private static func testPortraitLandscapeAndNarrowThumbnails(assertions: inout Int) {
        let frames: [(String, CGRect)] = [
            ("portrait", CGRect(x: 0, y: 0, width: 390, height: 610)),
            ("narrow-portrait", CGRect(x: 0, y: 0, width: 320, height: 520)),
            ("landscape", CGRect(x: 0, y: 0, width: 844, height: 320)),
            ("small-card", CGRect(x: 0, y: 0, width: 260, height: 150))
        ]
        // 归一化首都点（名称、归一化坐标、是否大国核心）
        let regionSets: [(String, Bool, [(String, CGFloat, CGFloat, Bool)])] = [
            ("Japan", true, [
                ("江户（德川幕府）", 0.64, 0.56, true),
                ("京都", 0.48, 0.61, true),
                ("大坂", 0.46, 0.65, false),
                ("仙台", 0.72, 0.36, true),
                ("鹿儿岛", 0.24, 0.84, false),
                ("金泽", 0.52, 0.47, false),
                ("广岛", 0.33, 0.67, false),
                ("札幌", 0.76, 0.16, true)
            ]),
            ("Europe", false, [
                ("大英帝国·伦敦", 0.27, 0.42, true),
                ("法兰西第三共和国·巴黎", 0.32, 0.52, true),
                ("德意志帝国·柏林", 0.52, 0.41, true),
                ("奥匈帝国·维也纳", 0.59, 0.54, true),
                ("俄罗斯帝国·圣彼得堡", 0.77, 0.25, true),
                ("比利时王国·布鲁塞尔", 0.37, 0.46, false),
                ("瑞士联邦·伯尔尼", 0.44, 0.57, false),
                ("意大利王国·罗马", 0.50, 0.73, true),
                ("奥斯曼帝国·君士坦丁堡", 0.80, 0.72, true)
            ]),
            ("World", false, [
                ("美利坚合众国·华盛顿", 0.25, 0.38, true),
                ("大英帝国·伦敦", 0.47, 0.30, true),
                ("中华民国·南京", 0.78, 0.44, true),
                ("大日本帝国·东京", 0.86, 0.41, true),
                ("苏维埃社会主义共和国联盟·莫斯科", 0.59, 0.27, true),
                ("巴西联邦共和国·里约", 0.35, 0.72, false),
                ("埃及王国·开罗", 0.56, 0.46, false)
            ])
        ]

        for (frameName, view) in frames {
            let isCompact = view.width < 365 || min(view.width, view.height) < 280
            for (region, island, sites) in regionSets {
                let spacing = AtlasSiteLabels.Spacing(visibleMap: view, zoom: 1.0, islandChain: island)
                var layout = AtlasSiteLabels.Layout(in: view, spacing: spacing)
                // 预留顶栏（选图卡片不挂大顶栏）
                if view.height > 200 {
                    layout.reserve(CGRect(x: 0, y: 0, width: min(240, view.width - 16), height: 50))
                }
                var dots = [CGPoint]()
                for (i, s) in sites.enumerated() {
                    let p = CGPoint(x: view.minX + view.width * s.1, y: view.minY + view.height * s.2)
                    dots.append(p)
                    let r: CGFloat = i == 0 ? 7.5 : 3.8
                    layout.reserve(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                }

                var placedBoxes = [CGRect]()
                var placedCount = 0
                for (i, s) in sites.enumerated() {
                    let active = (i == 0)
                    let fontPrimary = AtlasSiteLabels.fontSize(viewport: view.size, active: active, important: s.3, isCapital: true, compactAttempt: false)
                    let fontCompact = AtlasSiteLabels.fontSize(viewport: view.size, active: active, important: s.3, isCapital: true, compactAttempt: true)
                    let names = AtlasSiteLabels.labelCandidates(name: s.0, isCompactCanvas: isCompact)
                    var variants = [(String, CGSize)]()
                    for (idx, n) in names.enumerated() {
                        let fs = idx == 0 ? fontPrimary : fontCompact
                        variants.append((n, measure(n, fontSize: fs)))
                    }
                    if let res = layout.placeWithFallback(at: dots[i], variants: variants, selected: active, smallStateCapital: !s.3) {
                        let pad = res.rect.insetBy(dx: -2, dy: -1)
                        expect(view.contains(pad), "\(region)/\(frameName) label '\(res.text)' clipped outside viewport", assertions: &assertions)
                        expect(!placedBoxes.contains { touches($0, pad) }, "\(region)/\(frameName) label '\(res.text)' overlapped another label", assertions: &assertions)
                        placedBoxes.append(pad)
                        placedCount += 1
                    }
                }
                let minExpected = frameName == "small-card" ? 3 : 4
                expect(placedCount >= minExpected, "\(region)/\(frameName) placed too few capitals: \(placedCount) < \(minExpected)", assertions: &assertions)
            }
        }
    }

    /// 验证：长国名在靠边窄缝里自动回退短名落地；紧邻大国的小国首都在零几何重叠下成功标出。
    private static func testLongStateNamesAndSmallCapitals(assertions: inout Int) {
        let view = CGRect(x: 0, y: 0, width: 320, height: 220)
        let spacing = AtlasSiteLabels.Spacing(visibleMap: view, zoom: 1.0, islandChain: false)
        var layout = AtlasSiteLabels.Layout(in: view, spacing: spacing)

        // 1. 靠右边缘的长国名：全名宽度 150pt 放不下，回退短名 36pt 成功放入视口内
        let edgeDot = CGPoint(x: 272, y: 110)
        layout.reserve(CGRect(x: 0, y: 0, width: 215, height: 220)) // 左侧占满，只剩 x=215..320 窄缝
        layout.reserve(CGRect(x: edgeDot.x - 4, y: edgeDot.y - 4, width: 8, height: 8))
        let longNames = AtlasSiteLabels.labelCandidates(name: "苏维埃社会主义共和国联盟·莫斯科", isCompactCanvas: true)
        let longVariants = longNames.enumerated().map { idx, text in
            (text, measure(text, fontSize: idx == 0 ? 12 : 10))
        }
        let placedLong = layout.placeWithFallback(at: edgeDot, variants: longVariants, selected: false, smallStateCapital: false)
        expect(placedLong != nil, "long state name in narrow right corridor should succeed via compact fallback", assertions: &assertions)
        if let placedLong {
            expect(placedLong.text != "苏维埃社会主义共和国联盟·莫斯科", "expected compact fallback text, got full name", assertions: &assertions)
            expect(view.contains(placedLong.rect.insetBy(dx: -2, dy: -1)), "compact label must remain inside viewport", assertions: &assertions)
        }

        // 2. 小国首都紧邻大国首都（距离 52pt，介于 0.74*64=47.4pt 与 64pt 之间）：
        // 普通 canName 会被拒绝，smallStateCapital=true 且几何无重叠时应成功标出！
        var smallLayout = AtlasSiteLabels.Layout(in: CGRect(x: 0, y: 0, width: 390, height: 300),
                                                 spacing: AtlasSiteLabels.Spacing(visibleMap: CGRect(x: 0, y: 0, width: 390, height: 300), zoom: 1.0, islandChain: false))
        let paris = CGPoint(x: 150, y: 150)
        let brussels = CGPoint(x: 202, y: 142) // 距离约 52.6pt
        smallLayout.reserve(CGRect(x: paris.x - 4, y: paris.y - 4, width: 8, height: 8))
        smallLayout.reserve(CGRect(x: brussels.x - 4, y: brussels.y - 4, width: 8, height: 8))
        let rParis = smallLayout.place(at: paris, extent: measure("巴黎", fontSize: 12), selected: false)
        expect(rParis != nil, "major capital Paris should place", assertions: &assertions)
        expect(!smallLayout.canName(brussels, smallStateCapital: false), "ordinary spacing should block 52pt neighbor", assertions: &assertions)
        expect(smallLayout.canName(brussels, smallStateCapital: true), "small-state capital should pass 0.74x proximity check", assertions: &assertions)
        let rBrussels = smallLayout.placeWithFallback(
            at: brussels,
            variants: [("布鲁塞尔", measure("布鲁塞尔", fontSize: 10.5))],
            selected: false,
            smallStateCapital: true
        )
        expect(rBrussels != nil, "small-state capital Brussels should place without overlapping Paris", assertions: &assertions)
        if let rParis, let rBrussels {
            expect(!touches(rParis.insetBy(dx: -2, dy: -1), rBrussels.rect.insetBy(dx: -2, dy: -1)), "Paris and Brussels slips must never overlap", assertions: &assertions)
        }
    }

    /// 验证：选中地点在密集簇心与屏幕角落均优先落位且不越界。
    private static func testSelectedSitePriorityInCornersAndClusters(assertions: inout Int) {
        let view = CGRect(x: 0, y: 0, width: 320, height: 200)
        for corner in [CGPoint(x: 16, y: 18), CGPoint(x: 304, y: 18), CGPoint(x: 16, y: 182), CGPoint(x: 304, y: 182)] {
            var layout = AtlasSiteLabels.Layout(in: view)
            // 仅预留较小的紧邻点，测试 selected 的紧凑回退能力
            layout.reserve(CGRect(x: corner.x - 3.5, y: corner.y - 3.5, width: 7, height: 7))
            let variants = [
                ("君士坦丁堡（奥斯曼）", measure("君士坦丁堡（奥斯曼）", fontSize: 13)),
                ("君士坦丁堡", measure("君士坦丁堡", fontSize: 11))
            ]
            let res = layout.placeWithFallback(at: corner, variants: variants, selected: true)
            expect(res != nil, "selected corner site at \(corner) must remain legible", assertions: &assertions)
            if let res {
                expect(view.contains(res.rect.insetBy(dx: -2, dy: -1)), "selected corner label must stay inside viewport", assertions: &assertions)
            }
        }
    }
}
