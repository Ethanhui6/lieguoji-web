import Foundation

/// 发布日仅用来合并页面刷新。实际读取的时间范围由开始和结束时的游戏日期确定。
struct NationPageRead: Equatable, Sendable {
    struct Owner: Equatable, Sendable {
        let world: UUID
        let epoch: Int
        let revision: Int
        let nation: Int
        let nationID: String?
        let editRevision: UInt64

        // Both reports share the same identity. Local retries bypass cached
        // values but the fresh reply can still be reused after reopening.
        var cacheKey: String {
            let identity = nationID.map { "id:" + $0 } ?? "legacy"
            return "\(world)/\(epoch)/\(revision)/\(nation)/\(editRevision)/\(identity)"
        }
    }
    let owner: Owner
    let publishedDay: Int
    let edit: Int

    /// 首屏尚空时不因推演发布新日期而反复取消同一个慢请求。
    struct Primary: Equatable, Sendable {
        let owner: Owner
        let edit: Int
        let day: Int?
    }

    func primary(ready: NationPageRead?, failed: NationPageRead?) -> Primary {
        let hasResult = ready?.owner == owner || failed?.owner == owner
        return Primary(owner: owner, edit: edit, day: hasResult ? publishedDay : nil)
    }

    enum Section: Equatable, Sendable { case spirits, posts, history, profile }
    struct Extra: Equatable, Sendable {
        let key: NationPageRead
        let section: Section
    }

    func extra(ready: NationPageRead?, focused: Bool, alive: Bool,
               overviewHome: Bool, court: Bool, history: Bool, profile: Bool) -> Extra? {
        guard ready == self, !focused else { return nil }
        if overviewHome && alive { return Extra(key: self, section: .spirits) }
        if court { return Extra(key: self, section: .posts) }
        if history { return Extra(key: self, section: .history) }
        if profile { return Extra(key: self, section: .profile) }
        return nil
    }

    func accepts(current: NationPageRead, started: Int, finished: Int, cancelled: Bool,
                 firstRead: Bool = false) -> Bool {
        guard !cancelled, finished >= started, owner == current.owner, edit == current.edit else { return false }
        return publishedDay == current.publishedDay || (firstRead && publishedDay < current.publishedDay)
    }

    func mayDisplay(whileReading next: Self, currentEdit: Int) -> Bool {
        owner == next.owner && edit == currentEdit && edit == next.edit && publishedDay <= next.publishedDay
    }

    struct DateMark: Equatable, Sendable {
        let day: Int
        let text: String

        func notice(through end: Self, including extraStart: Self? = nil,
                    until extraEnd: Self? = nil, currentDay: Int) -> String? {
            let start = extraStart.flatMap { $0.day < day ? $0 : nil } ?? self
            let finish = extraEnd.flatMap { $0.day > end.day ? $0 : nil } ?? end
            return start.dateNotice(through: finish, currentDay: currentDay)
        }

        private func dateNotice(through end: Self, currentDay: Int) -> String? {
            if end.day > day { return "详情读取期间　\(text) 至 \(end.text)" }
            return day < currentDay ? "详情读取于　\(text)" : nil
        }
    }
}
