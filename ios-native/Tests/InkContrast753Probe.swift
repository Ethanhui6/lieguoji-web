import Foundation

@main
struct InkContrast753Probe {
    private static var checks = 0

    private static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, "FAIL [\(checks)]: \(message)")
    }

    static func main() throws {
        // 1. Ocean chart theme adaptation across dark/obsidian, mid/atlas, and light/parchment seas.
        do {
            let dark = InkContrastPolicy.oceanChartWeights(luminance: 0.08)
            let mid = InkContrastPolicy.oceanChartWeights(luminance: 0.35)
            let light = InkContrastPolicy.oceanChartWeights(luminance: 0.72)

            expect(dark.seaLight == 0, "very dark ocean resolves to 0 seaLight")
            expect(light.seaLight == 1, "bright parchment ocean resolves to 1 seaLight")
            expect(mid.seaLight > 0.3 && mid.seaLight < 0.7, "mid ocean smoothly interpolates seaLight")

            expect(dark.jadeScale < 0.65 && light.jadeScale == 1.0, "dark sea scales down shelf jade belt")
            expect(dark.graticuleScale < 0.68 && light.graticuleScale == 1.0, "dark sea softens graticule")
            expect(InkContrastPolicy.luma(dark.jadeTint) < InkContrastPolicy.luma(light.jadeTint) - 0.25,
                   "dark sea jade tint avoids chalky near-white mix")
            expect(InkContrastPolicy.luma(dark.gridTint) < InkContrastPolicy.luma(light.gridTint) - 0.18,
                   "dark sea grid tint stays subdued")

            // Monotonic non-decreasing sweep across 0...1 and NaN safety.
            var prev = InkContrastPolicy.oceanChartWeights(luminance: 0)
            for step in 1...100 {
                let cur = InkContrastPolicy.oceanChartWeights(luminance: Float(step) / 100.0)
                expect(cur.seaLight >= prev.seaLight - 1e-6, "seaLight monotonic at \(step)")
                expect(cur.jadeScale >= prev.jadeScale - 1e-6, "jadeScale monotonic at \(step)")
                expect(cur.graticuleScale >= prev.graticuleScale - 1e-6, "graticuleScale monotonic at \(step)")
                prev = cur
            }
            let invalid = InkContrastPolicy.oceanChartWeights(luminance: .nan)
            expect(invalid.seaLight == 0 && invalid.jadeScale.isFinite, "NaN luminance falls back cleanly")
        }

        // 2. Attacker pigment guardrails: vivid normal colors, deepened pale colors, lifted ultra-dark colors.
        do {
            let crimson = InkContrastPolicy.guardedAttackerPigment(SIMD3(0.76, 0.18, 0.20))
            expect(crimson.x > crimson.y + 0.45 && crimson.x > crimson.z + 0.45, "crimson retains dominant red hue")

            let azure = InkContrastPolicy.guardedAttackerPigment(SIMD3(0.16, 0.44, 0.78))
            expect(azure.z > azure.x + 0.45, "azure retains dominant blue hue")

            let paleRaw = SIMD3<Float>(0.96, 0.94, 0.78)
            let paleGuarded = InkContrastPolicy.guardedAttackerPigment(paleRaw)
            expect(InkContrastPolicy.luma(paleGuarded) < InkContrastPolicy.luma(paleRaw) - 0.08,
                   "ultra-pale attacker is deepened for parchment legibility")
            expect(paleGuarded.x >= paleGuarded.z, "pale gold/cream keeps warm hue")

            let darkRaw = SIMD3<Float>(0.04, 0.05, 0.12)
            let darkGuarded = InkContrastPolicy.guardedAttackerPigment(darkRaw)
            expect(InkContrastPolicy.luma(darkGuarded) > InkContrastPolicy.luma(darkRaw) + 0.03,
                   "ultra-dark attacker is lifted above featureless black")
            expect(darkGuarded.z > darkGuarded.x, "dark navy keeps blue hue after lift")

            let invalid = InkContrastPolicy.guardedAttackerPigment(SIMD3(.nan, .infinity, -1))
            expect(invalid.x.isFinite && invalid.y.isFinite && invalid.z.isFinite, "non-finite pigment guarded")
        }

        // 3. Remaining MapEffects & MapView CALayer continuous corners verified in source.
        do {
            let render = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Render")
            let effects = try String(contentsOf: render.appendingPathComponent("MapEffects.swift"), encoding: .utf8)
            let mapView = try String(contentsOf: render.appendingPathComponent("MapView.swift"), encoding: .utf8)
            expect(effects.contains("strength.cornerRadius = 2.4; strength.cornerCurve = .continuous"),
                   "naval strength bar uses continuous corner curve")
            expect(effects.contains("strength.cornerRadius = 2.5; strength.cornerCurve = .continuous"),
                   "land battle strength bar uses continuous corner curve")
            expect(effects.contains("stamp.cornerRadius = InkContrastPolicy.encirclementSealCornerRadius")
                   && effects.contains("stamp.cornerCurve = .continuous"),
                   "encirclement seal uses continuous circular radius")
            expect(mapView.contains("metrics.layer.cornerRadius = InkContrastPolicy.metricsHudCornerRadius; metrics.layer.cornerCurve = .continuous"),
                   "metrics HUD uses continuous 12pt corner radius")
        }

        print("PASS InkContrast753Probe (\(checks) assertions: theme-ocean, attacker-guardrails, continuous-calayers)")
    }
}
