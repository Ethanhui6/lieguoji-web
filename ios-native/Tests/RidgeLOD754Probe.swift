import Foundation

@main
struct RidgeLOD754Probe {
    private static var checks = 0

    private static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, "FAIL [\(checks)]: \(message)")
    }

    static func main() {
        // 1. Mid-zoom 4.8x must NOT trigger premature ridge warm-up.
        for scale: Float in [0.5, 1.8, 3.2, 4.8, 6.2] {
            expect(!RidgeLODPolicy.shouldWarmRidges(scale: scale, tabletop: true, hot: false, interacting: false),
                   "scale \(scale) must defer ridge warm-up")
        }
        // Approaching 8x ridge reveal warms smoothly when cool & idle.
        expect(RidgeLODPolicy.shouldWarmRidges(scale: 7.0, tabletop: true, hot: false, interacting: false),
               "7.0x cool idle warms ridges ahead of 8x reveal")
        expect(!RidgeLODPolicy.shouldWarmRidges(scale: 7.0, tabletop: true, hot: true, interacting: false),
               "7.0x hot defers warm-up until 7.6x")
        expect(RidgeLODPolicy.shouldWarmRidges(scale: 7.8, tabletop: true, hot: true, interacting: false),
               "7.8x hot warms ridges")
        expect(!RidgeLODPolicy.shouldWarmRidges(scale: 7.4, tabletop: true, hot: false, interacting: true),
               "interacting below 8x defers warm-up")
        expect(RidgeLODPolicy.shouldWarmRidges(scale: 9.0, tabletop: true, hot: true, interacting: true),
               "above 8x warms even when interacting")
        expect(!RidgeLODPolicy.shouldWarmRidges(scale: 13.0, tabletop: false, hot: false, interacting: false),
               "flat map never warms ridges")
        expect(!RidgeLODPolicy.shouldWarmRidges(scale: .nan, tabletop: true, hot: false, interacting: false),
               "NaN scale rejected")

        // 2. LOD tier selection at 8x–13x (mid) vs 16x–34x (fine) with pinch hysteresis.
        for scale: Float in [8.2, 10.0, 13.0, 14.8] {
            expect(RidgeLODPolicy.tier(scale: scale, previous: .mid, hot: false, interacting: false, hasMidBuffer: true) == .mid,
                   "scale \(scale) from mid stays mid (75% triangle savings at 13x)")
        }
        expect(RidgeLODPolicy.tier(scale: 15.5, previous: .mid, hot: false, interacting: false, hasMidBuffer: true) == .fine,
               "15.5x cool enters fine")
        // Pinch chatter inside hysteresis band [13.4, 15.2] must stay sticky.
        var fromMid: RidgeLODPolicy.Tier = .mid
        var fromFine: RidgeLODPolicy.Tier = .fine
        for i in 0..<120 {
            let s: Float = i.isMultiple(of: 2) ? 13.6 : 15.0
            fromMid = RidgeLODPolicy.tier(scale: s, previous: fromMid, hot: false, interacting: false, hasMidBuffer: true)
            fromFine = RidgeLODPolicy.tier(scale: s, previous: fromFine, hot: false, interacting: false, hasMidBuffer: true)
            expect(fromMid == .mid && fromFine == .fine, "hysteresis chatter stability at step \(i)")
        }
        expect(RidgeLODPolicy.tier(scale: 13.0, previous: .fine, hot: false, interacting: false, hasMidBuffer: true) == .mid,
               "13.0x exits fine back to mid")
        expect(RidgeLODPolicy.tier(scale: 16.0, previous: .mid, hot: true, interacting: false, hasMidBuffer: true) == .mid,
               "hot thermal state keeps mid up to 18.5x")
        expect(RidgeLODPolicy.tier(scale: 19.0, previous: .mid, hot: true, interacting: false, hasMidBuffer: true) == .fine,
               "hot thermal state still enters fine above 18.5x")
        expect(RidgeLODPolicy.tier(scale: 15.8, previous: .fine, hot: false, interacting: true, hasMidBuffer: true) == .mid,
               "active gesture below 16.5x uses mid for smooth pinch")
        expect(RidgeLODPolicy.tier(scale: 10.0, previous: .mid, hot: false, interacting: false, hasMidBuffer: false) == .fine,
               "missing mid buffer falls back cleanly to fine")

        // 3. Early fragment discard matches palaceFragment smoothstep(41, 57, alt) cutoff exactly.
        expect(RidgeLODPolicy.shouldEarlyDiscardFragment(altitude: 40.9, close: 1.0), "alt < 41 discards")
        expect(RidgeLODPolicy.shouldEarlyDiscardFragment(altitude: 41.0, close: 1.0), "alt == 41 discards")
        expect(!RidgeLODPolicy.shouldEarlyDiscardFragment(altitude: 41.5, close: 0.5), "alt > 41 and visible close proceeds")
        expect(RidgeLODPolicy.shouldEarlyDiscardFragment(altitude: 80.0, close: 0.0), "close == 0 discards")
        expect(RidgeLODPolicy.shouldEarlyDiscardFragment(altitude: 80.0, close: 0.0004), "tiny close discards")
        expect(RidgeLODPolicy.shouldEarlyDiscardFragment(altitude: .nan, close: 1.0), "NaN altitude discards")

        print("PASS RidgeLOD754Probe (\(checks) assertions: warm-up deferral, 13x mid-LOD hysteresis, thermal/gesture, early-discard)")
    }
}
