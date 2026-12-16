import Foundation

enum FramePacingReport {
    static func stats(intervals: [Double], refreshHz: Int) -> [String: Any] {
        var valid: [Double] = []
        valid.reserveCapacity(intervals.count)
        var rejected = 0

        for dt in intervals {
            if dt.isFinite && dt > 0.0 {
                valid.append(dt)
            } else {
                rejected += 1
            }
        }

        let budgetMs: Double?
        let hzValue: Any
        let budgetValue: Any
        if refreshHz > 0 {
            let budget = 1000.0 / Double(refreshHz)
            budgetMs = budget
            hzValue = refreshHz
            budgetValue = budget
        } else {
            budgetMs = nil
            hzValue = NSNull()
            budgetValue = NSNull()
        }

        guard !valid.isEmpty else {
            return [
                "n": 0,
                "rejected": rejected,
                "hz": hzValue,
                "budgetMs": budgetValue,
                "p50": NSNull(),
                "p95": NSNull(),
                "p99": NSNull(),
                "max": NSNull(),
                "over50": NSNull(),
                "over250": NSNull(),
                "durationMs": NSNull(),
                "excessMs": NSNull(),
                "excessMsPerSecond": NSNull()
            ]
        }

        let sorted = valid.sorted()
        let p50 = nearestRankPercentile(50, sorted: sorted)
        let p95 = nearestRankPercentile(95, sorted: sorted)
        let p99 = nearestRankPercentile(99, sorted: sorted)
        let maxInterval = sorted[sorted.count - 1]

        var over50 = 0
        var over250 = 0
        var durationMs = 0.0
        for dt in valid {
            if dt > 50.0 {
                over50 += 1
            }
            if dt > 250.0 {
                over250 += 1
            }
            durationMs += dt
        }

        let durationValue: Any
        if durationMs.isFinite {
            durationValue = durationMs
        } else {
            durationValue = NSNull()
        }

        let excessValue: Any
        let excessPerSecondValue: Any
        if let budget = budgetMs {
            var excessMs = 0.0
            for dt in valid {
                let over = dt - budget
                if over > 0.0 {
                    excessMs += over
                }
            }

            if excessMs.isFinite {
                excessValue = excessMs
                if durationMs.isFinite {
                    let durationSeconds = durationMs / 1000.0
                    if durationSeconds > 0.0 {
                        let rate = excessMs / durationSeconds
                        if rate.isFinite {
                            excessPerSecondValue = rate
                        } else {
                            excessPerSecondValue = NSNull()
                        }
                    } else if excessMs == 0.0 {
                        excessPerSecondValue = 0.0
                    } else {
                        excessPerSecondValue = NSNull()
                    }
                } else {
                    excessPerSecondValue = NSNull()
                }
            } else {
                excessValue = NSNull()
                excessPerSecondValue = NSNull()
            }
        } else {
            excessValue = NSNull()
            excessPerSecondValue = NSNull()
        }

        return [
            "n": valid.count,
            "rejected": rejected,
            "hz": hzValue,
            "budgetMs": budgetValue,
            "p50": p50,
            "p95": p95,
            "p99": p99,
            "max": maxInterval,
            "over50": over50,
            "over250": over250,
            "durationMs": durationValue,
            "excessMs": excessValue,
            "excessMsPerSecond": excessPerSecondValue
        ]
    }

    private static func nearestRankPercentile(_ percentile: Int, sorted: [Double]) -> Double {
        let count = sorted.count
        let rank = (count / 100) * percentile + ((count % 100) * percentile + 99) / 100
        let index = Swift.max(0, Swift.min(count - 1, rank - 1))
        return sorted[index]
    }
}
