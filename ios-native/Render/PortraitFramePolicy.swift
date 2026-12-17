import Foundation

/// Multi-size portrait full-map framing & HUD chrome spacing policy (v43.5.9 / Build 758).
/// Balances top/bottom paper margins across SE (320/375pt), Standard (390pt), Max (430pt),
/// and Landscape / iPad split viewports without altering map aspect ratio or projection.
enum PortraitFramePolicy {
    enum ScreenClass: String, Equatable, Sendable {
        case ultraNarrowPortrait // < 364pt (e.g. 320pt SE / Split View compact)
        case compactPortrait     // 364..<386pt (e.g. 375pt SE 2/3 / mini)
        case standardPortrait    // 386..<420pt (e.g. 390–414pt iPhone)
        case largePortrait       // >= 420pt portrait (e.g. 428–440pt Pro Max / iPad portrait)
        case landscapeSplit      // width > height, width < 960pt (iPhone landscape / iPad split)
        case wideLandscape       // width > height, width >= 960pt (iPad / desktop landscape)
    }

    struct ChromeMetrics: Equatable, Sendable {
        let screenClass: ScreenClass
        let stackTransport: Bool
        let compactNavLeaves: Bool
        let compactDate: Bool
        let toolButtonWidth: CGFloat
        let horizontalInset: CGFloat
        let topClearance: CGFloat
        let bottomClearance: CGFloat
    }

    struct FramingResult: Equatable, Sendable {
        let bands: SIMD4<Float>
        let opticalCenterY: Float
        let titleSafeTop: Float
        let titleSafeBottom: Float
        let verticalFillRatio: Float
    }

    static func classify(width: CGFloat, height: CGFloat) -> ScreenClass {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return .standardPortrait }
        if width > height {
            return width >= 960 ? .wideLandscape : .landscapeSplit
        }
        if width < 364 { return .ultraNarrowPortrait }
        if width < 386 { return .compactPortrait }
        if width < 420 { return .standardPortrait }
        return .largePortrait
    }

    /// Computes consistent HUD spacing, capsule sizing, and clearance across all screen sizes.
    static func chromeMetrics(
        width: CGFloat,
        height: CGFloat,
        wars: Int,
        dateChars: Int,
        measuredTop: CGFloat = 0,
        measuredBottom: CGFloat = 0,
        hudVisible: Bool = true
    ) -> ChromeMetrics {
        let safeW = (width.isFinite && width > 0) ? width : 390
        let safeH = (height.isFinite && height > 0) ? height : 844
        let cls = classify(width: safeW, height: safeH)
        let landscape = safeW > safeH
        let stack = !landscape && safeW < 364
        let compactNav = !landscape && safeW >= 364 && safeW < 386
        let compactDate = landscape
            ? (safeW < 625)
            : (safeW < 375 || (wars > 0 && dateChars >= 10) || (safeW < 386 && wars > 0 && dateChars >= 8))
        let crowded = wars > 0 || compactDate
        let inset: CGFloat = safeW < 364 ? 8 : (landscape && safeW >= 960 ? 16 : 12)
        let floorWidth: CGFloat = crowded ? 32 : 34
        let timeWidth: CGFloat = landscape ? 117 : 0
        let dateWidth: CGFloat = crowded ? (safeW < 364 ? 148 : 168) : 144
        let toolW = min(44, max(floorWidth, ((safeW - inset * 2 - dateWidth - 8 - 10 - timeWidth) / 4).rounded(.down)))

        let baseTop: CGFloat = hudVisible ? (landscape ? 47 : 48) : 12
        let baseBottom: CGFloat = hudVisible ? (landscape ? 14 : (stack ? 114 : 58)) : 12
        let topClear = hudVisible ? max(baseTop, measuredTop.isFinite ? measuredTop : 0) : 12
        let bottomClear = hudVisible ? max(baseBottom, measuredBottom.isFinite ? measuredBottom : 0) : 12
        return ChromeMetrics(
            screenClass: cls,
            stackTransport: stack,
            compactNavLeaves: compactNav,
            compactDate: compactDate,
            toolButtonWidth: toolW,
            horizontalInset: inset,
            topClearance: topClear,
            bottomClearance: bottomClear
        )
    }

    /// Computes restrained top/bottom paper frame bands for portrait full-map views while
    /// keeping the map projection & aspect ratio 100% intact.
    static func restrainedBands(
        rawBands: SIMD4<Float>,
        mapWidth: Float,
        mapHeight: Float,
        scale: Float,
        viewport: CGSize,
        topClearance: Float,
        bottomClearance: Float
    ) -> FramingResult {
        let w = Float(viewport.width), h = Float(viewport.height)
        guard w.isFinite, h.isFinite, w > 0, h > 0,
              mapWidth.isFinite, mapHeight.isFinite, mapWidth > 0, mapHeight > 0,
              scale.isFinite, scale > 0 else {
            return FramingResult(
                bands: rawBands,
                opticalCenterY: max(0, h * 0.5),
                titleSafeTop: 0,
                titleSafeBottom: max(0, h),
                verticalFillRatio: 0
            )
        }
        let wide = w > h
        let safeTop = min(max(0, topClearance), h * 0.45)
        let safeBottom = min(max(0, bottomClearance), h * 0.45)
        let usableH = max(1, h - safeTop - safeBottom)
        let opticalCenterY = safeTop + usableH * 0.5
        let chartH = mapHeight * scale
        let fillRatio = min(1, max(0, chartH / usableH))

        var adjusted = rawBands
        if !wide && rawBands.w > 0.001 {
            // Keep top/bottom paper reveal sleek and restrained (12–14% of chart height,
            // never bloating into oversized slabs behind HUD bars on tall 19.5:9 phones).
            let reveal = rawBands.w
            let sideRef = max(12 * reveal, rawBands.x * 1.25)
            let capByChart = max(16 * reveal, chartH * 0.13)
            let capByScreen = max(18 * reveal, usableH * 0.085)
            let maxPaperY = max(12 * reveal, min(max(sideRef, 20 * reveal), min(capByChart, capByScreen)))
            if adjusted.y > maxPaperY {
                adjusted.y = maxPaperY
            }
        }
        return FramingResult(
            bands: adjusted,
            opticalCenterY: opticalCenterY,
            titleSafeTop: safeTop + 4,
            titleSafeBottom: max(safeTop + 4, h - safeBottom - 4),
            verticalFillRatio: fillRatio
        )
    }

    /// Computes the optimal vertical world-center offset (in world coordinates) so a portrait
    /// full-map sits visually centered between the top HUD and bottom dock instead of colliding
    /// with the bottom bar on narrow phones.
    static func portraitOpticalCenterShift(
        viewportHeight: Float,
        topClearance: Float,
        bottomClearance: Float,
        scale: Float,
        overviewActive: Bool
    ) -> Float {
        guard overviewActive, viewportHeight.isFinite, scale.isFinite, viewportHeight > 0, scale > 0 else { return 0 }
        let safeTop = min(max(0, topClearance), viewportHeight * 0.45)
        let safeBottom = min(max(0, bottomClearance), viewportHeight * 0.45)
        let opticalMid = (safeTop + (viewportHeight - safeBottom)) * 0.5
        let screenMid = viewportHeight * 0.5
        // Positive delta means optical center is above geometric center (bottom dock taller than top bar),
        // so camera centerY shifts slightly downward in world space to lift the map upward cleanly.
        let deltaPt = screenMid - opticalMid
        let clampedPt = max(-42, min(42, deltaPt))
        return clampedPt / scale
    }
}
