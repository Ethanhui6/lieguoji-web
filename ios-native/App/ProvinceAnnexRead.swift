import Foundation

/// The header and the two lower sections use the same 30-day refresh cadence.
/// A same-day edit, a new controller or a new session starts a new request.
struct ProvinceAnnexReadKey: Equatable, Sendable {
    let world: UUID
    let epoch: Int
    let revision: Int
    let province: Int
    let owner: Int
    let period: Int
    let refresh: Int
    let editRevision: UInt64

    init(world: UUID, epoch: Int, revision: Int, province: Int, owner: Int, publishedDay: Int,
         refresh: Int, editRevision: UInt64) {
        self.world = world
        self.epoch = epoch
        self.revision = revision
        self.province = province
        self.owner = owner
        self.period = publishedDay / 30
        self.refresh = refresh
        self.editRevision = editRevision
    }

    func accepts(_ current: Self?) -> Bool {
        !Task.isCancelled && current == self
    }

    /// Only the date delivered by the report describes its contents.
    static func notice(reportDay: Int?, currentDay: Int?) -> String? {
        guard let reportDay, let currentDay, reportDay >= 0, reportDay < currentDay else { return nil }
        return "第\(reportDay)日州报"
    }

    func annex(ready: Self?, visible: Bool, era: String, year: Int) -> Self? {
        guard visible, ready == self, era == "ww2" || era == "modern" || year >= 1938 else { return nil }
        return self
    }

    func canKeepHeader(for other: Self) -> Bool {
        world == other.world && epoch == other.epoch && revision == other.revision
            && province == other.province && owner == other.owner && refresh == other.refresh
            && editRevision == other.editRevision && period <= other.period
    }
}

/// One completed result per section. An empty array is a valid result, not a cache miss.
struct ProvinceAnnexRead<Value> {
    let key: ProvinceAnnexReadKey
    let value: Value

    func result(for current: ProvinceAnnexReadKey?) -> Value? {
        current == key ? value : nil
    }

    /// Keep a stable header while the next monthly report loads. Never reuse it after edits.
    func header(for current: ProvinceAnnexReadKey?) -> Value? {
        guard let current, key.canKeepHeader(for: current) else { return nil }
        return value
    }
}
