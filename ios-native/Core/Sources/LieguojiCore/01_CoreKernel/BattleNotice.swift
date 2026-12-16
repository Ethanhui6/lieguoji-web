import Foundation

/// Bounded presentation evidence. An optional archive field survives resume without changing live rule state.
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

    // The live simulation and scenario exports must not acquire UI fields. Only a shallow
    // copy of the run written to an archive carries these rows, in stable province ID order
    // for the contact dictionary. Loading reattaches the window to the new run identity.
    private static let archiveKey = "_lgjBattleWindowV1"

    static func archived(_ run: JS) -> JS {
        let today = run.world.day.asInt
        let saved: ([Entry], [String: Int])? = store.synchronized {
            guard let w = store.windows[ObjectIdentifier(run)], w.run === run, w.day <= today else { return nil }
            return (w.rows, w.recentContact)
        }
        guard let (rows, recent) = saved else { return run }
        let notices = JS.array()
        for entry in rows where entry.day >= today - horizon && entry.day <= today {
            let row = JS.array([JS(entry.kind.rawValue), JS(entry.day), JS(entry.province)])
            if let army = entry.army { row.push(JS(army)) }
            notices.push(row)
        }
        let contacts = JS.array()
        for id in recent.keys.sorted() {
            guard let last = recent[id], last >= today - 7, last <= today else { continue }
            contacts.push(.array([JS(id), JS(last)]))
        }
        guard notices.length > 0 || contacts.length > 0 else { return run }
        let copy = run.shallowClone()
        copy[archiveKey] = .array([JS(today), notices, contacts])
        return copy
    }

    static func restore(_ run: JS) {
        let data = run[archiveKey]
        guard !data.isNull else { return }
        run.delete(archiveKey)
        let today = run.world.day.asInt
        guard data.isArray, data.length == 3, data[0].optionalNumber == Double(today),
              let rows = data[1].optionalArray, rows.count <= limit,
              let contacts = data[2].optionalArray, contacts.count <= limit else { return }
        let window = Window(run, day: today)
        for row in rows {
            guard row.isArray, row.length == 3 || row.length == 4,
                  let raw = row[0].optionalString, let kind = BattleNotice.Kind(rawValue: raw),
                  let date = row[1].optionalNumber, let day = Int(exactly: date),
                  day >= (window.rows.last?.day ?? (today - horizon)), day <= today,
                  let place = row[2].optionalString, !place.isEmpty,
                  row.length == 3 || row[3].optionalString != nil else { return }
            window.rows.append(Entry(kind: kind, day: day, province: place,
                                     army: row.length == 4 ? row[3].optionalString : nil))
        }
        for item in contacts {
            guard item.isArray, item.length == 2, let id = item[0].optionalString, !id.isEmpty,
                  let date = item[1].optionalNumber, let day = Int(exactly: date),
                  day >= today - 7, day <= today else { return }
            window.recentContact[id] = day
        }
        guard !window.rows.isEmpty || !window.recentContact.isEmpty else { return }
        store.synchronized {
            install(window, for: ObjectIdentifier(run))
            store.writes &+= 1
            window.lastWrite = store.writes
        }
    }

    private static func install(_ window: Window, for key: ObjectIdentifier) {
        store.windows = store.windows.filter { $0.value.run != nil }
        if store.windows.count >= 16, let oldest = store.windows.min(by: { $0.value.lastWrite < $1.value.lastWrite }) {
            store.windows.removeValue(forKey: oldest.key)
        }
        store.windows[key] = window
    }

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
                w = Window(run, day: today)
                install(w, for: key)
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
