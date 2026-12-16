import Foundation

/// Same-day edits and rewinds invalidate the board. Normal play keeps the
/// dated board visible until its successor is ready, even on a slow device.
struct StatisticsRead: Equatable, Sendable {
    struct Scope: Equatable, Sendable {
        let world: UUID
        let epoch: Int
        let edit: UInt64
        let category: String
    }

    let scope: Scope
    let publishedDay: Int
    let retry: UInt64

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
