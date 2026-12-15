import Foundation

@main
enum AtlasSiteLabelsProbe {
    private static var totalChecks = 0
    private static var failures: [String] = []

    static func main() {
        testEmptyAndCardinalPriority()
        let view = CGRect(x: 0, y: 0, width: 280, height: 240)
        let ring = CGRect(x: 112, y: 112, width: 16, height: 16)
        let chosen = AtlasSiteLabels.placement(at: CGPoint(x: 120, y: 120), extent: CGSize(width: 52, height: 16),
                                               in: view, occupied: [ring], selected: true)
        check(chosen != nil && !ring.intersects(chosen!.insetBy(dx: -2, dy: -1)), "selected ring needs clearance")
        testDiagonalsWhenCardinalsBlocked()
        testFourEdgesAndCorners()
        testFullyBlocked()
        testInvalidInputsAndTinyViewports()
        testDenseKinkiCluster()
        testDenseEuropeCluster()
        testDeterminismAndImmutability()

        if failures.isEmpty {
            print("AtlasSiteLabelsProbe: \(totalChecks)/\(totalChecks) checks passed.")
        } else {
            for message in failures {
                print("FAIL: \(message)")
            }
            print("AtlasSiteLabelsProbe: \(failures.count) failed out of \(totalChecks) checks.")
            exit(1)
        }
    }

    // MARK: - Assertions

    private static func check(_ condition: Bool, _ message: String) {
        totalChecks += 1
        if !condition {
            failures.append(message)
        }
    }

    private static func approxEqual(_ a: CGFloat, _ b: CGFloat, tol: CGFloat = 1e-6) -> Bool {
        abs(a - b) <= tol
    }

    private static func rectApproxEqual(_ a: CGRect, _ b: CGRect, tol: CGFloat = 1e-6) -> Bool {
        approxEqual(a.origin.x, b.origin.x, tol: tol)
            && approxEqual(a.origin.y, b.origin.y, tol: tol)
            && approxEqual(a.size.width, b.size.width, tol: tol)
            && approxEqual(a.size.height, b.size.height, tol: tol)
    }

    private static func distanceFromPoint(_ dot: CGPoint, to rect: CGRect) -> CGFloat {
        let clampedX = min(max(dot.x, rect.minX), rect.maxX)
        let clampedY = min(max(dot.y, rect.minY), rect.maxY)
        return hypot(dot.x - clampedX, dot.y - clampedY)
    }

    private static func assertValidPlacement(
        _ rect: CGRect,
        dot: CGPoint,
        extent: CGSize,
        viewport: CGRect,
        occupied: [CGRect],
        label: String
    ) {
        check(
            approxEqual(rect.size.width, extent.width) && approxEqual(rect.size.height, extent.height),
            "\(label): returned rect size \(rect.size) must match raw extent \(extent)"
        )
        let pad = rect.insetBy(dx: -2, dy: -1)
        check(
            pad.minX >= viewport.minX - 1e-6
                && pad.maxX <= viewport.maxX + 1e-6
                && pad.minY >= viewport.minY - 1e-6
                && pad.maxY <= viewport.maxY + 1e-6,
            "\(label): padded rect \(pad) escapes viewport \(viewport)"
        )
        for (idx, blocker) in occupied.enumerated() {
            if blocker.isNull { continue }
            if blocker.isInfinite {
                check(false, "\(label): placed despite infinite occupied[\(idx)]")
                continue
            }
            guard blocker.origin.x.isFinite, blocker.origin.y.isFinite,
                  blocker.size.width.isFinite, blocker.size.height.isFinite,
                  blocker.size.width > 0, blocker.size.height > 0 else { continue }
            check(
                !pad.intersects(blocker),
                "\(label): padded rect \(pad) intersects occupied[\(idx)] \(blocker)"
            )
        }
        let maxAnchorDistance = hypot(CGFloat(6), CGFloat(5)) + 1e-6
        let dist = distanceFromPoint(dot, to: rect)
        check(
            dist <= maxAnchorDistance,
            "\(label): rect \(rect) is too far from dot \(dot) (distance \(dist))"
        )
    }

    // MARK: - 1. Empty & Cardinal Priority

    private static func testEmptyAndCardinalPriority() {
        let viewport = CGRect(x: 0, y: 0, width: 320, height: 240)
        let dot = CGPoint(x: 160, y: 120)
        let extent = CGSize(width: 40, height: 14)
        let dotBox = CGRect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7)

        let expectedEast = CGRect(x: 166, y: 113, width: 40, height: 14)
        let expectedWest = CGRect(x: 114, y: 113, width: 40, height: 14)
        let expectedNorth = CGRect(x: 140, y: 100, width: 40, height: 14)
        let expectedSouth = CGRect(x: 140, y: 126, width: 40, height: 14)

        // 空位默认优先右侧
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: []) {
            check(rectApproxEqual(placed, expectedEast), "empty: expected east \(expectedEast), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: [], label: "empty")
        } else {
            check(false, "empty: unexpected nil")
        }

        // 含自身 7x7 点位盒仍应优先右侧
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: [dotBox]) {
            check(rectApproxEqual(placed, expectedEast), "self dotBox: expected east \(expectedEast), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: [dotBox], label: "self dotBox")
        } else {
            check(false, "self dotBox: unexpected nil")
        }

        // 依次挡住右、左、上，验证四向顺位：右 -> 左 -> 上 -> 下
        let blockEast = CGRect(x: 170, y: 118, width: 10, height: 4)
        let blockWest = CGRect(x: 140, y: 118, width: 10, height: 4)
        let blockNorth = CGRect(x: 158, y: 104, width: 4, height: 6)

        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: [dotBox, blockEast]) {
            check(rectApproxEqual(placed, expectedWest), "block east: expected west \(expectedWest), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: [dotBox, blockEast], label: "block east")
        } else {
            check(false, "block east: unexpected nil")
        }

        let occEW = [dotBox, blockEast, blockWest]
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: occEW) {
            check(rectApproxEqual(placed, expectedNorth), "block E+W: expected north \(expectedNorth), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: occEW, label: "block E+W")
        } else {
            check(false, "block E+W: unexpected nil")
        }

        let occEWN = [dotBox, blockEast, blockWest, blockNorth]
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: occEWN) {
            check(rectApproxEqual(placed, expectedSouth), "block E+W+N: expected south \(expectedSouth), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: occEWN, label: "block E+W+N")
        } else {
            check(false, "block E+W+N: unexpected nil")
        }

        // 非零原点视口
        let shiftedViewport = CGRect(x: 24, y: 40, width: 200, height: 160)
        let shiftedDot = CGPoint(x: 100, y: 100)
        if let placed = AtlasSiteLabels.placement(at: shiftedDot, extent: extent, in: shiftedViewport, occupied: []) {
            let exp = CGRect(x: 106, y: 93, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "shifted viewport: expected \(exp), got \(placed)")
            assertValidPlacement(placed, dot: shiftedDot, extent: extent, viewport: shiftedViewport, occupied: [], label: "shifted viewport")
        } else {
            check(false, "shifted viewport: unexpected nil")
        }
    }

    // MARK: - 2. Diagonals When Cardinals Blocked

    private static func testDiagonalsWhenCardinalsBlocked() {
        let viewport = CGRect(x: 0, y: 0, width: 320, height: 240)
        let dot = CGPoint(x: 160, y: 120)
        let extent = CGSize(width: 40, height: 14)
        let dotBox = CGRect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7)

        let blockEast = CGRect(x: 170, y: 118, width: 10, height: 4)
        let blockWest = CGRect(x: 140, y: 118, width: 10, height: 4)
        let blockNorth = CGRect(x: 158, y: 104, width: 4, height: 6)
        let blockSouth = CGRect(x: 158, y: 130, width: 4, height: 6)
        let allCardinals = [dotBox, blockEast, blockWest, blockNorth, blockSouth]

        let expectedNE = CGRect(x: 166, y: 101, width: 40, height: 14)
        let expectedNW = CGRect(x: 114, y: 101, width: 40, height: 14)
        let expectedSE = CGRect(x: 166, y: 125, width: 40, height: 14)
        let expectedSW = CGRect(x: 114, y: 125, width: 40, height: 14)

        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: allCardinals) {
            check(rectApproxEqual(placed, expectedNE), "cardinals blocked -> NE: expected \(expectedNE), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: allCardinals, label: "diag NE")
        } else {
            check(false, "cardinals blocked -> NE: unexpected nil")
        }

        let blockNE = CGRect(x: 170, y: 102, width: 10, height: 6)
        let occNoNE = allCardinals + [blockNE]
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: occNoNE) {
            check(rectApproxEqual(placed, expectedNW), "NE blocked -> NW: expected \(expectedNW), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: occNoNE, label: "diag NW")
        } else {
            check(false, "NE blocked -> NW: unexpected nil")
        }

        let blockNW = CGRect(x: 130, y: 102, width: 10, height: 6)
        let occNoN = occNoNE + [blockNW]
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: occNoN) {
            check(rectApproxEqual(placed, expectedSE), "NE+NW blocked -> SE: expected \(expectedSE), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: occNoN, label: "diag SE")
        } else {
            check(false, "NE+NW blocked -> SE: unexpected nil")
        }

        let blockSE = CGRect(x: 170, y: 130, width: 10, height: 6)
        let occOnlySW = occNoN + [blockSE]
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: occOnlySW) {
            check(rectApproxEqual(placed, expectedSW), "NE+NW+SE blocked -> SW: expected \(expectedSW), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: occOnlySW, label: "diag SW")
        } else {
            check(false, "NE+NW+SE blocked -> SW: unexpected nil")
        }

        // 同轴四邻点（7x7 都城盒）围堵四向，验证紧贴斜向不会与同轴邻点擦碰
        let axialNeighbors = [
            dotBox,
            CGRect(x: dot.x + 16 - 3.5, y: dot.y - 3.5, width: 7, height: 7),
            CGRect(x: dot.x - 16 - 3.5, y: dot.y - 3.5, width: 7, height: 7),
            CGRect(x: dot.x - 3.5, y: dot.y - 14 - 3.5, width: 7, height: 7),
            CGRect(x: dot.x - 3.5, y: dot.y + 14 - 3.5, width: 7, height: 7),
        ]
        if let placed = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: axialNeighbors) {
            check(rectApproxEqual(placed, expectedNE), "axial 7x7 neighbors -> NE: expected \(expectedNE), got \(placed)")
            assertValidPlacement(placed, dot: dot, extent: extent, viewport: viewport, occupied: axialNeighbors, label: "axial neighbors")
        } else {
            check(false, "axial 7x7 neighbors: unexpected nil")
        }
    }

    // MARK: - 3. Four Edges & Corners

    private static func testFourEdgesAndCorners() {
        let viewport = CGRect(x: 0, y: 0, width: 200, height: 140)
        let extent = CGSize(width: 40, height: 14)

        // 右边贴边 -> 落正左
        let rightEdgeDot = CGPoint(x: 192, y: 70)
        if let placed = AtlasSiteLabels.placement(at: rightEdgeDot, extent: extent, in: viewport, occupied: []) {
            let exp = CGRect(x: 146, y: 63, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "right edge: expected west \(exp), got \(placed)")
            assertValidPlacement(placed, dot: rightEdgeDot, extent: extent, viewport: viewport, occupied: [], label: "right edge")
        } else {
            check(false, "right edge: unexpected nil")
        }

        // 左边贴边且正右被挡 -> 正左越界，落正上或正下（需确保正上水平不越界，因此 x = 24）
        let leftEdgeDot = CGPoint(x: 24, y: 70)
        let leftEdgeOcc = [CGRect(x: 34, y: 66, width: 12, height: 8)]
        if let placed = AtlasSiteLabels.placement(at: leftEdgeDot, extent: extent, in: viewport, occupied: leftEdgeOcc) {
            let exp = CGRect(x: 4, y: 50, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "left edge: expected north \(exp), got \(placed)")
            assertValidPlacement(placed, dot: leftEdgeDot, extent: extent, viewport: viewport, occupied: leftEdgeOcc, label: "left edge")
        } else {
            check(false, "left edge: unexpected nil")
        }

        // 上边贴边且左右被挡 -> 正上越界，落正下
        let topEdgeDot = CGPoint(x: 100, y: 12)
        let topEdgeOcc = [
            CGRect(x: 110, y: 10, width: 10, height: 4),
            CGRect(x: 80, y: 10, width: 10, height: 4),
        ]
        if let placed = AtlasSiteLabels.placement(at: topEdgeDot, extent: extent, in: viewport, occupied: topEdgeOcc) {
            let exp = CGRect(x: 80, y: 18, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "top edge: expected south \(exp), got \(placed)")
            assertValidPlacement(placed, dot: topEdgeDot, extent: extent, viewport: viewport, occupied: topEdgeOcc, label: "top edge")
        } else {
            check(false, "top edge: unexpected nil")
        }

        // 下边贴边且左右上全被挡 -> 正下越界，落右上 NE
        let bottomEdgeDot = CGPoint(x: 100, y: 128)
        let bottomEdgeOcc = [
            CGRect(x: 110, y: 126, width: 10, height: 4),
            CGRect(x: 80, y: 126, width: 10, height: 4),
            CGRect(x: 98, y: 112, width: 4, height: 6),
        ]
        if let placed = AtlasSiteLabels.placement(at: bottomEdgeDot, extent: extent, in: viewport, occupied: bottomEdgeOcc) {
            let exp = CGRect(x: 106, y: 109, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "bottom edge: expected NE \(exp), got \(placed)")
            assertValidPlacement(placed, dot: bottomEdgeDot, extent: extent, viewport: viewport, occupied: bottomEdgeOcc, label: "bottom edge")
        } else {
            check(false, "bottom edge: unexpected nil")
        }

        // 四角极限：贴角且唯一未越界正交向被挡时，由对角内侧斜向救场
        let tlDot = CGPoint(x: 10, y: 10)
        let tlOcc = [CGRect(x: 20, y: 8, width: 10, height: 4)]
        if let placed = AtlasSiteLabels.placement(at: tlDot, extent: extent, in: viewport, occupied: tlOcc) {
            let exp = CGRect(x: 16, y: 15, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "top-left corner: expected SE \(exp), got \(placed)")
            assertValidPlacement(placed, dot: tlDot, extent: extent, viewport: viewport, occupied: tlOcc, label: "top-left corner")
        } else {
            check(false, "top-left corner: unexpected nil")
        }

        let trDot = CGPoint(x: 190, y: 10)
        let trOcc = [CGRect(x: 170, y: 8, width: 10, height: 4)]
        if let placed = AtlasSiteLabels.placement(at: trDot, extent: extent, in: viewport, occupied: trOcc) {
            let exp = CGRect(x: 144, y: 15, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "top-right corner: expected SW \(exp), got \(placed)")
            assertValidPlacement(placed, dot: trDot, extent: extent, viewport: viewport, occupied: trOcc, label: "top-right corner")
        } else {
            check(false, "top-right corner: unexpected nil")
        }

        let blDot = CGPoint(x: 10, y: 130)
        let blOcc = [CGRect(x: 20, y: 128, width: 10, height: 4)]
        if let placed = AtlasSiteLabels.placement(at: blDot, extent: extent, in: viewport, occupied: blOcc) {
            let exp = CGRect(x: 16, y: 111, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "bottom-left corner: expected NE \(exp), got \(placed)")
            assertValidPlacement(placed, dot: blDot, extent: extent, viewport: viewport, occupied: blOcc, label: "bottom-left corner")
        } else {
            check(false, "bottom-left corner: unexpected nil")
        }

        let brDot = CGPoint(x: 190, y: 130)
        let brOcc = [CGRect(x: 170, y: 128, width: 10, height: 4)]
        if let placed = AtlasSiteLabels.placement(at: brDot, extent: extent, in: viewport, occupied: brOcc) {
            let exp = CGRect(x: 144, y: 111, width: 40, height: 14)
            check(rectApproxEqual(placed, exp), "bottom-right corner: expected NW \(exp), got \(placed)")
            assertValidPlacement(placed, dot: brDot, extent: extent, viewport: viewport, occupied: brOcc, label: "bottom-right corner")
        } else {
            check(false, "bottom-right corner: unexpected nil")
        }

        // 贴紧顶边导致 padding (dy = 1) 刚好越界 0.5pt，不得越界放右/左
        let tightTopDot = CGPoint(x: 100, y: 7.5)
        if let placed = AtlasSiteLabels.placement(at: tightTopDot, extent: extent, in: viewport, occupied: []) {
            let expSouth = CGRect(x: 80, y: 13.5, width: 40, height: 14)
            check(rectApproxEqual(placed, expSouth), "tight top padding guard: expected south \(expSouth), got \(placed)")
            assertValidPlacement(placed, dot: tightTopDot, extent: extent, viewport: viewport, occupied: [], label: "tight top")
        } else {
            check(false, "tight top padding guard: unexpected nil")
        }
    }

    // MARK: - 4. Fully Blocked

    private static func testFullyBlocked() {
        let viewport = CGRect(x: 0, y: 0, width: 320, height: 240)
        let dot = CGPoint(x: 160, y: 120)
        let extent = CGSize(width: 40, height: 14)

        let eightBlockers = [
            CGRect(x: 170, y: 118, width: 10, height: 4),
            CGRect(x: 140, y: 118, width: 10, height: 4),
            CGRect(x: 158, y: 104, width: 4, height: 6),
            CGRect(x: 158, y: 130, width: 4, height: 6),
            CGRect(x: 170, y: 102, width: 10, height: 6),
            CGRect(x: 130, y: 102, width: 10, height: 6),
            CGRect(x: 170, y: 130, width: 10, height: 6),
            CGRect(x: 130, y: 130, width: 10, height: 6),
        ]
        check(
            AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: eightBlockers) == nil,
            "all 8 candidates blocked must return nil"
        )
        check(
            AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: [viewport]) == nil,
            "full viewport occupied must return nil"
        )
        check(
            AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: [.infinite]) == nil,
            "infinite blocker must return nil"
        )
    }

    // MARK: - 5. Invalid Inputs & Tiny Viewports

    private static func testInvalidInputsAndTinyViewports() {
        let validViewport = CGRect(x: 0, y: 0, width: 300, height: 200)
        let validDot = CGPoint(x: 150, y: 100)
        let validExtent = CGSize(width: 36, height: 14)

        // 非法点位
        let badDots = [
            CGPoint(x: CGFloat.nan, y: 100),
            CGPoint(x: 150, y: CGFloat.nan),
            CGPoint(x: CGFloat.infinity, y: 100),
            CGPoint(x: 150, y: -CGFloat.infinity),
            CGPoint(x: CGFloat.greatestFiniteMagnitude, y: 100),
            CGPoint(x: -CGFloat.greatestFiniteMagnitude, y: 100),
            CGPoint(x: 1000, y: 1000),
        ]
        for (i, dot) in badDots.enumerated() {
            check(
                AtlasSiteLabels.placement(at: dot, extent: validExtent, in: validViewport, occupied: []) == nil,
                "badDots[\(i)] \(dot) must return nil"
            )
        }

        // 非法或非正文字尺寸
        let badExtents = [
            CGSize(width: 0, height: 14),
            CGSize(width: 36, height: 0),
            CGSize(width: -10, height: 14),
            CGSize(width: 36, height: -5),
            CGSize(width: CGFloat.nan, height: 14),
            CGSize(width: 36, height: CGFloat.nan),
            CGSize(width: CGFloat.infinity, height: 14),
            CGSize(width: 36, height: CGFloat.infinity),
        ]
        for (i, ext) in badExtents.enumerated() {
            check(
                AtlasSiteLabels.placement(at: validDot, extent: ext, in: validViewport, occupied: []) == nil,
                "badExtents[\(i)] \(ext) must return nil"
            )
        }

        // 非法或极小视口
        let badViewports = [
            CGRect.zero,
            CGRect.null,
            CGRect.infinite,
            CGRect(x: 0, y: 0, width: -100, height: 100),
            CGRect(x: 0, y: 0, width: 100, height: -100),
            CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100),
            CGRect(x: 0, y: CGFloat.infinity, width: 100, height: 100),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100),
            CGRect(x: CGFloat.greatestFiniteMagnitude, y: 0, width: 100, height: 100),
            // 极小视口：仅比带外扩的文字小 0.5pt（带外扩需 40x16）
            CGRect(x: 130, y: 90, width: 39.5, height: 16),
            CGRect(x: 130, y: 90, width: 40, height: 15.5),
            CGRect(x: 145, y: 95, width: 10, height: 10),
        ]
        for (i, vp) in badViewports.enumerated() {
            check(
                AtlasSiteLabels.placement(at: validDot, extent: validExtent, in: vp, occupied: []) == nil,
                "badViewports[\(i)] \(vp) must return nil"
            )
        }

        // occupied 中混入空/负尺寸/NaN/null 矩形不应崩溃，且不影响正常放位
        let noisyOccupied: [CGRect] = [
            .null,
            .zero,
            CGRect(x: 160, y: 95, width: -20, height: 10),
            CGRect(x: 160, y: 95, width: 20, height: 0),
            CGRect(x: CGFloat.nan, y: 95, width: 20, height: 10),
            CGRect(x: 160, y: CGFloat.nan, width: 20, height: 10),
            CGRect(x: 160, y: 95, width: CGFloat.nan, height: 10),
        ]
        if let placed = AtlasSiteLabels.placement(at: validDot, extent: validExtent, in: validViewport, occupied: noisyOccupied) {
            let exp = CGRect(x: 156, y: 93, width: 36, height: 14)
            check(rectApproxEqual(placed, exp), "noisy occupied: expected \(exp), got \(placed)")
            assertValidPlacement(placed, dot: validDot, extent: validExtent, viewport: validViewport, occupied: noisyOccupied, label: "noisy occupied")
        } else {
            check(false, "noisy occupied: unexpected nil")
        }
    }

    // MARK: - 6. Dense Clusters (Japan Kinki & Europe)

    private struct SiteSample {
        let name: String
        let dot: CGPoint
        let extent: CGSize
        let isCapital: Bool
    }

    private static func cardinalOnlyPlacement(
        at dot: CGPoint,
        extent: CGSize,
        in viewport: CGRect,
        occupied: [CGRect]
    ) -> CGRect? {
        let candidates = [
            CGRect(x: dot.x + 6, y: dot.y - extent.height / 2, width: extent.width, height: extent.height),
            CGRect(x: dot.x - extent.width - 6, y: dot.y - extent.height / 2, width: extent.width, height: extent.height),
            CGRect(x: dot.x - extent.width / 2, y: dot.y - extent.height - 6, width: extent.width, height: extent.height),
            CGRect(x: dot.x - extent.width / 2, y: dot.y + 6, width: extent.width, height: extent.height),
        ]
        for rect in candidates {
            let pad = rect.insetBy(dx: -2, dy: -1)
            guard viewport.contains(pad), !occupied.contains(where: { $0.intersects(pad) }) else { continue }
            return rect
        }
        return nil
    }

    private static func runCluster(
        title: String,
        viewport: CGRect,
        chromeOccupied: [CGRect],
        sites: [SiteSample]
    ) -> (results: [CGRect?], placedCount: Int, diagonalCount: Int, cardinalOnlyCount: Int) {
        var baseOccupied = chromeOccupied
        for site in sites {
            let r: CGFloat = site.isCapital ? 3.5 : 3.2
            baseOccupied.append(CGRect(x: site.dot.x - r, y: site.dot.y - r, width: r * 2, height: r * 2))
        }

        var occupied = baseOccupied
        var results: [CGRect?] = []
        var placedCount = 0
        var diagonalCount = 0

        for site in sites {
            let placed = AtlasSiteLabels.placement(
                at: site.dot,
                extent: site.extent,
                in: viewport,
                occupied: occupied
            )
            results.append(placed)
            if let rect = placed {
                assertValidPlacement(
                    rect,
                    dot: site.dot,
                    extent: site.extent,
                    viewport: viewport,
                    occupied: occupied,
                    label: "\(title)/\(site.name)"
                )
                let pad = rect.insetBy(dx: -2, dy: -1)
                occupied.append(pad)
                placedCount += 1

                let isCardinal =
                    approxEqual(rect.minY, site.dot.y - site.extent.height * 0.5)
                    || approxEqual(rect.minX, site.dot.x - site.extent.width * 0.5)
                if !isCardinal {
                    diagonalCount += 1
                }
            }
        }

        var cardinalOccupied = baseOccupied
        var cardinalOnlyCount = 0
        for site in sites {
            if let rect = cardinalOnlyPlacement(
                at: site.dot,
                extent: site.extent,
                in: viewport,
                occupied: cardinalOccupied
            ) {
                cardinalOccupied.append(rect.insetBy(dx: -2, dy: -1))
                cardinalOnlyCount += 1
            }
        }

        return (results, placedCount, diagonalCount, cardinalOnlyCount)
    }

    private static func kinkiClusterFixture() -> (viewport: CGRect, chrome: [CGRect], sites: [SiteSample]) {
        let viewport = CGRect(x: 0, y: 0, width: 390, height: 300)
        let chrome = [
            CGRect(x: 0, y: 0, width: 296, height: 54),      // 顶部标题图例
            CGRect(x: 0, y: 236, width: 98, height: 64),     // 底左寻地
            CGRect(x: 174, y: 236, width: 216, height: 64),  // 底右缩放
        ]
        let sites: [SiteSample] = [
            // 京都被四邻点位围堵四向，斜向可直接落右上
            SiteSample(name: "京都", dot: CGPoint(x: 180, y: 140), extent: CGSize(width: 28, height: 14), isCapital: true),
            SiteSample(name: "大津", dot: CGPoint(x: 196, y: 140), extent: CGSize(width: 28, height: 14), isCapital: true),
            SiteSample(name: "龟冈", dot: CGPoint(x: 164, y: 140), extent: CGSize(width: 28, height: 14), isCapital: false),
            SiteSample(name: "鞍马", dot: CGPoint(x: 180, y: 126), extent: CGSize(width: 28, height: 14), isCapital: false),
            SiteSample(name: "伏见", dot: CGPoint(x: 180, y: 154), extent: CGSize(width: 28, height: 14), isCapital: true),
            SiteSample(name: "大阪", dot: CGPoint(x: 156, y: 168), extent: CGSize(width: 28, height: 14), isCapital: true),
            SiteSample(name: "奈良", dot: CGPoint(x: 188, y: 174), extent: CGSize(width: 28, height: 14), isCapital: true),
            SiteSample(name: "堺", dot: CGPoint(x: 154, y: 180), extent: CGSize(width: 16, height: 14), isCapital: false),
            SiteSample(name: "神户", dot: CGPoint(x: 132, y: 168), extent: CGSize(width: 28, height: 14), isCapital: false),
            SiteSample(name: "宇治", dot: CGPoint(x: 186, y: 162), extent: CGSize(width: 28, height: 14), isCapital: false),
        ]
        return (viewport, chrome, sites)
    }

    private static func testDenseKinkiCluster() {
        let fixture = kinkiClusterFixture()
        let run = runCluster(
            title: "Kinki",
            viewport: fixture.viewport,
            chromeOccupied: fixture.chrome,
            sites: fixture.sites
        )
        check(run.results.first != nil && run.results[0] != nil, "Kinki: Kyoto must be placed via diagonal fallback")
        check(run.diagonalCount >= 1, "Kinki: expected at least 1 diagonal placement, got \(run.diagonalCount)")
        check(
            run.placedCount > run.cardinalOnlyCount,
            "Kinki: 8-way (\(run.placedCount)) should place more labels than 4-way (\(run.cardinalOnlyCount))"
        )
    }

    private static func testDenseEuropeCluster() {
        let viewport = CGRect(x: 0, y: 0, width: 390, height: 300)
        let chrome = [
            CGRect(x: 0, y: 0, width: 296, height: 54),
            CGRect(x: 0, y: 236, width: 98, height: 64),
            CGRect(x: 174, y: 236, width: 216, height: 64),
            CGRect(x: 224, y: 86, width: 68, height: 18), // 地标预览占区
        ]
        let sites: [SiteSample] = [
            SiteSample(name: "布鲁塞尔", dot: CGPoint(x: 170, y: 136), extent: CGSize(width: 52, height: 14), isCapital: true),
            SiteSample(name: "安特卫普", dot: CGPoint(x: 170, y: 122), extent: CGSize(width: 52, height: 14), isCapital: false),
            SiteSample(name: "根特", dot: CGPoint(x: 152, y: 136), extent: CGSize(width: 28, height: 14), isCapital: false),
            SiteSample(name: "列日", dot: CGPoint(x: 188, y: 136), extent: CGSize(width: 28, height: 14), isCapital: false),
            SiteSample(name: "那慕尔", dot: CGPoint(x: 170, y: 150), extent: CGSize(width: 40, height: 14), isCapital: false),
            SiteSample(name: "卢森堡", dot: CGPoint(x: 192, y: 164), extent: CGSize(width: 40, height: 14), isCapital: true),
            SiteSample(name: "阿姆斯特丹", dot: CGPoint(x: 178, y: 102), extent: CGSize(width: 64, height: 14), isCapital: true),
            SiteSample(name: "巴黎", dot: CGPoint(x: 142, y: 182), extent: CGSize(width: 28, height: 14), isCapital: true),
            SiteSample(name: "科隆", dot: CGPoint(x: 214, y: 132), extent: CGSize(width: 28, height: 14), isCapital: false),
            SiteSample(name: "法兰克福", dot: CGPoint(x: 228, y: 156), extent: CGSize(width: 52, height: 14), isCapital: false),
        ]
        let run = runCluster(
            title: "Europe",
            viewport: viewport,
            chromeOccupied: chrome,
            sites: sites
        )
        check(run.results[0] != nil, "Europe: Brussels must be placed via diagonal fallback")
        check(run.diagonalCount >= 1, "Europe: expected at least 1 diagonal placement, got \(run.diagonalCount)")
        check(
            run.placedCount >= run.cardinalOnlyCount,
            "Europe: 8-way (\(run.placedCount)) must not place fewer labels than 4-way (\(run.cardinalOnlyCount))"
        )
    }

    // MARK: - 7. Determinism & Immutability

    private static func testDeterminismAndImmutability() {
        let fixture = kinkiClusterFixture()
        let baseline = runCluster(
            title: "Det-0",
            viewport: fixture.viewport,
            chromeOccupied: fixture.chrome,
            sites: fixture.sites
        ).results

        for round in 1...4 {
            let current = runCluster(
                title: "Det-\(round)",
                viewport: fixture.viewport,
                chromeOccupied: fixture.chrome,
                sites: fixture.sites
            ).results
            check(current.count == baseline.count, "determinism round \(round): count mismatch")
            for idx in baseline.indices {
                check(
                    current[idx] == baseline[idx],
                    "determinism round \(round) site[\(idx)]: \(String(describing: current[idx])) != \(String(describing: baseline[idx]))"
                )
            }
        }

        // 验证输入副本不被变更（值语义保障 + 重复调用结果完全一致）
        let dot = CGPoint(x: 180, y: 140)
        let extent = CGSize(width: 28, height: 14)
        let viewport = fixture.viewport
        let occupied = fixture.chrome + [
            CGRect(x: 176.5, y: 136.5, width: 7, height: 7),
            CGRect(x: 192.5, y: 136.5, width: 7, height: 7),
            CGRect(x: 160.5, y: 136.5, width: 7, height: 7),
            CGRect(x: 176.5, y: 122.5, width: 7, height: 7),
            CGRect(x: 176.5, y: 150.5, width: 7, height: 7),
        ]
        let occupiedSnapshot = occupied
        let first = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: occupied)
        let second = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport, occupied: occupied)
        check(first == second, "repeat single call must be bitwise identical")
        check(occupied == occupiedSnapshot, "occupied snapshot must remain unchanged")
    }
}
