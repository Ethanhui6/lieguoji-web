import Foundation

/// Pure deterministic color-contrast and continuous-corner policy shared between
/// far-zoom ocean cartography, attacker-colored ink wash, and floating combat chrome.
enum InkContrastPolicy {
    struct OceanChartWeights: Equatable {
        let seaLight: Float
        let jadeScale: Float
        let graticuleScale: Float
        let jadeTint: SIMD3<Float>
        let gridTint: SIMD3<Float>
    }

    private static func clamp01(_ v: Float) -> Float {
        guard v.isFinite else { return 0 }
        return min(1, max(0, v))
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        guard edge0.isFinite, edge1.isFinite, x.isFinite, edge1 > edge0 else { return 0 }
        let t = clamp01((x - edge0) / (edge1 - edge0))
        return t * t * (3 - 2 * t)
    }

    private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        a + (b - a) * clamp01(t)
    }

    /// Mirrors `seaFragment` in `MapShaders.swift`: dark/obsidian oceans soften the
    /// shelf jade belt and antique graticule so lines stay refined instead of chalky.
    static func oceanChartWeights(luminance: Float) -> OceanChartWeights {
        let lum = clamp01(luminance)
        let seaLight = smoothstep(0.14, 0.56, lum)
        let jadeScale = 0.58 + (1.0 - 0.58) * seaLight
        let graticuleScale = 0.62 + (1.0 - 0.62) * seaLight
        let jadeTint = mix(SIMD3<Float>(0.46, 0.60, 0.62), SIMD3<Float>(0.87, 0.93, 0.91), seaLight)
        let gridTint = mix(SIMD3<Float>(0.54, 0.68, 0.72), SIMD3<Float>(0.86, 0.92, 0.90), seaLight)
        return OceanChartWeights(
            seaLight: seaLight,
            jadeScale: jadeScale,
            graticuleScale: graticuleScale,
            jadeTint: jadeTint,
            gridTint: gridTint
        )
    }

    /// Mirrors `inkCompositeFragment` (`Ink.swift`) and `MarchInk.resolvePigment` (`MapRenderer.swift`):
    /// preserves true attacker hue while preventing ultra-pale nations from vanishing on paper
    /// and ultra-dark nations from crushing into featureless black.
    static func guardedAttackerPigment(_ raw: SIMD3<Float>) -> SIMD3<Float> {
        let clamped = SIMD3<Float>(clamp01(raw.x), clamp01(raw.y), clamp01(raw.z))
        let luma = clamped.x * 0.299 + clamped.y * 0.587 + clamped.z * 0.114
        let sat = clamped * 1.30 - SIMD3<Float>(repeating: luma * 0.30)
        var col = SIMD3<Float>(clamp01(sat.x), clamp01(sat.y), clamp01(sat.z))
        let paleDrop = smoothstep(0.74, 0.96, luma)
        if paleDrop > 0 {
            let deepened = SIMD3<Float>(col.x * 0.76, col.y * 0.74, col.z * 0.72)
            col = mix(col, deepened, paleDrop * 0.55)
        }
        let darkLift = 1.0 - smoothstep(0.06, 0.22, luma)
        if darkLift > 0 {
            let lifted = SIMD3<Float>(
                max(col.x, col.x * 1.45 + 0.055),
                max(col.y, col.y * 1.45 + 0.052),
                max(col.z, col.z * 1.45 + 0.058)
            )
            col = mix(col, lifted, darkLift * 0.65)
        }
        return SIMD3<Float>(clamp01(col.x), clamp01(col.y), clamp01(col.z))
    }

    static func luma(_ rgb: SIMD3<Float>) -> Float {
        rgb.x * 0.299 + rgb.y * 0.587 + rgb.z * 0.114
    }

    /// Continuous Apple-aligned radii for UIKit/CALayer map combat chrome.
    static let combatStrengthBarCornerCurveContinuous = true
    static let encirclementSealCornerRadius: CGFloat = 11.0
    static let metricsHudCornerRadius: CGFloat = 12.0
}
