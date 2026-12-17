import Foundation

/// Pure, deterministic panel reopen & dismiss performance policy (v43.5.7 / Build 756).
/// - Eliminates redundant per-body chronicle filtering and year-grouping allocations.
/// - Encodes root observation boundaries and smooth dismiss-to-map wake-up timing.
enum PanelOpenPolicy {
    struct ChronicleCacheKey: Equatable, Hashable, Sendable {
        let worldID: UUID
        let worldEpoch: Int
        let revision: UInt64
        let category: String
        let query: String
        let filterYear: Int?
        let nationFilter: Int?
        let cap: Int
        let stateDay: Int
        let displayYear: Int
        let dateMonth: Int
        let dateDay: Int
        let entryCount: Int
    }

    struct YearBucket<Entry>: Identifiable {
        let id: Int
        var items: [Entry]
    }

    struct ChronicleDerived<Entry> {
        let shownCount: Int
        let newestID: String?
        let groups: [YearBucket<Entry>]
    }

    /// Reference-type memoization box stored inside `@State` so cache reads/updates
    /// during `body` never emit SwiftUI state-mutation warnings or trigger extra diffs.
    final class ChronicleDerivedCache<Entry> {
        private var lastKey: ChronicleCacheKey?
        private var lastValue: ChronicleDerived<Entry>?
        private(set) var computeCount: Int = 0
        private(set) var hitCount: Int = 0

        func resolve(
            key: ChronicleCacheKey,
            entries: [Entry],
            idOf: (Entry) -> String,
            yearOf: (Entry) -> Int,
            matches: (Entry) -> Bool
        ) -> ChronicleDerived<Entry> {
            if lastKey == key, let cached = lastValue {
                hitCount += 1
                return cached
            }
            computeCount += 1
            var shownCount = 0
            var newestID: String?
            var groups: [YearBucket<Entry>] = []
            let limit = max(0, key.cap)
            var collected = 0
            for entry in entries {
                guard matches(entry) else { continue }
                if newestID == nil { newestID = idOf(entry) }
                shownCount += 1
                if collected < limit {
                    let y = yearOf(entry)
                    if let lastIdx = groups.indices.last, groups[lastIdx].id == y {
                        groups[lastIdx].items.append(entry)
                    } else {
                        groups.append(YearBucket(id: y, items: [entry]))
                    }
                    collected += 1
                }
            }
            let derived = ChronicleDerived(shownCount: shownCount, newestID: newestID, groups: groups)
            lastKey = key
            lastValue = derived
            return derived
        }

        func invalidate() {
            lastKey = nil
            lastValue = nil
        }
    }

    /// Deterministic calendar year helper matching `ChronicleSheet.yearOf(_:)`.
    static func yearOf(
        day: Int,
        stateDay: Int,
        displayYear: Int,
        month: Int,
        dayOfMonth: Int
    ) -> Int {
        let dayOfYear = Double(month - 1) * 30.44 + Double(dayOfMonth - 1)
        return displayYear + Int(((dayOfYear - Double(stateDay - day)) / 365.25).rounded(.down))
    }

    /// Heavy sheets that perform noticeable SwiftUI teardown on dismissal and benefit
    /// from deferring simulation/ambient map wake-up past the first dismiss frame.
    static func isHeavyPanelID(_ panelID: String) -> Bool {
        switch panelID {
        case "chronicle", "editor", "menu", "nation", "nations", "statistics", "diplomacy", "military":
            return true
        default:
            return false
        }
    }

    /// Milliseconds to defer post-dismissal map wake-up (ambient weather/waves and
    /// auto-unpause catch-up) so sheet teardown and map resume do not collide in one frame.
    static func dismissResumeDelayMs(
        panelID: String,
        wasCovered: Bool,
        cameraDirty: Bool,
        reducedMotion: Bool
    ) -> Int {
        guard wasCovered, !reducedMotion else { return 0 }
        if cameraDirty { return 0 }
        return isHeavyPanelID(panelID) ? 160 : 80
    }

    /// Whether map ambient effects and non-urgent redraws should wait past the dismiss frame.
    static func shouldDeferReturnWork(
        wasCovered: Bool,
        worldDirty: Bool,
        cameraDirty: Bool,
        reducedMotion: Bool
    ) -> Bool {
        guard wasCovered, !reducedMotion else { return false }
        return !cameraDirty && !worldDirty
    }
}
