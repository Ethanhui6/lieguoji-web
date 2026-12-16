import Foundation

/// A seven-faction save has no Fanyang nation. Never manufacture a new actor in
/// that save or infer the outcome of a decision which the player did not make.
enum HistoricalTang {
    private typealias Transfer = (nation: String, from: String, to: String)
    private static let successions: [String: Transfer] = [
        "tongguan_lingwu_756": ("tang", "李隆基", "李亨"),
        "tang637_an_qingxu": ("anlushan", "安禄山", "安庆绪"),
        "tang637_shi_siming": ("anlushan", "安庆绪", "史思明"),
        "tang637_shi_chaoyi": ("anlushan", "史思明", "史朝义")
    ]
    private static let ministers: [String: [String]] = [
        "mawei_mutiny_756": ["杨国忠"],
        "changshan_yan_756": ["郭子仪", "李光弼", "颜真卿"],
        "v181_tang_shuofang_rally_756": ["郭子仪", "李光弼"],
        "sui_yang_757": ["张巡"],
        "v39_tg_suiyang_zhangxun": ["张巡"],
        "xiangjisi_changan_757": ["郭子仪"],
        "tibet_changan_763": ["郭子仪"],
        "v39_tg_guozhiyi_uyghur": ["郭子仪"],
        "yuanhe_revival_772": ["李愬"]
    ]

    private static func member(_ r: JS, nation: String, name: String) -> JS? {
        guard let state = r.people.nations[nation].id.safeOptionalInt else { return nil }
        return r.kin.persons.objectValues.first { p in
            p.isAlive.isTruthy && p.stateId.safeOptionalInt == state && p.identity.name.optionalString == name &&
                r.people.persons[p.id.asInt.description].nationId.optionalString == nation
        }
    }

    static func mismatch(_ r: JS, event: String) -> Bool {
        guard let tang = HistoricalEvents.nationId(r, specId: "tang") else { return true }
        if event == "mawei_mutiny_756" || event == "v181_tang_shuofang_rally_756" {
            let expected = event == "mawei_mutiny_756" ? "李隆基" : "李亨"
            guard HistoricalTransitions.leader(r, tang)?.identity.name.optionalString == expected else { return true }
        }
        if event == "anshi_755" {
            guard let rebel = HistoricalEvents.nationId(r, specId: "anlushan"),
                  HistoricalTransitions.leader(r, rebel)?.identity.name.optionalString == "安禄山"
            else { return true }
        }
        if let change = successions[event] {
            guard let nid = HistoricalEvents.nationId(r, specId: change.nation),
                  HistoricalTransitions.leader(r, nid)?.identity.name.optionalString == change.from,
                  r.regimes.historicalSuccessors[nid][0].name.optionalString == change.to,
                  HistoricalRoster.eligible(r, r.regimes.historicalSuccessors[nid][0])
            else { return true }
            // A named general who has died or defected must not be re-created by succession.
            if change.to == "安庆绪" || change.to == "史思明" {
                return member(r, nation: nid, name: change.to) == nil
            }
            if let pid = r.regimes.historicalSuccessors[nid][0].personId.safeOptionalInt, pid > 0 {
                return member(r, nation: nid, name: change.to)?.id.safeOptionalInt != pid
            }
        }
        return ministers[event]?.contains { member(r, nation: tang, name: $0) == nil } ?? false
    }

    // The news reached the court after the uprising. The two appointments
    // were separate decisions, seven and eight days after the start.
    static func advance(_ r: JS, year: Int, month: Int, day: Int) {
        guard year == 755, month == 12, day >= 23,
              r.regimes["historyChoices"]["anshi_755"]["historical"].isTruthy,
              let tang = HistoricalEvents.nationId(r, specId: "tang"),
              let fan = HistoricalEvents.nationId(r, specId: "anlushan"),
              Wars.relation(r, tang, fan)?.status.optionalString == "war" else { return }
        if day == 23, let guo = member(r, nation: tang, name: "郭子仪"),
           guo.historicalTitle.optionalString == "九原太守" {
            guo.historicalTitle = JS("朔方节度使")
            guo.relationNote = JS("兼灵武太守，奉命统领朔方军")
        }
        if day == 24, let feng = member(r, nation: tang, name: "封常清"),
           feng.historicalTitle.optionalString == "安西节度使" {
            feng.historicalTitle = JS("范阳、平卢节度使")
            feng.relationNote = JS("唐廷授职，奉命募兵，未接管范阳军")
        }
    }

    static func onDecision(_ r: JS, event: String) {
        guard let tang = HistoricalEvents.nationId(r, specId: "tang"),
              let rebel = HistoricalEvents.nationId(r, specId: "anlushan"),
              !mismatch(r, event: event) else { return }
        if event == "mawei_mutiny_756" {
            if let yang = member(r, nation: tang, name: "杨国忠") {
                People.die(r, yang, cause: "executed")
            }
        } else if let change = successions[event] {
            // A load or player action may have changed the front since a card appeared.
            guard Wars.relation(r, tang, rebel)?.status.optionalString == "war",
                  let nid = HistoricalEvents.nationId(r, specId: change.nation),
                  let incumbent = HistoricalTransitions.leader(r, nid),
                  HistoricalTransitions.transfer(r, nation: nid, from: change.from, to: change.to)
            else { return }
            if nid == tang {
                incumbent.historicalTitle = JS("太上皇")
                if let rid = r.chronicle.leaders[nid].asArray.last?.id.optionalString {
                    if r.regimes.reignLore.isNull { r.regimes.reignLore = .object() }
                    let key = "\(nid)|\(rid)"
                    if r.regimes.reignLore[key].isNull { r.regimes.reignLore[key] = .object() }
                    r.regimes.reignLore[key].era = JS("至德")
                }
            } else if incumbent.isAlive.isTruthy {
                // The role is closed first, so the death cannot select a second successor.
                People.die(r, incumbent, cause: "executed")
            }
        }
    }
}
