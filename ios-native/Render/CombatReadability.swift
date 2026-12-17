import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Version 43.3.0 battlefield readability policy for city silhouette clearance,
/// zoom/thermal-adaptive effect scaling, and overflow-safe combat attack axes.
enum CombatReadability {
    private static let cityClearanceStartScale: Double = 8.0
    private static let cityClearanceFullScale: Double = 34.0
    private static let cityClearanceInvSpan: Double = 1.0 / (34.0 - 8.0)
    private static let cityClearanceMaxRadius: Double = 80.0

    private static let effectFarZoomScale: Double = 1.0
    private static let effectMidZoomScale: Double = 8.0
    private static let effectNearZoomScale: Double = 34.0
    private static let effectFarToMidInvSpan: Double = 1.0 / (8.0 - 1.0)
    private static let effectMidToNearInvSpan: Double = 1.0 / (34.0 - 8.0)

    private static let effectFarMultiplier: Double = 0.72
    private static let effectMidMultiplier: Double = 1.0
    private static let effectNearMultiplier: Double = 1.12
    private static let effectHotAttenuation: Double = 0.90

    private static let defaultAttackAxis = SIMD2<Float>(1.0, 0.0)
    private static let fastNormMinScale: Double = 1e-150
    private static let fastNormMaxScale: Double = 1e150

    @inline(__always)
    private static func smoothstep(_ t: Double) -> Double {
        let clamped = min(max(t, 0.0), 1.0)
        return clamped * clamped * (3.0 - 2.0 * clamped)
    }

    /// Returns the vertical clearance radius (in points) that keeps close-up combat
    /// overlays from occluding city architecture: 0 at or below 8x zoom, smoothly
    /// ramping with C1 continuity up to an 80pt cap at 34x zoom and above.
    /// Non-finite inputs safely return 0.
    @inline(__always)
    static func cityClearance(scale: Double) -> CGFloat {
        guard scale.isFinite, scale > cityClearanceStartScale else {
            return 0
        }
        if scale >= cityClearanceFullScale {
            return CGFloat(cityClearanceMaxRadius)
        }
        let t = (scale - cityClearanceStartScale) * cityClearanceInvSpan
        let radius = cityClearanceMaxRadius * smoothstep(t)
        return CGFloat(min(radius, cityClearanceMaxRadius))
    }

    /// Returns a continuous combat VFX scale factor across zoom levels:
    /// 0.72 at far overview (<= 1x), 1.0 at mid-range (8x), and 1.12 at close-up (>= 34x),
    /// attenuated gently when the device is thermally warm (`hot == true`).
    /// Non-finite scales safely fall back to the neutral mid-range value (thermal-adjusted).
    @inline(__always)
    static func effectScale(scale: Double, hot: Bool) -> Float {
        let base: Double
        if !scale.isFinite {
            base = effectMidMultiplier
        } else if scale <= effectFarZoomScale {
            base = effectFarMultiplier
        } else if scale < effectMidZoomScale {
            let t = (scale - effectFarZoomScale) * effectFarToMidInvSpan
            base = effectFarMultiplier + (effectMidMultiplier - effectFarMultiplier) * smoothstep(t)
        } else if scale < effectNearZoomScale {
            let t = (scale - effectMidZoomScale) * effectMidToNearInvSpan
            base = effectMidMultiplier + (effectNearMultiplier - effectMidMultiplier) * smoothstep(t)
        } else {
            base = effectNearMultiplier
        }

        let adjusted = hot ? (base * effectHotAttenuation) : base
        return Float(adjusted)
    }

    /// Returns the Euclidean unit direction vector pointing from `(ax, ay)` to `(bx, by)`.
    /// Safely handles non-finite inputs, zero-length deltas, subtraction overflow,
    /// sum-of-squares overflow, and subnormal underflow; falls back to `(1, 0)`.
    @inline(__always)
    static func attackAxis(ax: Double, ay: Double, bx: Double, by: Double) -> SIMD2<Float> {
        guard ax.isFinite && ay.isFinite && bx.isFinite && by.isFinite else {
            return defaultAttackAxis
        }

        var dx = bx - ax
        var dy = by - ay
        if !dx.isFinite || !dy.isFinite {
            dx = bx * 0.5 - ax * 0.5
            dy = by * 0.5 - ay * 0.5
        }

        let maxComponent = max(abs(dx), abs(dy))
        guard maxComponent > 0.0 else {
            return defaultAttackAxis
        }

        if maxComponent > fastNormMinScale && maxComponent < fastNormMaxScale {
            let invLength = 1.0 / (dx * dx + dy * dy).squareRoot()
            return SIMD2<Float>(Float(dx * invLength), Float(dy * invLength))
        }

        let scaledX = dx / maxComponent
        let scaledY = dy / maxComponent
        let scaledLength = (scaledX * scaledX + scaledY * scaledY).squareRoot()
        return SIMD2<Float>(Float(scaledX / scaledLength), Float(scaledY / scaledLength))
    }
}
