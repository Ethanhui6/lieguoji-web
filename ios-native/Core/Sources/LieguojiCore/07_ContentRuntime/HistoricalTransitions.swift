import Foundation

/// Apply a documented change only while the person and state in question still exist.
/// The player's succession, an earlier death or a missing successor takes precedence.
enum HistoricalTransitions {
    private static let changes: [String: (spec: String, outgoing: String, incoming: String)] = [
        "okehazama_1560": ("imagawa", "今川义元", "今川氏真"),
        "honnoji_1582": ("oda", "织田信长", "织田秀信"),
        "shimazu_kyushu_1565": ("shimazu", "岛津贵久", "岛津义久"),
        "kyoto_joraku_1568": ("ashikaga", "足利义辉", "足利义昭"),
        "date_one_eyed_dragon_1570": ("date", "伊达辉宗", "伊达政宗")
    ]

    static func leader(_ r: JS, _ id: String) -> JS? {
        guard let pid = r.people.nations[id].leaderId.safeOptionalInt,
              let p = People.person(r, pid), p.isAlive.isTruthy else { return nil }
        return p
    }

    static func mismatch(_ r: JS, event: String) -> Bool {
        guard let change = changes[event], r.regimes.historicalScenarioId.optionalString == "sengoku_1560",
              (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return false }
        guard let nid = HistoricalEvents.nationId(r, specId: change.spec),
              let p = leader(r, nid) else { return true }
        return p.identity.name.optionalString != change.outgoing
    }

    static func onDecision(_ r: JS, event: String, historical: Bool) {
        guard historical, let change = changes[event],
              r.regimes.historicalScenarioId.optionalString == "sengoku_1560",
              !mismatch(r, event: event), let nid = HistoricalEvents.nationId(r, specId: change.spec),
              let person = leader(r, nid) else { return }
        if event == "okehazama_1560" {
            People.die(r, person, cause: "battle")
            if let v = HistoricalEvents.nationId(r, specId: "matsudaira"), Vassals.overlord(r, v) == nid {
                Vassals.release(r, v)
            }
        } else if event == "honnoji_1582" {
            // Nobutada died the same day. Do not insert his reign between Nobunaga and Sanboshi.
            let queue = r.regimes.historicalSuccessors[nid].asArray
            r.regimes.historicalSuccessors[nid] = .array(queue.filter { $0.name.optionalString != "织田信忠" })
            let state = r.people.nations[nid].id.asInt
            if let son = r.kin.persons.objectValues.first(where: {
                $0.stateId.asInt == state && $0.identity.name.optionalString == "织田信忠" && $0.isAlive.isTruthy
            }) {
                People.die(r, son, cause: "battle")
            }
            People.die(r, person, cause: "battle")
        } else {
            transfer(r, nation: nid, from: change.outgoing, to: change.incoming)
        }
    }

    @discardableResult
    static func transfer(_ r: JS, nation: String, from: String, to: String) -> Bool {
        guard let current = leader(r, nation), current.identity.name.optionalString == from,
              r.regimes.historicalSuccessors[nation][0].name.optionalString == to,
              let heir = HistoricalRoster.peekNextSuccessor(r, nationId: nation, excludingPersonId: current.id.asInt),
              heir.identity.name.optionalString == to, heir.isAlive.isTruthy else { return false }
        Government.closeLeaderRole(r, nation, "succession")
        People.appointKnownPerson(r, nation, heir, cause: "succession")
        return true
    }

    static func advance(_ r: JS, year: Int, month: Int, day: Int) {
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return }
        HistoricalRoster.admitDueNotables(r)
        guard HistoricalEvents.isHistoricalRoute(r) else { return }
        if r.regimes.historicalScenarioId.optionalString == "sengoku_1560",
           year == 1565, month == 1, day == 1,
           let date = HistoricalEvents.nationId(r, specId: "date"), Vassals.alive(r, date) {
            transfer(r, nation: date, from: "伊达晴宗", to: "伊达辉宗")
        }
    }
}
