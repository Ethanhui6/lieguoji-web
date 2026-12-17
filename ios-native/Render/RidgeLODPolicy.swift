import Foundation

/// Pure, deterministic ridge mesh LOD and warm-up scheduling policy (v43.5.5 / Build 754).
/// Reduces mid/near-zoom ridge GPU and CPU load without altering mountain heights,
/// snowlines, tree supports, or close-up rock craftsmanship.
enum RidgeLODPolicy {
    enum Tier: Equatable, Sendable {
        case mid
        case fine
    }

    /// Altitude floor below which `palaceFragment` mountain cover is identically zero (`smoothstep(41, 57, alt)`).
    static let earlyDiscardAltitude: Float = 41.0
    /// Minimum interpolated `close` weight below which mountain cover cannot exceed the `0.003` alpha cutoff.
    static let earlyDiscardClose: Float = 0.0005

    /// Scale floor before `drawLandscapePlots` begins asynchronous `MountainRelief` mesh synthesis.
    /// Keeps 4.8× mid-zoom farmland/valley views free of unneeded ridge-building CPU spikes while
    /// warming the atlas shortly before `showRidges` engages above 8×.
    static func shouldWarmRidges(scale: Float, tabletop: Bool, hot: Bool, interacting: Bool) -> Bool {
        guard tabletop, scale.isFinite, scale > 0 else { return false }
        if interacting && scale <= 8.0 { return false }
        let threshold: Float = hot ? 7.6 : 6.6
        return scale >= threshold
    }

    /// Selects between the shared-vertex 1/4 coarse index buffer (`mid`) and full refined
    /// index buffer (`fine`) with hysteresis so pinch-zooming never chatters across the boundary.
    static func tier(
        scale: Float,
        previous: Tier,
        hot: Bool,
        interacting: Bool,
        hasMidBuffer: Bool
    ) -> Tier {
        guard hasMidBuffer, scale.isFinite, scale > 0 else { return .fine }
        if interacting && scale < 16.5 { return .mid }
        let enterFine: Float = hot ? 18.5 : 15.2
        let exitFine: Float = hot ? 16.2 : 13.4
        switch previous {
        case .mid:
            return scale >= enterFine ? .fine : .mid
        case .fine:
            return scale <= exitFine ? .mid : .fine
        }
    }

    /// Mirrors `palaceFragment`'s early-out check before derivative normal calculation.
    static func shouldEarlyDiscardFragment(altitude: Float, close: Float) -> Bool {
        !altitude.isFinite || !close.isFinite || altitude <= earlyDiscardAltitude || close <= earlyDiscardClose
    }
}
