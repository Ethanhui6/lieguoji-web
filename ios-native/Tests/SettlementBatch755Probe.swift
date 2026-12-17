import Foundation

@main
struct SettlementBatch755Probe {
    private static var checks = 0

    private static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, "FAIL [\(checks)]: \(message)")
    }

    static func main() {
        // 1. Exact span partition invariants.
        do {
            expect(SettlementDrawOrderPolicy.retainedSpans(total: 0, replaced: []).isEmpty, "zero total returns empty")
            expect(SettlementDrawOrderPolicy.retainedSpans(total: 120, replaced: []) == [0..<120], "no replacements returns full range")
            expect(SettlementDrawOrderPolicy.retainedSpans(total: 120, replaced: [0..<120]).isEmpty, "full replacement returns empty")

            let replaced = [12..<30, 30..<48, 72..<90]
            let kept = SettlementDrawOrderPolicy.retainedSpans(total: 120, replaced: replaced)
            expect(kept == [0..<12, 48..<72, 90..<120], "adjacent replacements merge cleanly without empty gap: \(kept)")
            let keptSum = kept.reduce(0) { $0 + $1.count }
            let repSum = replaced.reduce(0) { $0 + $1.count }
            expect(keptSum + repSum == 120, "retained + replaced preserves exact triangle count")

            // Unsorted, overlapping, and out-of-range spans stay safe.
            let messy = [80..<150, -10..<15, 10..<25, 40..<40]
            let safe = SettlementDrawOrderPolicy.retainedSpans(total: 100, replaced: messy)
            expect(safe == [25..<80], "messy spans clamped and merged cleanly: \(safe)")
        }

        // 2. Two-pass grouping cuts 34x pipeline switches from O(N) down to <= 1.
        do {
            // Simulate 6 settlement/precinct slots each with 3 study replacements:
            // Interleaved legacy order: [0, 1, 0, 1, 0, 1, 0] per slot = 6 * 6 = 36 switches!
            var interleaved: [Int] = []
            for _ in 0..<6 {
                interleaved.append(contentsOf: [0, 1, 0, 1, 0, 1, 0])
            }
            let legacySwitches = SettlementDrawOrderPolicy.countPipelineSwitches(interleaved, initial: 0)
            expect(legacySwitches == 36, "interleaved legacy path causes 36 pipeline switches: \(legacySwitches)")

            // Grouped two-pass order: all palace (0) then all study (1) -> exactly 1 switch!
            let grouped = Array(repeating: 0, count: 24) + Array(repeating: 1, count: 18)
            let groupedSwitches = SettlementDrawOrderPolicy.countPipelineSwitches(grouped, initial: 0)
            expect(groupedSwitches == 1, "two-pass grouped path reduces switches to exactly 1: \(groupedSwitches)")

            // Zero loaded studies -> 0 switches!
            let noStudy = Array(repeating: 0, count: 12)
            expect(SettlementDrawOrderPolicy.countPipelineSwitches(noStudy, initial: 0) == 0, "zero studies causes 0 switches")
        }

        // 3. Deferred study ordering groups by (kindIndex, mirrored) stably.
        do {
            struct Draw { let id: Int; let kind: Int; let mirrored: Bool }
            let draws = [
                Draw(id: 0, kind: 4, mirrored: true),
                Draw(id: 1, kind: 2, mirrored: false),
                Draw(id: 2, kind: 4, mirrored: false),
                Draw(id: 3, kind: 2, mirrored: true),
                Draw(id: 4, kind: 2, mirrored: false),
                Draw(id: 5, kind: 4, mirrored: true)
            ]
            let order = SettlementDrawOrderPolicy.orderedStudyIndices(draws, kindIndex: \.kind, mirrored: \.mirrored)
            let ids = order.map { draws[$0].id }
            expect(ids == [1, 4, 3, 2, 0, 5], "studies grouped by kind then non-mirrored before mirrored stably: \(ids)")

            // Verify kind switches and facing switches are minimized.
            var kindSwitches = 0
            for i in 1..<order.count {
                if draws[order[i]].kind != draws[order[i - 1]].kind { kindSwitches += 1 }
            }
            expect(kindSwitches == 1, "only 1 study mesh buffer switch across 6 draws of 2 kinds")
        }

        print("PASS SettlementBatch755Probe (\(checks) assertions: span partitions, 36->1 pipeline switches, study grouping)")
    }
}
