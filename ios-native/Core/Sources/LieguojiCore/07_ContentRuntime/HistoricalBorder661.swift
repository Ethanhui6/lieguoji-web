import Foundation

/// 1962 年 11 月 21 日中方宣布，22 日零时起停火。只处理十月事件实际
/// 新建的双边战役，不能从两国正在交战或旧档曾弹出事件反推其来源。
enum HistoricalBorder661 {
    static let event = "cb1962_sino_indian_border"

    private static func pair(_ r: JS) -> (String, String)? {
        guard r.regimes["borderCeasefire661"].isTruthy,
              r.regimes.historicalScenarioId.optionalString == "cuban_1962",
              let a = HistoricalEvents.nationId(r, specId: "prc_1962"),
              let b = HistoricalEvents.nationId(r, specId: "india_1962"), a != b else { return nil }
        return (a, b)
    }

    /// 两国可以同时另有战事。只要另一个战役也涉及这对国家，就不能用双边停战处理。
    private static func originalWar(_ r: JS, id: Int) -> (String, String)? {
        let choice = r.regimes["historyChoices"][event]
        guard let (a, b) = pair(r), HistoricalEvents.isHistoricalRoute(r),
              HistoricalEvents.historicalFreedom(r) != "sandbox", HistoricalEvents.eventControlMode(r) != "random",
              choice["historical"].isTruthy, let day = choice.day.safeOptionalInt,
              Vassals.alive(r, a), Vassals.alive(r, b),
              let sa = r.people.nations[a].id.safeOptionalInt, let sb = r.people.nations[b].id.safeOptionalInt,
              sa > 0, sb > 0, sa != sb, let rel = Wars.relation(r, a, b),
              rel.status.optionalString == "war", rel.sinceDay.safeOptionalInt == day else { return nil }

        func bilateral(_ members: [JS]) -> Bool {
            members.count == 2 &&
                members.contains { $0.stateId.safeOptionalInt == sa && $0.side.safeOptionalInt == 0 } &&
                members.contains { $0.stateId.safeOptionalInt == sb && $0.side.safeOptionalInt == 1 }
        }
        var found = false
        for war in r.nativeWars.campaigns.asArray where war.endedTick.isNull {
            let members = war.participants.asArray
            if war.id.safeOptionalInt == id {
                guard !found, war.attacker.optionalString == a, war.defender.optionalString == b,
                      war.relationId.optionalString == Wars.relationIdentity(a, b, day),
                      bilateral(members), bilateral(war.coalition.members.asArray),
                      war.destroyedParticipants.asArray.isEmpty, war.coalition.departures.asArray.isEmpty else { return nil }
                found = true
            } else {
                let all = members + war.destroyedParticipants.asArray + (war.coalition.members.optionalArray ?? [])
                if all.contains(where: { $0.stateId.safeOptionalInt == sa }) &&
                    all.contains(where: { $0.stateId.safeOptionalInt == sb }) { return nil }
            }
        }
        return found ? (a, b) : nil
    }

    static func record(_ r: JS, expectedID: Int) {
        guard r.nativeWars.nextId.safeOptionalInt == expectedID + 1,
              originalWar(r, id: expectedID) != nil else { return }
        r.regimes["historyChoices"][event]["borderWarId"] = JS(expectedID)
    }

    /// 玩家直接改写外交关系时，同日休战再开可能保留旧的战役号和起日。
    static func invalidate(_ r: JS, a: String, b: String) {
        guard let (left, right) = pair(r),
              (a == left && b == right) || (a == right && b == left) else { return }
        r.regimes["historyChoices"][event].delete("borderWarId")
    }

    static func cease(_ r: JS) {
        let choice = r.regimes["historyChoices"][event]
        guard let id = choice["borderWarId"].safeOptionalInt,
              let (a, b) = originalWar(r, id: id) else { return }
        HistoricalEvents.forceHistoricalPeace(r, a: a, b: b)
        choice.delete("borderWarId")
        let note = "11月21日中方宣布自22日零时起全线停火。边界争议仍未解决。"
        if choice["changes"].isNull { choice["changes"] = .array() }
        choice["changes"].push(JS(note))
        _ = People.announce(r, kind: "diplomacy", text: "中印边境停火", reason: note,
                            nations: [a, b], province: nil)
    }
}
