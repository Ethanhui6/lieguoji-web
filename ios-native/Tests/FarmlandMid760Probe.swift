import Foundation

@main
struct FarmlandMid760Probe {
    private static var checks = 0

    private static func expect(_ cond: Bool, _ msg: String) {
        checks += 1
        precondition(cond, "FAIL [\(checks)]: \(msg)")
    }

    static func main() {
        let winter = SIMD4<Float>(1, 0, 0, 0)
        let spring = SIMD4<Float>(0, 1, 0, 0)
        let summer = SIMD4<Float>(0, 0, 1, 0)
        let autumn = SIMD4<Float>(0, 0, 0, 1)

        // 1. Mid-zoom window peaks near 11x (20i) and vanishes at 4x (20h) and 34x (20j).
        let w4 = MidZoomFarmlandPolicy.midZoomWindow(scale: 4.0)
        let w11 = MidZoomFarmlandPolicy.midZoomWindow(scale: 11.0)
        let w34 = MidZoomFarmlandPolicy.midZoomWindow(scale: 34.0)
        expect(w4 == 0, "4x far view must have 0 mid-zoom boost, got \(w4)")
        expect(w11 >= 0.95, "11x mid view (20i) must sit near peak window (>=0.95), got \(w11)")
        expect(w34 == 0, "34x close-up (20j) must have 0 mid-zoom boost so fine detail stays untouched, got \(w34)")

        // 2. All four seasons get clear adjacent-plot readability at 11x, with winter bare-earth/stubble strongest.
        for (name, sw) in [("winter", winter), ("spring", spring), ("summer", summer), ("autumn", autumn)] {
            let p11 = MidZoomFarmlandPolicy.profile(scale: 11.0, seasonWeights: sw)
            let p34 = MidZoomFarmlandPolicy.profile(scale: 34.0, seasonWeights: sw)
            let delta11 = MidZoomFarmlandPolicy.adjacentPlotDelta(scale: 11.0, seasonWeights: sw)
            expect(p11.toneSpreadBoost >= 0.30, "\(name) 11x toneSpreadBoost must be >=0.30")
            expect(p11.fieldInkBoost >= 0.16 && p11.fieldInkBoost <= 0.22, "\(name) 11x fieldInkBoost bounded")
            expect(p11.maxBankHalfWidth <= 0.018, "\(name) narrow low bank invariant preserved")
            expect(!p11.ditchEnabled && p34.ditchEnabled, "\(name) curved ditch remains gated >12.5x")
            expect(delta11 >= 0.72, "\(name) 11x adjacent plot contrast delta must be >=0.72, got \(delta11)")
            expect(p34.toneSpreadBoost == 0 && p34.fieldInkBoost == 0, "\(name) 34x untouched")
        }

        // 3. Winter 11x contrast exceeds summer 11x contrast (compensating pale/dappled winter ground).
        let winterDelta = MidZoomFarmlandPolicy.adjacentPlotDelta(scale: 11.0, seasonWeights: winter)
        let summerDelta = MidZoomFarmlandPolicy.adjacentPlotDelta(scale: 11.0, seasonWeights: summer)
        expect(winterDelta > summerDelta, "winter 11x contrast (\(winterDelta)) should exceed summer (\(summerDelta))")

        // 4. Continuity sweep across 1x..36x: no NaN, non-negative, smooth transitions.
        var prev = MidZoomFarmlandPolicy.midZoomWindow(scale: 1.0)
        for step in 2...72 {
            let s = Float(step) * 0.5
            let cur = MidZoomFarmlandPolicy.midZoomWindow(scale: s)
            expect(cur.isFinite && cur >= 0 && cur <= 1, "window finite & bounded at \(s)x")
            expect(abs(cur - prev) <= 0.25, "window must transition smoothly at \(s)x")
            prev = cur
        }

        print("PASS FarmlandMid760Probe (\(checks) assertions: 11x peak contrast, 4 seasons, narrow banks & 34x invariants)")
    }
}
