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
}
