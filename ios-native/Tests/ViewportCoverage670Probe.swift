import Foundation

@main
enum ViewportCoverage670Probe {
    private static var totalAssertions = 0
    private static var failures: [String] = []

    static func main() {
        testInvalidInputsAndDisjoint()
        testFullMapOverview()
        testPortraitTallScreen()
        testLandscapeScreen()
        testCrossEdgeAndSafetyMargin()
        testExact75PercentBoundary()
        testDeterministicScaleAndPanGrid()
        testMonotonicityAndSymmetryInvariants()
        testDeterministicPseudoRandomSweep()

        if !failures.isEmpty {
            print("ViewportCoverage670Probe FAILED (\(failures.count) failure(s) out of \(totalAssertions) assertions):")
            for item in failures {
                print("  - \(item)")
            }
            fatalError("ViewportCoverage670Probe failed with \(failures.count) failure(s)")
        }

        print("ViewportCoverage670Probe PASSED (\(totalAssertions) assertions across 9 test groups)")
    }

    // MARK: - Helpers

    private static func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
        CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }

    private static func expectNull(
        _ visible: CGRect,
        mapWidth: Float,
        mapHeight: Float,
        _ label: String
    ) {
        totalAssertions += 1
        let actual = ViewportCoverage.clipped(visible, mapWidth: mapWidth, mapHeight: mapHeight)
        if !actual.isNull {
            failures.append("[\(label)] expected CGRect.null, got \(describe(actual)) (input=\(describe(visible)), map=\(mapWidth)x\(mapHeight))")
        }
    }

    private static func expectExactVisible(
        _ visible: CGRect,
        mapWidth: Float,
        mapHeight: Float,
        _ label: String
    ) {
        totalAssertions += 1
        let actual = ViewportCoverage.clipped(visible, mapWidth: mapWidth, mapHeight: mapHeight)
        let exactMatch = !actual.isNull
            && actual == visible
            && actual.origin.x == visible.origin.x
            && actual.origin.y == visible.origin.y
            && actual.size.width == visible.size.width
            && actual.size.height == visible.size.height
        if !exactMatch {
            failures.append("[\(label)] expected exact input \(describe(visible)), got \(describe(actual)) (map=\(mapWidth)x\(mapHeight))")
        }
    }

    private static func expectTrue(_ condition: Bool, _ label: String) {
        totalAssertions += 1
        if !condition {
            failures.append("[\(label)] expected true, got false")
        }
    }

    private static func describe(_ r: CGRect) -> String {
        if r.isNull { return "CGRect.null" }
        if r.isInfinite { return "CGRect.infinite" }
        return "(\(r.origin.x), \(r.origin.y), \(r.size.width), \(r.size.height))"
    }

    private static func referenceClipped(
        _ visible: CGRect,
        mapWidth: Float,
        mapHeight: Float
    ) -> CGRect {
        guard mapWidth.isFinite, mapHeight.isFinite, mapWidth > 0, mapHeight > 0,
              visible.width > 0, visible.height > 0, !visible.isNull, !visible.isInfinite,
              visible.minX.isFinite, visible.maxX.isFinite,
              visible.minY.isFinite, visible.maxY.isFinite else {
            return .null
        }
        let w = CGFloat(mapWidth)
        let h = CGFloat(mapHeight)
        let interMinX = max(CGFloat(0), visible.minX)
        let interMaxX = min(w, visible.maxX)
        let interMinY = max(CGFloat(0), visible.minY)
        let interMaxY = min(h, visible.maxY)
        let interW = interMaxX - interMinX
        let interH = interMaxY - interMinY
        guard interW > 0, interH > 0 else { return .null }
        let ratio = (interW * interH) / (w * h)
        // Use exact product comparison to match 75% threshold cleanly.
        if interW * interH < w * h * 0.75 {
            _ = ratio
            return visible
        }
        return .null
    }

    // MARK: - 1. Invalid Inputs & Disjoint

    private static func testInvalidInputsAndDisjoint() {
        let validViewport = rect(100, 100, 200, 200)

        // Invalid map dimensions
        expectNull(validViewport, mapWidth: 0, mapHeight: 1000, "invalid mapWidth=0")
        expectNull(validViewport, mapWidth: 1000, mapHeight: 0, "invalid mapHeight=0")
        expectNull(validViewport, mapWidth: 0, mapHeight: 0, "invalid map 0x0")
        expectNull(validViewport, mapWidth: -500, mapHeight: 1000, "invalid mapWidth<0")
        expectNull(validViewport, mapWidth: 1000, mapHeight: -1, "invalid mapHeight<0")
        expectNull(validViewport, mapWidth: .nan, mapHeight: 1000, "invalid mapWidth=NaN")
        expectNull(validViewport, mapWidth: 1000, mapHeight: .nan, "invalid mapHeight=NaN")
        expectNull(validViewport, mapWidth: .infinity, mapHeight: 1000, "invalid mapWidth=+Inf")
        expectNull(validViewport, mapWidth: 1000, mapHeight: -.infinity, "invalid mapHeight=-Inf")

        // Invalid viewport rects
        expectNull(.null, mapWidth: 1000, mapHeight: 1000, "invalid visible=.null")
        expectNull(.infinite, mapWidth: 1000, mapHeight: 1000, "invalid visible=.infinite")
        expectNull(.zero, mapWidth: 1000, mapHeight: 1000, "invalid visible=.zero")
        expectNull(rect(100, 100, 0, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible width=0")
        expectNull(rect(100, 100, 200, 0), mapWidth: 1000, mapHeight: 1000, "invalid visible height=0")
        expectNull(rect(.nan, 100, 200, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible x=NaN")
        expectNull(rect(100, .nan, 200, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible y=NaN")
        expectNull(rect(100, 100, .nan, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible w=NaN")
        expectNull(rect(100, 100, 200, .nan), mapWidth: 1000, mapHeight: 1000, "invalid visible h=NaN")
        expectNull(rect(.infinity, 100, 200, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible x=+Inf")
        expectNull(rect(-.infinity, 100, 200, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible x=-Inf")
        expectNull(rect(100, .infinity, 200, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible y=+Inf")
        expectNull(rect(100, 100, .infinity, 200), mapWidth: 1000, mapHeight: 1000, "invalid visible w=+Inf")
        expectNull(rect(100, 100, 200, .infinity), mapWidth: 1000, mapHeight: 1000, "invalid visible h=+Inf")

        // Finite origin/size whose maxX or maxY overflows to +Inf
        let overflowMaxX = CGRect(
            x: CGFloat.greatestFiniteMagnitude,
            y: 10,
            width: CGFloat.greatestFiniteMagnitude,
            height: 100
        )
        let overflowMaxY = CGRect(
            x: 10,
            y: CGFloat.greatestFiniteMagnitude,
            width: 100,
            height: CGFloat.greatestFiniteMagnitude
        )
        expectNull(overflowMaxX, mapWidth: 1000, mapHeight: 1000, "invalid visible maxX overflow")
        expectNull(overflowMaxY, mapWidth: 1000, mapHeight: 1000, "invalid visible maxY overflow")

        // Completely disjoint & tangent (zero intersection area)
        expectNull(rect(-300, 100, 200, 200), mapWidth: 1000, mapHeight: 1000, "disjoint left")
        expectNull(rect(-200, 100, 200, 200), mapWidth: 1000, mapHeight: 1000, "tangent left maxX==0")
        expectNull(rect(1100, 100, 200, 200), mapWidth: 1000, mapHeight: 1000, "disjoint right")
        expectNull(rect(1000, 100, 200, 200), mapWidth: 1000, mapHeight: 1000, "tangent right minX==mapWidth")
        expectNull(rect(100, -300, 200, 200), mapWidth: 1000, mapHeight: 1000, "disjoint top")
        expectNull(rect(100, -200, 200, 200), mapWidth: 1000, mapHeight: 1000, "tangent top maxY==0")
        expectNull(rect(100, 1100, 200, 200), mapWidth: 1000, mapHeight: 1000, "disjoint bottom")
        expectNull(rect(100, 1000, 200, 200), mapWidth: 1000, mapHeight: 1000, "tangent bottom minY==mapHeight")
        expectNull(rect(1050, 1050, 200, 200), mapWidth: 1000, mapHeight: 1000, "disjoint diagonal")
        expectNull(rect(-200, -200, 200, 200), mapWidth: 1000, mapHeight: 1000, "tangent top-left corner")
    }

    // MARK: - 2. Full Map Overview

    private static func testFullMapOverview() {
        expectNull(rect(0, 0, 1000, 1000), mapWidth: 1000, mapHeight: 1000, "full square map exact")
        expectNull(rect(-120, -80, 1240, 1160), mapWidth: 1000, mapHeight: 1000, "full square map with safety margin")
        expectNull(rect(0, 0, 2048, 1024), mapWidth: 2048, mapHeight: 1024, "full wide map exact")
        expectNull(rect(-64, -64, 2176, 1152), mapWidth: 2048, mapHeight: 1024, "full wide map with overscan")
        expectNull(rect(0, 0, 900, 1600), mapWidth: 900, mapHeight: 1600, "full tall map exact")
        expectNull(rect(-50, -90, 1000, 1780), mapWidth: 900, mapHeight: 1600, "full tall map with overscan")
    }

    // MARK: - 3. Portrait / Tall Screen (e.g. 9:19.5 Phone)

    private static func testPortraitTallScreen() {
        // Wide scenario map (2048x1024) viewed in portrait at modest zoom (full height + vertical margin)
        // Intersection = 472 x 1024 => 23.05% < 75% => must keep full padded rect
        expectExactVisible(
            rect(700, -60, 472, 1144),
            mapWidth: 2048,
            mapHeight: 1024,
            "portrait on wide map modest zoom preserves vertical margin"
        )

        // Square scenario map (1000x1000) viewed in portrait covering full height, 46% width
        expectExactVisible(
            rect(270, -80, 460, 1160),
            mapWidth: 1000,
            mapHeight: 1000,
            "portrait on square map modest zoom (46%)"
        )

        // Tall scenario map (900x1600): zoomed out portrait covering 81.25% => full draw
        expectNull(
            rect(-40, 50, 980, 1300),
            mapWidth: 900,
            mapHeight: 1600,
            "portrait on tall map zoomed out (81.25%) -> full draw"
        )

        // Tall scenario map (900x1600): portrait covering 68.75% with left/right margins => keep rect
        expectExactVisible(
            rect(-40, 200, 980, 1100),
            mapWidth: 900,
            mapHeight: 1600,
            "portrait on tall map 68.75% preserves horizontal margin"
        )

        // Very tall narrow slice across full map height
        expectExactVisible(
            rect(410, -200, 180, 1400),
            mapWidth: 1000,
            mapHeight: 1000,
            "ultra-tall slice (18%)"
        )
    }

    // MARK: - 4. Landscape Screen (19.5:9 / 16:9 / 4:3)

    private static func testLandscapeScreen() {
        // Tall map (900x1600) viewed in landscape covering full width + horizontal margin, 30% height
        expectExactVisible(
            rect(-100, 400, 1100, 480),
            mapWidth: 900,
            mapHeight: 1600,
            "landscape on tall map preserves horizontal margin (30%)"
        )

        // Wide map (2048x1024) viewed in landscape zoomed out: 1800x900 => 77.25% >= 75% => full draw
        expectNull(
            rect(124, 62, 1800, 900),
            mapWidth: 2048,
            mapHeight: 1024,
            "landscape on wide map zoomed out (77.25%) -> full draw"
        )

        // Wide map (2048x1024) viewed in landscape closer zoom: 1400x700 => 46.73% < 75% => keep rect
        expectExactVisible(
            rect(324, 162, 1400, 700),
            mapWidth: 2048,
            mapHeight: 1024,
            "landscape on wide map medium zoom (46.73%)"
        )

        // 4:3 tablet landscape on 1600x1200 map: 960x720 => 36%
        expectExactVisible(
            rect(200, 150, 960, 720),
            mapWidth: 1600,
            mapHeight: 1200,
            "tablet 4:3 landscape focused (36%)"
        )

        // 19.5:9 ultra-wide landscape strip across full map width: 1000x380 => 38%
        expectExactVisible(
            rect(-80, 310, 1160, 380),
            mapWidth: 1000,
            mapHeight: 1000,
            "ultra-wide landscape strip preserves side margins (38%)"
        )
    }

    // MARK: - 5. Cross-Edge & Safety Margin Preservation

    private static func testCrossEdgeAndSafetyMargin() {
        // Viewport area exceeds full map (1200x1000 = 120%), but crosses left edge so intersection is 70% < 75%.
        // Must NOT clip off the left overhang / safety margin.
        expectExactVisible(
            rect(-500, 0, 1200, 1000),
            mapWidth: 1000,
            mapHeight: 1000,
            "cross left edge (70% intersection, 120% viewport area)"
        )
        expectExactVisible(
            rect(300, -50, 1200, 1100),
            mapWidth: 1000,
            mapHeight: 1000,
            "cross right edge (70% intersection, padded top/bottom)"
        )
        expectExactVisible(
            rect(-80, -400, 1160, 1100),
            mapWidth: 1000,
            mapHeight: 1000,
            "cross top edge (70% intersection, padded left/right)"
        )
        expectExactVisible(
            rect(-80, 300, 1160, 1100),
            mapWidth: 1000,
            mapHeight: 1000,
            "cross bottom edge (70% intersection, padded left/right)"
        )

        // Cross-edge with intersection >= 75% => full draw
        expectNull(
            rect(-200, -100, 1000, 1200),
            mapWidth: 1000,
            mapHeight: 1000,
            "cross left/top/bottom with 80% intersection -> full draw"
        )
        expectNull(
            rect(200, -100, 1000, 1200),
            mapWidth: 1000,
            mapHeight: 1000,
            "cross right/top/bottom with 80% intersection -> full draw"
        )

        // Four corners
        expectExactVisible(rect(-200, -200, 500, 500), mapWidth: 1000, mapHeight: 1000, "cross top-left corner (9%)")
        expectExactVisible(rect(700, -200, 500, 500), mapWidth: 1000, mapHeight: 1000, "cross top-right corner (9%)")
        expectExactVisible(rect(-200, 700, 500, 500), mapWidth: 1000, mapHeight: 1000, "cross bottom-left corner (9%)")
        expectExactVisible(rect(700, 700, 500, 500), mapWidth: 1000, mapHeight: 1000, "cross bottom-right corner (9%)")

        // Tiny positive sliver inside map
        expectExactVisible(
            rect(-99.9999, 100, 100, 200),
            mapWidth: 1000,
            mapHeight: 1000,
            "tiny left-edge overlap sliver"
        )
        expectExactVisible(
            rect(999.9999, 100, 100, 200),
            mapWidth: 1000,
            mapHeight: 1000,
            "tiny right-edge overlap sliver"
        )
    }

    // MARK: - 6. Exact 75% Boundary

    private static func testExact75PercentBoundary() {
        // Exact 75% on 1000x1000 (750000.0 is exact in IEEE-754)
        expectNull(rect(0, 0, 750, 1000), mapWidth: 1000, mapHeight: 1000, "exact 75% horizontal (750x1000)")
        expectNull(rect(0, 0, 1000, 750), mapWidth: 1000, mapHeight: 1000, "exact 75% vertical (1000x750)")
        expectNull(rect(100, 31.25, 800, 937.5), mapWidth: 1000, mapHeight: 1000, "exact 75% 2D interior (800x937.5)")
        expectNull(rect(-100, -50, 850, 1100), mapWidth: 1000, mapHeight: 1000, "exact 75% cross-edge (750x1000 inter)")

        // Tight neighborhood around 75% on 1000x1000
        expectExactVisible(rect(0, 0, 749.9999, 1000), mapWidth: 1000, mapHeight: 1000, "just below 75% horizontal")
        expectNull(rect(0, 0, 750.0001, 1000), mapWidth: 1000, mapHeight: 1000, "just above 75% horizontal")
        expectExactVisible(rect(-100, -50, 849.999, 1100), mapWidth: 1000, mapHeight: 1000, "just below 75% cross-edge")
        expectNull(rect(-100, -50, 850.001, 1100), mapWidth: 1000, mapHeight: 1000, "just above 75% cross-edge")

        // Uniform square zoom around sqrt(0.75) ~= 0.8660254037844386
        expectExactVisible(rect(60, 60, 866.025, 866.025), mapWidth: 1000, mapHeight: 1000, "just below sqrt(0.75) square")
        expectNull(rect(60, 60, 866.026, 866.026), mapWidth: 1000, mapHeight: 1000, "just above sqrt(0.75) square")

        // Exact 1-ULP boundary on power-of-two map 1024x1024 (768 * 1024 = 786432 = exact 75%)
        let wExact = CGFloat(768.0)
        let wBelowULP = wExact.nextDown
        let wAboveULP = wExact.nextUp
        expectNull(
            CGRect(x: 0, y: 0, width: wExact, height: 1024),
            mapWidth: 1024,
            mapHeight: 1024,
            "1024x1024 exact 75% (768x1024)"
        )
        expectExactVisible(
            CGRect(x: 0, y: 0, width: wBelowULP, height: 1024),
            mapWidth: 1024,
            mapHeight: 1024,
            "1024x1024 1-ULP below 75% (width=768.nextDown)"
        )
        expectNull(
            CGRect(x: 0, y: 0, width: wAboveULP, height: 1024),
            mapWidth: 1024,
            mapHeight: 1024,
            "1024x1024 1-ULP above 75% (width=768.nextUp)"
        )
        expectExactVisible(
            CGRect(x: 0, y: 0, width: 1024, height: wBelowULP),
            mapWidth: 1024,
            mapHeight: 1024,
            "1024x1024 1-ULP below 75% (height=768.nextDown)"
        )
    }

    // MARK: - 7. Deterministic Scale & Pan Grid (All Scenario Aspect Ratios)

    private static func testDeterministicScaleAndPanGrid() {
        let maps: [(name: String, width: Float, height: Float)] = [
            ("square_1024", 1024, 1024),
            ("wide_2048x1024", 2048, 1024),
            ("tall_960x1600", 960, 1600),
            ("non_int_1365p5x768p25", 1365.5, 768.25)
        ]

        // Normalized (widthFraction, heightFraction) pairs spanning portrait, square, tablet, landscape
        let viewportShapes: [(name: String, wf: Double, hf: Double)] = [
            ("portrait_9_19p5", 0.461538, 1.0),
            ("square_1_1", 1.0, 1.0),
            ("tablet_4_3", 1.0, 0.75),
            ("landscape_19p5_9", 1.0, 0.461538)
        ]

        let scales: [Double] = [0.15, 0.35, 0.55, 0.75, 0.85, 0.95, 1.25]
        let centerNorms: [Double] = [-0.25, 0.0, 0.25, 0.5, 0.75, 1.0, 1.25]

        var clippedHits = 0
        var fullDrawHits = 0
        var crossEdgeClippedHits = 0

        for map in maps {
            let mw = Double(map.width)
            let mh = Double(map.height)
            for shape in viewportShapes {
                for scale in scales {
                    let vw = mw * shape.wf * scale
                    let vh = mh * shape.hf * scale
                    for cxNorm in centerNorms {
                        for cyNorm in centerNorms {
                            let vx = mw * cxNorm - vw * 0.5
                            let vy = mh * cyNorm - vh * 0.5
                            let visible = rect(vx, vy, vw, vh)
                            let expected = referenceClipped(visible, mapWidth: map.width, mapHeight: map.height)
                            let actual = ViewportCoverage.clipped(visible, mapWidth: map.width, mapHeight: map.height)
                            totalAssertions += 1
                            let label = "grid[\(map.name)/\(shape.name)/s=\(scale)/c=(\(cxNorm),\(cyNorm))]"
                            if expected.isNull {
                                fullDrawHits += 1
                                if !actual.isNull {
                                    failures.append("[\(label)] expected null, got \(describe(actual))")
                                }
                            } else {
                                clippedHits += 1
                                let crossesEdge = visible.minX < 0 || visible.minY < 0
                                    || visible.maxX > CGFloat(map.width) || visible.maxY > CGFloat(map.height)
                                if crossesEdge { crossEdgeClippedHits += 1 }
                                if actual.isNull || actual != visible {
                                    failures.append("[\(label)] expected exact \(describe(visible)), got \(describe(actual))")
                                }
                            }

                            // Determinism check on same inputs
                            let repeatActual = ViewportCoverage.clipped(visible, mapWidth: map.width, mapHeight: map.height)
                            if actual.isNull != repeatActual.isNull || (!actual.isNull && actual != repeatActual) {
                                failures.append("[\(label)] non-deterministic result across identical calls")
                            }
                        }
                    }
                }
            }
        }

        expectTrue(clippedHits > 0, "grid exercised clipped branch")
        expectTrue(fullDrawHits > 0, "grid exercised full-draw branch")
        expectTrue(crossEdgeClippedHits > 0, "grid exercised cross-edge clipped branch")
    }

    // MARK: - 8. Monotonicity & Symmetry Invariants

    private static func testMonotonicityAndSymmetryInvariants() {
        // Monotonicity: centered square viewport growing from 5% to 120% switches from clipped -> null exactly once
        let mapW: Float = 1024
        let mapH: Float = 1024
        var switchedToNull = false
        var switchCount = 0
        for step in 1...120 {
            let frac = Double(step) * 0.01
            let side = Double(mapW) * frac
            let origin = (Double(mapW) - side) * 0.5
            let visible = rect(origin, origin, side, side)
            let result = ViewportCoverage.clipped(visible, mapWidth: mapW, mapHeight: mapH)
            if result.isNull {
                if !switchedToNull {
                    switchedToNull = true
                    switchCount += 1
                }
            } else {
                expectTrue(!switchedToNull, "monotonicity: step=\(step) returned clipped after null")
                expectTrue(result == visible, "monotonicity: step=\(step) preserved rect")
            }
        }
        expectTrue(switchCount == 1, "monotonicity: exactly one transition from clipped to null")

        // Mirror symmetry across horizontal & vertical center axes (binary-exact coordinates)
        let symW: Float = 1024
        let symH: Float = 512
        let samples: [CGRect] = [
            rect(-64, 32, 384, 256),
            rect(64, -32, 768, 448),
            rect(128, 64, 512, 256),
            rect(-128, -64, 960, 512),
            rect(800, 400, 320, 256)
        ]
        for (idx, v) in samples.enumerated() {
            let mirrorX = CGRect(
                x: CGFloat(symW) - v.maxX,
                y: v.minY,
                width: v.width,
                height: v.height
            )
            let mirrorY = CGRect(
                x: v.minX,
                y: CGFloat(symH) - v.maxY,
                width: v.width,
                height: v.height
            )
            let r0 = ViewportCoverage.clipped(v, mapWidth: symW, mapHeight: symH)
            let rx = ViewportCoverage.clipped(mirrorX, mapWidth: symW, mapHeight: symH)
            let ry = ViewportCoverage.clipped(mirrorY, mapWidth: symW, mapHeight: symH)
            expectTrue(r0.isNull == rx.isNull, "horizontal mirror symmetry[\(idx)]")
            expectTrue(r0.isNull == ry.isNull, "vertical mirror symmetry[\(idx)]")
        }
    }

    // MARK: - 9. Deterministic Pseudo-Random Sweep

    private struct SplitMix64 {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func nextUnit() -> Double {
            Double(next() >> 11) / Double(UInt64(1) << 53)
        }

        mutating func nextRange(_ lower: Double, _ upper: Double) -> Double {
            lower + (upper - lower) * nextUnit()
        }
    }

    private static func testDeterministicPseudoRandomSweep() {
        var rng = SplitMix64(seed: 0x0670_2026_1216_A55A)
        var clippedCount = 0
        var fullCount = 0
        var disjointCount = 0

        for i in 0..<256 {
            let mapWidth = Float(rng.nextRange(256.0, 4096.0).rounded())
            let mapHeight = Float(rng.nextRange(256.0, 4096.0).rounded())
            let scaleX = rng.nextRange(0.05, 1.4)
            let scaleY = rng.nextRange(0.05, 1.4)
            let vw = Double(mapWidth) * scaleX
            let vh = Double(mapHeight) * scaleY
            let vx = rng.nextRange(-Double(mapWidth) * 0.6, Double(mapWidth) * 1.2)
            let vy = rng.nextRange(-Double(mapHeight) * 0.6, Double(mapHeight) * 1.2)
            let visible = rect(vx, vy, vw, vh)

            let expected = referenceClipped(visible, mapWidth: mapWidth, mapHeight: mapHeight)
            let actual = ViewportCoverage.clipped(visible, mapWidth: mapWidth, mapHeight: mapHeight)
            totalAssertions += 1

            let spanX = min(CGFloat(mapWidth), visible.maxX) - max(0, visible.minX)
            let spanY = min(CGFloat(mapHeight), visible.maxY) - max(0, visible.minY)
            if spanX <= 0 || spanY <= 0 {
                disjointCount += 1
            }

            if expected.isNull {
                fullCount += 1
                if !actual.isNull {
                    failures.append("[prng#\(i)] expected null, got \(describe(actual))")
                }
            } else {
                clippedCount += 1
                if actual.isNull || actual != visible {
                    failures.append("[prng#\(i)] expected exact \(describe(visible)), got \(describe(actual))")
                }
            }
        }

        expectTrue(clippedCount > 0, "prng exercised clipped branch")
        expectTrue(fullCount > 0, "prng exercised full-draw branch")
        expectTrue(disjointCount > 0, "prng exercised disjoint branch")
    }
}
