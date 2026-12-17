import Foundation

/// 43.4.5 (Build 744) 定向开合探针：
/// 覆盖纪事、编辑器、菜单、国情、排行五大面板在同一冻结局下连续开关三轮的首帧可交互性、
/// 次级分节延迟挂载、快照数据时效边界，以及返回地图避免集中补画的恢复策略。
@main
enum PanelOpening744Probe {
    typealias Budget = StatisticsRead.OpeningBudget
    typealias SnapshotKey = Budget.SnapshotKey

    private struct PanelCycleMetrics {
        let panel: Budget.PanelKind
        let cycle: Int
        let firstInteractiveImmediate: Bool
        let openingDeferredMounted: Bool
        let settledDeferredMounted: Bool
        let cacheHit: Bool
        let resumeNeedsImmediateDraw: Bool
        let resumeDefersAmbient: Bool
        let freshnessValid: Bool
    }

    static func main() {
        var assertions = 0

        let cycleMetrics = testFivePanelsThreeFrozenCycles(assertions: &assertions)
        testSnapshotFreshnessBoundaries(assertions: &assertions)
        testRankingOpeningRowCapAndMultiCategoryReuse(assertions: &assertions)
        testChronicleProgressiveEntryLimits(assertions: &assertions)
        testMapResumePlanMatrix(assertions: &assertions)

        let totalPanels = Budget.PanelKind.allCases.count
        print(
            "PanelOpening744Probe PASSED: \(totalPanels) panels x 3 frozen cycles " +
            "(\(cycleMetrics.count) cycles), \(assertions) assertions verified."
        )
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        assertions: inout Int,
        line: UInt = #line
    ) {
        assertions += 1
        if !condition() {
            fatalError("PanelOpening744Probe FAILED (line \(line)): \(message())")
        }
    }

    /// 模拟同一冻结世界（固定 world / epoch / edit / revision / day）下
    /// 纪事、编辑器、菜单、国情、排行各连续开关 3 轮。
    private static func testFivePanelsThreeFrozenCycles(assertions: inout Int) -> [PanelCycleMetrics] {
        let world = UUID()
        let frozenDay = 492
        let frozenRevision: UInt64 = 1048
        var cacheByPanel = [Budget.PanelKind: SnapshotKey]()
        var results = [PanelCycleMetrics]()

        for panel in Budget.PanelKind.allCases {
            for cycle in 1...3 {
                let key = SnapshotKey(
                    world: world,
                    epoch: 1,
                    edit: 0,
                    revision: frozenRevision,
                    day: frozenDay,
                    tab: defaultTab(for: panel)
                )
                let cacheHit = Budget.isFresh(cached: cacheByPanel[panel], current: key)
                expect(
                    cacheHit == (cycle > 1),
                    "\(panel.rawValue) cycle \(cycle) cacheHit expected \(cycle > 1), got \(cacheHit)",
                    assertions: &assertions
                )

                // 首帧入场阶段（settled == false, reducedMotion == false, interacting == false）：
                // 顶部标题、分段与主要入口立即可交互；下方次级区块延后挂载。
                let mountOnOpen = Budget.shouldMountDeferredSection(settled: false, reducedMotion: false, interacting: false)
                expect(!mountOnOpen, "\(panel.rawValue) cycle \(cycle) should defer heavy section while presenting", assertions: &assertions)

                if panel == .chronicle {
                    let openLimit = Budget.chronicleEntryLimit(
                        settled: false,
                        reducedMotion: false,
                        cachedFresh: cacheHit,
                        requestedLimit: 80
                    )
                    if cycle == 1 {
                        expect(openLimit == 0, "chronicle cold open should show controls before full list", assertions: &assertions)
                    } else {
                        expect(openLimit == 16, "chronicle warm reopen should show bounded 16 cached items immediately", assertions: &assertions)
                    }
                } else if panel == .ranking {
                    let cap = Budget.openingRowCap(settled: false, reducedMotion: false, searching: false, total: 90)
                    expect(cap == 12, "ranking opening frame should cap rows at 12, got \(cap)", assertions: &assertions)
                }

                // 抽屉到位后（settled == true）：挂载完整区块并写入冻结局缓存。
                let mountOnSettled = Budget.shouldMountDeferredSection(settled: true, reducedMotion: false, interacting: false)
                expect(mountOnSettled, "\(panel.rawValue) cycle \(cycle) must mount full section once settled", assertions: &assertions)
                cacheByPanel[panel] = key

                // 关窗返回冻结局地图（世界和镜头均未脏变，也未无效化 surface）：
                // 不应集中补画，环境波浪/天气延后恢复，跳过多余标签重排。
                let isCoveringModal = (panel != .nation)
                let resume = Budget.mapResume(
                    wasCovered: isCoveringModal,
                    worldDirty: false,
                    cameraDirty: false,
                    surfaceInvalidated: false
                )
                expect(!resume.needsImmediateDraw, "\(panel.rawValue) frozen close must avoid immediate redraw", assertions: &assertions)
                expect(resume.skipLabelRelayout, "\(panel.rawValue) frozen close must skip label relayout", assertions: &assertions)
                expect(resume.deferAmbientEffects == isCoveringModal, "\(panel.rawValue) covering modal close must defer ambient effects", assertions: &assertions)

                let freshness = Budget.CycleFreshness(
                    expectedDay: frozenDay,
                    reportedDay: frozenDay,
                    worldMatches: true,
                    interactiveOnOpeningFrame: true
                )
                expect(freshness.isValid, "\(panel.rawValue) cycle \(cycle) freshness should pass", assertions: &assertions)

                results.append(PanelCycleMetrics(
                    panel: panel,
                    cycle: cycle,
                    firstInteractiveImmediate: true,
                    openingDeferredMounted: mountOnOpen,
                    settledDeferredMounted: mountOnSettled,
                    cacheHit: cacheHit,
                    resumeNeedsImmediateDraw: resume.needsImmediateDraw,
                    resumeDefersAmbient: resume.deferAmbientEffects,
                    freshnessValid: freshness.isValid
                ))
            }
        }
        return results
    }

    private static func defaultTab(for panel: Budget.PanelKind) -> String {
        switch panel {
        case .chronicle: return "annals"
        case .editor: return "brush"
        case .menu: return "game"
        case .nation: return "overview"
        case .ranking: return "power"
        }
    }

    /// 核对数据时效：同快照命中；任何世界 ID、代次、编辑计数、推演 revision、天数前进/回退或切页均必须失效。
    private static func testSnapshotFreshnessBoundaries(assertions: inout Int) {
        let worldA = UUID()
        let worldB = UUID()
        let base = SnapshotKey(world: worldA, epoch: 2, edit: 5, revision: 88, day: 300, tab: "annals")

        expect(!Budget.isFresh(cached: nil, current: base), "nil cache must miss", assertions: &assertions)
        expect(Budget.isFresh(cached: base, current: base), "exact snapshot must hit", assertions: &assertions)

        let staleVariants: [(String, SnapshotKey)] = [
            ("world changed", SnapshotKey(world: worldB, epoch: 2, edit: 5, revision: 88, day: 300, tab: "annals")),
            ("epoch changed", SnapshotKey(world: worldA, epoch: 3, edit: 5, revision: 88, day: 300, tab: "annals")),
            ("same-day edit", SnapshotKey(world: worldA, epoch: 2, edit: 6, revision: 88, day: 300, tab: "annals")),
            ("revision advanced", SnapshotKey(world: worldA, epoch: 2, edit: 5, revision: 89, day: 300, tab: "annals")),
            ("day advanced", SnapshotKey(world: worldA, epoch: 2, edit: 5, revision: 88, day: 301, tab: "annals")),
            ("day rewound", SnapshotKey(world: worldA, epoch: 2, edit: 5, revision: 88, day: 299, tab: "annals")),
            ("tab switched", SnapshotKey(world: worldA, epoch: 2, edit: 5, revision: 88, day: 300, tab: "era"))
        ]
        for (label, next) in staleVariants {
            expect(!Budget.isFresh(cached: base, current: next), "stale cache must miss on \(label)", assertions: &assertions)
        }

        // CycleFreshness 负向用例
        expect(
            !Budget.CycleFreshness(expectedDay: 300, reportedDay: 299, worldMatches: true, interactiveOnOpeningFrame: true).isValid,
            "mismatched day must fail freshness",
            assertions: &assertions
        )
        expect(
            !Budget.CycleFreshness(expectedDay: 300, reportedDay: 300, worldMatches: false, interactiveOnOpeningFrame: true).isValid,
            "mismatched world must fail freshness",
            assertions: &assertions
        )
        expect(
            !Budget.CycleFreshness(expectedDay: 300, reportedDay: 300, worldMatches: true, interactiveOnOpeningFrame: false).isValid,
            "non-interactive opening frame must fail freshness",
            assertions: &assertions
        )
        expect(
            Budget.CycleFreshness(expectedDay: 300, reportedDay: nil, worldMatches: true, interactiveOnOpeningFrame: true).isValid,
            "stateless panel without day field should still validate",
            assertions: &assertions
        )
    }

    /// 核对排行首帧行数上限、搜索/减弱动态放行，以及多分类缓存复用与失效边界。
    private static func testRankingOpeningRowCapAndMultiCategoryReuse(assertions: inout Int) {
        expect(Budget.openingRowCap(settled: false, reducedMotion: false, searching: false, total: 0) == 0, "empty total returns 0", assertions: &assertions)
        expect(Budget.openingRowCap(settled: false, reducedMotion: false, searching: false, total: 7) == 7, "small total not inflated", assertions: &assertions)
        expect(Budget.openingRowCap(settled: false, reducedMotion: false, searching: false, total: 64) == 12, "large total capped during presentation", assertions: &assertions)
        expect(Budget.openingRowCap(settled: true, reducedMotion: false, searching: false, total: 64) == 64, "settled lifts cap", assertions: &assertions)
        expect(Budget.openingRowCap(settled: false, reducedMotion: true, searching: false, total: 64) == 64, "reduceMotion lifts cap", assertions: &assertions)
        expect(Budget.openingRowCap(settled: false, reducedMotion: false, searching: true, total: 64) == 64, "active search lifts cap", assertions: &assertions)

        let pub = StatisticsRead.Publication(world: UUID(), epoch: 1, edit: 0, day: 120)
        for cat in ["power", "population", "territory", "economy", "military", "wars"] {
            let req = pub.request(category: cat, retry: 0)
            expect(req.canReuseCachedBoard(from: req, revision: 42, current: 42), "same \(cat) revision should reuse", assertions: &assertions)
            expect(!req.canReuseCachedBoard(from: req, revision: 42, current: 43), "changed revision must invalidate \(cat)", assertions: &assertions)
            let retryReq = pub.request(category: cat, retry: 1)
            expect(!retryReq.canReuseCachedBoard(from: req, revision: 42, current: 42), "retry must bypass cache for \(cat)", assertions: &assertions)
            let otherCat = pub.request(category: cat == "power" ? "territory" : "power", retry: 0)
            expect(!otherCat.canReuseCachedBoard(from: req, revision: 42, current: 42), "different category must not reuse \(cat)", assertions: &assertions)
        }

        // 确保原有 Load 契约保持不变
        let powerReq = pub.request(category: "power", retry: 0)
        let loadOpening = StatisticsRead.Load(powerReq, settled: false, searching: false)
        expect(loadOpening.overviewOnly, "power opening should be overviewOnly", assertions: &assertions)
        expect(loadOpening.detailRequest(prepared: powerReq, visible: powerReq.scope) == nil, "visible overview skips detail during slide", assertions: &assertions)
        let loadSettled = StatisticsRead.Load(powerReq, settled: true, searching: false)
        expect(!loadSettled.overviewOnly, "settled lifts overviewOnly", assertions: &assertions)
        expect(loadSettled.detailRequest(prepared: powerReq, visible: powerReq.scope) == powerReq, "settled requests detail", assertions: &assertions)
    }

    /// 核对纪事页冷开、热重开、用户主动交互及减弱动态下的条数与延后分节策略。
    private static func testChronicleProgressiveEntryLimits(assertions: inout Int) {
        expect(Budget.chronicleEntryLimit(settled: false, reducedMotion: false, cachedFresh: false, requestedLimit: 80) == 0, "cold open mounts 0 rows until settled", assertions: &assertions)
        expect(Budget.chronicleEntryLimit(settled: false, reducedMotion: false, cachedFresh: true, requestedLimit: 80) == 16, "warm reopen mounts 16 rows immediately", assertions: &assertions)
        expect(Budget.chronicleEntryLimit(settled: false, reducedMotion: false, cachedFresh: true, requestedLimit: 10) == 10, "warm reopen respects smaller requestedLimit", assertions: &assertions)
        expect(Budget.chronicleEntryLimit(settled: true, reducedMotion: false, cachedFresh: false, requestedLimit: 80) == 80, "settled restores full 80 rows", assertions: &assertions)
        expect(Budget.chronicleEntryLimit(settled: false, reducedMotion: true, cachedFresh: false, requestedLimit: 80) == 80, "reduceMotion skips staging", assertions: &assertions)
        expect(Budget.chronicleEntryLimit(settled: true, reducedMotion: false, cachedFresh: true, requestedLimit: -5) == 0, "negative requestedLimit clamped to 0", assertions: &assertions)

        // 交互抢占立即挂载次级分节
        expect(Budget.shouldMountDeferredSection(settled: false, reducedMotion: false, interacting: true), "explicit interaction mounts deferred section immediately", assertions: &assertions)
        expect(Budget.shouldMountDeferredSection(settled: false, reducedMotion: true, interacting: false), "reduceMotion mounts deferred section immediately", assertions: &assertions)
    }

    /// 穷举返回地图恢复矩阵（2x2x2x2 = 16 种状态组合）。
    private static func testMapResumePlanMatrix(assertions: inout Int) {
        for wasCovered in [false, true] {
            for worldDirty in [false, true] {
                for cameraDirty in [false, true] {
                    for surfaceInvalidated in [false, true] {
                        let plan = Budget.mapResume(
                            wasCovered: wasCovered,
                            worldDirty: worldDirty,
                            cameraDirty: cameraDirty,
                            surfaceInvalidated: surfaceInvalidated
                        )
                        let expectedDraw = worldDirty || cameraDirty || surfaceInvalidated
                        let expectedSkipLabels = !worldDirty && !cameraDirty
                        expect(plan.needsImmediateDraw == expectedDraw, "draw mismatch for (\(wasCovered),\(worldDirty),\(cameraDirty),\(surfaceInvalidated))", assertions: &assertions)
                        expect(plan.deferAmbientEffects == wasCovered, "ambient defer mismatch for wasCovered=\(wasCovered)", assertions: &assertions)
                        expect(plan.skipLabelRelayout == expectedSkipLabels, "label skip mismatch for (\(worldDirty),\(cameraDirty))", assertions: &assertions)
                    }
                }
            }
        }
    }
}
