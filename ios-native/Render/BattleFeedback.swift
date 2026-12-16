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
        var minimumScale = 0.0
        var heading: SIMD2<Float>? = nil
        var breakthrough = false
        enum Role { case outcome, siege, retreat, contact }
        var role = Role.outcome
        // Already formatted by the simulation snapshot. A pan/zoom only
        // decides which caption fits, and never walks the armies again.
        var closeTitle: String?
        static let contactDetailScale = 6.0

        // One animation on the label, no timer or display link. Re-entering
        // during the fade samples the same point on the original timeline.
        func departure(at now: Double) -> (delay: Double, offset: Double)? {
            guard role == .outcome, now.isFinite, expires.isFinite, expires > now else { return nil }
            let start = expires - 0.24
            return (max(0, start - now), max(0, now - start))
        }

        func arrivalOffset(at now: Double) -> Double? {
            guard breakthrough else { return nil }
            let age = now - (expires - 2)
            return age >= 0 && age < 0.28 ? age : nil
        }

        func caption(camera: MapCamera) -> String {
            if role == .contact, camera.scale >= Self.contactDetailScale, let closeTitle { return closeTitle }
            guard let heading else { return title }
            let d = camera.screenDelta(Double(heading.x), Double(heading.y))
            guard d.x.isFinite, d.y.isFinite, d.x != 0 || d.y != 0 else { return title }
            // 八方标识跟随镜头的旋转和俯仰。只表达眼前这一小段行军。
            let slope = 0.414213562373095
            if abs(d.y) <= abs(d.x) * slope { return d.x > 0 ? "退却 →" : "退却 ←" }
            if abs(d.x) <= abs(d.y) * slope { return d.y > 0 ? "退却 ↓" : "退却 ↑" }
            if d.x > 0 { return d.y > 0 ? "退却 ↘" : "退却 ↗" }
            return d.y > 0 ? "退却 ↙" : "退却 ↖"
        }
    }

    /// 陆上进度是尚存城防。按剩余城防由低到高取前两城，同等时按州编号稳定选择。
    static func urgentSieges(_ sieges: [GameState.Siege], provinceCount: Int) -> [GameState.Siege] {
        var candidates = [GameState.Siege]()
        for siege in sieges where siege.province >= 0 && siege.province < provinceCount
            && siege.progress.isFinite && (0...1).contains(siege.progress) {
            let index = candidates.firstIndex {
                siege.progress < $0.progress || (siege.progress == $0.progress && siege.province < $0.province)
            } ?? candidates.count
            guard index < 2 else { continue }
            candidates.insert(siege, at: index)
            if candidates.count > 2 { candidates.removeLast() }
        }
        return candidates
    }

    /// 只需比对刚才仍在撤离的单位。重排时保守刷新，不拿相邻军团的方向接续。
    static func changedRetreat(from before: GameState?, to after: GameState) -> Bool {
        guard let before else { return true }
        for i in before.armies.indices {
            let old = before.armies[i]
            guard old.status == "retreating", old.travel == "moving" else { continue }
            guard after.armies.indices.contains(i) else { return true }
            let current = after.armies[i]
            if current.id != old.id || current.status != old.status || current.travel != old.travel ||
               current.troops <= 0 || current.embarked != old.embarked || current.destination != old.destination ||
               current.pathHash != old.pathHash { return true }
        }
        return false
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
    static func summaries(_ records: [BattleNotice]) -> [(province: Int, title: String, breakthrough: Bool)] {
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
            return (p, titles.joined(separator: "·"), kinds.contains(.breakthrough))
        }
    }
}
