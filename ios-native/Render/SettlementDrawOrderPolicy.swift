import Foundation

/// Pure, deterministic draw-order & pipeline-grouping planner for 34× settlement/landmark
/// batches (v43.5.6 / Build 755). Separates opaque procedural `palacePipeline` draws from
/// detailed `studyPipeline` landmark replacements so depth-tested 34× close-ups perform
/// at most ONE pipeline transition per frame instead of thrashing per-building.
enum SettlementDrawOrderPolicy {
    struct Span: Equatable, Sendable {
        let lowerBound: Int
        let upperBound: Int
        var isEmpty: Bool { upperBound <= lowerBound }
        var count: Int { max(0, upperBound - lowerBound) }

        init(_ range: Range<Int>) {
            self.lowerBound = range.lowerBound
            self.upperBound = range.upperBound
        }

        init(lowerBound: Int, upperBound: Int) {
            self.lowerBound = lowerBound
            self.upperBound = upperBound
        }

        var range: Range<Int> { lowerBound..<upperBound }
    }

    /// Computes the remaining non-replaced vertex/index spans in ascending order given a
    /// total element count and the spans actually replaced by loaded study assets.
    /// Safe against empty, adjacent, overlapping, or out-of-range inputs.
    static func retainedSpans(total: Int, replaced: [Range<Int>]) -> [Range<Int>] {
        guard total > 0 else { return [] }
        if replaced.isEmpty { return [0..<total] }
        var clipped: [Range<Int>] = []
        clipped.reserveCapacity(replaced.count)
        for r in replaced {
            let lo = max(0, min(total, r.lowerBound))
            let hi = max(lo, min(total, r.upperBound))
            if hi > lo { clipped.append(lo..<hi) }
        }
        if clipped.isEmpty { return [0..<total] }
        clipped.sort { $0.lowerBound != $1.lowerBound ? $0.lowerBound < $1.lowerBound : $0.upperBound < $1.upperBound }

        var out: [Range<Int>] = []
        out.reserveCapacity(clipped.count + 1)
        var cursor = 0
        for r in clipped {
            if r.lowerBound > cursor {
                out.append(cursor..<r.lowerBound)
            }
            if r.upperBound > cursor {
                cursor = r.upperBound
            }
        }
        if cursor < total {
            out.append(cursor..<total)
        }
        return out
    }

    struct DeferredStudyKey: Equatable, Hashable, Sendable {
        let kindIndex: Int
        let mirrored: Bool
    }

    /// Sorts deferred study draws by `(kindIndex, mirrored, originalOrder)` so all instances
    /// sharing the same study mesh and culling winding issue consecutively with zero redundant
    /// `setRenderPipelineState`, `setFrontFacing`, or study vertex/index buffer binds.
    static func orderedStudyIndices<T>(
        _ items: [T],
        kindIndex: (T) -> Int,
        mirrored: (T) -> Bool
    ) -> [Int] {
        items.indices.sorted { a, b in
            let ka = kindIndex(items[a]), kb = kindIndex(items[b])
            if ka != kb { return ka < kb }
            let ma = mirrored(items[a]), mb = mirrored(items[b])
            if ma != mb { return !ma && mb }
            return a < b
        }
    }

    /// Counts pipeline transitions for a sequence of pipeline IDs (0 = palace, 1 = study),
    /// starting with palace pipeline already bound (0).
    static func countPipelineSwitches(_ sequence: [Int], initial: Int = 0) -> Int {
        var current = initial
        var switches = 0
        for p in sequence {
            if p != current {
                switches += 1
                current = p
            }
        }
        return switches
    }
}
