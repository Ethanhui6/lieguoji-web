import Foundation

@main
struct PortraitFrame758Probe {
    private static var checks = 0

    private static func expect(_ cond: Bool, _ msg: String) {
        checks += 1
        precondition(cond, "FAIL [\(checks)]: \(msg)")
    }

    static func main() {
        let screens: [(String, CGFloat, CGFloat, PortraitFramePolicy.ScreenClass)] = [
            ("SE-1st", 320, 568, .ultraNarrowPortrait),
            ("SE-3rd", 375, 667, .compactPortrait),
            ("iPhone-Std", 390, 844, .standardPortrait),
            ("iPhone-Max", 430, 932, .largePortrait),
            ("iPhone-Land", 844, 390, .landscapeSplit),
            ("iPad-Land", 1194, 834, .wideLandscape)
        ]

        // 1. Screen classification & chrome metrics across all 6 form factors.
        for (label, w, h, expected) in screens {
            let cls = PortraitFramePolicy.classify(width: w, height: h)
            expect(cls == expected, "\(label): expected \(expected), got \(cls)")

            for wars in [0, 3, 18] {
                let m = PortraitFramePolicy.chromeMetrics(width: w, height: h, wars: wars, dateChars: 11)
                expect(m.toolButtonWidth >= 32 && m.toolButtonWidth <= 44, "\(label) tool width out of bounds: \(m.toolButtonWidth)")
                expect(m.horizontalInset >= 8 && m.horizontalInset <= 16, "\(label) horizontal inset out of bounds")
                expect(m.topClearance >= 47 && m.bottomClearance >= 14, "\(label) HUD clearance too small")
                if w < 364 {
                    expect(m.stackTransport && !m.compactNavLeaves, "320pt must stack transport")
                } else if w < 386 && h > w {
                    expect(!m.stackTransport && m.compactNavLeaves, "375pt should keep single row with compact nav leaves")
                } else if w > h {
                    expect(!m.stackTransport && !m.compactNavLeaves, "landscape should not stack bottom transport")
                }
            }
        }

        // 2. Portrait full-map paper restraint: 16:9 world map on 390x844 & 430x932 must NEVER produce huge 200+pt blank slabs.
        let mapW: Float = 1600, mapH: Float = 900
        for (w, h) in [(320.0, 568.0), (375.0, 667.0), (390.0, 844.0), (430.0, 932.0)] {
            let scale = Float(w) / mapW
            let rawBands = SIMD4<Float>(10, 295, 1, 1) // simulated raw ScrollMountLayout tall portrait band
            let m = PortraitFramePolicy.chromeMetrics(width: w, height: h, wars: 2, dateChars: 10)
            let framed = PortraitFramePolicy.restrainedBands(
                rawBands: rawBands,
                mapWidth: mapW,
                mapHeight: mapH,
                scale: scale,
                viewport: CGSize(width: w, height: h),
                topClearance: Float(m.topClearance),
                bottomClearance: Float(m.bottomClearance)
            )
            expect(framed.bands.y <= 36, "portrait (\(w)x\(h)) vertical paper band must stay sleek (<=36pt), got \(framed.bands.y)")
            expect(framed.bands.y >= 12, "portrait (\(w)x\(h)) vertical paper band must stay visible (>=12pt), got \(framed.bands.y)")
            expect(framed.bands.x == rawBands.x && framed.bands.z == rawBands.z && framed.bands.w == rawBands.w, "side bands & reveal preserved")
            expect(framed.titleSafeTop < framed.titleSafeBottom, "title safe band valid")
            expect(framed.opticalCenterY > framed.titleSafeTop && framed.opticalCenterY < framed.titleSafeBottom, "optical center inside safe band")
        }

        // 3. Landscape viewports pass raw bands untouched.
        let landRaw = SIMD4<Float>(48, 16, 1, 1)
        let landFramed = PortraitFramePolicy.restrainedBands(
            rawBands: landRaw, mapWidth: mapW, mapHeight: mapH, scale: 844.0 / mapW,
            viewport: CGSize(width: 844, height: 390), topClearance: 47, bottomClearance: 14
        )
        expect(landFramed.bands == landRaw, "landscape bands must stay untouched")

        // 4. Portrait optical center shift lifts map above stacked/taller bottom bar, stays bounded, and is 0 when not in overview.
        let shiftNarrow = PortraitFramePolicy.portraitOpticalCenterShift(
            viewportHeight: 568, topClearance: 48, bottomClearance: 114, scale: 0.2, overviewActive: true
        )
        expect(shiftNarrow > 0, "taller bottom bar should shift camera centerY down to lift map cleanly")
        expect(abs(shiftNarrow * 0.2) <= 42.01, "optical shift must stay bounded to <=42pt")
        let shiftZoomed = PortraitFramePolicy.portraitOpticalCenterShift(
            viewportHeight: 844, topClearance: 48, bottomClearance: 58, scale: 2.0, overviewActive: false
        )
        expect(shiftZoomed == 0, "optical shift disabled outside overview")

        // 5. Degenerate / NaN inputs safe.
        let nanFramed = PortraitFramePolicy.restrainedBands(
            rawBands: SIMD4(10, 10, 1, 1), mapWidth: .nan, mapHeight: 900, scale: 1,
            viewport: CGSize(width: 390, height: 844), topClearance: 48, bottomClearance: 58
        )
        expect(nanFramed.bands == SIMD4(10, 10, 1, 1), "NaN mapWidth falls back safely")

        print("PASS PortraitFrame758Probe (\(checks) assertions: 6 screen classes, sleek portrait margins, optical centering)")
    }
}
