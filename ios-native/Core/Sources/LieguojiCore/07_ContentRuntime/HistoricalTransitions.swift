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

    private static let accessions: [String: (nation: String, from: String, heir: String)] = [
        "v39_vc_01_queen_victoria": ("britain", "威廉四世", "维多利亚"),
        "v642_vc_alexander": ("russia", "尼古拉一世", "亚历山大")
    ]

    static func mismatch(_ r: JS, event: String) -> Bool {
        if let seat = accessions[event], r.regimes.historicalScenarioId.optionalString == "victorian_1836",
           (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 {
            guard let nid = HistoricalEvents.nationId(r, specId: seat.nation),
                  leader(r, nid)?.identity.name.optionalString == seat.from else { return true }
            let entry = r.regimes.historicalSuccessors[nid][0]
            guard entry.name.optionalString == seat.heir, HistoricalRoster.eligible(r, entry) else { return true }
            if let pid = entry.personId.safeOptionalInt, pid > 0 {
                guard let person = People.person(r, pid), person.isAlive.isTruthy,
                      person.stateId.safeOptionalInt == r.people.nations[nid].id.safeOptionalInt,
                      person.identity.name.optionalString == seat.heir else { return true }
            }
            return false
        }
        if r.regimes.historicalScenarioId.optionalString == "tang_755",
           (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 {
            return HistoricalTang.mismatch(r, event: event)
        }
        guard let change = changes[event], r.regimes.historicalScenarioId.optionalString == "sengoku_1560",
              (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return false }
        guard let nid = HistoricalEvents.nationId(r, specId: change.spec),
              let p = leader(r, nid) else { return true }
        return p.identity.name.optionalString != change.outgoing
    }

    static func onDecision(_ r: JS, event: String, historical: Bool) {
        if historical, let seat = accessions[event], r.regimes.historicalScenarioId.optionalString == "victorian_1836",
           !mismatch(r, event: event), let nation = HistoricalEvents.nationId(r, specId: seat.nation),
           let incumbent = leader(r, nation) {
            // A documented death, not a voluntary abdication. Reuse the actual heir.
            People.die(r, incumbent, cause: "age")
            return
        }
        // A defection only releases the old tie after acceptance. Old saves may
        // still carry a forced vassal contract from the initial Chu–Han setup.
        if historical, r.regimes.historicalScenarioId.optionalString == "chu_han_206bce",
           event == "v39_ch_10_suihe_yingbu" || event == "v39_ch_17_hengshan_wurui",
           let v = HistoricalEvents.nationId(r, specId: event == "v39_ch_10_suihe_yingbu" ? "jiujiang" : "hengshan"),
           let chu = HistoricalEvents.nationId(r, specId: "xichu") {
            if Vassals.overlord(r, v) == chu { Vassals.release(r, v) }
            if Alliances.areAllies(r, v, chu) { Vassals.leaveAlliance(r, v, force: true) }
        }
        if historical, r.regimes.historicalScenarioId.optionalString == "napoleon_1812",
           event == "treaty_of_kiel_1814", let denmark = HistoricalEvents.nationId(r, specId: "denmark"),
           let france = HistoricalEvents.nationId(r, specId: "france"),
           Alliances.areAllies(r, denmark, france) {
            Vassals.leaveAlliance(r, denmark, force: true)
        }
        if historical, r.regimes.historicalScenarioId.optionalString == "tang_755" {
            HistoricalTang.onDecision(r, event: event)
            return
        }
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

    private static func cabinet(_ r: JS, from: String, to: String) {
        guard let nid = HistoricalEvents.nationId(r, specId: "france"), Vassals.alive(r, nid),
              let president = leader(r, nid), president.identity.name.optionalString == "阿尔贝·勒布伦" else { return }
        let row = r.regimes.historicalHeadOfGov[nid]
        guard row.name.optionalString == from, row.leaderId.safeOptionalInt == president.id.safeOptionalInt else { return }
        row.name = JS(to)
        _ = People.announce(r, kind: "diplomacy", text: "法国改组内阁，\(to)接任总理",
                            reason: "勒布伦继续担任共和国总统。", nations: [nid], province: nil)
    }

    private static func madrid(_ r: JS, id: String, month: Int, day: Int) {
        let old = "尼塞托·阿尔卡拉-萨莫拉", acting = "迭戈·马丁内斯·巴里奥", azana = "曼努埃尔·阿萨尼亚"
        let barcia = "奥古斯托·巴尔西亚"
        guard let president = leader(r, id) else { return }
        let row = r.regimes.historicalHeadOfGov[id]
        let linked = row.leaderId.safeOptionalInt == president.id.safeOptionalInt && !row.name.isNull
        switch (month, day) {
        case (4, 8), (5, 11):
            let from = month == 4 ? old : acting, to = month == 4 ? acting : azana
            if transfer(r, nation: id, from: from, to: to), linked {
                row.leaderId = r.people.nations[id].leaderId
                row["confirmedOffice"] = JS(true)
            }
        case (2, 19), (5, 10), (5, 13):
            let expected = month == 2 ? old : (day == 10 ? acting : azana)
            let before = month == 2 ? "曼努埃尔·波特拉" : (day == 10 ? azana : barcia)
            let after = month == 2 ? azana : (day == 10 ? barcia : "圣地亚哥·卡萨雷斯·基罗加")
            guard linked, president.identity.name.optionalString == expected, row.name.optionalString == before else { return }
            row.name = JS(after)
            _ = People.announce(r, kind: "diplomacy", text: "西班牙由\(after)主持内阁",
                                reason: "共和国总统与内阁分别交接。", nations: [id], province: nil)
        default: break
        }
    }

    static func advance(_ r: JS, year: Int, month: Int, day: Int) {
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return }
        HistoricalRoster.admitDueNotables(r)
        guard HistoricalEvents.isHistoricalRoute(r) else { return }
        let scene = r.regimes.historicalScenarioId.optionalString
        if scene == "tang_755" {
            HistoricalTang.advance(r, year: year, month: month, day: day)
            return
        }
        if scene == "ww2_eve_1936", year == 1936 {
            if (month, day) == (1, 24) {
                cabinet(r, from: "皮埃尔·赖伐尔", to: "阿尔贝·萨罗")
            } else if (month, day) == (6, 4) {
                cabinet(r, from: "阿尔贝·萨罗", to: "莱昂·布鲁姆")
            }
            if [2, 4, 5].contains(month), let republic = HistoricalEvents.nationId(r, specId: "spain"),
               Vassals.alive(r, republic) {
                madrid(r, id: republic, month: month, day: day)
            }
        }
        if scene == "europe_1944", (year, month, day) == (1944, 8, 4),
           let finland = HistoricalEvents.nationId(r, specId: "finland_1944"), Vassals.alive(r, finland) {
            transfer(r, nation: finland, from: "里斯托·吕蒂", to: "卡尔·曼纳海姆")
        }
        if scene == "sengoku_1560",
           year == 1565, month == 1, day == 1,
           let date = HistoricalEvents.nationId(r, specId: "date"), Vassals.alive(r, date) {
            transfer(r, nation: date, from: "伊达晴宗", to: "伊达辉宗")
        }
    }
}
