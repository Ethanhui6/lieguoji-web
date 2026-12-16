import Foundation

/// Bounded, presentation-only evidence between snapshots. No save data or simulation rules.
public struct BattleNotice: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case contact, siege, breakthrough, retreat, eliminated, encircled
    }

    public let kind: Kind
    public let day: Int
    public let province: Int
    public let army: String?

    public init(_ kind: Kind, day: Int, province: Int, army: String? = nil) {
        self.kind = kind
        self.day = day
        self.province = province
        self.army = army
    }

    /// Include same-day additions. A salvo can finish before the next day boundary.
    /// A full first frame, a rewind, and replaying the same frame never produce a burst.
    public static func additions(_ before: [Self]?, through previousDay: Int,
                                 _ after: [Self]?, day: Int) -> [Self] {
        guard day >= previousDay, let after, !after.isEmpty, before != after else { return [] }
        var seen = Set(before ?? [])
        return after.filter {
            $0.province >= 0 && $0.day >= previousDay && $0.day <= day && seen.insert($0).inserted
        }
    }

    public var label: String {
        switch kind {
        case .contact: return "交锋"
        case .siege: return "围城"
        case .breakthrough: return "防线突破"
        case .retreat: return "退却"
        case .eliminated: return "全灭"
        case .encircled: return "合围全歼"
        }
    }
}

enum BattleNoticeJournal {
    /// The source uses stable province identifiers. Resolve current indices only at snapshot time.
    private struct Entry: Hashable {
        let kind: BattleNotice.Kind
        let day: Int
        let province: String
        let army: String?
    }

    private final class Window {
        weak var run: JS?
        var rows = [Entry]()
        var recentContact = [String: Int]()
        var lastWrite: UInt64 = 0
        var day: Int
        init(_ run: JS, day: Int) { self.run = run; self.day = day }
    }

    // Engines have independent run objects and can sample on different threads. The table never
    // retains a world. All mutable window state is protected by this lock.
    private final class Store: @unchecked Sendable {
        private let lock = NSLock()

        // The Linux Swift 5.10 Foundation used by CI lacks NSLock.withLock.
        func synchronized<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }

        var writes: UInt64 = 0
        var windows = [ObjectIdentifier: Window]()
    }
    private static let store = Store()
    static let limit = 192
    private static let horizon = 64

    static func record(_ run: JS, _ kind: BattleNotice.Kind, province: String, army: String? = nil) {
        guard !province.isEmpty, UnitKinds.enabled, !run.regimes.isNull, run.regimes.enabled.isTruthy else { return }
        let today = run.world.day.asInt
        let key = ObjectIdentifier(run)
        let entry = Entry(kind: kind, day: today, province: province, army: army)
        store.synchronized {
            let w: Window
            if let cached = store.windows[key], cached.run === run, cached.day <= today {
                w = cached
            } else {
                store.windows = store.windows.filter { $0.value.run != nil }
                if store.windows.count >= 16, let oldest = store.windows.min(by: { $0.value.lastWrite < $1.value.lastWrite }) {
                    store.windows.removeValue(forKey: oldest.key)
                }
                w = Window(run, day: today)
                store.windows[key] = w
            }
            store.writes &+= 1
            w.lastWrite = store.writes
            if today != w.day {
                w.day = today
                if let first = w.rows.first, first.day < today - horizon {
                    w.rows.removeAll { $0.day < today - horizon }
                }
            }
            if kind == .contact {
                if w.recentContact.count >= limit && w.recentContact[province] == nil,
                   let oldest = w.recentContact.min(by: { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }) {
                    w.recentContact.removeValue(forKey: oldest.key)
                }
                let last = w.recentContact.updateValue(today, forKey: province)
                if let last, today - last <= 7 { return }
            }
            guard !w.rows.reversed().prefix(while: { $0.day == today }).contains(entry) else { return }
            if w.rows.count >= limit { w.rows.removeFirst() }
            w.rows.append(entry)
        }
    }

    static func snapshot(_ run: JS, provinces: [String: Int]) -> [BattleNotice]? {
        let key = ObjectIdentifier(run)
        let today = run.world.day.asInt
        let entries: [Entry] = store.synchronized {
            guard let w = store.windows[key], w.run === run else { return [] }
            guard w.day <= today else {
                store.windows.removeValue(forKey: key)
                return []
            }
            return w.rows
        }
        guard !entries.isEmpty else { return nil }
        let records: [BattleNotice] = entries.compactMap { e in
            guard e.day >= today - horizon, e.day <= today, let p = provinces[e.province], p >= 0 else { return nil }
            return BattleNotice(e.kind, day: e.day, province: p, army: e.army)
        }
        return records.isEmpty ? nil : records
    }
}
