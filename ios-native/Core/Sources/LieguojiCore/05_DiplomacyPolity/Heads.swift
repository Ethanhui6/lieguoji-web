import Foundation

/// 元首与掌权者 (本作规则): a form of government names two seats, not one. The head of state reigns
/// (皇帝、国王、天皇、总统、主席); where the form has one, a head of government runs the state
/// (首相、总理、丞相、征夷大将军、摄政王). In a constitutional monarchy, a parliamentary republic, a
/// shogunate or a regency it is the second who holds power, and the first reigns on while cabinets
/// come and go. The head of government is the engine's own Chancellor office under the form's title.
extension Regimes {
    public struct Seats: Equatable {
        /// The head of state's title where the form sets one; nil keeps the engine's title.
        public let head: String?
        /// The head of government's title; nil where the head of state governs alone.
        public let premier: String?
        /// The head of government, not the head of state, holds power.
        public let premierRules: Bool
        /// The head of government is chosen at the general election and falls with his cabinet.
        public let elected: Bool
    }

    /// The chief minister of a crown that governs itself, by culture.
    static func minister(_ culture: String) -> String {
        switch culture {
        case "chinese", "vietnamese": return "丞相"
        case "japanese": return "关白"
        case "korean": return "领议政"
        case "arab", "persian", "turkic", "egyptian": return "维齐尔"
        case "mongol": return "断事官"
        default: return "宰相"
        }
    }

    static func seats(_ r: JS, _ id: String) -> Seats {
        let civ = r.civilization.nations[id], culture = civ.cultureId.optionalString ?? "", polity = civ.polity.optionalString ?? "Kingdom"
        let s = style(r, id)
        func crown(_ base: String) -> String { People.rulerTitle(culture: culture, polity: base, religion: civ.religionId.optionalString ?? "", gender: 0) }
        switch s.id {
        case "constitutional":
            // 君主立宪: the crown reigns, the prime minister governs.
            return Seats(head: sovereign(r, id, culture == "japanese" ? "天皇" : crown("Kingdom")), premier: culture == "chinese" ? "内阁总理" : culture == "german" ? "宰相" : "首相", premierRules: true, elected: true)
        case "dualMonarchy":
            // 二元君主立宪：君主为国家元首，内阁总理大臣/帝国宰相组阁施政（如大日本帝国昭和体制、德意志帝国）
            let pm = (culture == "japanese" || culture == "chinese") ? "内阁总理大臣" : (culture == "german" ? "帝国宰相" : "首相")
            return Seats(head: sovereign(r, id, culture == "japanese" ? "天皇" : crown("Empire")), premier: pm, premierRules: true, elected: true)
        case "semiPresidential":
            // 半总统共和：民选总统掌外交国防，总理主内政
            return Seats(head: "总统", premier: "总理", premierRules: false, elected: true)
        case "technocracy":
            return Seats(head: "首席执政", premier: "国务总监", premierRules: false, elected: false)
        case "directorate":
            return Seats(head: "第一执政", premier: "执政秘书长", premierRules: false, elected: true)
        case "union":
            return Seats(head: crown("Kingdom"), premier: "首相", premierRules: true, elected: true)
        case "parliamentary":
            // 议会共和: a president for the state, a premier for the government.
            return Seats(head: "总统", premier: "总理", premierRules: true, elected: true)
        case "shogunate":
            return Seats(head: sovereign(r, id, crown("Empire")), premier: "征夷大将军", premierRules: true, elected: false)
        case "regency":
            return Seats(head: crown("Kingdom"), premier: "摄政王", premierRules: true, elected: false)
        case "communist":
            return Seats(head: "主席", premier: "总理", premierRules: false, elected: false)
        case "socialist":
            return Seats(head: "总书记", premier: "部长会议主席", premierRules: false, elected: false)
        case "sultanate", "caliphate":
            return Seats(head: nil, premier: "大维齐尔", premierRules: false, elected: false)
        case "papacy":
            return Seats(head: nil, premier: "国务枢机", premierRules: false, elected: false)
        case "empire", "despotism", "dynasty":
            return Seats(head: sovereign(r, id, s.title ?? crown(polity)), premier: minister(culture), premierRules: false, elected: false)
        case "absolute", "feudal", "elective", "principality", "tsardom":
            return Seats(head: nil, premier: minister(culture), premierRules: false, elected: false)
        default:
            // 总统共和、联邦、独裁、军政府、部落、神权…: one seat.
            return Seats(head: nil, premier: nil, premierRules: false, elected: false)
        }
    }

    /// 天皇只有一位: among the living Japanese crowns only the eldest state's sovereign is 天皇; a
    /// younger one is a 大王. The exception is 南北朝: two courts at war with each other both claim it.
    static func sovereign(_ r: JS, _ id: String, _ title: String) -> String {
        guard title == "天皇" else { return title }
        func claims(_ other: String) -> Bool {
            let c = r.civilization.nations[other]
            guard !c.isNull, c.cultureId.optionalString == "japanese", Vassals.alive(r, other) else { return false }
            let polity = c.polity.optionalString ?? "", st = style(r, other).id
            return polity == "Empire" || st == "constitutional"
        }
        for n in r.world.nations.asArray {
            let other = n.id.asString
            if other == id { return title }          // nobody senior: this is the one
            if claims(other) && !atWar(r, id, other) { return "大王" }
        }
        return title
    }
    static func atWar(_ r: JS, _ a: String, _ b: String) -> Bool {
        let relations = r.world.statecraft.relations
        guard !relations.isNull else { return false }
        return relations.asArray.contains { x in
            x.status.optionalString == "war" && ((x.a.optionalString == a && x.b.optionalString == b) || (x.a.optionalString == b && x.b.optionalString == a))
        }
    }

    /// The forms in which the head of government, not the head of state, holds power.
    static let premierStyles: Set<String> = ["constitutional", "dualMonarchy", "union", "parliamentary", "shogunate", "regency"]
    /// 实际掌权者 (本作规则): the living head of government where the form gives him power; nil where the
    /// head of state governs (and in a plain run, which keeps the original's single ruler). The state's
    /// leverage, its temper, its diplomacy, its taxes, its fortune and its command in battle read his
    /// abilities and traits; the head of state keeps only what legitimacy gives (stability).
    static func governor(_ r: JS, _ id: String) -> JS? {
        guard UnitKinds.enabled, !r.regimes.isNull, let st = r.regimes.nations[id].style.optionalString, premierStyles.contains(st),
              style(r, id).id == st, let p = premier(r, id), p.isAlive.asBool, !p.base.isNull else { return nil }
        return p
    }
    /// The head of government: the Chancellor's holder.
    static func premier(_ r: JS, _ id: String) -> JS? { Offices.holder(r, id, "Chancellor", Offices.stateId(r, id)) }

    /// 政体切换或提前大选后，立即为需要内阁首脑／摄政／幕府将军的国家补位（优先非宗室能臣）。
    static func ensurePremier(_ r: JS, _ id: String) {
        let seat = seats(r, id)
        guard seat.premier != nil else { return }
        if let cur = premier(r, id), cur.isAlive.asBool { return }
        let sid = Offices.stateId(r, id), head = ruler(r, id)
        let all = People.electionFamilies(r, id).filter { $0.k.stateId.asInt == sid }
        let commons = all.filter { $0.k.id.asInt != (head?.familyId.asInt ?? -1) }
        if let next = People.republicLeader(r, families: commons.isEmpty ? all : commons, excluding: head?.id.asInt ?? 0) {
            Offices.appoint(Offices.context(r, id), "Chancellor", 0, sid, next.id.asInt)
            book(r, id).premierSeen = next.id.clone()
        }
    }

    static func personName(_ p: JS) -> String {
        if let name = p.identity.name.optionalString, !name.isEmpty { return name }
        let culture = p.cultureName.optionalString ?? "", first = p.firstName.optionalString ?? "", last = p.lastName.optionalString ?? ""
        return NamingCatalog.formatPerson(culture: culture, given: first, house: last, gender: p.gender.asInt)
    }

    /// 更替必书: every change of the head of government is written in the chronicle with its reason, also
    /// the ones the court makes on its own (the yearly review dismissing a minister, a death in office,
    /// the player's appointment). The seat's holder is compared month by month with the one last recorded.
    static func watchPremier(_ r: JS, _ n: JS, _ id: String) {
        let seat = seats(r, id), b = book(r, id)
        guard let title = seat.premier else { b.premierSeen = .null; return }
        let now = premier(r, id), seen = b.premierSeen.safeOptionalInt
        guard now?.id.asInt != seen else { return }
        b.premierSeen = now.map { $0.id.clone() } ?? .null
        // The first month under this form only records who sits.
        guard let seen, let before = People.person(r, seen) else { return }
        if !r.regimes.isNull && !r.regimes.historicalHeadOfGov.isNull {
            r.regimes.historicalHeadOfGov[id] = .null
        }
        let state = n.name.asString, old = personName(before)
        let why: String
        if !before.isAlive.asBool { why = "\(title)\(old)卒于任上" }
        else if before.stateId.asInt != Offices.stateId(r, id) { why = "\(title)\(old)已不在本国" }
        else if Offices.book(r, id).manual.isTruthy { why = "奉君命改任，\(old)去职" }
        else { why = seat.elected ? "议会改组内阁，\(old)去职" : "朝廷岁末考核，\(old)政绩不称而罢" }
        if let now {
            _ = People.announce(r, kind: "politics", text: "\(personName(now))继任\(state)\(title)", reason: why + "；" + (seat.premierRules ? "国政自此由新任\(title)主持。" : "新任\(title)辅佐国政。"), nations: [id], province: nil)
        } else {
            _ = People.announce(r, kind: "politics", text: "\(state)\(title)出缺", reason: why + "；朝中暂无合适人选。", nations: [id], province: nil)
        }
    }

    /// 组阁与倒阁, each month, where the head of government is elected: at the general election the
    /// majority names him; when the state does badly a vote of no confidence may bring him down between
    /// elections. The head of state is never touched: the crown (or the president) reigns on.
    static func cabinet(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        let seat = seats(r, id)
        guard seat.elected, let title = seat.premier, !Offices.book(r, id).manual.isTruthy else { return }
        let sid = Offices.stateId(r, id), current = premier(r, id), head = ruler(r, id)
        let election = key % 48 == sid % 48
        let defeat = defeatPenalty(r, id)
        let fall = !election && current != nil && mood(r, id) < -0.35 && chance("\(id)|\(key)|cabinet") < (defeat >= 0.22 ? 0.28 : 0.04)
        guard election || fall || current == nil else { return }
        let all = People.electionFamilies(r, id).filter { $0.k.stateId.asInt == sid }
        // The reigning house does not sit in the cabinet where another house can.
        let commons = all.filter { $0.k.id.asInt != (head?.familyId.asInt ?? -1) }
        let barred = fall ? (current?.id.asInt ?? 0) : (head?.id.asInt ?? 0)
        guard let next = People.republicLeader(r, families: commons.isEmpty ? all : commons, excluding: barred),
              next.id.asInt != (head?.id.asInt ?? -1), next.id.asInt != (current?.id.asInt ?? -1) else { return }
        Offices.appoint(Offices.context(r, id), "Chancellor", 0, sid, next.id.asInt)
        book(r, id).premierSeen = next.id.clone()
        let state = n.name.asString, who = personName(next), reigning = seat.head ?? "元首"
        if fall, let current {
            let reason = defeat >= 0.22
                ? "战败失地引发朝野究责，议会通过不信任案问责内阁，内阁总辞；\(reigning)在位如故。"
                : "国势不振、民怨沸腾，议会通过不信任案，内阁总辞；\(reigning)在位如故。"
            _ = People.announce(r, kind: "politics", text: "\(state)倒阁：\(title)\(personName(current))去职，\(who)组阁",
                                reason: reason, nations: [id], province: nil)
        } else {
            _ = People.announce(r, kind: "politics", text: "\(who)出任\(state)\(title)",
                                reason: (election ? "大选之后，议会多数推举\(title)组阁，掌理国政；" : "\(title)出缺，议会推举新阁；") + "\(reigning)在位如故。", nations: [id], province: nil)
        }
    }
}
