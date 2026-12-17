import Foundation

/// Calibrated 11× mid-zoom farmland readability & seasonal ground contrast policy (v43.6.1 / Build 760).
/// Mirrors the exact shader parameters in `MapShaders.swift` (`palaceFragment` cultivated field branch)
/// so 8×–16× views (notably 11× `20i`) distinguish terraced plots clearly across all four seasons
/// while preserving narrow low banks, dark curved ditches, and untouched 34× close-up fidelity.
enum MidZoomFarmlandPolicy {
    struct ShaderProfile: Equatable, Sendable {
        let midWindow: Float
        let toneSpreadBoost: Float
        let bankContrastGain: Float
        let fieldInkBoost: Float
        let seasonalChromaLift: Float
        let maxBankHalfWidth: Float
        let ditchEnabled: Bool
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        guard edge1 > edge0 else { return x >= edge1 ? 1 : 0 }
        let t = max(0, min(1, (x - edge0) / (edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }

    /// Evaluates mid-zoom contrast bell peaking smoothly around 9×–14× (11× = ~0.95)
    /// and fading back to 0 by 21× so 34× close-up (`20j`) stays subtle and fine-grained.
    static func midZoomWindow(scale: Float) -> Float {
        guard scale.isFinite, scale > 0 else { return 0 }
        let rise = smoothstep(5.0, 10.5, scale)
        let fall = 1.0 - smoothstep(13.5, 21.0, scale)
        return rise * fall
    }

    /// Computes seasonal farmland contrast profile for `seasonWeights = (winter, spring, summer, autumn)`.
    static func profile(scale: Float, seasonWeights: SIMD4<Float>) -> ShaderProfile {
        let w = midZoomWindow(scale: scale)
        let winter = max(0, min(1, seasonWeights.x.isFinite ? seasonWeights.x : 0))
        let spring = max(0, min(1, seasonWeights.y.isFinite ? seasonWeights.y : 0))
        let summer = max(0, min(1, seasonWeights.z.isFinite ? seasonWeights.z : 0))
        let autumn = max(0, min(1, seasonWeights.w.isFinite ? seasonWeights.w : 0))

        // Winter stubble/bare soil needs slightly stronger warm-vs-ochre plot contrast against dappled terrain;
        // summer & spring get gentle terrace separation without turning neon green.
        let seasonalLift = winter * 0.24 + spring * 0.16 + summer * 0.14 + autumn * 0.20
        return ShaderProfile(
            midWindow: w,
            toneSpreadBoost: w * (0.34 + 0.10 * winter),
            bankContrastGain: w * 0.14,
            fieldInkBoost: w * 0.19,
            seasonalChromaLift: w * seasonalLift,
            maxBankHalfWidth: 0.017, // narrow low bank invariant preserved verbatim
            ditchEnabled: scale > 12.5
        )
    }

    /// Evaluates the luminance separation between two adjacent plots (`across = -0.5` vs `+0.5`)
    /// at a given scale and season so regression probes verify 11× readability directly.
    static func adjacentPlotDelta(scale: Float, seasonWeights: SIMD4<Float>) -> Float {
        let p = profile(scale: scale, seasonWeights: seasonWeights)
        let middle = smoothstep(4.5, 12.5, scale)
        // Mirrors tone delta between adjacent terraces: across = ±0.5, lo-hi = ±0.5
        let baseDelta = middle * 0.48
        let boostedDelta = baseDelta + p.toneSpreadBoost + p.seasonalChromaLift * 0.45
        return min(0.95, max(0, boostedDelta))
    }
}
