import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
enum DrawerPresentation733Probe {
    private static func expect(_ ok: Bool, _ label: String) {
        if !ok { fatalError("DrawerPresentation733Probe failed: \(label)") }
    }

    static func main() {
        var settledTrue = 0
        for s in [false, true] {
            for a in [false, true] {
                for c in [false, true] {
                    for r in [false, true] {
                        let got = DrawerPresentationPolicy.settled(sidebar: s, appeared: a, transitionComplete: c, reducedMotion: r)
                        let want = r ? true : (c && (s || a))
                        expect(got == want, "settled(\(s),\(a),\(c),\(r))")
                        if got { settledTrue += 1 }
                    }
                }
            }
        }
        expect(settledTrue == 11, "settledTrueCount")

        let (nan, inf, big) = (CGFloat.nan, CGFloat.infinity, CGFloat.greatestFiniteMagnitude)
        let padCases: [(top: CGFloat, minY: CGFloat, want: CGFloat)] = [
            (nan, 0, 0), (44, nan, 0), (inf, 0, 0), (44, inf, 0), (-inf, 0, 0), (44, -inf, 0),
            (-0.01, 0, 0), (-10, -20, 0), (0, 12, 0), (0, 6, 0), (0, 0, 6), (0, -10, 16),
            (0, -70, 72), (59, 65, 0), (59, 64.76, 0), (59, 64.75, 0.5), (59, 59, 6),
            (59, 58.75, 6.5), (59, 58.25, 7), (59, -6.74, 71.5), (59, -6.75, 72),
            (59, -20, 72), (59, -big, 72), (59, big, 0),
        ]
        for (idx, tc) in padCases.enumerated() {
            let got = DrawerPresentationPolicy.padding(top: tc.top, minY: tc.minY)
            expect(got == tc.want, "padding[\(idx)] got=\(got) want=\(tc.want)")
        }

        var prev: CGFloat = 0
        var transitions = 0
        for step in 0...900 {
            let got = DrawerPresentationPolicy.padding(top: 54, minY: 66 - CGFloat(step) * 0.1)
            expect(step > 0 || got == 0, "dragStart")
            expect(got.isFinite && got >= 0 && got <= 72, "dragBounds[\(step)]")
            expect((got * 2).rounded() == got * 2, "dragHalfPt[\(step)]")
            expect(got >= prev && got - prev <= 0.5, "dragMonotonic[\(step)]")
            if got > prev { transitions += 1 }
            prev = got
        }
        expect(prev == 72 && transitions == 144, "dragSpan")

        let fbCases: [(prev: String?, curr: String?, changed: Bool, on: Bool, want: Bool)] = [
            ("realm", "realm", true, true, true), ("realm", "realm", true, false, false),
            ("realm", "realm", false, true, false), (nil, "realm", true, true, false),
            ("realm", nil, true, true, false), (nil, nil, true, true, false),
            ("realm", "city", true, true, false), ("", "", true, true, false),
            ("", "realm", true, true, false), ("realm", "", true, true, false),
            (nil, "", true, true, false), ("", nil, true, true, false),
        ]
        for (idx, tc) in fbCases.enumerated() {
            let got = DrawerPresentationPolicy.feedback(previous: tc.prev, current: tc.curr, detentChanged: tc.changed, enabled: tc.on)
            expect(got == tc.want, "feedback[\(idx)]")
        }
        print("DrawerPresentation733Probe OK")
    }
}
