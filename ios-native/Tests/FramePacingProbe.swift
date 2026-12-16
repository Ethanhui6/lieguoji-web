#if FRAME_PACING_PROBE
import Foundation
@main
struct FramePacingProbe {
    private struct ProbeFailure: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    private static let expectedKeys: Set<String> = [
        "n",
        "rejected",
        "hz",
        "budgetMs",
        "p50",
        "p95",
        "p99",
        "max",
        "over50",
        "over250",
        "durationMs",
        "excessMs",
        "excessMsPerSecond"
    ]

    static func main() throws {
        try verifyNormalAndNearestRank()
        try verifyInvalidFilteringAndEmptySamples()
        try verifyNonPositiveRefreshRates()
        try verifyLongStallPreservation()
        try verify60Vs120HzComparison()
        try verifyOverflowJSONSafety()
        print("FramePacingProbe: all checks passed")
    }

    private static func verifyNormalAndNearestRank() throws {
        let shuffled: [Double] = [
            20, 5, 13, 1, 18, 9, 15, 3, 11, 7,
            19, 4, 14, 2, 17, 8, 16, 6, 12, 10
        ]
        let report = FramePacingReport.stats(intervals: shuffled, refreshHz: 60)
        try verifyJSON(report, context: "normal_20_60hz")

        let budget = 1000.0 / 60.0
        let expectedExcess = (17.0 - budget) + (18.0 - budget) + (19.0 - budget) + (20.0 - budget)
        try expectInt(report, "n", 20, context: "normal_20_60hz")
        try expectInt(report, "rejected", 0, context: "normal_20_60hz")
        try expectInt(report, "hz", 60, context: "normal_20_60hz")
        try expectDouble(report, "budgetMs", budget, context: "normal_20_60hz")
        try expectDouble(report, "p50", 10.0, context: "normal_20_60hz")
        try expectDouble(report, "p95", 19.0, context: "normal_20_60hz")
        try expectDouble(report, "p99", 20.0, context: "normal_20_60hz")
        try expectDouble(report, "max", 20.0, context: "normal_20_60hz")
        try expectInt(report, "over50", 0, context: "normal_20_60hz")
        try expectInt(report, "over250", 0, context: "normal_20_60hz")
        try expectDouble(report, "durationMs", 210.0, context: "normal_20_60hz")
        try expectDouble(report, "excessMs", expectedExcess, context: "normal_20_60hz")
        try expectDouble(report, "excessMsPerSecond", expectedExcess / 0.210, context: "normal_20_60hz")

        let pair = FramePacingReport.stats(intervals: [30.0, 10.0], refreshHz: 60)
        try verifyJSON(pair, context: "nearest_rank_pair")
        try expectDouble(pair, "p50", 10.0, context: "nearest_rank_pair")
        try expectDouble(pair, "p95", 30.0, context: "nearest_rank_pair")
        try expectDouble(pair, "p99", 30.0, context: "nearest_rank_pair")
        try expectDouble(pair, "max", 30.0, context: "nearest_rank_pair")

        let single = FramePacingReport.stats(intervals: [16.5], refreshHz: 60)
        try verifyJSON(single, context: "single_sample")
        try expectInt(single, "n", 1, context: "single_sample")
        try expectDouble(single, "p50", 16.5, context: "single_sample")
        try expectDouble(single, "p95", 16.5, context: "single_sample")
        try expectDouble(single, "p99", 16.5, context: "single_sample")
        try expectDouble(single, "max", 16.5, context: "single_sample")
        try expectDouble(single, "excessMs", 0.0, context: "single_sample")
        try expectDouble(single, "excessMsPerSecond", 0.0, context: "single_sample")
    }

    private static func verifyInvalidFilteringAndEmptySamples() throws {
        let mixed: [Double] = [
            16.0, 0.0, -0.0, -12.5, .nan, .signalingNaN, .infinity, -.infinity, 20.0
        ]
        let mixedReport = FramePacingReport.stats(intervals: mixed, refreshHz: 60)
        try verifyJSON(mixedReport, context: "mixed_invalid")

        let budget60 = 1000.0 / 60.0
        let expectedExcess = 20.0 - budget60
        try expectInt(mixedReport, "n", 2, context: "mixed_invalid")
        try expectInt(mixedReport, "rejected", 7, context: "mixed_invalid")
        try expectDouble(mixedReport, "p50", 16.0, context: "mixed_invalid")
        try expectDouble(mixedReport, "p95", 20.0, context: "mixed_invalid")
        try expectDouble(mixedReport, "p99", 20.0, context: "mixed_invalid")
        try expectDouble(mixedReport, "max", 20.0, context: "mixed_invalid")
        try expectDouble(mixedReport, "durationMs", 36.0, context: "mixed_invalid")
        try expectDouble(mixedReport, "excessMs", expectedExcess, context: "mixed_invalid")
        try expectDouble(mixedReport, "excessMsPerSecond", expectedExcess / 0.036, context: "mixed_invalid")

        let emptyReport = FramePacingReport.stats(intervals: [], refreshHz: 60)
        let emptyJSON = try verifyJSON(emptyReport, context: "empty_60hz")
        try expectInt(emptyReport, "n", 0, context: "empty_60hz")
        try expectInt(emptyReport, "rejected", 0, context: "empty_60hz")
        try expectInt(emptyReport, "hz", 60, context: "empty_60hz")
        try expectDouble(emptyReport, "budgetMs", budget60, context: "empty_60hz")
        for key in ["p50", "p95", "p99", "max", "over50", "over250", "durationMs", "excessMs", "excessMsPerSecond"] {
            try expectNull(emptyReport, key, context: "empty_60hz")
        }
        guard emptyJSON.contains("\"p50\":null") && emptyJSON.contains("\"excessMsPerSecond\":null") else {
            throw ProbeFailure(message: "empty_60hz: expected null tokens in JSON, got \(emptyJSON)")
        }

        let allInvalid = FramePacingReport.stats(intervals: [0.0, -1.0, .nan, .infinity, -.infinity], refreshHz: 120)
        try verifyJSON(allInvalid, context: "all_invalid_120hz")
        try expectInt(allInvalid, "n", 0, context: "all_invalid_120hz")
        try expectInt(allInvalid, "rejected", 5, context: "all_invalid_120hz")
        try expectInt(allInvalid, "hz", 120, context: "all_invalid_120hz")
        try expectDouble(allInvalid, "budgetMs", 1000.0 / 120.0, context: "all_invalid_120hz")
        for key in ["p50", "p95", "p99", "max", "over50", "over250", "durationMs", "excessMs", "excessMsPerSecond"] {
            try expectNull(allInvalid, key, context: "all_invalid_120hz")
        }
    }

    private static func verifyNonPositiveRefreshRates() throws {
        let zeroHz = FramePacingReport.stats(intervals: [16.0, 50.0, 50.1, 250.0, 250.1], refreshHz: 0)
        let zeroHzJSON = try verifyJSON(zeroHz, context: "zero_hz")
        try expectInt(zeroHz, "n", 5, context: "zero_hz")
        try expectInt(zeroHz, "rejected", 0, context: "zero_hz")
        for key in ["hz", "budgetMs", "excessMs", "excessMsPerSecond"] {
            try expectNull(zeroHz, key, context: "zero_hz")
        }
        try expectDouble(zeroHz, "p50", 50.1, context: "zero_hz")
        try expectDouble(zeroHz, "p95", 250.1, context: "zero_hz")
        try expectDouble(zeroHz, "p99", 250.1, context: "zero_hz")
        try expectDouble(zeroHz, "max", 250.1, context: "zero_hz")
        try expectInt(zeroHz, "over50", 3, context: "zero_hz")
        try expectInt(zeroHz, "over250", 1, context: "zero_hz")
        try expectDouble(zeroHz, "durationMs", 616.2, context: "zero_hz")
        guard zeroHzJSON.contains("\"budgetMs\":null") && zeroHzJSON.contains("\"hz\":null") else {
            throw ProbeFailure(message: "zero_hz: expected null refresh fields in JSON, got \(zeroHzJSON)")
        }

        let negHzEmpty = FramePacingReport.stats(intervals: [], refreshHz: -60)
        try verifyJSON(negHzEmpty, context: "neg_hz_empty")
        try expectInt(negHzEmpty, "n", 0, context: "neg_hz_empty")
        try expectInt(negHzEmpty, "rejected", 0, context: "neg_hz_empty")
        for key in [
            "hz", "budgetMs", "p50", "p95", "p99", "max",
            "over50", "over250", "durationMs", "excessMs", "excessMsPerSecond"
        ] {
            try expectNull(negHzEmpty, key, context: "neg_hz_empty")
        }
    }

    private static func verifyLongStallPreservation() throws {
        var intervals = Array(repeating: 16.0, count: 98)
        intervals.append(120.0)
        intervals.append(1500.0)

        let report = FramePacingReport.stats(intervals: intervals, refreshHz: 60)
        try verifyJSON(report, context: "long_stall")

        let budget = 1000.0 / 60.0
        let duration = 98.0 * 16.0 + 120.0 + 1500.0
        let excess = (120.0 - budget) + (1500.0 - budget)
        try expectInt(report, "n", 100, context: "long_stall")
        try expectInt(report, "rejected", 0, context: "long_stall")
        try expectDouble(report, "p50", 16.0, context: "long_stall")
        try expectDouble(report, "p95", 16.0, context: "long_stall")
        try expectDouble(report, "p99", 120.0, context: "long_stall")
        try expectDouble(report, "max", 1500.0, context: "long_stall")
        try expectInt(report, "over50", 2, context: "long_stall")
        try expectInt(report, "over250", 1, context: "long_stall")
        try expectDouble(report, "durationMs", duration, context: "long_stall")
        try expectDouble(report, "excessMs", excess, context: "long_stall")
        try expectDouble(report, "excessMsPerSecond", excess / (duration / 1000.0), context: "long_stall")
    }

    private static func verify60Vs120HzComparison() throws {
        let intervals = Array(repeating: 10.0, count: 5)
        let r60 = FramePacingReport.stats(intervals: intervals, refreshHz: 60)
        let r120 = FramePacingReport.stats(intervals: intervals, refreshHz: 120)
        try verifyJSON(r60, context: "compare_60hz")
        try verifyJSON(r120, context: "compare_120hz")

        try expectInt(r60, "hz", 60, context: "compare_60hz")
        try expectDouble(r60, "budgetMs", 1000.0 / 60.0, context: "compare_60hz")
        try expectDouble(r60, "excessMs", 0.0, context: "compare_60hz")
        try expectDouble(r60, "excessMsPerSecond", 0.0, context: "compare_60hz")

        let budget120 = 1000.0 / 120.0
        let expectedExcess120 = 5.0 * (10.0 - budget120)
        try expectInt(r120, "hz", 120, context: "compare_120hz")
        try expectDouble(r120, "budgetMs", budget120, context: "compare_120hz")
        try expectDouble(r120, "p50", 10.0, context: "compare_120hz")
        try expectDouble(r120, "p95", 10.0, context: "compare_120hz")
        try expectDouble(r120, "p99", 10.0, context: "compare_120hz")
        try expectDouble(r120, "max", 10.0, context: "compare_120hz")
        try expectDouble(r120, "durationMs", 50.0, context: "compare_120hz")
        try expectDouble(r120, "excessMs", expectedExcess120, context: "compare_120hz")
        try expectDouble(r120, "excessMsPerSecond", expectedExcess120 / 0.050, context: "compare_120hz")
    }

    private static func verifyOverflowJSONSafety() throws {
        let huge = FramePacingReport.stats(intervals: [1e308, 1e308], refreshHz: 60)
        try verifyJSON(huge, context: "overflow_safety")
        try expectInt(huge, "n", 2, context: "overflow_safety")
        try expectInt(huge, "over50", 2, context: "overflow_safety")
        try expectInt(huge, "over250", 2, context: "overflow_safety")
        try expectNull(huge, "durationMs", context: "overflow_safety")
        try expectNull(huge, "excessMs", context: "overflow_safety")
        try expectNull(huge, "excessMsPerSecond", context: "overflow_safety")
    }

    @discardableResult
    private static func verifyJSON(_ dict: [String: Any], context: String) throws -> String {
        guard Set(dict.keys) == expectedKeys else {
            throw ProbeFailure(message: "\(context): key set mismatch \(dict.keys.sorted())")
        }
        guard JSONSerialization.isValidJSONObject(dict) else {
            throw ProbeFailure(message: "\(context): dictionary is not a valid JSON object")
        }
        let data = try JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])
        guard let jsonString = String(data: data, encoding: .utf8) else {
            throw ProbeFailure(message: "\(context): failed to decode UTF-8 JSON")
        }
        let decoded = try JSONSerialization.jsonObject(with: data, options: [])
        guard let decodedDict = decoded as? [String: Any], Set(decodedDict.keys) == expectedKeys else {
            throw ProbeFailure(message: "\(context): JSON round-trip key set mismatch")
        }
        for key in expectedKeys where dict[key] is NSNull {
            guard decodedDict[key] is NSNull else {
                throw ProbeFailure(message: "\(context): JSON round-trip lost NSNull for '\(key)'")
            }
        }
        return jsonString
    }

    private static func expectInt(_ dict: [String: Any], _ key: String, _ expected: Int, context: String) throws {
        guard let value = dict[key] as? Int, !(dict[key] is Bool) else {
            throw ProbeFailure(message: "\(context): expected Int for '\(key)', got \(String(describing: dict[key]))")
        }
        guard value == expected else {
            throw ProbeFailure(message: "\(context): '\(key)' expected \(expected), got \(value)")
        }
    }

    private static func expectDouble(
        _ dict: [String: Any],
        _ key: String,
        _ expected: Double,
        tolerance: Double = 1e-9,
        context: String
    ) throws {
        guard let value = dict[key] as? Double else {
            throw ProbeFailure(message: "\(context): expected Double for '\(key)', got \(String(describing: dict[key]))")
        }
        guard value.isFinite, abs(value - expected) <= tolerance else {
            throw ProbeFailure(message: "\(context): '\(key)' expected \(expected), got \(value)")
        }
    }

    private static func expectNull(_ dict: [String: Any], _ key: String, context: String) throws {
        guard dict[key] is NSNull else {
            throw ProbeFailure(message: "\(context): expected NSNull for '\(key)', got \(String(describing: dict[key]))")
        }
    }
}
#endif
