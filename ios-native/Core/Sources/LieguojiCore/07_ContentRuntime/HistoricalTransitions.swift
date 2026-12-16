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
        if HistoricalSengoku650.handles(r, event) {
            return HistoricalSengoku650.reason(r, event) != nil
        }
        guard let change = changes[event], r.regimes.historicalScenarioId.optionalString == "sengoku_1560",
              (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return false }
        guard let nid = HistoricalEvents.nationId(r, specId: change.spec),
              let p = leader(r, nid) else { return true }
        return p.identity.name.optionalString != change.outgoing
    }

    static func onDecision(_ r: JS, event: String, historical: Bool) {
        if historical, event == "xinlingjun_qiefu_257bce",
           (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643,
           r.regimes.historicalScenarioId.optionalString == "zhanguo_260bce",
           let nid = HistoricalEvents.nationId(r, specId: "wei"),
           let sid = r.people.nations[nid].id.safeOptionalInt, sid > 0,
           let commander = r.kin.persons.objectValues.first(where: {
               $0.stateId.safeOptionalInt == sid && $0.identity.name.optionalString == "晋鄙" && $0.isAlive.isTruthy
           }) {
            People.die(r, commander)
            return
        }
        if historical, event == "v652_cq_song_relief",
           (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643,
           r.regimes.historicalScenarioId.optionalString == "chunqiu_632bce",
           let nid = HistoricalEvents.nationId(r, specId: "chu_632"),
           let sid = r.people.nations[nid].id.safeOptionalInt, sid > 0,
           leader(r, nid)?.identity.name.optionalString == "熊恽",
           let commander = r.kin.persons.objectValues.first(where: {
               $0.isAlive.isTruthy && $0.stateId.safeOptionalInt == sid && $0.identity.name.optionalString == "成得臣"
           }) {
            People.die(r, commander)
            return
        }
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
        if historical, r.regimes.historicalScenarioId.optionalString == "wudai_936" {
            HistoricalWudai.onDecision(r, event: event)
            return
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
        if historical, HistoricalSengoku650.handles(r, event) {
            HistoricalSengoku650.apply(r, event)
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

    private static func cabinet(_ r: JS, nation: String = "france", from: String, to: String) {
        let poland = nation == "poland"
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 650
        guard !poland || revised, let nid = HistoricalEvents.nationId(r, specId: nation), Vassals.alive(r, nid),
              let president = leader(r, nid),
              president.identity.name.optionalString == (poland ? "伊格纳齐·莫希齐茨基" : "阿尔贝·勒布伦") else { return }
        let row = r.regimes.historicalHeadOfGov[nid]
        guard row.name.optionalString == from, row.leaderId.safeOptionalInt == president.id.safeOptionalInt else { return }
        if revised {
            guard let sid = r.people.nations[nid].id.safeOptionalInt, sid > 0,
                  let current = Offices.holder(r, nid, "Chancellor", sid),
                  current.identity.name.optionalString == from, current.isAlive.isTruthy,
                  let next = r.kin.persons.objectValues.first(where: {
                      $0.isAlive.isTruthy && $0.stateId.safeOptionalInt == sid && $0.identity.name.optionalString == to
                  }) else { return }
            let book = Regimes.book(r, nid)
            Offices.appoint(Offices.context(r, nid), "Chancellor", 0, sid, next.id.asInt)
            for key in book.posts.objectKeys where book.posts[key].safeOptionalInt == next.id.safeOptionalInt {
                book.posts[key] = .null
            }
            book.posts["personnel"] = next.id.clone()
            book.premierSeen = next.id.clone()
            current.historicalTitle = JS("前总理")
            next.historicalTitle = JS(poland ? "波兰总理兼内务部长" : "法国总理")
        }
        row.name = JS(to)
        let label = poland ? "波兰" : "法国"
        _ = People.announce(r, kind: "diplomacy", text: "\(label)改组内阁，\(to)接任总理",
                            reason: "\(president.identity.name.asString)继续担任共和国总统。", nations: [nid], province: nil)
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

    // 按《左传》的纪月换位。没有可靠月日的只取年内执行窗口。
    // 仅限本月在任者和名册首位同时吻合的史实局，不跨年追补或取代玩家另立的君主。
    private static func springAutumn(_ r: JS, year: Int, month: Int) {
        let seat: (spec: String, from: String, to: String)
        switch (year, month) {
        case (-628, 4): seat = ("zheng_632", "姬捷", "姬兰")
        case (-628, 12): seat = ("jin_632", "姬重耳", "姬欢")
        case (-627, 12): seat = ("lu_632", "姬申", "姬兴")
        case (-626, 10): seat = ("chu_632", "熊恽", "熊商臣")
        case (-621, 4): seat = ("qin_632", "嬴任好", "嬴罃")
        case (-621, 8): seat = ("jin_632", "姬欢", "姬夷皋")
        case (-620, 4): seat = ("song_632", "子王臣", "子杵臼")
        case (-613, 5): seat = ("qi_632", "姜潘", "姜舍")
        case (-613, 7): seat = ("chu_632", "熊商臣", "熊侣")
        case (-613, 9): seat = ("qi_632", "姜舍", "姜商人")
        case (-611, 11): seat = ("song_632", "子杵臼", "子鲍")
        case (-609, 5): seat = ("qi_632", "姜商人", "姜元")
        case (-607, 9): seat = ("jin_632", "姬夷皋", "姬黑臀")
        case (-606, 10): seat = ("zheng_632", "姬兰", "姬夷")
        case (-605, 6): seat = ("zheng_632", "姬夷", "姬坚")
        case (-600, 9): seat = ("jin_632", "姬黑臀", "姬据")
        case (-591, 7): seat = ("chu_632", "熊侣", "熊审")
        case (-589, 8): seat = ("song_632", "子鲍", "子瑕")
        case (-581, 6): seat = ("jin_632", "姬据", "姬寿曼")
        default: return
        }
        replaceIncumbent(r, seat: seat)
    }

    private static func replaceIncumbent(_ r: JS, seat: (spec: String, from: String, to: String)) {
        guard let nid = HistoricalEvents.nationId(r, specId: seat.spec), Vassals.alive(r, nid),
              let sid = r.people.nations[nid].id.safeOptionalInt, sid > 0,
              let incumbent = leader(r, nid), incumbent.stateId.safeOptionalInt == sid,
              incumbent.identity.name.optionalString == seat.from else { return }
        let next = r.regimes.historicalSuccessors[nid][0]
        guard next.name.optionalString == seat.to, HistoricalRoster.eligible(r, next) else { return }
        if let pid = next.personId.safeOptionalInt, pid > 0 {
            guard let heir = People.person(r, pid), heir.isAlive.isTruthy, heir.stateId.safeOptionalInt == sid,
                  heir.identity.name.optionalString == seat.to else { return }
        }
        if transfer(r, nation: nid, from: seat.from, to: seat.to) {
            // 官位已经正常交接。保留前任履历，不能让他在下一代重新入朝。
            People.die(r, incumbent)
        }
    }

    static func advance(_ r: JS, year: Int, month: Int, day: Int) {
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return }
        HistoricalRoster.admitDueNotables(r)
        guard HistoricalEvents.isHistoricalRoute(r) else { return }
        let scene = r.regimes.historicalScenarioId.optionalString
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643 {
            // 仅载年份的交接在该年内办理。只接受当事人及继承队首都吻合的局面。
            switch (scene, year) {
            case ("zhanguo_260bce", -243): replaceIncumbent(r, seat: ("wei", "魏圉", "魏增"))
            case ("zhanguo_260bce", -228): replaceIncumbent(r, seat: ("wei", "魏增", "魏假"))
            case ("hanwu_133bce", -126): replaceIncumbent(r, seat: ("xiongnu_133", "军臣", "伊稚斜"))
            case ("hanwu_133bce", -87) where month >= 2: replaceIncumbent(r, seat: ("han_133", "刘彻", "刘弗陵"))
            default: break
            }
        }
        if scene == "tang_755" {
            HistoricalTang.advance(r, year: year, month: month, day: day)
            return
        }
        if scene == "chunqiu_632bce", (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643 {
            springAutumn(r, year: year, month: month)
            return
        }
        if scene == "ww2_eve_1936", year == 1936 {
            if (month, day) == (1, 24) {
                cabinet(r, from: "皮埃尔·赖伐尔", to: "阿尔贝·萨罗")
            } else if (month, day) == (5, 15) {
                cabinet(r, nation: "poland", from: "马里安·曾德拉姆-科希恰乌科夫斯基",
                        to: "费利齐安·斯瓦沃伊-斯克瓦德科夫斯基")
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
        if scene == "wudai_936" {
            HistoricalWudai.advance(r, year: year, month: month, day: day)
            return
        }
        if scene == "sengoku_1560",
           year == 1565, month == 1, day == 1,
           let date = HistoricalEvents.nationId(r, specId: "date"), Vassals.alive(r, date) {
            transfer(r, nation: date, from: "伊达晴宗", to: "伊达辉宗")
        }
    }
}
