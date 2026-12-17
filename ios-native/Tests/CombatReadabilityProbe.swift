import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(ucrt)
import ucrt
#endif

@main
enum CombatReadabilityProbe {
    private struct ProbeRunner {
        var passed: Int = 0
        var failed: Int = 0

        mutating func expect(
            _ condition: @autoclosure () -> Bool,
            _ message: @autoclosure () -> String,
            file: StaticString = #fileID,
            line: UInt = #line
        ) {
            if condition() {
                passed += 1
            } else {
                failed += 1
                print("FAIL [\(file):\(line)] \(message())")
            }
        }

        mutating func expectApprox(
            _ actual: Double,
            _ expected: Double,
            tolerance: Double,
            _ label: String,
            file: StaticString = #fileID,
            line: UInt = #line
        ) {
            expect(
                actual.isFinite && abs(actual - expected) <= tolerance,
                "\(label): expected \(expected) ± \(tolerance), got \(actual)",
                file: file,
                line: line
            )
        }

        mutating func expectUnitAxis(
            _ actual: SIMD2<Float>,
            expectedX: Double,
            expectedY: Double,
            tolerance: Double = 1e-5,
            _ label: String,
            file: StaticString = #fileID,
            line: UInt = #line
        ) {
            expect(
                actual.x.isFinite && actual.y.isFinite,
                "\(label): expected finite SIMD2<Float>, got (\(actual.x), \(actual.y))",
                file: file,
                line: line
            )
            let x = Double(actual.x)
            let y = Double(actual.y)
            let length = (x * x + y * y).squareRoot()
            expect(
                length.isFinite && abs(length - 1.0) <= tolerance,
                "\(label): expected unit length, got \(length) for (\(actual.x), \(actual.y))",
                file: file,
                line: line
            )
            expect(
                abs(x - expectedX) <= tolerance && abs(y - expectedY) <= tolerance,
                "\(label): expected (\(expectedX), \(expectedY)) ± \(tolerance), got (\(x), \(y))",
                file: file,
                line: line
            )
        }
    }

    static func main() {
        var runner = ProbeRunner()

        testCityClearanceBadInputs(&runner)
        testCityClearanceBoundsAndSmoothness(&runner)
        testEffectScaleBadInputs(&runner)
        testEffectScaleBoundsThermalAndSmoothness(&runner)
        testAttackAxisDirections(&runner)
        testAttackAxisEdgeCases(&runner)

        if runner.failed > 0 {
            print("CombatReadabilityProbe: \(runner.failed) failed, \(runner.passed) passed.")
            #if canImport(Darwin) || canImport(Glibc) || canImport(ucrt)
            exit(1)
            #else
            fatalError("CombatReadabilityProbe failed with \(runner.failed) error(s).")
            #endif
        }

        print("CombatReadabilityProbe: all \(runner.passed) assertions passed.")
    }

    private static func testCityClearanceBadInputs(_ runner: inout ProbeRunner) {
        let nonFiniteScales: [Double] = [
            .nan,
            .signalingNaN,
            .infinity,
            -.infinity
        ]
        for bad in nonFiniteScales {
            let radius = CombatReadability.cityClearance(scale: bad)
            runner.expect(
                radius.isFinite && radius == 0,
                "cityClearance(\(bad)) should safely return 0, got \(radius)"
            )
        }

        let belowThresholdScales: [Double] = [
            -Double.greatestFiniteMagnitude,
            -1_000.0,
            -8.0,
            -0.0,
            0.0,
            Double.leastNonzeroMagnitude,
            1.0,
            7.999_999,
            8.0
        ]
        for scale in belowThresholdScales {
            let radius = CombatReadability.cityClearance(scale: scale)
            runner.expect(
                radius.isFinite && radius == 0,
                "cityClearance(\(scale)) should be 0 at or below 8x, got \(radius)"
            )
        }
    }

    private static func testCityClearanceBoundsAndSmoothness(_ runner: inout ProbeRunner) {
        let cappedScales: [Double] = [
            34.0,
            34.000_1,
            64.0,
            1e9,
            Double.greatestFiniteMagnitude
        ]
        for scale in cappedScales {
            let radius = CombatReadability.cityClearance(scale: scale)
            runner.expectApprox(Double(radius), 80.0, tolerance: 1e-9, "cityClearance cap at \(scale)")
        }

        let justAboveStart = Double(CombatReadability.cityClearance(scale: Double(8.0).nextUp))
        runner.expect(
            justAboveStart.isFinite && justAboveStart >= 0.0 && justAboveStart < 0.01,
            "cityClearance just above 8x should stay near 0, got \(justAboveStart)"
        )

        let justBelowFull = Double(CombatReadability.cityClearance(scale: Double(34.0).nextDown))
        runner.expect(
            justBelowFull.isFinite && justBelowFull <= 80.0 && justBelowFull > 79.99,
            "cityClearance just below 34x should stay near 80, got \(justBelowFull)"
        )

        runner.expectApprox(
            Double(CombatReadability.cityClearance(scale: 21.0)),
            40.0,
            tolerance: 1e-9,
            "cityClearance midpoint at 21x"
        )

        for offset in [2.0, 5.0, 8.0, 12.0] {
            let low = Double(CombatReadability.cityClearance(scale: 8.0 + offset))
            let high = Double(CombatReadability.cityClearance(scale: 34.0 - offset))
            runner.expectApprox(low + high, 80.0, tolerance: 1e-9, "cityClearance smoothstep symmetry offset=\(offset)")
        }

        var previous = Double(CombatReadability.cityClearance(scale: 0.0))
        for step in 1...160 {
            let scale = Double(step) * 0.25
            let current = Double(CombatReadability.cityClearance(scale: scale))
            runner.expect(
                current.isFinite && current >= 0.0 && current <= 80.0,
                "cityClearance(\(scale)) out of [0, 80]: \(current)"
            )
            runner.expect(
                current >= previous,
                "cityClearance must be monotonically non-decreasing at \(scale): \(current) < \(previous)"
            )
            if scale > 8.0 && scale <= 34.0 {
                runner.expect(
                    current > previous,
                    "cityClearance must strictly increase inside (8, 34] at \(scale): \(current) <= \(previous)"
                )
            }
            runner.expect(
                (current - previous) < 1.2,
                "cityClearance step jump too steep at \(scale): delta=\(current - previous)"
            )
            previous = current
        }

        let entryDelta = Double(CombatReadability.cityClearance(scale: 8.25))
            - Double(CombatReadability.cityClearance(scale: 8.0))
        let midDelta = Double(CombatReadability.cityClearance(scale: 21.25))
            - Double(CombatReadability.cityClearance(scale: 21.0))
        let capDelta = Double(CombatReadability.cityClearance(scale: 34.0))
            - Double(CombatReadability.cityClearance(scale: 33.75))
        runner.expect(
            entryDelta > 0.0 && entryDelta < midDelta * 0.1,
            "cityClearance should ease smoothly out of 8x (entryDelta=\(entryDelta), midDelta=\(midDelta))"
        )
        runner.expect(
            capDelta > 0.0 && capDelta < midDelta * 0.1,
            "cityClearance should ease smoothly into 80pt cap (capDelta=\(capDelta), midDelta=\(midDelta))"
        )
    }

    private static func testEffectScaleBadInputs(_ runner: inout ProbeRunner) {
        let nonFiniteScales: [Double] = [
            .nan,
            .signalingNaN,
            .infinity,
            -.infinity
        ]
        for bad in nonFiniteScales {
            let cool = CombatReadability.effectScale(scale: bad, hot: false)
            let hot = CombatReadability.effectScale(scale: bad, hot: true)
            runner.expect(cool.isFinite && cool > 0.5 && cool <= 1.2, "effectScale(\(bad), hot: false) unsafe: \(cool)")
            runner.expect(hot.isFinite && hot > 0.5 && hot <= 1.2, "effectScale(\(bad), hot: true) unsafe: \(hot)")
            runner.expectApprox(Double(cool), 1.0, tolerance: 1e-5, "effectScale bad cool fallback (\(bad))")
            runner.expect(hot < cool, "effectScale hot fallback should remain below cool for \(bad)")
        }

        for lowScale in [-Double.greatestFiniteMagnitude, -50.0, -0.0, 0.0, 0.5, 1.0] {
            let cool = CombatReadability.effectScale(scale: lowScale, hot: false)
            let hot = CombatReadability.effectScale(scale: lowScale, hot: true)
            runner.expectApprox(Double(cool), 0.72, tolerance: 1e-5, "effectScale far cool at \(lowScale)")
            runner.expect(hot.isFinite && hot < cool && hot > 0.60, "effectScale far hot at \(lowScale): \(hot)")
        }
    }

    private static func testEffectScaleBoundsThermalAndSmoothness(_ runner: inout ProbeRunner) {
        runner.expectApprox(
            Double(CombatReadability.effectScale(scale: 1.0, hot: false)),
            0.72,
            tolerance: 1e-5,
            "effectScale far anchor"
        )
        runner.expectApprox(
            Double(CombatReadability.effectScale(scale: 8.0, hot: false)),
            1.0,
            tolerance: 1e-5,
            "effectScale mid anchor"
        )
        runner.expectApprox(
            Double(CombatReadability.effectScale(scale: 34.0, hot: false)),
            1.12,
            tolerance: 1e-5,
            "effectScale near anchor"
        )
        runner.expectApprox(
            Double(CombatReadability.effectScale(scale: Double.greatestFiniteMagnitude, hot: false)),
            1.12,
            tolerance: 1e-5,
            "effectScale extreme finite near cap"
        )
        runner.expectApprox(
            Double(CombatReadability.effectScale(scale: 4.5, hot: false)),
            0.86,
            tolerance: 1e-5,
            "effectScale far-to-mid midpoint"
        )
        runner.expectApprox(
            Double(CombatReadability.effectScale(scale: 21.0, hot: false)),
            1.06,
            tolerance: 1e-5,
            "effectScale mid-to-near midpoint"
        )

        for hot in [false, true] {
            var previous = CombatReadability.effectScale(scale: 0.0, hot: hot)
            for step in 1...160 {
                let scale = Double(step) * 0.25
                let current = CombatReadability.effectScale(scale: scale, hot: hot)
                runner.expect(current.isFinite && current > 0.5 && current <= 1.2, "effectScale(\(scale), hot:\(hot)) out of bounds: \(current)")
                runner.expect(current >= previous, "effectScale must be monotonically non-decreasing at \(scale) (hot:\(hot)): \(current) < \(previous)")
                runner.expect((current - previous) < 0.02, "effectScale jump too steep at \(scale) (hot:\(hot)): delta=\(current - previous)")
                previous = current
            }

            let milestones: [Double] = [1.0, 2.0, 4.0, 6.0, 8.0, 14.0, 21.0, 28.0, 34.0]
            for index in 1..<milestones.count {
                let low = CombatReadability.effectScale(scale: milestones[index - 1], hot: hot)
                let high = CombatReadability.effectScale(scale: milestones[index], hot: hot)
                runner.expect(
                    high > low,
                    "effectScale should strictly increase from \(milestones[index - 1]) to \(milestones[index]) (hot:\(hot)): \(low) -> \(high)"
                )
            }

            for knot in [1.0, 8.0, 34.0] {
                let left = CombatReadability.effectScale(scale: knot - 1e-3, hot: hot)
                let right = CombatReadability.effectScale(scale: knot + 1e-3, hot: hot)
                runner.expect(
                    abs(Double(right - left)) < 1e-4,
                    "effectScale must be continuous across \(knot) (hot:\(hot)): left=\(left), right=\(right)"
                )
            }
        }

        for step in 0...160 {
            let scale = Double(step) * 0.25
            let cool = CombatReadability.effectScale(scale: scale, hot: false)
            let hot = CombatReadability.effectScale(scale: scale, hot: true)
            runner.expect(
                hot < cool && hot > cool * 0.80 && hot < cool * 0.98,
                "effectScale thermal attenuation should gently reduce scale at \(scale): cool=\(cool), hot=\(hot)"
            )
        }
    }

    private static func testAttackAxisDirections(_ runner: inout ProbeRunner) {
        let invSqrt2 = 1.0 / Double(2.0).squareRoot()

        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 0, bx: 10, by: 0), expectedX: 1, expectedY: 0, "+X cardinal")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 10, ay: 0, bx: 0, by: 0), expectedX: -1, expectedY: 0, "-X cardinal")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 0, bx: 0, by: 10), expectedX: 0, expectedY: 1, "+Y cardinal")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 10, bx: 0, by: 0), expectedX: 0, expectedY: -1, "-Y cardinal")

        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 1, ay: 2, bx: 4, by: 6), expectedX: 0.6, expectedY: 0.8, "3-4-5 Q1")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 1, ay: 2, bx: -2, by: 6), expectedX: -0.6, expectedY: 0.8, "3-4-5 Q2")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 1, ay: 2, bx: -2, by: -2), expectedX: -0.6, expectedY: -0.8, "3-4-5 Q3")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 1, ay: 2, bx: 4, by: -2), expectedX: 0.6, expectedY: -0.8, "3-4-5 Q4")

        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 0, bx: 5, by: 5), expectedX: invSqrt2, expectedY: invSqrt2, "diagonal Q1")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 0, bx: -5, by: 5), expectedX: -invSqrt2, expectedY: invSqrt2, "diagonal Q2")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 0, bx: -5, by: -5), expectedX: -invSqrt2, expectedY: -invSqrt2, "diagonal Q3")
        runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 0, bx: 5, by: -5), expectedX: invSqrt2, expectedY: -invSqrt2, "diagonal Q4")

        let sampleDeltas: [(Double, Double)] = [
            (3, 1), (2, 1), (3, 2), (2, 3), (1, 2), (1, 3),
            (-3, 1), (-1, 3), (-3, -2), (2, -3), (5, -12), (-8, 15)
        ]
        for (dx, dy) in sampleDeltas {
            let norm = (dx * dx + dy * dy).squareRoot()
            let axis = CombatReadability.attackAxis(ax: 100.25, ay: -50.5, bx: 100.25 + dx, by: -50.5 + dy)
            runner.expectUnitAxis(axis, expectedX: dx / norm, expectedY: dy / norm, "translated delta (\(dx), \(dy))")
        }

        let forward = CombatReadability.attackAxis(ax: 12.5, ay: -7.25, bx: -4.0, by: 19.75)
        let reverse = CombatReadability.attackAxis(ax: -4.0, ay: 19.75, bx: 12.5, by: -7.25)
        runner.expect(
            abs(Double(forward.x + reverse.x)) <= 1e-6 && abs(Double(forward.y + reverse.y)) <= 1e-6,
            "attackAxis must be antisymmetric: forward=\(forward), reverse=\(reverse)"
        )
    }

    private static func testAttackAxisEdgeCases(_ runner: inout ProbeRunner) {
        let invSqrt2 = 1.0 / Double(2.0).squareRoot()
        let twoOverSqrt5 = 2.0 / Double(5.0).squareRoot()
        let oneOverSqrt5 = 1.0 / Double(5.0).squareRoot()

        // Zero-length inputs
        let zeroCases: [(Double, Double, Double, Double)] = [
            (0.0, 0.0, 0.0, 0.0),
            (-0.0, 0.0, 0.0, -0.0),
            (42.5, -19.25, 42.5, -19.25),
            (1e300, -1e300, 1e300, -1e300)
        ]
        for (ax, ay, bx, by) in zeroCases {
            runner.expectUnitAxis(
                CombatReadability.attackAxis(ax: ax, ay: ay, bx: bx, by: by),
                expectedX: 1.0,
                expectedY: 0.0,
                "zero-length (\(ax), \(ay)) -> (\(bx), \(by))"
            )
        }

        // Non-finite inputs in every parameter slot
        let badValues: [Double] = [.nan, .signalingNaN, .infinity, -.infinity]
        for bad in badValues {
            runner.expectUnitAxis(CombatReadability.attackAxis(ax: bad, ay: 0, bx: 1, by: 2), expectedX: 1, expectedY: 0, "bad ax=\(bad)")
            runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: bad, bx: 1, by: 2), expectedX: 1, expectedY: 0, "bad ay=\(bad)")
            runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 1, bx: bad, by: 2), expectedX: 1, expectedY: 0, "bad bx=\(bad)")
            runner.expectUnitAxis(CombatReadability.attackAxis(ax: 0, ay: 1, bx: 2, by: bad), expectedX: 1, expectedY: 0, "bad by=\(bad)")
        }

        // Sum-of-squares overflow with finite deltas
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: 3e200, by: 4e200),
            expectedX: 0.6,
            expectedY: 0.8,
            "hypot overflow 3e200/4e200"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: -1e300, by: 1e300),
            expectedX: -invSqrt2,
            expectedY: invSqrt2,
            "hypot overflow -1e300/1e300"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: Double.greatestFiniteMagnitude, by: 0),
            expectedX: 1.0,
            expectedY: 0.0,
            "greatestFiniteMagnitude +X"
        )

        // Subtraction overflow (bx - ax or by - ay exceeds Double.greatestFiniteMagnitude)
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: -1e308, ay: 0, bx: 1e308, by: 0),
            expectedX: 1.0,
            expectedY: 0.0,
            "subtraction overflow +X"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 1e308, ay: 0, bx: -1e308, by: 0),
            expectedX: -1.0,
            expectedY: 0.0,
            "subtraction overflow -X"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: -1.5e308, ay: -1.5e308, bx: 1.5e308, by: 1.5e308),
            expectedX: invSqrt2,
            expectedY: invSqrt2,
            "subtraction overflow diagonal"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(
                ax: -Double.greatestFiniteMagnitude,
                ay: 0,
                bx: Double.greatestFiniteMagnitude,
                by: Double.greatestFiniteMagnitude
            ),
            expectedX: twoOverSqrt5,
            expectedY: oneOverSqrt5,
            "subtraction overflow 2:1 ratio"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(
                ax: 0,
                ay: Double.greatestFiniteMagnitude,
                bx: 0,
                by: -Double.greatestFiniteMagnitude
            ),
            expectedX: 0.0,
            expectedY: -1.0,
            "subtraction overflow -Y"
        )

        // Sum-of-squares underflow (tiny normals and subnormals)
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: 3e-200, by: 4e-200),
            expectedX: 0.6,
            expectedY: 0.8,
            "underflow 3e-200/4e-200"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: -3e-300, by: -4e-300),
            expectedX: -0.6,
            expectedY: -0.8,
            "underflow -3e-300/-4e-300"
        )

        let tiny = Double.leastNonzeroMagnitude
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: 3.0 * tiny, by: 4.0 * tiny),
            expectedX: 0.6,
            expectedY: 0.8,
            "subnormal 3:4:5"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: tiny, by: -tiny),
            expectedX: invSqrt2,
            expectedY: -invSqrt2,
            "subnormal diagonal"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: 0, by: tiny),
            expectedX: 0.0,
            expectedY: 1.0,
            "subnormal +Y"
        )

        // Extreme aspect ratios
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: 1e200, by: 1e-200),
            expectedX: 1.0,
            expectedY: 0.0,
            "extreme aspect ratio +X"
        )
        runner.expectUnitAxis(
            CombatReadability.attackAxis(ax: 0, ay: 0, bx: 1e-200, by: -1e200),
            expectedX: 0.0,
            expectedY: -1.0,
            "extreme aspect ratio -Y"
        )
    }
}
