import Foundation

@main
enum SettlementBatch743Probe {
    private struct SanctuaryItem {
        let factor: Float
        let shown: Bool
    }

    private struct Scenario {
        let name: String
        let items: [SanctuaryItem]
        let expectStableWindow: Bool
    }

    static func main() {
        var totalComparisons = 0
        testEmptyAndReset(comparisons: &totalComparisons)
        testInvalidRecordsUntilReset()
        testThresholdBoundaries(comparisons: &totalComparisons)
        testMixedAndContinuousSweeps(comparisons: &totalComparisons)
        testCanGrowExhaustive()
        print("SettlementBatch743Probe PASSED: \(totalComparisons) scale comparisons, 16 canGrow states verified.")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        line: UInt = #line
    ) {
        if !condition() {
            fatalError("SettlementBatch743Probe FAILED (line \(line)): \(message())")
        }
    }

    private static func stepFloat(_ value: Float, by ulps: Int) -> Float {
        var current = value
        if ulps > 0 {
            for _ in 0..<ulps {
                current = current.nextUp
            }
        } else if ulps < 0 {
            for _ in 0..<(-ulps) {
                current = current.nextDown
            }
        }
        return current
    }

    private static func fullScanNeedsRefresh(
        items: [SanctuaryItem],
        scale: Double
    ) -> Bool {
        for item in items {
            guard item.factor.isFinite, item.factor > 0 else {
                return true
            }
        }
        guard scale.isFinite, scale > 0 else {
            return true
        }
        let floatScale = Float(scale)
        guard floatScale.isFinite, floatScale > 0 else {
            return true
        }
        for item in items {
            let metric = item.factor * floatScale
            if item.shown {
                if metric < 5.6 {
                    return true
                }
            } else {
                if metric >= 6.5 {
                    return true
                }
            }
        }
        return false
    }

    private static func verifyAgainstFullScan(
        policy: SettlementBatchPolicy,
        items: [SanctuaryItem],
        scale: Double,
        context: String,
        comparisons: inout Int,
        line: UInt = #line
    ) -> Bool {
        let actual = policy.needsRefresh(scale: scale)
        let expected = fullScanNeedsRefresh(items: items, scale: scale)
        comparisons += 1
        expect(
            actual == expected,
            "\(context) scale=\(scale) Float(scale)=\(Float(scale)): actual=\(actual), expected=\(expected)",
            line: line
        )
        return actual
    }

    private static func testEmptyAndReset(comparisons: inout Int) {
        var policy = SettlementBatchPolicy()
        let normalScales: [Double] = [
            Double(Float.leastNonzeroMagnitude),
            1e-6, 0.01, 0.5, 1.0, 5.6, 6.5, 42.0, 1e12,
            Double(Float.greatestFiniteMagnitude)
        ]
        let abnormalScales: [Double] = [
            0.0, -0.0, -1e-6, -10.0,
            Double.nan, Double.infinity, -Double.infinity,
            Double.leastNonzeroMagnitude, 1e100
        ]

        for scale in normalScales {
            let result = verifyAgainstFullScan(
                policy: policy,
                items: [],
                scale: scale,
                context: "empty-normal",
                comparisons: &comparisons
            )
            expect(!result, "Empty policy must pass normal scale \(scale)")
        }
        for scale in abnormalScales {
            let result = verifyAgainstFullScan(
                policy: policy,
                items: [],
                scale: scale,
                context: "empty-abnormal",
                comparisons: &comparisons
            )
            expect(result, "Empty policy must conservatively refresh on abnormal scale \(scale)")
        }

        policy.record(factor: 1.0, shown: true)
        policy.record(factor: 1.0, shown: false)
        expect(policy.needsRefresh(scale: 4.0), "Recorded shown item should trigger refresh below threshold")
        expect(policy.needsRefresh(scale: 7.0), "Recorded hidden item should trigger refresh above threshold")

        policy.reset()
        expect(
            policy.minShownFactor == nil && policy.maxHiddenFactor == nil && !policy.isInvalidated,
            "reset() must clear bounds and invalidation state"
        )
        for scale in normalScales {
            expect(!policy.needsRefresh(scale: scale), "Post-reset policy must pass normal scale \(scale)")
        }
        for scale in abnormalScales {
            expect(policy.needsRefresh(scale: scale), "Post-reset policy must still reject abnormal scale \(scale)")
        }
    }

    private static func testInvalidRecordsUntilReset() {
        let invalidFactors: [Float] = [
            0.0, -0.0, -0.25, -100.0,
            Float.nan, Float.infinity, -Float.infinity
        ]
        let probeScales: [Double] = [0.5, 1.0, 6.0, 10.0, 100.0]

        for badFactor in invalidFactors {
            for shown in [true, false] {
                var policy = SettlementBatchPolicy()
                policy.record(factor: 1.0, shown: true)
                policy.record(factor: badFactor, shown: shown)
                policy.record(factor: 0.5, shown: false)

                for scale in probeScales {
                    expect(
                        policy.needsRefresh(scale: scale),
                        "Invalid factor \(badFactor) (shown=\(shown)) must keep needsRefresh=true at scale=\(scale)"
                    )
                }

                policy.reset()
                for scale in probeScales {
                    expect(!policy.needsRefresh(scale: scale), "reset() must clear invalidation for scale=\(scale)")
                }

                policy.record(factor: 1.0, shown: true)
                expect(!policy.needsRefresh(scale: 6.0), "Valid record after reset() must work at scale=6.0")
                expect(policy.needsRefresh(scale: 5.5), "Valid record after reset() must detect drop at scale=5.5")
            }
        }
    }

    private static func testThresholdBoundaries(comparisons: inout Int) {
        // Exact 5.6 / 6.5 boundaries for unit factor
        var shownUnit = SettlementBatchPolicy()
        shownUnit.record(factor: 1.0, shown: true)
        expect(!shownUnit.needsRefresh(scale: Double(Float(5.6))), "factor*scale == 5.6 must not refresh")
        expect(shownUnit.needsRefresh(scale: Double(Float(5.6).nextDown)), "factor*scale < 5.6 must refresh")
        expect(!shownUnit.needsRefresh(scale: Double(Float(5.6).nextUp)), "factor*scale > 5.6 must not refresh")
        // 5.59999995 is < 5.6 in Double, but rounds to Float(5.6)
        let roundedToFivePointSix = 5.59999995
        expect(Float(roundedToFivePointSix) == Float(5.6), "Test precondition: Double rounds to Float(5.6)")
        expect(
            !shownUnit.needsRefresh(scale: roundedToFivePointSix),
            "Must use Float(scale) semantics when Double rounds to Float(5.6)"
        )

        var hiddenUnit = SettlementBatchPolicy()
        hiddenUnit.record(factor: 1.0, shown: false)
        expect(hiddenUnit.needsRefresh(scale: Double(Float(6.5))), "factor*scale == 6.5 must refresh")
        expect(!hiddenUnit.needsRefresh(scale: Double(Float(6.5).nextDown)), "factor*scale < 6.5 must not refresh")
        expect(hiddenUnit.needsRefresh(scale: Double(Float(6.5).nextUp)), "factor*scale > 6.5 must refresh")

        // Multi-factor ULP neighborhoods around both thresholds
        let factors: [Float] = [0.25, 0.3, 0.7, 1.0, 1.1, 1.37, 2.0, 2.7, 3.3, 5.6, 6.5, 13.0]
        for factor in factors {
            for shown in [true, false] {
                let items = [SanctuaryItem(factor: factor, shown: shown)]
                var policy = SettlementBatchPolicy()
                policy.record(factor: factor, shown: shown)

                let target: Float = shown ? 5.6 : 6.5
                let approxBoundary = target / factor
                var sawTrue = false
                var sawFalse = false

                for ulp in -8...8 {
                    let candidate = stepFloat(approxBoundary, by: ulp)
                    let refreshed = verifyAgainstFullScan(
                        policy: policy,
                        items: items,
                        scale: Double(candidate),
                        context: "threshold(factor=\(factor),shown=\(shown),ulp=\(ulp))",
                        comparisons: &comparisons
                    )
                    if refreshed { sawTrue = true } else { sawFalse = true }
                }
                expect(
                    sawTrue && sawFalse,
                    "Expected transition across ULP neighborhood for factor=\(factor), shown=\(shown)"
                )
            }
        }
    }

    private static func testMixedAndContinuousSweeps(comparisons: inout Int) {
        let scenarios: [Scenario] = [
            Scenario(
                name: "shown-only",
                items: [
                    SanctuaryItem(factor: 1.37, shown: true),
                    SanctuaryItem(factor: 0.45, shown: true),
                    SanctuaryItem(factor: 2.8, shown: true),
                    SanctuaryItem(factor: 0.82, shown: true)
                ],
                expectStableWindow: true
            ),
            Scenario(
                name: "hidden-only",
                items: [
                    SanctuaryItem(factor: 0.35, shown: false),
                    SanctuaryItem(factor: 1.9, shown: false),
                    SanctuaryItem(factor: 0.72, shown: false),
                    SanctuaryItem(factor: 1.45, shown: false)
                ],
                expectStableWindow: true
            ),
            Scenario(
                name: "mixed-stable-window",
                items: [
                    SanctuaryItem(factor: 1.6, shown: true),
                    SanctuaryItem(factor: 1.2, shown: true),
                    SanctuaryItem(factor: 2.5, shown: true),
                    SanctuaryItem(factor: 0.4, shown: false),
                    SanctuaryItem(factor: 0.9, shown: false),
                    SanctuaryItem(factor: 0.75, shown: false)
                ],
                expectStableWindow: true
            ),
            Scenario(
                name: "mixed-hysteresis-band",
                items: [
                    SanctuaryItem(factor: 1.0, shown: true),
                    SanctuaryItem(factor: 1.0, shown: false)
                ],
                expectStableWindow: true
            ),
            Scenario(
                name: "mixed-overlapping-empty-window",
                items: [
                    SanctuaryItem(factor: 0.8, shown: true),
                    SanctuaryItem(factor: 0.5, shown: true),
                    SanctuaryItem(factor: 1.1, shown: false),
                    SanctuaryItem(factor: 1.5, shown: false)
                ],
                expectStableWindow: false
            ),
            Scenario(
                name: "mixed-wide-dynamic-range",
                items: [
                    SanctuaryItem(factor: 50.0, shown: true),
                    SanctuaryItem(factor: 0.05, shown: true),
                    SanctuaryItem(factor: 0.01, shown: true),
                    SanctuaryItem(factor: 0.002, shown: false),
                    SanctuaryItem(factor: 0.008, shown: false)
                ],
                expectStableWindow: true
            ),
            Scenario(
                name: "mixed-dense-non-dyadic",
                items: [
                    SanctuaryItem(factor: 3.17, shown: true),
                    SanctuaryItem(factor: 1.73, shown: true),
                    SanctuaryItem(factor: 1.41, shown: true),
                    SanctuaryItem(factor: 1.13, shown: true),
                    SanctuaryItem(factor: 0.23, shown: false),
                    SanctuaryItem(factor: 0.61, shown: false),
                    SanctuaryItem(factor: 0.97, shown: false),
                    SanctuaryItem(factor: 0.89, shown: false)
                ],
                expectStableWindow: true
            )
        ]

        var continuousScales: [Double] = []
        for step in 1...1000 {
            continuousScales.append(Double(step) * 0.025)
        }
        var geo = 1e-4
        while geo <= 1e4 {
            continuousScales.append(geo)
            geo *= 1.03
        }
        let specialScales: [Double] = [
            0.0, -0.0, -1.0, Double.nan, Double.infinity, -Double.infinity,
            Double.leastNonzeroMagnitude, Double(Float.leastNonzeroMagnitude),
            Double(Float.greatestFiniteMagnitude), 1e100
        ]

        for scenario in scenarios {
            var policy = SettlementBatchPolicy()
            for item in scenario.items {
                policy.record(factor: item.factor, shown: item.shown)
            }

            var sawStable = false
            var sawRefresh = false

            for scale in continuousScales {
                let refreshed = verifyAgainstFullScan(
                    policy: policy,
                    items: scenario.items,
                    scale: scale,
                    context: scenario.name,
                    comparisons: &comparisons
                )
                if refreshed { sawRefresh = true } else { sawStable = true }
            }

            for item in scenario.items {
                let base = (item.shown ? Float(5.6) : Float(6.5)) / item.factor
                for ulp in -4...4 {
                    let candidate = stepFloat(base, by: ulp)
                    let refreshed = verifyAgainstFullScan(
                        policy: policy,
                        items: scenario.items,
                        scale: Double(candidate),
                        context: "\(scenario.name)-ulp",
                        comparisons: &comparisons
                    )
                    if refreshed { sawRefresh = true } else { sawStable = true }
                }
            }

            for scale in specialScales {
                _ = verifyAgainstFullScan(
                    policy: policy,
                    items: scenario.items,
                    scale: scale,
                    context: "\(scenario.name)-special",
                    comparisons: &comparisons
                )
            }

            expect(sawRefresh, "\(scenario.name) must trigger refresh on out-of-range scales")
            if scenario.expectStableWindow {
                expect(sawStable, "\(scenario.name) expected a non-empty stable scale window")
            } else {
                expect(!sawStable, "\(scenario.name) expected no stable scale window")
            }
        }
    }

    private static func testCanGrowExhaustive() {
        let bools = [false, true]
        for eraMatches in bools {
            for previousGates in bools {
                for gates in bools {
                    for hadMarket in bools {
                        let expected: Bool
                        if !eraMatches {
                            expected = false
                        } else if !hadMarket {
                            expected = true
                        } else {
                            expected = !previousGates && !gates
                        }
                        let actual = SettlementBatchPolicy.canGrow(
                            eraMatches: eraMatches,
                            previousGates: previousGates,
                            gates: gates,
                            hadMarket: hadMarket
                        )
                        expect(
                            actual == expected,
                            "canGrow(era:\(eraMatches), prevGates:\(previousGates), gates:\(gates), hadMarket:\(hadMarket)) = \(actual), expected \(expected)"
                        )
                    }
                }
            }
        }

        // Key named checks
        expect(
            SettlementBatchPolicy.canGrow(eraMatches: true, previousGates: false, gates: false, hadMarket: true),
            "Same era + market + both gates closed must allow growth"
        )
        expect(
            !SettlementBatchPolicy.canGrow(eraMatches: true, previousGates: true, gates: true, hadMarket: true),
            "Same era + market + both gates open must disallow growth"
        )
        expect(
            !SettlementBatchPolicy.canGrow(eraMatches: true, previousGates: false, gates: true, hadMarket: true),
            "Same era + market + gates opened must disallow growth"
        )
        expect(
            !SettlementBatchPolicy.canGrow(eraMatches: true, previousGates: true, gates: false, hadMarket: true),
            "Same era + market + gates closed from open must disallow growth"
        )
        expect(
            SettlementBatchPolicy.canGrow(eraMatches: true, previousGates: true, gates: true, hadMarket: false),
            "Same era + no market must allow growth regardless of gates"
        )
        expect(
            !SettlementBatchPolicy.canGrow(eraMatches: false, previousGates: false, gates: false, hadMarket: false),
            "Mismatched era must never allow growth"
        )
    }
}
