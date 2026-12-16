// Compile with ios-native/Render/BattleFeedback.swift and a testable LieguojiCore module.
import Foundation
@testable import LieguojiCore

@main private enum BattleFeedbackProbe {
    static func main() {
        func state(_ day: Int, records: [BattleNotice]? = nil, status: String? = nil,
                   siege: Bool = false, removed: String? = nil, travel: String = "halted") -> GameState {
            var frame = GameState(day: day, date: .init(year: 755, month: 12, day: 16),
                                  owners: [1, 1, 1, 1], labels: nil, nations: [], armies: [], wars: [],
                                  sieges: siege ? [.init(province: 2, nation: 1, progress: 0.6, attacker: 0)] : [], events: [])
            if let status {
                frame.armies = [.init(id: "u", name: "守军", nation: 1, troops: 30, unit: "Infantry",
                                     status: status, travel: travel, province: 2, supplies: 60, morale: 70,
                                     x: 13, y: 34, manual: false, destination: nil, mission: nil)]
            }
            if let removed {
                frame.removedArmies = [.init(id: "u", name: "守军", nation: 1, unit: "Infantry",
                                              province: 2, day: day, reason: removed)]
            }
            frame.battleNotices = records
            return frame
        }
        let records = [BattleNotice(.contact, day: 1, province: 2),
                       .init(.retreat, day: 1, province: 2, army: "d"),
                       .init(.retreat, day: 2, province: 2, army: "x"),
                       .init(.siege, day: 1, province: 3),
                       .init(.breakthrough, day: 2, province: 3),
                       .init(.eliminated, day: 3, province: 1, army: "z")]
        let summaries = BattleFeedback.summaries(records)
        precondition(summaries.map(\.title) == ["退却", "围城·突破", "全灭"])
        precondition(summaries.map(\.breakthrough) == [false, true, false])
        let outcome = BattleFeedback.Marker(key: "b", x: 0, y: 0, title: "突破", expires: 12, breakthrough: true)
        precondition(outcome.arrivalOffset(at: 9) == nil && outcome.arrivalOffset(at: 10.1) != nil)
        precondition(outcome.arrivalOffset(at: 10.3) == nil && outcome.arrivalOffset(at: 11.99) == nil)
        let lens = MapCamera(centerX: 0, centerY: 0, scale: 2)
        let arrow = BattleFeedback.Marker(key: "r", x: 1, y: 2, title: "退却", heading: SIMD2(1, 0))
        precondition(arrow.caption(camera: lens) == "退却 →")
        precondition(arrow.caption(camera: lens.oriented(heading: .pi/2, pitch: 0.4)) == "退却 ↓")
        precondition(arrow.caption(camera: lens.oriented(heading: -.pi/4, pitch: 0.1)) == "退却 ↗")
        precondition(outcome.caption(camera: lens) == "突破")
        let urgent = BattleFeedback.urgentSieges([
            .init(province: 0, nation: 1, progress: 1), .init(province: 9, nation: 1, progress: 0),
            .init(province: 3, nation: 1, progress: 0.22), .init(province: 1, nation: 1, progress: 0.22),
            .init(province: 2, nation: 1, progress: .nan), .init(province: 4, nation: 1, progress: 0.023)
        ], provinceCount: 5)
        precondition(urgent.map(\.province) == [4,1])
        let before = state(1, records: []), after = state(3, records: records)
        precondition(BattleFeedback.newRecords(from: before, to: after) == records)
        precondition(BattleFeedback.newRecords(from: after, to: after).isEmpty)
        precondition(BattleFeedback.newRecords(from: after, to: before).isEmpty)
        let moving = state(1, status: "retreating", travel: "moving")
        precondition(!BattleFeedback.changedRetreat(from: moving, to: moving))
        precondition(BattleFeedback.changedRetreat(from: moving, to: state(2, status: "retreating")))
        precondition(BattleFeedback.changedRetreat(from: moving, to: state(2)))
        let contact = state(1, status: "fighting")
        let retreat = state(2, status: "retreating", siege: true)
        precondition(BattleFeedback.newRecords(from: contact, to: retreat).map(\.kind) == [.siege, .retreat])
        precondition(BattleFeedback.newRecords(from: retreat, to: state(3, status: "retreating", siege: true)).isEmpty)
        var territory = state(2)
        territory.owners[2] = 0
        precondition(BattleFeedback.newRecords(from: contact, to: territory).isEmpty)
        for reason in ["combat", "merged", "starved", "rebel", "nuke", "sunk", "unknown", "disbanded", "annexed"] {
            precondition(BattleFeedback.newRecords(from: contact, to: state(2, removed: reason)).isEmpty)
        }
        precondition(BattleFeedback.newRecords(from: contact, to: state(2, removed: "encircled")).map(\.kind) == [.encircled])
        let legacy = state(3, removed: "combat").removedArmies![0]
        let match = BattleNotice(.eliminated, day: 3, province: 2, army: "u")
        precondition(BattleFeedback.confirmedElimination(legacy, records: [match]))
        let mismatches = [BattleNotice(.eliminated, day: 2, province: 2, army: "u"),
                          .init(.eliminated, day: 3, province: 1, army: "u"),
                          .init(.eliminated, day: 3, province: 2, army: "v"),
                          .init(.retreat, day: 3, province: 2, army: "u")]
        precondition(!BattleFeedback.confirmedElimination(legacy, records: []))
        precondition(!BattleFeedback.confirmedElimination(legacy, records: mismatches))
        precondition(!BattleFeedback.confirmedElimination(state(3, removed: "merged").removedArmies![0], records: [match]))
        var cases = 0
        for mask in 0..<64 {
            let visible = mask & 1 != 0, animations = mask & 2 != 0, reduce = mask & 4 != 0
            let smoke = mask & 8 != 0, fire = mask & 16 != 0, paused = mask & 32 != 0
            let policy = BattleFeedback.Presentation(visible: visible, animations: animations,
                                                     reduceMotion: reduce, smoke: smoke, fire: fire, paused: paused)
            if visible {
                precondition(policy.staticContacts != (policy.animate && smoke))
                precondition(policy.staticSieges != (policy.animate && fire))
                precondition(policy.showOutcomes == !paused)
                if reduce || !animations { precondition(policy.staticContacts && policy.staticSieges && !policy.animate) }
            } else {
                precondition(!policy.staticContacts && !policy.staticSieges && !policy.showOutcomes && !policy.animate)
            }
            for speed in [1, 2, 4, 8, 16, 32, 64] {
                let check: (Bool, Bool, Bool, Double) -> Bool = { event, record, change, elapsed in
                    BattleFeedback.needsRefresh(playing: !paused, speed: speed, elapsed: elapsed,
                                                newEvent: event, newEvidence: record, contactsChanged: change)
                }
                precondition(check(true, false, false, 0) && check(false, true, false, 0) && check(false, false, true, 0))
                precondition(check(false, false, false, 0.16))
                precondition(check(false, false, false, 0.02) == (paused || speed < 8))
                cases += 1
            }
        }
        print("PASS \(cases) policy and speed combinations, same-day/multi-day reduction, old snapshots and no inferred victory")
    }
}
