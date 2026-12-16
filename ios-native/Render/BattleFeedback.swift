import Foundation
import LieguojiCore

/// The engine records *outcomes*. The normal contact and siege layers still show current conditions.
/// This adapter never infers a victory from ownership changes or from a missing army alone.
enum BattleFeedback {
    struct Presentation {
        let visible: Bool
        let animate: Bool
        let smoke: Bool
        let fire: Bool
        let paused: Bool

        init(visible: Bool, animations: Bool, reduceMotion: Bool, smoke: Bool, fire: Bool, paused: Bool) {
            self.visible = visible
            self.animate = visible && animations && !reduceMotion
            self.smoke = smoke
            self.fire = fire
            self.paused = paused
        }

        var staticContacts: Bool { visible && (!animate || !smoke) }
        var staticSieges: Bool { visible && (!animate || !fire) }
        var showOutcomes: Bool { visible && !paused }
    }

    static func needsRefresh(playing: Bool, speed: Int, elapsed: Double,
                             newEvent: Bool, newEvidence: Bool, contactsChanged: Bool) -> Bool {
        !playing || speed < 8 || elapsed >= 0.16 || newEvent || newEvidence || contactsChanged
    }

    struct Marker: Equatable {
        let key: String
        let x: Double
        let y: Double
        let title: String
        var expires = Double.infinity
    }

    static func newRecords(from before: GameState, to after: GameState) -> [BattleNotice] {
        guard after.day >= before.day else { return [] }
        if let recent = after.battleNotices {
            return BattleNotice.additions(before.battleNotices, through: before.day, recent, day: after.day)
        }
        // Older/compact streams can prove these changes but do not preserve short-lived intermediate states.
        var rows = [BattleNotice]()
        for siege in after.sieges where siege.province >= 0 && siege.attacker != nil {
            if !before.sieges.contains(where: { $0.province == siege.province }) {
                rows.append(.init(.siege, day: after.day, province: siege.province))
            }
        }
        var index: [String: GameState.Army]?
        for unit in after.armies where unit.status == "retreating" && unit.troops > 0 && unit.province >= 0 {
            if index == nil {
                index = Dictionary(before.armies.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
            guard let old = index?[unit.id], old.nation == unit.nation, old.status != "retreating" else { continue }
            rows.append(.init(.retreat, day: after.day, province: unit.province, army: unit.id))
        }
        for entry in after.removedArmies ?? [] where entry.reason == "encircled" && entry.unit != "Fleet"
            && entry.province >= 0 && entry.day >= before.day && entry.day <= after.day {
            if before.removedArmies?.contains(entry) != true {
                rows.append(.init(.encircled, day: entry.day, province: entry.province, army: entry.id))
            }
        }
        return rows
    }

    /// Legacy departures may use "combat" as their fallback even for retired armies.
    /// Require the matching resolution before playing a destruction effect.
    static func confirmedElimination(_ departure: GameState.ArmyRemoval, records: [BattleNotice]) -> Bool {
        guard departure.reason == "combat", departure.unit != "Fleet", departure.province >= 0 else { return false }
        return records.contains {
            $0.kind == .eliminated && $0.army == departure.id && $0.day == departure.day
                && $0.province == departure.province
        }
    }

    /// Multiple days can arrive in one update. Keep every distinct outcome at a place in time order,
    /// coalescing salvos and units rather than displaying the same "退却" label once per army.
    static func summaries(_ records: [BattleNotice]) -> [(province: Int, title: String)] {
        var order = [Int]()
        var groups = [Int: [BattleNotice.Kind]]()
        for item in records where item.province >= 0 {
            if groups[item.province] == nil { order.append(item.province) }
            if groups[item.province]?.contains(item.kind) != true {
                groups[item.province, default: []].append(item.kind)
            }
        }
        return order.compactMap { p in
            guard var kinds = groups[p] else { return nil }
            if kinds.count > 1 { kinds.removeAll { $0 == .contact } }
            if kinds.contains(.encircled) { kinds.removeAll { $0 == .eliminated } }
            let titles = kinds.map { kind -> String in
                switch kind {
                case .contact: return "交锋"
                case .siege: return "围城"
                case .breakthrough: return "突破"
                case .retreat: return "退却"
                case .eliminated: return "全灭"
                case .encircled: return "合围全歼"
                }
            }
            return (p, titles.joined(separator: "·"))
        }
    }
}
