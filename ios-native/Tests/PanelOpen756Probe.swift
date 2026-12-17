import Foundation

@main
struct PanelOpen756Probe {
    private static var checks = 0

    private static func expect(_ cond: Bool, _ msg: String) {
        checks += 1
        precondition(cond, "FAIL [\(checks)]: \(msg)")
    }

    struct StubEntry: Equatable {
        let id: String
        let day: Int
        let text: String
        let nation: Int
    }

    static func main() {
        let worldA = UUID()
        let worldB = UUID()

        // Generate 400 synthetic chronicle entries across ~12 years.
        var entries: [StubEntry] = []
        for i in 0..<400 {
            let day = 4000 - i * 10
            entries.append(StubEntry(
                id: "e-\(i)",
                day: day,
                text: i % 5 == 0 ? "大齐宣战大楚" : "边疆丰收记事 \(i)",
                nation: i % 4
            ))
        }

        let cache = PanelOpenPolicy.ChronicleDerivedCache<StubEntry>()

        func makeKey(
            world: UUID = worldA,
            epoch: Int = 1,
            rev: UInt64 = 10,
            cat: String = "all",
            query: String = "",
            filterYear: Int? = nil,
            nation: Int? = nil,
            cap: Int = 80
        ) -> PanelOpenPolicy.ChronicleCacheKey {
            PanelOpenPolicy.ChronicleCacheKey(
                worldID: world,
                worldEpoch: epoch,
                revision: rev,
                category: cat,
                query: query,
                filterYear: filterYear,
                nationFilter: nation,
                cap: cap,
                stateDay: 4000,
                displayYear: 1937,
                dateMonth: 7,
                dateDay: 7,
                entryCount: entries.count
            )
        }

        let yearCalc: (StubEntry) -> Int = { entry in
            PanelOpenPolicy.yearOf(day: entry.day, stateDay: 4000, displayYear: 1937, month: 7, dayOfMonth: 7)
        }

        // 1. First resolve computes once; repeated 2nd/3rd opens & body diffs hit cache with 0 recomputations.
        let key1 = makeKey(cap: 16)
        let r1 = cache.resolve(key: key1, entries: entries, idOf: \.id, yearOf: yearCalc, matches: { _ in true })
        expect(cache.computeCount == 1 && cache.hitCount == 0, "first resolve should compute once")
        expect(r1.shownCount == 400, "shownCount should reflect full matching set even when cap=16")
        expect(r1.newestID == "e-0", "newestID should be first matching entry")
        let totalGrouped1 = r1.groups.reduce(0) { $0 + $1.items.count }
        expect(totalGrouped1 == 16, "groups should hold exactly cap=16 items")

        for _ in 0..<10 {
            let hit = cache.resolve(key: key1, entries: entries, idOf: \.id, yearOf: yearCalc, matches: { _ in true })
            expect(hit.shownCount == r1.shownCount && hit.groups.count == r1.groups.count && hit.newestID == r1.newestID, "cache hit must match")
        }
        expect(cache.computeCount == 1 && cache.hitCount == 10, "10 repeated body evaluations must not recompute")

        // 2. Settling expands cap from 16 -> 80 -> single recompute, then hits cleanly.
        let keySettled = makeKey(cap: 80)
        let r2 = cache.resolve(key: keySettled, entries: entries, idOf: \.id, yearOf: yearCalc, matches: { _ in true })
        expect(cache.computeCount == 2, "cap expansion should trigger one recompute")
        expect(r2.groups.reduce(0) { $0 + $1.items.count } == 80, "settled groups should have 80 entries")
        expect(r2.shownCount == 400, "shownCount remains 400")

        // 3. Filtering by query & nation updates shownCount accurately and maintains descending year grouping.
        let keyFiltered = makeKey(query: "宣战", nation: 0, cap: 80)
        let r3 = cache.resolve(
            key: keyFiltered,
            entries: entries,
            idOf: \.id,
            yearOf: yearCalc,
            matches: { $0.nation == 0 && $0.text.contains("宣战") }
        )
        expect(cache.computeCount == 3, "filter change should recompute")
        expect(r3.shownCount == 20, "every 20th entry matches nation==0 && i%5==0 (400/20 = 20)")
        expect(r3.groups.reduce(0) { $0 + $1.items.count } == 20, "all 20 filtered entries fit under cap=80")
        for idx in 1..<r3.groups.count {
            expect(r3.groups[idx].id < r3.groups[idx - 1].id, "year buckets should remain strictly descending")
        }

        // 4. Cap == 0 (first frame without fresh cache) computes shownCount/newestID with empty groups.
        let keyZero = makeKey(cap: 0)
        let rZero = cache.resolve(key: keyZero, entries: entries, idOf: \.id, yearOf: yearCalc, matches: { _ in true })
        expect(rZero.groups.isEmpty && rZero.shownCount == 400 && rZero.newestID == "e-0", "cap=0 should produce empty groups")

        // 5. World switch / revision change / invalidate forces recompute.
        let keyWorldB = makeKey(world: worldB, cap: 80)
        _ = cache.resolve(key: keyWorldB, entries: entries, idOf: \.id, yearOf: yearCalc, matches: { _ in true })
        expect(cache.computeCount == 5, "world switch must invalidate cache")
        cache.invalidate()
        _ = cache.resolve(key: keyWorldB, entries: entries, idOf: \.id, yearOf: yearCalc, matches: { _ in true })
        expect(cache.computeCount == 6, "explicit invalidate must force recompute")

        // 6. BCE/CE year calculation stability.
        let yNow = PanelOpenPolicy.yearOf(day: 1000, stateDay: 1000, displayYear: 1, month: 6, dayOfMonth: 15)
        let yPrev = PanelOpenPolicy.yearOf(day: 1000 - 400, stateDay: 1000, displayYear: 1, month: 6, dayOfMonth: 15)
        expect(yNow == 1 && yPrev == 0, "yearOf should step across year boundary cleanly")

        // 7. Dismiss resume policy: heavy panels defer wake-up past dismiss frame; reduced motion & dirty camera resume immediately.
        for heavy in ["chronicle", "editor", "menu", "nation", "nations", "statistics", "diplomacy", "military"] {
            expect(PanelOpenPolicy.isHeavyPanelID(heavy), "\(heavy) should be classified as heavy")
            expect(
                PanelOpenPolicy.dismissResumeDelayMs(panelID: heavy, wasCovered: true, cameraDirty: false, reducedMotion: false) == 160,
                "heavy covered panel should defer 160ms"
            )
            expect(
                PanelOpenPolicy.dismissResumeDelayMs(panelID: heavy, wasCovered: true, cameraDirty: false, reducedMotion: true) == 0,
                "reduced motion should never delay"
            )
            expect(
                PanelOpenPolicy.dismissResumeDelayMs(panelID: heavy, wasCovered: true, cameraDirty: true, reducedMotion: false) == 0,
                "dirty camera should redraw immediately"
            )
            expect(
                PanelOpenPolicy.dismissResumeDelayMs(panelID: heavy, wasCovered: false, cameraDirty: false, reducedMotion: false) == 0,
                "uncovered sidebar should not delay"
            )
        }
        expect(
            PanelOpenPolicy.dismissResumeDelayMs(panelID: "province", wasCovered: true, cameraDirty: false, reducedMotion: false) == 80,
            "light sheet should defer 80ms"
        )
        expect(PanelOpenPolicy.shouldDeferReturnWork(wasCovered: true, worldDirty: false, cameraDirty: false, reducedMotion: false), "clean covered return should defer ambient work")
        expect(!PanelOpenPolicy.shouldDeferReturnWork(wasCovered: true, worldDirty: true, cameraDirty: false, reducedMotion: false), "dirty world should not defer")
        expect(!PanelOpenPolicy.shouldDeferReturnWork(wasCovered: false, worldDirty: false, cameraDirty: false, reducedMotion: false), "uncovered should not defer")

        print("PASS PanelOpen756Probe (\(checks) assertions: chronicle derived cache, year buckets, heavy-panel dismiss resume)")
    }
}
