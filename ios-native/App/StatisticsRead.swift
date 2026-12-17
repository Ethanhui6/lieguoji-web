import Foundation

/// Same-day edits and rewinds invalidate the board. Normal play keeps the
/// dated board visible until its successor is ready, even on a slow device.
struct StatisticsRead: Equatable, Sendable {
    struct Publication: Equatable, Sendable {
        let world: UUID
        let epoch: Int
        let edit: UInt64
        let day: Int

        func request(category: String, retry: UInt64) -> StatisticsRead {
            StatisticsRead(scope: Scope(world: world, epoch: epoch, edit: edit, category: category),
                           publishedDay: day, retry: retry)
        }
    }

    struct Scope: Equatable, Sendable {
        let world: UUID
        let epoch: Int
        let edit: UInt64
        let category: String
    }

    let scope: Scope
    let publishedDay: Int
    let retry: UInt64

    // A bounded local projection avoids inserting a spinner before the first rows.
    // Large or incomplete worlds still use the asynchronous path.
    func canPreviewInline(nations: Int) -> Bool {
        scope.category == "power" && retry == 0 && (1...64).contains(nations)
    }

    /// The same paused board can be reopened without a second engine read.
    /// A retry, edit, rewind, world switch or new state revision must go through.
    func canReuseDetail(from prior: StatisticsRead, revision: UInt64, current: UInt64) -> Bool {
        scope.category == "power" && retry == 0 && self == prior && revision == current
    }

    /// Reopening any unchanged ranking category on the same frozen snapshot
    /// can reuse the previously formatted board without a fresh engine read.
    func canReuseCachedBoard(from prior: StatisticsRead, revision: UInt64, current: UInt64) -> Bool {
        retry == 0 && self == prior && revision == current
    }

    /// During a sheet transition present one usable score board. Its detailed
    /// successor can wait for the slide unless a player requests it directly.
    struct Load: Equatable {
        let request: StatisticsRead
        let overviewOnly: Bool

        init(_ request: StatisticsRead, settled: Bool, searching: Bool) {
            self.request = request
            overviewOnly = !settled && !searching && request.retry == 0 && request.scope.category == "power"
        }

        func needsDetail(visible: Scope?) -> Bool {
            !overviewOnly || visible != request.scope
        }

        /// The preview task is keyed only by the request. Finishing a slide
        /// or starting a search cannot cancel and restart the same sort.
        func detailRequest(prepared: StatisticsRead?, visible: Scope?) -> StatisticsRead? {
            if request.scope.category != "power" || request.retry != 0 { return request }
            guard prepared == request, needsDetail(visible: visible) else { return nil }
            return request
        }
    }

    func accepts(_ other: StatisticsRead, cancelled: Bool) -> Bool {
        !cancelled && self == other
    }

    static func period(start: String?, end: String?) -> String? {
        guard let start, let end, start != end else { return start ?? end }
        return "读取期间 \(start) 至 \(end)"
    }

    static func invalidatesBoard(previous: Int?, next: Int?) -> Bool {
        guard let previous, let next else { return previous != next }
        return next <= previous
    }

    /// Shared opening-frame and return-to-map policy for heavy sheets
    /// (chronicle, editor, menu, nation, ranking). Keeps interactive controls
    /// immediately responsive during presentation while deferring below-the-fold
    /// sections and avoiding concentrated map catch-up redraws on dismissal.
    enum OpeningBudget {
        enum PanelKind: String, CaseIterable, Equatable, Sendable {
            case chronicle
            case editor
            case menu
            case nation
            case ranking
        }

        struct SnapshotKey: Equatable, Sendable {
            let world: UUID
            let epoch: Int
            let edit: UInt64
            let revision: UInt64
            let day: Int
            let tab: String
        }

        struct MapResumePlan: Equatable, Sendable {
            let needsImmediateDraw: Bool
            let deferAmbientEffects: Bool
            let skipLabelRelayout: Bool
        }

        struct CycleFreshness: Equatable, Sendable {
            let expectedDay: Int
            let reportedDay: Int?
            let worldMatches: Bool
            let interactiveOnOpeningFrame: Bool

            var isValid: Bool {
                worldMatches && interactiveOnOpeningFrame && (reportedDay == nil || reportedDay == expectedDay)
            }
        }

        /// Any change in world identity, epoch, manual edit, state revision,
        /// calendar day, or active sub-tab invalidates a cached panel snapshot.
        static func isFresh(cached: SnapshotKey?, current: SnapshotKey) -> Bool {
            guard let cached else { return false }
            return cached == current
        }

        /// Secondary sections below the initial viewport wait until the sheet
        /// finishes presenting unless Reduce Motion is enabled or the player
        /// actively switches/interacts with the panel.
        static func shouldMountDeferredSection(settled: Bool, reducedMotion: Bool, interacting: Bool = false) -> Bool {
            settled || reducedMotion || interacting
        }

        /// Cap initial ranking rows while the drawer is still sliding in so
        /// the header, category bar, search field, and top ranks appear on the
        /// first frame without laying out the full table during transition.
        static func openingRowCap(
            settled: Bool,
            reducedMotion: Bool,
            searching: Bool,
            total: Int,
            openingLimit: Int = 12
        ) -> Int {
            guard total > 0 else { return 0 }
            if settled || reducedMotion || searching { return total }
            return min(total, max(1, openingLimit))
        }

        /// Cap initial chronicle rows during presentation: if a fresh snapshot
        /// for the exact world revision is cached, render a bounded first page
        /// immediately; otherwise present interactive controls first and wait
        /// for drawer arrival to populate the full batch.
        static func chronicleEntryLimit(
            settled: Bool,
            reducedMotion: Bool,
            cachedFresh: Bool,
            requestedLimit: Int,
            openingLimit: Int = 16
        ) -> Int {
            let safeLimit = max(0, requestedLimit)
            if settled || reducedMotion { return safeLimit }
            guard cachedFresh else { return 0 }
            return min(safeLimit, max(1, openingLimit))
        }

        /// Returning to the map from a covering sheet should never pile ambient
        /// wave/weather restoration and redundant label relayout onto the
        /// dismissal frame when nothing changed while the sheet was open.
        static func mapResume(
            wasCovered: Bool,
            worldDirty: Bool,
            cameraDirty: Bool,
            surfaceInvalidated: Bool
        ) -> MapResumePlan {
            let contentChanged = worldDirty || cameraDirty
            let needsDraw = contentChanged || surfaceInvalidated
            if !wasCovered {
                return MapResumePlan(
                    needsImmediateDraw: needsDraw,
                    deferAmbientEffects: false,
                    skipLabelRelayout: !contentChanged
                )
            }
            return MapResumePlan(
                needsImmediateDraw: needsDraw,
                deferAmbientEffects: true,
                skipLabelRelayout: !contentChanged
            )
        }
    }
}
