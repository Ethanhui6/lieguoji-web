import Foundation

/// The playable Ashikaga faction outlasts an incumbent. Between the attack
/// and the investiture the faction's representative is only a candidate.
enum HistoricalSengoku650 {
    private typealias Seat = (spec: String, from: String, to: String?, prior: String?)
    private static let seats: [String: Seat] = [
        "v650_jp_eiroku": ("ashikaga", "足利义辉", "足利义荣", nil),
        "v650_jp_yoshihide": ("ashikaga", "足利义荣", nil, "v650_jp_eiroku"),
        "kyoto_joraku_1568": ("ashikaga", "足利义荣", "足利义昭", "v650_jp_yoshihide"),
        "v650_jp_hojo": ("hojo", "北条氏政", "北条氏直", nil)
    ]

    static func handles(_ r: JS, _ id: String) -> Bool {
        seats[id] != nil && (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 650
            && r.regimes.historicalScenarioId.optionalString == "sengoku_1560"
    }

    static func reason(_ r: JS, _ id: String) -> String? {
        guard handles(r, id), let seat = seats[id] else { return nil }
        if let prior = seat.prior, !r.regimes["historyChoices"][prior]["historical"].isTruthy {
            return "此前的拥立或任命未按史实发生。"
        }
        guard let nid = HistoricalEvents.nationId(r, specId: seat.spec), Vassals.alive(r, nid),
              let sid = r.people.nations[nid].id.safeOptionalInt, sid > 0,
              let ruler = HistoricalTransitions.leader(r, nid), ruler.stateId.safeOptionalInt == sid,
              ruler.identity.name.optionalString == seat.from else { return seat.from + "已不在位。" }
        guard let incoming = seat.to else { return nil }
        let entry = r.regimes.historicalSuccessors[nid][0]
        guard entry.name.optionalString == incoming, HistoricalRoster.eligible(r, entry) else {
            return incoming + "已不具备继任条件。"
        }
        if let pid = entry.personId.safeOptionalInt, pid > 0 {
            guard let person = People.person(r, pid), person.isAlive.isTruthy,
                  person.identity.name.optionalString == incoming, person.stateId.safeOptionalInt == sid else {
                return incoming + "已不在这一方的在世人物中。"
            }
        }
        return nil
    }

    static func apply(_ r: JS, _ id: String) {
        guard let seat = seats[id], reason(r, id) == nil,
              let nid = HistoricalEvents.nationId(r, specId: seat.spec),
              let ruler = HistoricalTransitions.leader(r, nid) else { return }
        if let incoming = seat.to {
            guard HistoricalTransitions.transfer(r, nation: nid, from: seat.from, to: incoming) else { return }
            if id == "v650_jp_eiroku" { People.die(r, ruler, cause: "battle") }
        } else if id == "v650_jp_yoshihide" {
            let title = JS("征夷大将军")
            ruler.historicalTitle = title
            ruler.identity.titleAtAccession = title
            for role in ruler.roles.asArray where role.nativeKind.optionalString == "leader" {
                role.title = title
            }
        }
    }
}
