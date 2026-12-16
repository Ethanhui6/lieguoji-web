import Foundation

/// The two scenario IDs survive a change of regime. Only an explicit choice
/// enables the corresponding dynastic transfer. Never infer acceptance from
/// an event having appeared in the log or on a pending card.
enum HistoricalWudai {
    private static let jin = "later_jin_936", wu = "southern_tang_936", khitan = "liao_936"
    private static let founding = "v3885_wd_nantang_founding", restore = "wd643_wu_restore_939"
    private static let jing = "wd643_li_jing_943", shi = "wd643_shi_chonggui_942"
    private static let war = "wd936_liao_southward_944", han = "wd643_liu_zhiyuan_947"
    private static let zhou = "v3885_wd_guowei_later_zhou", gaoping = "wd936_zhongyuan_revival"
    private typealias Seat = (state: String, from: String, to: String)
    private static let transfers: [String: Seat] = [
        founding: (wu, "杨溥", "徐知诰"), jing: (wu, "李昪", "李璟"),
        shi: (jin, "石敬瑭", "石重贵"), han: (jin, "石重贵", "刘知远"),
        zhou: (jin, "刘承祐", "郭威")
    ]

    private static func current(_ r: JS) -> Bool {
        r.regimes.historicalScenarioId.optionalString == "wudai_936" &&
            (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643
    }

    private static func accepted(_ r: JS, _ id: String) -> Bool {
        r.regimes["historyChoices"][id]["historical"].isTruthy
    }

    static func blocksSuccession(_ r: JS, spec: JS) -> Bool {
        guard spec.role.optionalString == "Successor", current(r),
              let name = spec.name.optionalString else { return false }
        switch name {
        case "徐知诰": return !accepted(r, founding)
        case "李璟": return !accepted(r, jing)
        case "石重贵": return !accepted(r, shi)
        case "刘知远", "刘承祐": return !accepted(r, han)
        case "郭威", "柴荣": return !accepted(r, zhou)
        default: return false
        }
    }

    private static func id(_ r: JS, _ spec: String) -> String? {
        guard let nid = HistoricalEvents.nationId(r, specId: spec), Vassals.alive(r, nid) else { return nil }
        return nid
    }

    private static func holds(_ r: JS, _ spec: String, _ name: String) -> Bool {
        guard let nid = id(r, spec), let leader = HistoricalTransitions.leader(r, nid) else { return false }
        return leader.identity.name.optionalString == name &&
            leader.stateId.safeOptionalInt == r.people.nations[nid].id.safeOptionalInt
    }

    private static func ready(_ r: JS, _ seat: Seat) -> Bool {
        guard let nid = id(r, seat.state), holds(r, seat.state, seat.from),
              let sid = r.people.nations[nid].id.safeOptionalInt else { return false }
        let entry = r.regimes.historicalSuccessors[nid][0]
        let year = HistoricalEra.displayYear(r)
        guard entry.name.optionalString == seat.to, (entry.earliestYear.safeOptionalInt ?? 0) <= year,
              (entry.birthYear.safeOptionalInt ?? 0) <= year else { return false }
        let link = entry.personId.safeOptionalInt ?? 0
        // Guo and Chai may have been admitted after the initial roster linked its queue.
        // Do not replace a dead, dismissed or defected minister with another copy.
        if link > 0 || ["徐知诰", "刘知远", "郭威", "柴荣"].contains(seat.to) {
            return r.kin.persons.objectValues.contains { p in
                (link == 0 || p.id.safeOptionalInt == link) && p.stateId.safeOptionalInt == sid &&
                    p.identity.name.optionalString == seat.to && p.isAlive.isTruthy &&
                    r.people.persons[p.id.asInt.description].nationId.optionalString == nid
            }
        }
        return !r.kin.persons.objectValues.contains {
            $0.identity.name.optionalString == seat.to && (!$0.isAlive.isTruthy || $0.stateId.safeOptionalInt != sid)
        }
    }

    static func reason(_ r: JS, event: String) -> String? {
        guard current(r) else {
            return event.hasPrefix("wd643_") ? "旧档沿用原来的在位者，不补插五代交接。" : nil
        }
        guard let ev = HistoricalEvents.eventById[event], ev.scenarioIds.contains("wudai_936") else { return nil }
        if let before = ev.requiresEvent, !accepted(r, before) { return "前一项抉择未沿用该路线。" }
        guard id(r, ev.actorSpecId) != nil else { return "原属势力已不在场。" }
        if let target = ev.targetSpecId, id(r, target) == nil { return "相关势力已不在场。" }
        if let seat = transfers[event], !ready(r, seat) {
            return "\(seat.from)与\(seat.to)已经不能依此交接。"
        }
        switch event {
        case restore:
            if !holds(r, wu, "徐知诰") { return "徐知诰已不在任。" }
        case "v3885_wd_yanyun_aftermath", war:
            if !holds(r, jin, event == war ? "石重贵" : "石敬瑭") || !holds(r, khitan, "耶律德光") {
                return "晋、契丹两方当事人已不同。"
            }
            if let a = id(r, jin), let b = id(r, khitan), Wars.relation(r, a, b)?.status.optionalString == "war" {
                return "晋与契丹已经交战。"
            }
        case han:
            guard let a = id(r, jin), let b = id(r, khitan),
                  Wars.relation(r, a, b)?.status.optionalString == "war" else { return "晋与契丹已经停战。" }
        case "wd936_southern_tang_expansion", "wd643_chu_951":
            if !holds(r, wu, "李璟") { return "李璟已不在任。" }
        case gaoping, "v3885_wd_chairong_reforms", "wd936_huainan_campaign":
            if !holds(r, jin, "柴荣") { return "柴荣未接掌后周。" }
            if event == "wd936_huainan_campaign", !accepted(r, jing) || !holds(r, wu, "李璟") {
                return "江南未由李璟在位。"
            }
        case "v3885_wd_later_shu_culture":
            if !holds(r, "later_shu_936", "孟昶") { return "孟昶已不在任。" }
        default: break
        }
        return nil
    }

    private static func rename(_ r: JS, _ nid: String, _ name: String, _ short: String) {
        guard let nation = r.world.nations.asArray.first(where: { $0.id.optionalString == nid }) else { return }
        nation.name = JS(name)
        nation.shortName = JS(short)
    }

    private static func move(_ r: JS, _ seat: Seat, death: String? = nil) -> Bool {
        guard ready(r, seat), let nid = id(r, seat.state), let old = HistoricalTransitions.leader(r, nid),
              HistoricalTransitions.transfer(r, nation: nid, from: seat.from, to: seat.to),
              holds(r, seat.state, seat.to) else { return false }
        if let death = death, old.isAlive.isTruthy { People.die(r, old, cause: death) }
        return true
    }

    static func onDecision(_ r: JS, event: String) {
        guard current(r), accepted(r, event), reason(r, event: event) == nil else { return }
        if event == war, let a = id(r, jin), let b = id(r, khitan), Alliances.areAllies(r, a, b) {
            Vassals.leaveAlliance(r, b, force: true)
        }
        if event == restore, let nid = id(r, wu), let p = HistoricalTransitions.leader(r, nid) {
            p.identity.name = JS("李昪")
            p.identity.regnalName = JS("李昪")
            p.identity.surname = JS("李")
            p.identity.given = JS("昪")
            p.historicalTitle = JS("南唐皇帝")
            r.people.persons[p.id.asInt.description].name = JS("李昪")
            rename(r, nid, "南唐", "唐")
            r.regimes["historyChoices"][event]["changes"] = .array([JS("徐知诰复姓改名李昪，沿用同一人。")])
            return
        }
        guard let seat = transfers[event], let nid = id(r, seat.state),
              let old = HistoricalTransitions.leader(r, nid) else { return }
        let cause = (event == shi || event == jing) ? "age" : (event == zhou ? "battle" : nil)
        guard move(r, seat, death: cause) else { return }
        switch event {
        case founding:
            old.historicalTitle = JS("让皇")
            r.regimes.historicalHeadOfGov[nid] = .null
            rename(r, nid, "齐", "齐")
        case han:
            old.historicalTitle = JS("后晋故主")
            rename(r, nid, "后汉", "汉")
        case zhou:
            rename(r, nid, "后周", "周")
        default: break
        }
    }

    // Only the historical calendar takes these two steps between documented decisions.
    static func advance(_ r: JS, year: Int, month: Int, day: Int) {
        guard current(r), day == 1, month == 2 else { return }
        if year == 948, accepted(r, han) {
            _ = move(r, (jin, "刘知远", "刘承祐"), death: "age")
        }
        if year == 954, accepted(r, zhou) {
            _ = move(r, (jin, "郭威", "柴荣"), death: "age")
        }
    }
}
