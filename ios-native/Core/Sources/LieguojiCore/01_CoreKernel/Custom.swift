import Foundation

/// 政体更迭 (regime changes): a state in turmoil can fall to revolution — a kingdom or empire becomes
/// a republic or federation, a republic can restore the crown (a restored empire is the Second, the
/// Third…), a theocracy or tribe becomes a kingdom. Each polity also carries its standing bonus, applied
/// every month. Turned on for worlds the app runs (`r.regimes.enabled`); a run without the flag (the
/// engine's parity goldens) is untouched. Deterministic: the monthly roll hashes state and month.
public enum Regimes {
    static let titles = ["Kingdom": "王国", "Empire": "帝国", "Federation": "联邦", "Republic": "共和国", "Tribal": "部族", "Theocracy": "神权国"]
    static let ordinals = ["", "", "第二", "第三", "第四", "第五", "第六"]
    /// Monthly standing bonus of each polity (gold share of income, destiny points).
    public static let traits: [String: String] = [
        "Empire": "帝国：皇权集中，国运每月 +0.3",
        "Kingdom": "王国：王权稳固，国运每月 +0.15、国库每月 +1%",
        "Republic": "共和国：商贸兴盛，国库每月 +3%",
        "Federation": "联邦：诸邦共治，国库每月 +2%、更不易爆发革命",
        "Theocracy": "神权国：信仰凝聚，国运每月 +0.25",
        "Tribal": "部落联盟：骁勇善战，革命后转为王国",
    ]

    /// 国家性格 (app rules): each state's standing character, drawn from the world's seed and its id (the
    /// player may set it): how readily it goes to war, and what it is good at.
    public struct Persona: Sendable { public let key: String, name: String, text: String, temper: Double, income: Double, attack: Double, defense: Double, destiny: Double }
    public static let personas: [Persona] = [
        Persona(key: "expansionist", name: "开疆拓土", text: "好大喜功，惯于扩张：开战意愿 ×1.25", temper: 1.25, income: 0, attack: 0, defense: 0, destiny: 0),
        Persona(key: "martial", name: "尚武", text: "以武立国：开战意愿 ×1.1，所部攻击 +6%", temper: 1.1, income: 0, attack: 6, defense: 0, destiny: 0),
        Persona(key: "steadfast", name: "守成持重", text: "慎于兵事，善守本土：开战意愿 ×0.8，所部受伤 −8%", temper: 0.8, income: 0, attack: 0, defense: 8, destiny: 0),
        Persona(key: "mercantile", name: "重商务实", text: "通商致富：岁入 +6%，开战意愿 ×0.9", temper: 0.9, income: 6, attack: 0, defense: 0, destiny: 0),
        Persona(key: "pious", name: "崇信教化", text: "敬天礼神：国运每年 +1.2", temper: 1.0, income: 0, attack: 0, defense: 0, destiny: 0.1),
        Persona(key: "balanced", name: "中庸", text: "不偏不倚，随君主与时势而变", temper: 1.0, income: 0, attack: 0, defense: 0, destiny: 0),
    ]
    public static func persona(_ r: JS, _ id: String) -> Persona? {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy else { return nil }
        if let set = r.regimes.persona[id].optionalString, let p = personas.first(where: { $0.key == set }) { return p }
        var h: UInt32 = 0x811c9dc5
        for u in "\(r.world.custom.seed.optionalString ?? "")|\(id)|persona".utf8 { h = (h ^ UInt32(u)) &* 0x1000193 }
        return personas[Int(h % UInt32(personas.count))]
    }

    /// A state's temper for the AI: its ruler's traits and its polity (warlike > 1 > peaceful).
    public static func temper(_ r: JS, _ id: String) -> Double {
        var t = 1.0
        if let p = Regimes.governor(r, id) ?? r.people.nations[id].leaderId.optionalNumber.flatMap({ People.person(r, Int($0)) }), !p.traits.isNull {
            let w: [String: Double] = ["Hawkish": 1.35, "Ambitious": 1.2, "Wrathful": 1.15, "Cruel": 1.1, "Brave": 1.08, "Unifier": 1.15, "Strategist": 1.05,
                                       "Dovish": 0.72, "Merciful": 0.85, "Patient": 0.88, "WarWeary": 0.75, "Craven": 0.8, "Just": 0.92]
            for trait in p.traits.asArray {
                let k = trait.asString
                t *= w[k] ?? MonarchLore.extraByKey[k]?.temper ?? 1
            }
        }
        // 自定义好战程度 overrides the ruler's and the polity's temper.
        if !r.regimes.isNull, let set = r.regimes.temper[id].optionalNumber { return min(1.6, max(0.6, set)) }
        switch r.civilization.nations[id].polity.optionalString ?? "" {
        case "Empire": t *= 1.12
        case "Tribal": t *= 1.1
        case "Republic": t *= 0.9
        case "Federation": t *= 0.85
        default: break
        }
        if let p = persona(r, id) { t *= p.temper }
        if let g = governing(r, id) { t *= g.temper }
        if let c = stateCreed(r, id) { t *= c.temper }
        if !r.regimes.isNull && r.regimes.enabled.isTruthy {
            t *= (1.0 + styleProfile(r, id).temper)
            // 战败割地后的国内震荡在休养生息期内压低对外开战冲动，与民情、倒阁形成完整战略因果。
            let defeat = defeatPenalty(r, id)
            if defeat > 0.01 {
                t *= max(0.65, 1.0 - defeat * 0.65)
            }
        }
        return min(1.6, max(0.6, t))
    }

    // MARK: 政体细分 (styles)
    /// A form of government over one of the engine's six polities: its own name ending, head-of-state
    /// title and party system. The engine's rules follow the base polity.
    public struct Style: Sendable { public let id: String, base: String, label: String, suffix: String, title: String?, parties: Bool, single: String? }
    public static let styles: [Style] = [
        Style(id: "absolute", base: "Kingdom", label: "君主专制", suffix: "王国", title: nil, parties: false, single: nil),
        Style(id: "constitutional", base: "Kingdom", label: "君主立宪", suffix: "王国", title: nil, parties: true, single: nil),
        Style(id: "empire", base: "Empire", label: "帝制", suffix: "帝国", title: nil, parties: false, single: nil),
        Style(id: "junta", base: "Republic", label: "军政府", suffix: "国", title: "最高统帅", parties: false, single: nil),
        Style(id: "democratic", base: "Republic", label: "民主共和", suffix: "共和国", title: "总统", parties: true, single: nil),
        Style(id: "communist", base: "Republic", label: "人民共和（共产主义）", suffix: "人民共和国", title: "主席", parties: true, single: "共产党"),
        Style(id: "oligarchic", base: "Republic", label: "寡头共和", suffix: "共和国", title: "执政官", parties: true, single: nil),
        Style(id: "federal", base: "Federation", label: "联邦共和", suffix: "联邦", title: "联邦主席", parties: true, single: nil),
        Style(id: "theocracy", base: "Theocracy", label: "神权", suffix: "", title: nil, parties: false, single: nil),
        Style(id: "tribal", base: "Tribal", label: "部落联盟", suffix: "部族", title: nil, parties: false, single: nil),
        Style(id: "feudal", base: "Kingdom", label: "封建王国", suffix: "王国", title: nil, parties: false, single: nil),
        Style(id: "elective", base: "Kingdom", label: "选侯君主", suffix: "王国", title: "选王", parties: false, single: nil),
        Style(id: "sultanate", base: "Kingdom", label: "苏丹国", suffix: "苏丹国", title: "苏丹", parties: false, single: nil),
        Style(id: "principality", base: "Kingdom", label: "公国", suffix: "公国", title: "大公", parties: false, single: nil),
        Style(id: "regency", base: "Kingdom", label: "摄政", suffix: "王国", title: "摄政王", parties: false, single: nil),
        Style(id: "tsardom", base: "Empire", label: "沙皇专制", suffix: "沙皇国", title: "沙皇", parties: false, single: nil),
        Style(id: "shogunate", base: "Empire", label: "幕府", suffix: "幕府", title: "征夷大将军", parties: false, single: nil),
        Style(id: "despotism", base: "Empire", label: "专制帝国", suffix: "帝国", title: nil, parties: false, single: nil),
        Style(id: "citystate", base: "Republic", label: "城邦共和", suffix: "城邦", title: "执政官", parties: true, single: nil),
        Style(id: "merchant", base: "Republic", label: "商业共和", suffix: "共和国", title: "总督", parties: true, single: nil),
        Style(id: "parliamentary", base: "Republic", label: "议会共和", suffix: "共和国", title: "总理", parties: true, single: nil),
        Style(id: "presidential", base: "Republic", label: "总统共和", suffix: "共和国", title: "总统", parties: true, single: nil),
        Style(id: "socialist", base: "Republic", label: "社会主义", suffix: "社会主义共和国", title: "总书记", parties: true, single: "劳动党"),
        Style(id: "fascist", base: "Republic", label: "法西斯", suffix: "国", title: "领袖", parties: true, single: "国家法西斯党"),
        Style(id: "nazi", base: "Republic", label: "国家社会主义", suffix: "国", title: "元首", parties: true, single: "纳粹党"),
        Style(id: "dictatorship", base: "Republic", label: "独裁", suffix: "国", title: "元首", parties: false, single: nil),
        Style(id: "council", base: "Republic", label: "革命委员会", suffix: "共和国", title: "委员长", parties: true, single: "革命党"),
        Style(id: "confederation", base: "Federation", label: "邦联", suffix: "邦联", title: "邦联主席", parties: true, single: nil),
        Style(id: "union", base: "Federation", label: "联合王国", suffix: "联合王国", title: "君主", parties: true, single: nil),
        Style(id: "caliphate", base: "Theocracy", label: "哈里发国", suffix: "哈里发国", title: "哈里发", parties: false, single: nil),
        Style(id: "papacy", base: "Theocracy", label: "教宗国", suffix: "教宗国", title: "教宗", parties: false, single: nil),
        Style(id: "lamaism", base: "Theocracy", label: "政教合一", suffix: "国", title: "法王", parties: false, single: nil),
        Style(id: "order", base: "Theocracy", label: "骑士团国", suffix: "骑士团国", title: "大团长", parties: false, single: nil),
        Style(id: "khanate", base: "Tribal", label: "汗国", suffix: "汗国", title: "可汗", parties: false, single: nil),
        Style(id: "chiefdom", base: "Tribal", label: "酋邦", suffix: "酋邦", title: "大酋长", parties: false, single: nil),
        Style(id: "dynasty", base: "Empire", label: "新朝", suffix: "", title: "皇帝", parties: false, single: nil),
        Style(id: "warlord", base: "Empire", label: "军阀割据", suffix: "军政府", title: "大帅", parties: false, single: nil),
        Style(id: "peasant", base: "Tribal", label: "义军", suffix: "义军", title: "大元帅", parties: false, single: nil),
        Style(id: "holy", base: "Theocracy", label: "宗教政权", suffix: "教廷", title: "教主", parties: false, single: nil),
        Style(id: "dualMonarchy", base: "Empire", label: "二元君主立宪", suffix: "帝国", title: nil, parties: true, single: nil),
        Style(id: "semiPresidential", base: "Republic", label: "半总统共和", suffix: "共和国", title: "总统", parties: true, single: nil),
        Style(id: "technocracy", base: "Republic", label: "专家官僚制", suffix: "执政府", title: "首席执政", parties: false, single: nil),
        Style(id: "directorate", base: "Republic", label: "督政府", suffix: "督政府", title: "第一执政", parties: true, single: nil),
        // v4.2.4 扩充 14 种真实历史政体（总数 57 种）
        Style(id: "senatorial", base: "Republic", label: "元老院共和", suffix: "共和国", title: "首席执政官", parties: true, single: nil),
        Style(id: "consular", base: "Republic", label: "执政官共和", suffix: "执政府", title: "第一执政官", parties: true, single: nil),
        Style(id: "dogate", base: "Republic", label: "总督商业共和", suffix: "最尊贵共和国", title: "大总督", parties: true, single: nil),
        Style(id: "hanseatic", base: "Federation", label: "自由商盟邦", suffix: "商盟自由邦", title: "盟会长老", parties: true, single: nil),
        Style(id: "freeCity", base: "Republic", label: "帝国自由市", suffix: "自由市", title: "首席市长", parties: true, single: nil),
        Style(id: "protectorate", base: "Republic", label: "护国公制", suffix: "护国公领", title: "护国公", parties: false, single: nil),
        Style(id: "archduchy", base: "Kingdom", label: "大公领", suffix: "大公国", title: "大公", parties: false, single: nil),
        Style(id: "margraviate", base: "Kingdom", label: "边区侯国", suffix: "边区侯国", title: "边区侯", parties: false, single: nil),
        Style(id: "jiedushi", base: "Empire", label: "藩镇节度使", suffix: "节度镇", title: "节度使", parties: false, single: nil),
        Style(id: "duhufu", base: "Empire", label: "都护府", suffix: "都护府", title: "大都护", parties: false, single: nil),
        Style(id: "emirate", base: "Kingdom", label: "埃米尔国", suffix: "埃米尔国", title: "埃米尔", parties: false, single: nil),
        Style(id: "mamluk", base: "Kingdom", label: "马穆鲁克军政", suffix: "苏丹国", title: "军团苏丹", parties: false, single: nil),
        Style(id: "pharaonic", base: "Empire", label: "法老双冠王朝", suffix: "法老王朝", title: "法老", parties: false, single: nil),
        Style(id: "tusi", base: "Tribal", label: "土司宣慰司", suffix: "宣慰司", title: "宣慰使", parties: false, single: nil),
    ]
    static let defaultStyle = ["Kingdom": "absolute", "Empire": "empire", "Republic": "democratic", "Federation": "federal", "Theocracy": "theocracy", "Tribal": "tribal"]
    public static func style(_ r: JS, _ id: String) -> Style {
        let polity = r.civilization.nations[id].polity.optionalString ?? "Kingdom"
        let chosen = r.regimes.isNull ? nil : r.regimes.nations[id].style.optionalString
        if let chosen, let s = styles.first(where: { $0.id == chosen && $0.base == polity }) { return s }
        return styles.first { $0.id == defaultStyle[polity] } ?? styles[0]
    }
    /// 当前统治家族的清洗后姓氏（用于 `{姓}` 模板与国家页回显）。
    public static func rulingSurname(_ r: JS, _ id: String) -> String {
        let fid = People.rulingFamilyId(r, id)
        if fid > 0, let s = r.kin.families[String(fid)].surname.optionalString, !s.isEmpty {
            return NamingCatalog.cleanSurname(s)
        }
        return ""
    }
    /// The state's name for its base name and style (supports `{名}` `{号}` `{序}` `{姓}` and avoids duplicate suffixes).
    static func title(_ r: JS, _ id: String, base: String, style s: Style) -> String {
        let ordinal = restorationOrdinal(r, id)
        let religion = r.civilization.nations[id].religionId.optionalString ?? ""
        let culture = r.civilization.nations[id].cultureId.optionalString ?? ""
        let template = r.regimes.isNull ? nil : r.regimes.nations[id].nameTemplate.optionalString
        return NamingCatalog.formatStateTitle(
            base: base, style: s, religion: religion, culture: culture,
            ordinal: ordinal, rulingSurname: rulingSurname(r, id), template: template
        )
    }
    /// The original's restoration ordinal (StateNameFormatUtility, "第{0}", RestorationOrdinal): a state
    /// restored once is 第二, twice 第三… App-rule worlds only; the founding states have none.
    public static func restorationOrdinal(_ r: JS, _ id: String) -> String {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy, !r.sovereignty.isNull else { return "" }
        let n = Int(r.sovereignty.restorations[id].optionalNumber ?? 0)
        return n >= 1 ? "第" + chineseNumeral(n + 1) : ""
    }
    public static func chineseNumeral(_ n: Int) -> String {
        let d = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        if n < 10 { return d[max(0, n)] }
        let tens = n / 10 % 10, ones = n % 10
        return (tens == 1 ? "" : d[tens]) + "十" + (ones == 0 ? "" : d[ones])
    }
    /// After a restoration the state takes its ordinal at once (第二秦帝国).
    static func retitleRestored(_ r: JS, _ id: String) {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy, let n = r.world.nations.asArray.first(where: { $0.id.asString == id }) else { return }
        let base = r.civilization.nations[id].name.value.optionalString ?? MapLayers.stateLabel(n.name.asString, full: false)
        n.name = JS(title(r, id, base: base, style: style(r, id)))
    }

    // MARK: 朝廷职位 (posts)
    /// Twenty posts beyond the engine's three central offices. Each is held by a person of the state;
    /// the skill it calls for drives a monthly effect: treasury (gold), fortune (destiny) or the armies'
    /// morale. Titles follow the state's tradition.
    public struct Post: Sendable { public let id: String; public let skill: Int; public let effect: String; public let titles: [String] }
    // titles: east, west, republic, church, steppe. skill: 0 charisma, 1 military, 2 diplomatic, 3 administrative.
    public static let posts: [Post] = [
        Post(id: "revenue", skill: 3, effect: "gold", titles: ["户部尚书", "财政大臣", "财政部长", "司库主教", "必阇赤"]),
        Post(id: "war", skill: 1, effect: "morale", titles: ["兵部尚书", "陆军大臣", "国防部长", "护教军统领", "万户长"]),
        Post(id: "rites", skill: 2, effect: "destiny", titles: ["礼部尚书", "外务大臣", "外交部长", "礼仪枢机", "使臣长"]),
        Post(id: "justice", skill: 3, effect: "destiny", titles: ["刑部尚书", "大法官", "司法部长", "宗教裁判长", "札鲁忽赤"]),
        Post(id: "works", skill: 3, effect: "gold", titles: ["工部尚书", "工务大臣", "建设部长", "营造执事", "工匠长"]),
        Post(id: "personnel", skill: 3, effect: "destiny", titles: ["吏部尚书", "宫廷总管", "内政部长", "教区总铎", "怯薛长"]),
        Post(id: "censor", skill: 2, effect: "destiny", titles: ["御史大夫", "监察总长", "监察委员长", "监督主教", "断事官"]),
        Post(id: "tutor", skill: 0, effect: "destiny", titles: ["太傅", "王储导师", "教育部长", "神学院长", "智者"]),
        Post(id: "admiral", skill: 1, effect: "morale", titles: ["水师提督", "海军大臣", "海军部长", "圣舰队长", "船队长"]),
        Post(id: "envoy", skill: 2, effect: "destiny", titles: ["鸿胪寺卿", "首席使节", "驻外大使", "教廷使节", "通使"]),
        Post(id: "treasury", skill: 3, effect: "gold", titles: ["少府监", "国库总管", "央行行长", "教产总管", "仓官"]),
        Post(id: "guard", skill: 1, effect: "morale", titles: ["禁军统领", "近卫军长", "卫戍司令", "圣殿卫队长", "怯薛统领"]),
        Post(id: "spy", skill: 2, effect: "destiny", titles: ["皇城司使", "密探总管", "情报局长", "密使", "探马赤"]),
        Post(id: "history", skill: 0, effect: "destiny", titles: ["太史令", "宫廷史官", "档案馆长", "编年修士", "说唱人"]),
        Post(id: "horse", skill: 1, effect: "morale", titles: ["太仆卿", "马政大臣", "后勤部长", "骑士团军需", "牧马官"]),
        Post(id: "salt", skill: 3, effect: "gold", titles: ["盐铁使", "专卖总监", "工商部长", "什一税官", "商队长"]),
        Post(id: "grain", skill: 3, effect: "gold", titles: ["漕运总督", "粮务大臣", "农业部长", "施赈执事", "屯田官"]),
        Post(id: "academy", skill: 0, effect: "destiny", titles: ["国子祭酒", "学院院长", "科学院长", "大学神父", "博士"]),
        Post(id: "frontier", skill: 1, effect: "morale", titles: ["都护", "边境总督", "边防司令", "边区主教", "镇守千户"]),
        Post(id: "palace", skill: 0, effect: "destiny", titles: ["内侍监", "宫务大臣", "办公厅主任", "教宗内廷长", "斡耳朵总管"]),
    ]
    public static func tradition(_ r: JS, _ id: String) -> Int {
        let s = style(r, id), culture = r.civilization.nations[id].cultureId.optionalString ?? ""
        if s.base == "Republic" || s.base == "Federation" { return 2 }
        if s.base == "Theocracy" { return 3 }
        if s.base == "Tribal" || culture == "mongol" || culture == "turkic" { return 4 }
        if ["chinese", "korean", "japanese"].contains(culture) { return 0 }
        return 1
    }
    static func skill(_ p: JS, _ k: Int) -> Double { let s = People.skills(p); return [s.charisma, s.military, s.diplomatic, s.administrative][k] }
    /// The living adults of a state, for the posts (read when the panel opens, not every day).
    static func adults(_ r: JS, _ id: String) -> [JS] {
        let sid = Offices.stateId(r, id)
        return r.kin.persons.objectValues.filter { $0.isAlive.asBool && $0.stateId.asInt == sid && ($0.age.optionalNumber ?? 0) >= 18 && ($0.age.optionalNumber ?? 0) <= 75 }
    }
    /// Fills empty posts with the ablest free people (once, when the court is looked at or monthly when filled).
    static func fillPosts(_ r: JS, _ id: String) {
        let b = book(r, id)
        if b.posts.isNull { b.posts = JS.object() }
        let empty = posts.filter { p in
            guard let pid = b.posts[p.id].optionalNumber, let person = People.person(r, Int(pid)), person.isAlive.asBool else { return true }
            return false
        }
        guard !empty.isEmpty, !r.offices47.nations[id].manual.isTruthy else { return }
        var taken = Set(b.posts.objectValues.compactMap { $0.safeOptionalInt })
        let pool = adults(r, id)
        for p in empty {
            guard let best = pool.filter({ !taken.contains($0.id.asInt) }).max(by: { skill($0, p.skill) < skill($1, p.skill) }) else { break }
            b.posts[p.id] = JS(best.id.asInt); taken.insert(best.id.asInt)
        }
    }
    /// Monthly effects of the filled posts.
    static func postEffects(_ r: JS, _ id: String, addGold: (Double) -> Void, addDestiny: (Double) -> Void) {
        let b = book(r, id)
        guard !b.posts.isNull else { return }
        var morale = 0.0
        for p in posts {
            guard let pid = b.posts[p.id].optionalNumber, let person = People.person(r, Int(pid)), person.isAlive.asBool else { continue }
            let e = (skill(person, p.skill) - 50) / 50
            switch p.effect {
            case "gold": addGold(0.004 * e)
            case "destiny": addDestiny(0.02 * e)
            default: morale += 0.15 * e
            }
        }
        if morale != 0 {
            for a in r.world.armies.asArray where a.nationId.optionalString == id && a.troops.asNumber > 0 {
                a.morale = JS(min(100, max(0, (a.morale.optionalNumber ?? 0) + morale)))
            }
        }
    }

    // MARK: 党派 (parties)
    static let oligarchs = ["元老派", "商人公会", "贵族院派", "将门派"]
    /// Seats out of 100 for each party of a state with a party system (made once, re-dealt at elections).
    static func parties(_ r: JS, _ id: String, _ s: Style, seed: Int) -> JS {
        var h: UInt32 = 0x811c9dc5
        for u in "\(id)|\(seed)|parties".utf8 { h = (h ^ UInt32(u)) &* 0x1000193 }
        func next() -> UInt32 { h = h &* 1664525 &+ 1013904223; return h >> 8 }
        var names: [String]
        if let single = s.single { names = [single] }
        else if s.id == "oligarchic" { names = oligarchs }
        else {
            var pool = partyPool(r, id); names = []
            let count = min(pool.count, 4 + Int(next() % 3))
            for _ in 0..<count { names.append(pool.remove(at: Int(next() % UInt32(pool.count)))) }
        }
        var weights = names.map { _ in Double(10 + next() % 40) }
        if s.single != nil { weights = [100] }
        let total = weights.reduce(0, +)
        var seats = weights.map { Int(($0 / total * 100).rounded()) }
        seats[0] += 100 - seats.reduce(0, +)
        return .array(zip(names, seats).map { n, v in let o = JS.object(); o.name = JS(n); o.seats = JS(max(0, v)); return o })
    }
    /// Every four years a state with parties re-deals its seats; a new largest party takes power.
    static func election(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        let s = style(r, id)
        guard s.parties, s.single == nil else { return }
        let b = book(r, id)
        if b.parties.isNull { b.parties = parties(r, id, s, seed: key); return }
        // v10.0.0：一党执政/威权战时体制（如大政翼赞会/国民联盟 100 席）严禁举行假多党轮替大选！
        guard b.parties.asArray.count >= 2 else { return }
        guard key % 48 == Offices.stateId(r, id) % 48 else { return }
        let before = b.parties.asArray.max { $0.seats.asInt < $1.seats.asInt }?.name.optionalString
        // 大选: the same parties stand again; each swings a few seats, and the government pays for bad times
        // or gains from good ones.
        let list = b.parties.asArray, tilt = Int(mood(r, id) * 8)
        var votes = list.enumerated().map { i, p in max(1, p.seats.asInt + Int(draw("\(id)|\(key)|vote|\(i)") % 13) - 6 + (p.name.optionalString == before ? tilt : 0)) }
        let total = votes.reduce(0, +)
        votes = votes.map { max(1, Int((Double($0) / Double(total) * 100).rounded())) }
        if let top = votes.indices.max(by: { votes[$0] < votes[$1] }) { votes[top] += 100 - votes.reduce(0, +) }
        for (p, v) in zip(list, votes) { p.seats = JS(v) }
        let after = b.parties.asArray.max { $0.seats.asInt < $1.seats.asInt }?.name.optionalString ?? ""
        let text = after == before ? "\(n.name.asString)大选：\(after)连任执政" : "\(n.name.asString)大选：\(after)上台执政"
        _ = People.announce(r, kind: "event", text: text, reason: "四年一度的议会选举，议席重新分配；最大党组织政府。", nations: [id], province: nil)
        leaderElection(r, id)
    }
    /// 大选 (共和国、联邦): the head of state is chosen at each election by the republic candidate rule;
    /// the incumbent may stand again until he has served eight years.
    static func leaderElection(_ r: JS, _ id: String) {
        // v10.0.0：史实终身领袖或单党威权元首（如斯大林/希特勒/佛朗哥/萨拉查/裕仁等）不受普通议会换届罢免
        if !r.regimes.isNull && !r.regimes.historicalTermPolicy.isNull && r.regimes.historicalTermPolicy[id].isLifetimeRuler.isTruthy { return }
        let polity = r.civilization.nations[id].polity.optionalString ?? ""
        guard polity == "Republic" || polity == "Federation", let lid = r.people.nations[id].leaderId.optionalNumber, let old = People.person(r, Int(lid)), old.isAlive.asBool else { return }
        let reign = r.chronicle.leaders[id].isNull ? nil : r.chronicle.leaders[id].asArray.last
        let served = (r.world.day.asNumber - (reign?.ascendedDay.optionalNumber ?? 0)) / 365
        let stateId = r.people.nations[id].id.asInt
        let families = People.electionFamilies(r, id).filter { $0.k.stateId.asInt == stateId }
        guard let winner = People.republicLeader(r, families: families, excluding: served >= 8 ? old.id.asInt : 0), winner.id.asInt != old.id.asInt else { return }
        if !old.roles.isNull, let i = old.roles.asArray.firstIndex(where: { $0.nativeKind.optionalString == "leader" }) {
            if old.pastRoles.isNull { old.pastRoles = .array() }
            old.pastRoles.push(People.pastRole(old.roles.asArray[i], time: Native.fr(r.life.gameTime.asNumber), reason: "election"))
            old.roles.asArray.remove(at: i)
        }
        People.appointKnownPerson(r, id, winner, cause: "election")
    }

    // MARK: 条约 (treaties)
    /// A live non-aggression treaty between two states (pact, marriage, defense or tribute), if any.
    public static func treaty(_ r: JS, _ a: String, _ b: String) -> JS? {
        guard !r.regimes.isNull, !r.regimes.pacts.isNull else { return nil }
        let now = r.regimes.month.asInt
        return r.regimes.pacts.asArray.first { p in
            let x = p.a.asString, y = p.b.asString
            let kind = p.kind.optionalString ?? "pact"
            let blocksWar = kind == "pact" || kind == "marriage" || kind == "defense" || kind == "tribute"
            return blocksWar && ((x == a && y == b) || (x == b && y == a)) && p.until.asInt > now
        }
    }

    public static func enable(_ r: JS) {
        if r.regimes.isNull { let o = JS.object(); o.nations = JS.object(); o.month = JS(-1); r.regimes = o }
        r.regimes.enabled = JS(true)
        Shipyards.remember(r)
        if r.regimes.replay.isNull { ReplayEngine.capture(r, force: true) }
    }
    static func monthKey(_ r: JS) -> Int { r.life.currentDate.year.asInt * 12 + r.life.currentDate.month.asInt }

    /// v34.0.0 阶段 E2：每日推进多段途经行军队列（按军团 ID 字典序遍历，100% 确定性；无队列时单次判空零开销）。
    private static func tickArmyWaypoints(_ r: JS) {
        guard !r.regimes.armyWaypoints.isNull else { return }
        var keys = [String]()
        r.regimes.armyWaypoints.forEachEntry { k, _ in keys.append(k) }
        guard !keys.isEmpty else { return }
        keys.sort()

        let provCount = r.world.provinces.length
        var liveIds = Set<String>()
        liveIds.reserveCapacity(r.world.armies.length)
        for a in r.world.armies.asArray {
            if a.troops.asNumber > 0 && a.status.asString != "destroyed" {
                liveIds.insert(a.id.asString)
            }
        }
        let manualSet = Set(r.voyages.manualArmies.asArray.map(\.asString))
        var touchedAutonomy = false

        for aid in keys {
            let row = r.armyAutonomy.armies[aid]
            let isManual = manualSet.contains(aid) || row.decision.optionalString == "manual"
            guard liveIds.contains(aid), isManual else {
                r.regimes.armyWaypoints.delete(aid)
                if !r.regimes.armyWaypointDefend.isNull { r.regimes.armyWaypointDefend.delete(aid) }
                continue
            }
            let trStatus = r.armyPositions.records[aid].status.optionalString ?? "arrived"
            guard trStatus == "arrived" else { continue }

            var queue = r.regimes.armyWaypoints[aid].asArray.map(\.asInt)
            let defend = !r.regimes.armyWaypointDefend.isNull && r.regimes.armyWaypointDefend[aid].isTruthy
            while !queue.isEmpty {
                let nextProv = queue.removeFirst()
                guard nextProv >= 0 && nextProv < provCount else { continue }
                let action = ArmyOrders.Action.move(province: nextProv, retreat: defend)
                if case .success = ArmyOrders.resolve(r, aid, action) {
                    ArmyOrders.issue(r, aid, action, player: true)
                    if !row.isNull {
                        row.decision = JS("manual"); row.targetId = .null; row.garrisonId = .null; row.campaignId = .null
                        row.issuedTick = r.clock.tick.clone(); row.nextTick = r.clock.tick.clone()
                        row.reason = JS(queue.isEmpty ? "多段行军：已迈入末段目标。" : "多段行军：已续接下一途经点（余 \(queue.count) 站）。")
                    }
                    touchedAutonomy = true
                    break
                }
            }
            if queue.isEmpty {
                r.regimes.armyWaypoints.delete(aid)
                if !r.regimes.armyWaypointDefend.isNull { r.regimes.armyWaypointDefend.delete(aid) }
            } else {
                r.regimes.armyWaypoints[aid] = .array(queue.map { JS($0) })
            }
        }
        if touchedAutonomy {
            Vassals.bump(r.armyAutonomy)
        }
    }

    /// After each day: on a new month, every state's polity bonus and its revolution roll.
    public static func day(_ r: JS) {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        ReplayEngine.capture(r)
        // v8.0.0 真实历史事件链按日触发（德奥合并、九一八事变、闪击波兰、瓜分波兰、黄色方案、珍珠港等）
        HistoricalEvents.tickDay(r)
        // v34.0.0 阶段 E2：多段途经行军队列按日自动续接（无排队时单次判空零开销）
        tickArmyWaypoints(r)
        let key = monthKey(r)
        if r.regimes.month.asInt == key { return }
        r.regimes.month = JS(key)
        if DeclarationEngine.temper != nil { DeclarationEngine.nationIds = r.world.nations.asArray.map(\.id.asString) }
        // Treaties end in their month.
        if !r.regimes.pacts.isNull { r.regimes.pacts = .array(r.regimes.pacts.asArray.filter { $0.until.asInt > key }) }
        // 性能优化：每月一次预索引全图州郡、存粮、军团、战态与世家，消除逐国循环内的数十次全图遍历。
        beginMonthIndex(r, key: key)
        defer { endMonthIndex() }
        SovereignAI.beginMonth(r, key: key)
        defer { SovereignAI.endMonth() }
        for n in r.world.nations.asArray {
            let id = n.id.asString
            guard monthLandCount(r, id) > 0, !isBlank(r, id) else { continue }
            month(r, n, id, key)
        }
        disasterMonth(r, key)
        uprisingsMonth(r, key)
        editsMonth(r, key)
        FamilyPolitics.month(r, key)
        DiplomacyDeep.month(r, key)
        ArmyAutonomy.noAllySupport = r.regimes.world.noAssist.isTruthy
        Shipyards.month(r)
        WorldDepth.month(r, key: key)
        NuclearWarfare.month(r, key: key)
        Demographics.month(r, key: key)
        HistoricalDepthV176.month(r, key: key)
    }

    /// 国家加成 (自定义), in percent: income, attack, defense, growth (a year), speed. nil when unset.
    public static let bonusKeys = ["income", "attack", "defense", "growth", "speed"]
    public static func bonus(_ r: JS, _ id: String, _ key: String) -> Double? {
        guard !r.regimes.isNull, !r.regimes.bonus.isNull else { return nil }
        return r.regimes.bonus[id][key].optionalNumber
    }
    /// Damage multiplier for `attacker`'s army hitting `victim`'s (attack and defence bonuses, and the
    /// world's combat intensity).
    static func combatBonus(_ r: JS, attacker: String, victim: String, terrain: String? = nil) -> Double {
        let customAtk: Double = bonus(r, attacker, "attack") ?? 0
        let customDef: Double = bonus(r, victim, "defense") ?? 0
        var a: Double = 0
        a += persona(r, attacker)?.attack ?? 0
        a += governing(r, attacker)?.attack ?? 0
        a += stateCreed(r, attacker)?.attack ?? 0
        if holdsHolySite(r, attacker) { a += 12 }
        var d: Double = 0
        d += persona(r, victim)?.defense ?? 0
        d += governing(r, victim)?.defense ?? 0
        d += stateCreed(r, victim)?.defense ?? 0
        if holdsHolySite(r, victim) { d += 12 }
        a += leverage(r, attacker).attack
        d += leverage(r, victim).defense
        let appMode = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        if appMode {
            // 动员法案、战争支持度、军事学说（闪电战/大纵深/持久游击）与在阵史实名将综合实效
            let mobA = NuclearWarfare.mobilization(r, nationId: attacker)
            let mobD = NuclearWarfare.mobilization(r, nationId: victim)
            a += mobA.attackBonusPct + (NuclearWarfare.warSupport(r, nationId: attacker) - 50.0) * 0.14
            d += mobD.defenseBonusPct + (NuclearWarfare.warSupport(r, nationId: victim) - 50.0) * 0.10
            let docMod = MilitaryDoctrines.combatModifiers(r, attacker: attacker, victim: victim)
            a += docMod.attackPct
            d += docMod.defensePct
            let gsA = HistoricalDepthV176.grandStrategy(r, nationId: attacker)
            let gsD = HistoricalDepthV176.grandStrategy(r, nationId: victim)
            a += gsA.attackPct
            d += gsD.defensePct
        }
        let ratio: Double
        if appMode {
            // App 模式：玩家自定义攻防加成以真实独立乘法生效，绝不被大兵团数量压制淹没，让小国调优属性真正能以少胜多。
            let baseRatio = max(0.22, (1 + a / 100) / max(0.22, 1 + d / 100))
            let customRatio = max(0.25, (1 + customAtk / 100) / max(0.25, 1 + customDef / 100))
            ratio = baseRatio * customRatio
        } else {
            ratio = max(0.2, (1 + (a + customAtk) / 100) / max(0.2, 1 + (d + customDef) / 100))
        }
        var scaled: Double = ratio * rule(r, "damage") * Tuning.current.lethality
        // 兵力悬殊：在 App 模式下叠加科技代差、工业产能质量、制空权与海军舰炮岸轰（+18%），彻底杜绝无工业纯面积碾压。
        let rawOdds: Double = odds(r, attacker, victim)
        if appMode {
            let era = HistoricalEra.current(r)
            let milA = WorldDepth.techLevel(r, nation: attacker, branch: .military)
            let milB = WorldDepth.techLevel(r, nation: victim, branch: .military)
            let techMult = Volley.techGapMultiplier(attackerTech: milA, defenderTech: milB, era: era)
            let indMult = NuclearWarfare.industrialCombatRatio(r, attacker: attacker, victim: victim)
            let airMult = NuclearWarfare.airSuperiorityBonus(r, attacker: attacker, victim: victim, terrain: terrain)
            let shoreMult = Naval.hasShoreBombardment(r, attacker: attacker, against: victim) ? (era.isModernAirEra ? 1.28 : 1.18) : 1.0
            let strategicMult = techMult * indMult * airMult * shoreMult
            scaled *= strategicMult
            let qualityScale = max(0.22, min(5.5, (1 + customAtk / 100) / max(0.22, 1 + customDef / 100) * strategicMult))
            let effOdds = rawOdds * qualityScale
            // v15.0.0：强国压倒性优势（有效兵力 ≥ 2.6×、科技领先 ≥ 1 阶或综合压制 ≥ 1.30×）直接击穿小国坚韧，符合历史真实推进速度！
            let bypassGrit = effOdds >= 2.6 || (milA - milB) >= 1 || strategicMult >= 1.30
            return scaled * overwhelm(effOdds) / (bypassGrit ? 1 : grit(r, victim))
        }
        return scaled * overwhelm(rawOdds) / (rawOdds >= 4 ? 1 : grit(r, victim))
    }
    /// 小国坚韧 (app worlds): a small state fights on its last land with its back to the wall; its armies
    /// take less damage the fewer provinces it holds (none at eight or more), so a great power cannot
    /// swallow a small neighbour in one season.
    static func grit(_ r: JS, _ id: String) -> Double {
        let day = r.world.day.optionalNumber ?? 0
        if gritCache?.world.ref !== r || gritCache?.day != day {
            var counts = [String: Int]()
            for p in (r.world.provinces.isNull ? [] : r.world.provinces.asArray) { if let c = p.controller.optionalString { counts[c, default: 0] += 1 } }
            gritCache = (WeakBox(r), day, counts)
        }
        let n = gritCache?.counts[id] ?? 0
        guard n > 0, n < 8 else { return 1 }
        let baseGrit = (UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy) ? max(Tuning.current.smallStateGrit, 0.22) : Tuning.current.smallStateGrit
        return 1 + baseGrit * Double(8 - n) / 7
    }
    static var gritCache: (world: WeakBox<JS>, day: Double, counts: [String: Int])?

    /// 天下规则 (自定义): world-wide rates in percent of normal — war frequency, combat intensity, march
    /// speed, levy size, shipbuilding speed, navy scale and sea transport capacity. 100 (or unset) is normal.
    public static let ruleKeys = ["war", "damage", "march", "levy", "ships", "navyScale", "seaTransport", "rebel", "event", "autoConsolidate", "aiDifficulty", "aiAggression"]
    public static let ruleRanges: [String: ClosedRange<Double>] = ["war": 0...300, "damage": 25...400, "march": 25...300, "levy": 25...400, "ships": 25...400, "navyScale": 25...400, "seaTransport": 50...400, "rebel": 0...400, "event": 0...400, "autoConsolidate": 0...100, "aiDifficulty": 50...200, "aiAggression": 50...200]
    public static func rule(_ r: JS, _ key: String) -> Double {
        guard !r.regimes.isNull, let v = r.regimes.world[key].optionalNumber else { return 1 }
        if key == "war" || key == "rebel" || key == "event" || key == "autoConsolidate" { return max(0, v / 100) }
        return max(0.05, v / 100)
    }

    static func book(_ r: JS, _ id: String) -> JS {
        if r.regimes.nations[id].isNull {
            let b = JS.object(); b.history = .array([JS(r.civilization.nations[id].polity.optionalString ?? "Kingdom")]); b.empires = JS(r.civilization.nations[id].polity.optionalString == "Empire" ? 1 : 0); b.calm = JS(0)
            r.regimes.nations[id] = b
        }
        return r.regimes.nations[id]
    }

    static func month(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        let polity = r.civilization.nations[id].polity.optionalString ?? "Kingdom"
        let fin = r.finance.nations[id], gain = max(0, fin.goldPerMonth.optionalNumber ?? 0)
        let destiny = r.destiny.nations[id]
        func addGold(_ share: Double) { if !fin.isNull { fin.gold = JS((fin.gold.optionalNumber ?? 0) + gain * share) } }
        func addDestiny(_ v: Double) { if !destiny.isNull { destiny.destiny = JS(max(0, min(100, (destiny.destiny.optionalNumber ?? 0) + v))) } }
        switch polity {
        case "Empire": addDestiny(0.3)
        case "Kingdom": addDestiny(0.15); addGold(0.01)
        case "Republic": addGold(0.03)
        case "Federation": addGold(0.02)
        case "Theocracy": addDestiny(0.25)
        default: break
        }
        // 国家加成 (自定义): extra income and population growth each month.
        if let income = bonus(r, id, "income"), income != 0 { addGold(income / 100) }
        if let p = persona(r, id) { if p.income != 0 { addGold(p.income / 100) }; if p.destiny != 0 { addDestiny(p.destiny) } }
        if let g = governing(r, id) { if g.income != 0 { addGold(g.income / 100) }; if g.destiny != 0 { addDestiny(g.destiny) } }
        if let growth = bonus(r, id, "growth"), growth != 0 {
            for p in monthLand(r, id) {
                if let s = monthStock(r, p.id.asString) {
                    s.population = JS(max(100, ((s.population.optionalNumber ?? 0) * (1 + growth / 1200)).rounded()))
                }
            }
        }
        // 特产与贸易: the kinds of goods held and bought from partners at peace add to the income.
        let trade = Trade.share(r, id).rate
        if trade > 0 { addGold(trade) }
        // 海上封锁 (app rules): ports an enemy fleet holds take their share of the sea trade and customs
        // with them, up to three tenths of the monthly income when every port is held.
        let blocked = Naval.blockade(r, id)
        if blocked.ports > 0 { addGold(-0.3 * Double(blocked.held) / Double(blocked.ports)) }
        // 税制 and the treasury record (财政).
        Finance.month(r, id, addGold: addGold, addDestiny: addDestiny)
        // 昏君失政与明君励治的月度深度演化（App 模式）：昏君引发贪腐飙升、兵心涣散与国库挥霍，明君则清肃吏治、振奋三军。
        if UnitKinds.enabled {
            let eval = rulerAssessment(r, id)
            let strain = realmStrain(r, id)
            if strain.level >= 1 {
                Finance.setCorruption(r, id, Finance.corruption(r, id) + (strain.level >= 2 ? 0.55 : 0.25))
            }
            if eval.tier <= -2 {
                Finance.setCorruption(r, id, Finance.corruption(r, id) + 0.65)
                addDestiny(-0.45)
                if rule(r, "event") > 0, chance("\(id)|\(key)|badmonarch") < 0.055 * rule(r, "event") {
                    let which = Int(draw("\(id)|\(key)|badm_w") % 3)
                    let rName = ruler(r, id).map { NativeEngine.displayPersonName($0) } ?? "国主"
                    if which == 0 {
                        addGold(-2.0); addDestiny(-3)
                        _ = People.announce(r, kind: "politics", text: "\(n.name.asString)\(rName)大兴土木、挥霍国帑", reason: "君主昏庸失度，宠信近臣耗费国库两月岁入，腐化加剧、国运 −3。", nations: [id], province: nil)
                    } else if which == 1 {
                        for a in monthArmies(r, id) { a.morale = JS(max(15, a.morale.asNumber - 10)) }
                        _ = People.announce(r, kind: "politics", text: "\(n.name.asString)克扣军饷，将士离心", reason: "朝政腐败、赏罚失据，全军士气 −10，前线战意低迷。", nations: [id], province: nil)
                    } else {
                        Finance.setCorruption(r, id, Finance.corruption(r, id) + 4)
                        addDestiny(-2)
                        _ = People.announce(r, kind: "politics", text: "\(n.name.asString)奸佞弄权，忠良遭贬", reason: "昏主听信谗言、卖官鬻爵，腐化 +4，国运 −2，政变与民变隐患骤增。", nations: [id], province: nil)
                    }
                }
            } else if eval.tier >= 2 {
                Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 0.35))
                addDestiny(0.35)
                for a in monthArmies(r, id) { a.morale = JS(min(100, a.morale.asNumber + 2)) }
            }
        }
        happenings(r, n, id, key, gain: gain, addGold: addGold, addDestiny: addDestiny)
        // 为在位君主与实权掌权者补齐鲜明历史个性特质 + 24 项深度动态历史事件
        if let ldr = Regimes.ruler(r, id) { MonarchLore.ensurePersonalityTraits(r, person: ldr) }
        if let gov = Regimes.governor(r, id) { MonarchLore.ensurePersonalityTraits(r, person: gov) }
        MonarchLore.dynamicEventMonth(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        GrandSystems.month(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        // 党派对抗、家族对抗、国债.
        eventsMonth(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        faithMonth(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        unrestMonth(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        partyMonth(r, n, id, key)
        seizure(r, n, id, key)
        generalsMonth(r, n, id, key)
        leagueMonth(r, n, id, key)
        orderMonth(r, n, id, key)
        maturityMonth(r, n, id, key, addDestiny: addDestiny)
        attributeMonth(r, id, addGold: addGold)
        reformMonth(r, n, id, key, addGold: addGold)
        cultureMonth(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        religionMonth(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        feudMonth(r, n, id, key)
        debtMonth(r, n, id)
        if let g = governing(r, id), g.growth != 0 {
            for p in monthLand(r, id) {
                if let s = monthStock(r, p.id.asString) { s.population = JS((s.population.asNumber * (1 + g.growth / 1200)).rounded()) }
            }
        }
        if !book(r, id).posts.isNull { fillPosts(r, id) }
        postEffects(r, id, addGold: addGold, addDestiny: addDestiny)
        tribute(r, n, id, gain: gain)
        // 国力走势: the state's strength once a month, the last ten years.
        if r.regimes.power.isNull { r.regimes.power = JS.object() }
        var power = r.regimes.power[id].isNull ? [JS]() : r.regimes.power[id].asArray
        power.append(JS((War26.strength(r, id) * 10).rounded() / 10))
        r.regimes.power[id] = .array(Array(power.suffix(120)))
        coup(r, n, id, key)
        election(r, n, id, key)
        Regimes.cabinet(r, n, id, key)
        Regimes.watchPremier(r, n, id)
        reform(r, n, id, key)
        // 现实感政体更迭与政变引擎（由军变、权臣摄政、立宪维新、社会革命与复辟条件真实驱动）
        realisticPoliticsMonth(r, n, id, key)
        // v5.2.0 真实君主与执政更迭（战时亲征阵亡、战败兵变废立、共和定期换届、自然染疾）
        rulerTurnoverMonth(r, n, id, key)
        // v5.8.0 最高执政全系统自主治理管线（按皇帝/总统/首相等真实执政者属性自动运行抉择、基建、科技、方略、政令、奇观、霸业、盛世与远征）
        if UnitKinds.enabled {
            SovereignAI.month(r, nation: n, id: id, key: key, addGold: addGold, addDestiny: addDestiny)
        }
        // 季度权力失衡危机与议会定期换届大选（仅在 App 规则开启时运行，绝不影响网页黄金逐字节重放）
        if UnitKinds.enabled && key % 3 == 0 {
            aiAutonomousGovernanceQuarter(r, n, id, key, addGold: addGold, addDestiny: addDestiny)
        }
        // 冲龄幼主加冠亲政（满 16 岁首次收回辅政大权，国运 +5 并记入大事记）
        if UnitKinds.enabled, rule(r, "event") > 0, let ldr = Regimes.ruler(r, id) {
            let age = ldr.age.optionalNumber ?? 30
            let lid = ldr.id.asInt
            let b = book(r, id)
            if age < 16 {
                b.wasMinorLeader = JS(lid)
            } else if age >= 16 && age < 18 && b.wasMinorLeader.safeOptionalInt == lid && b.cameOfAgeLeader.safeOptionalInt != lid {
                b.cameOfAgeLeader = JS(lid)
                addDestiny(5)
                let rName = NativeEngine.displayPersonName(ldr)
                _ = People.announce(r, kind: "politics", text: "\(n.name.asString)幼主\(rName)加冠亲政",
                                    reason: "冲龄之君年满十六，行加冠大礼收回摄政大权，朝纲一新，国运 +5。",
                                    nations: [id], province: Rebellion.capitalProvince(r, id))
            }
        }
    }

    /// 纳贡 (app rule): a vassal sends a tenth of its monthly income to its overlord; each January the
    /// chronicle records it.
    static func tribute(_ r: JS, _ n: JS, _ id: String, gain: Double) {
        guard gain > 0, let lord = Vassals.overlord(r, id), lord != id else { return }
        let mine = r.finance.nations[id], theirs = r.finance.nations[lord]
        guard !mine.isNull, !theirs.isNull else { return }
        let amount = min(mine.gold.optionalNumber ?? 0, gain * 0.1)
        guard amount > 0 else { return }
        mine.gold = JS((mine.gold.optionalNumber ?? 0) - amount); theirs.gold = JS((theirs.gold.optionalNumber ?? 0) + amount)
        if r.life.currentDate.month.asInt == 1, let lordName = r.world.nations.asArray.first(where: { $0.id.asString == lord })?.name.asString {
            _ = People.announce(r, kind: "event", text: "\(n.name.asString)向\(lordName)纳贡", reason: "附庸每月以岁入一成上缴宗主国。", nations: [id, lord], province: nil)
        }
    }

    /// 权臣篡位 (app rule): a plotting house (relation to the rulers ≤ −50) stronger than the ruling house,
    /// in a badly governed state, may seize the throne without a war: its ablest adult takes the throne
    /// through the engine's own appointment (chronicle, roles, ruling house), the old reign closes.
    static func coup(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        guard !r.nobility.isNull, !r.nobility.families.isNull, Offices.governance(r, id) < 0.4 else { return }
        if !r.foundings.isNull && !r.foundings.enabled.isTruthy { return }
        guard Rebellion.rebelMode(r) != "off", rule(r, "rebel") > 0, rule(r, "event") > 0 else { return }
        let rid = People.rulingFamilyId(r, id)
        let ruling = rid > 0 ? String(rid) : ""
        guard !ruling.isEmpty, r.nobility.families.has(ruling) else { return }
        let rulingInfluence = r.nobility.families[ruling].influence.optionalNumber ?? 0
        var h: UInt32 = 0x811c9dc5
        for u in "\(id)|\(key)|coup".utf8 { h = (h ^ UInt32(u)) &* 0x1000193 }
        guard Double(h) / 4294967296 < 0.004 else { return }
        let rivals = r.nobility.families.objectEntries.filter { key, fam in
            key != ruling && fam.nationId.optionalString == id && (fam.influence.optionalNumber ?? 0) > rulingInfluence * 1.2
                && !r.kin.families[key].isNull && Nobility.relation(r, key, ruling) <= -50
        }
        guard let usurper = rivals.max(by: { ($0.1.influence.optionalNumber ?? 0) < ($1.1.influence.optionalNumber ?? 0) }) else { return }
        let adults = People.livingOwn(r, r.kin.families[usurper.0]).filter { ($0.age.optionalNumber ?? 0) >= 18 }
        func ability(_ p: JS) -> Double { let s = People.skills(p); return s.military + s.administrative + s.charisma + s.diplomatic }
        guard let claimant = adults.max(by: { ability($0) < ability($1) }) else { return }
        let oldName = n.name.asString, house = r.kin.families[usurper.0].surname.optionalString ?? ""
        if let lid = r.people.nations[id].leaderId.optionalNumber, let lp = People.person(r, Int(lid)),
           lp.roles.asArray.contains(where: { $0.nativeKind.optionalString == "leader" && $0.stateId.asInt == lp.stateId.asInt }) {
            Government.closeLeaderRole(r, id, "usurpation")
        }
        _ = People.appointKnownPerson(r, id, claimant, cause: "usurpation")
        Government.refreshLeaderCombat(r)
        r.nobility.families[ruling].influence = JS(max(0, rulingInfluence * 0.6))
        let d = r.destiny.nations[id]
        if !d.isNull { d.destiny = JS(max(0, (d.destiny.optionalNumber ?? 0) - 8)) }
        _ = People.announce(r, kind: "politics", text: "\(oldName)权臣\(house)氏篡位", reason: "宗室失德、朝政废弛，势力凌驾宗室的\(house)氏发动政变，族中贤能者登位；旧宗室势力大衰，国运 −8。", nations: [id], province: nil)
    }

    /// Whether the state's living ruler has a trait matching the catalogue test.
    static func rulerHas(_ r: JS, _ id: String, _ test: (JS) -> Bool) -> Bool {
        let lid = r.people.nations[id].leaderId
        guard !lid.isNull, let p = People.person(r, lid.asInt), !p.traits.isNull else { return false }
        return p.traits.asArray.contains { Nobility.trait($0.asString).map(test) ?? false }
    }

    /// 改革家 (the original's Reformer: a reform check when he comes to power, by his administration,
    /// that changes the state's corruption). Once per reign: success raises governance by 0.15 for as
    /// long as he reigns; failure costs three points of destiny.
    static func reform(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        let lid = r.people.nations[id].leaderId
        guard !lid.isNull, rulerHas(r, id, { $0.isReformer.isTruthy }), let p = People.person(r, lid.asInt) else { return }
        if r.regimes.reform.isNull { r.regimes.reform = .object() }
        if r.regimes.reform[id].leader.optionalNumber == lid.asNumber { return }
        let row = JS.object(); row.leader = lid.clone()
        let admin = People.skills(p).administrative, chance = min(0.9, max(0.15, admin / 100))
        var h: UInt32 = 0x811c9dc5
        for u in "\(id)|\(key)|reform".utf8 { h = (h ^ UInt32(u)) &* 0x1000193 }
        let who = n.name.asString + "君主"
        if Double(h) / 4294967296 < chance {
            row.bonus = JS(0.15)
            _ = People.announce(r, kind: "politics", text: who + "推行变法", reason: "改革家登位，整顿吏治、裁汰冗员：在位期间施政 +15%。", nations: [id], province: nil)
        } else {
            row.bonus = JS(0)
            let d = r.destiny.nations[id]
            if !d.isNull { d.destiny = JS(max(0, (d.destiny.optionalNumber ?? 0) - 3)) }
            _ = People.announce(r, kind: "politics", text: who + "变法受阻", reason: "改革家登位推行新政，朝野阻挠未能成功：国运 −3。", nations: [id], province: nil)
        }
        r.regimes.reform[id] = row
    }

    /// Rare monthly happenings that make each state's history its own: a bumper harvest, a disaster, a
    /// generation of able ministers, a plague. Deterministic per state and month.
    static func happenings(_ r: JS, _ n: JS, _ id: String, _ key: Int, gain: Double, addGold: (Double) -> Void, addDestiny: (Double) -> Void) {
        let evRate = rule(r, "event")
        guard evRate > 0 else { return }
        var h: UInt32 = 0x811c9dc5
        for u in "\(id)|\(key)|event".utf8 { h = (h ^ UInt32(u)) &* 0x1000193 }
        let roll = Double(h) / 4294967296 / evRate, name = n.name.asString
        // A second draw from the same seed picks the province or army an event falls on.
        let pick = Int((h &* 2654435761) >> 8)
        let land = r.world.provinces.asArray.filter { $0.controller.asString == id }
        let place = land.isEmpty ? nil : land[pick % land.count]
        func stock(_ p: JS) -> JS? { r.world.statecraft.provinces.asArray.first { $0.provinceId.asString == p.id.asString } }
        let mine = Set(land.map(\.id.asString))
        func everyStock(_ body: (JS) -> Void) { for s in r.world.statecraft.provinces.asArray where mine.contains(s.provinceId.asString) { body(s) } }
        let armies = r.world.armies.asArray.filter { $0.nationId.asString == id && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }
        func say(_ text: String, _ reason: String, _ province: JS? = nil) { _ = People.announce(r, kind: "event", text: text, reason: reason, nations: [id], province: province?.id.optionalString) }
        let season = WorldSeason.of(month: r.life.currentDate.month.asInt)
        switch roll {
        case ..<0.004:
            addGold(2)
            if let p = place { startDisaster(r, kind: "harvest", province: p.id.asString, months: 4) }
            say(season == .autumn ? "\(name)金秋大稔・五谷丰登" : "\(name)五谷丰登", "风调雨顺，仓廪充实：国库多收两月岁入，\(place?.name.asString ?? "诸州")连月丰收。", place)
        case ..<0.007:
            let fin = r.finance.nations[id]; if !fin.isNull { fin.gold = JS((fin.gold.optionalNumber ?? 0) * 0.85) }
            addDestiny(-3)
            if season == .winter, let p = place {
                startDisaster(r, kind: "snow", province: p.id.asString, months: 3)
                say("\(p.name.asString)暴雪封山", "严冬大雪封道，牲畜冻毙：国库赈济减一成半，\(p.name.asString)一带积雪连月、国运 −3。", p)
            } else if season == .summer, let p = place {
                startDisaster(r, kind: "drought", province: p.id.asString, months: 5)
                say("\(p.name.asString)赤地大旱", "盛夏酷暑无雨、田畴龟裂：国库赈济减一成半，\(p.name.asString)连旱五月、国运 −3。", p)
            } else if season == .spring, let p = place {
                startDisaster(r, kind: "flood", province: p.id.asString, months: 3)
                say("\(p.name.asString)梅雨洪涝", "春汛连绵、江河决堤：国库赈济减一成半，\(p.name.asString)泽国水患、国运 −3。", p)
            } else {
                say("\(name)遭遇天灾", "水旱相继，赈济耗费：国库减一成半，国运 −3。", place)
            }
        case ..<0.009:
            addDestiny(5); say("\(name)名臣辈出", "朝中贤能云集，政通人和：国运 +5。")
        case ..<0.0105:
            guard let p = place else { return }
            startDisaster(r, kind: "plague", province: p.id.asString, months: 8)
            addDestiny(-3); say("\(p.name.asString)爆发瘟疫", "疫病自\(p.name.asString)而起，将向邻州蔓延（持续约八个月，每月人口 −1.2%）；国运 −3。", p)
        case ..<0.0115 where gain > 0:
            addGold(4); say("\(name)商路大开", "远方商旅络绎不绝：国库多收四月岁入。")
        case ..<0.0135:
            guard let p = place, let s = stock(p) else { return }
            // 天灾随四季与气候：冬季或高寒州郡必起暴雪封山，温热时节生蝗灾
            if season == .winter || climate(r, p.id.asString).frozen > 0.5 {
                s.grain = JS((s.grain.asNumber * 0.6).rounded()); s.population = JS(max(100, (s.population.asNumber * 0.98).rounded()))
                startDisaster(r, kind: "snow", province: p.id.asString, months: 3)
                say("\(p.name.asString)雪灾", "大雪封山，牲畜冻毙：\(p.name.asString)存粮去四成，人口 −2%，大雪连月不止。", p); return
            }
            s.grain = JS((s.grain.asNumber * 0.4).rounded()); s.population = JS(max(100, (s.population.asNumber * 0.98).rounded()))
            say("\(p.name.asString)蝗灾", "飞蝗蔽日，禾稼一空：\(p.name.asString)存粮去六成，人口 −2%。", p)
        case ..<0.0145:
            guard let p = place, let s = stock(p) else { return }
            let d = r.upperCombat.provinces[p.id.asString]
            if !d.isNull, let v = d.storedDefense.optionalNumber, v > 1 { d.storedDefense = JS(v - 1) }
            s.population = JS(max(100, (s.population.asNumber * 0.96).rounded()))
            say("\(p.name.asString)地震", "地动山摇，城垣崩塌：\(p.name.asString)城防降一级，人口 −4%。", p)
        case ..<0.0160:
            guard let p = place, let s = stock(p) else { return }
            if season == .summer || climate(r, p.id.asString).arid > 0.5 {
                s.grain = JS((s.grain.asNumber * 0.5).rounded()); s.population = JS(max(100, (s.population.asNumber * 0.97).rounded()))
                startDisaster(r, kind: "drought", province: p.id.asString, months: 4)
                say("\(p.name.asString)旱灾", "井泉枯竭，赤地千里：\(p.name.asString)存粮减半，人口 −3%，旱情持续数月。", p); return
            }
            s.grain = JS(0); s.population = JS(max(100, (s.population.asNumber * 0.95).rounded()))
            startDisaster(r, kind: "flood", province: p.id.asString, months: 3)
            say("\(p.name.asString)洪水", "江河决堤，田庐漂没：\(p.name.asString)存粮尽失，人口 −5%，汛情漫延数月。", p)
        case ..<0.0176:
            everyStock { $0.grain = JS(($0.grain.asNumber * 0.7).rounded()) }
            if let p = place { startDisaster(r, kind: season == .winter ? "snow" : "drought", province: p.id.asString, months: 5) }
            if season == .winter {
                say("\(name)大寒雪灾", "朔风怒号、千里冰封：全国存粮减三成，\(place?.name.asString ?? "")连月大雪封道。", place)
            } else {
                say("\(name)大旱", "赤地千里：全国存粮减三成，\(place?.name.asString ?? "")旱荒五月不止。", place)
            }
        case ..<0.0190:
            everyStock { $0.population = JS(($0.population.asNumber * 1.02).rounded()) }
            if season == .spring, let p = place {
                startDisaster(r, kind: "harvest", province: p.id.asString, months: 3)
                say("\(name)春耕大兴", "仲春雪融水丰、农桑并举：全国人口 +2%，\(p.name.asString)连月丰饶。", p)
            } else {
                say("\(name)人丁兴旺", "太平日久，生齿日繁：全国人口 +2%。")
            }
        case ..<0.0192 where !armies.isEmpty:
            for a in armies { a.morale = JS(min(100, a.morale.asNumber + 15)) }
            say("\(name)名将出世", "良将练兵，三军用命：全国军队士气 +15。")
        case ..<0.0202 where !armies.isEmpty:
            let a = armies[pick % armies.count]
            a.troops = JS((a.troops.asNumber * 0.8).rounded(.down)); a.morale = JS(max(0, a.morale.asNumber - 25))
            say("\(a.name.asString)兵变", "欠饷生怨，士卒哗变：\(a.name.asString)折损两成兵力，士气 −25。")
        case ..<0.0214:
            addDestiny(-2); addGold(-0.5)
            say("\(name)盗匪蜂起", "山林啸聚，劫掠行旅：国运 −2，国库少收半月岁入。")
        case ..<0.0226:
            addDestiny(3); say("\(name)天降祥瑞", "景星庆云，民心振奋：国运 +3。")
        case ..<0.0236:
            addGold(3); say("\(name)发现矿藏", "山中掘得金银：国库多收三月岁入。")
        case ..<0.0246:
            addGold(1); addDestiny(2); say("\(name)学者云集", "四方文士来投，书院兴盛：国运 +2，国库多收一月岁入。")
        case ..<0.0254 where !r.vassals.isNull && r.vassals.records.asArray.contains(where: { $0.endedTick.isNull && $0.overlordId.asString == id }):
            addGold(2); say("\(name)诸藩朝贡", "附庸诸国遣使来朝：国库多收两月岁入。")
        default:
            break
        }
    }

    /// Sets a state's polity and retitles it; a restored empire counts its ordinal.
    @discardableResult
    public static func change(_ r: JS, _ id: String, to polity: String, reason: String) -> String {
        guard let n = r.world.nations.asArray.first(where: { $0.id.asString == id }) else { return "" }
        let civ = r.civilization.nations[id]
        let old = civ.polity.optionalString ?? "Kingdom", oldName = n.name.asString
        civ.polity = JS(polity)
        let b = r.regimes.isNull ? nil : book(r, id)
        var prefix = ""
        if polity == "Empire", let b {
            b.empires = JS(b.empires.asInt + 1)
            if b.empires.asInt >= 2 { prefix = ordinals[min(ordinals.count - 1, b.empires.asInt)] }
        }
        if let b { b.history.push(JS(polity)); b.calm = JS(0); b.parties = .null }
        let culture = civ.cultureId.optionalString ?? ""
        let religion = civ.religionId.optionalString ?? ""
        let s = style(r, id)
        var base = NamingCatalog.cleanStateBase(civ.name.value.optionalString ?? MapLayers.stateLabel(oldName, full: false))
        // 政体更迭现实校验：革命建立共和/联邦/军政府时，若原名是王朝/皇室名且玩家未设自定义名，则换为本文化地理名（如大明→中华共和国）。
        if b?.nameTemplate.optionalString == nil && civ.name.custom.isNull {
            let adapted = NamingCatalog.adaptBaseForStyle(base: base, culture: culture, style: s, seed: "\(r.world.custom.seed.optionalString ?? "")|\(id)|\(polity)|\(s.id)|\(r.clock.tick.asInt)", used: NamingCatalog.usedStateKeys(r))
            if !adapted.isEmpty && adapted != base {
                base = adapted
                if case .object = civ.storage, case .object = civ.name.storage { civ.name.value = JS(adapted) }
            }
        }
        let ord = prefix.isEmpty ? restorationOrdinal(r, id) : prefix
        n.name = JS(NamingCatalog.formatStateTitle(
            base: base, style: s, religion: religion, culture: culture,
            ordinal: ord, rulingSurname: rulingSurname(r, id), template: b?.nameTemplate.optionalString
        ))
        // Turmoil costs: a fifth of the treasury and ten points of destiny.
        let fin = r.finance.nations[id]
        if !fin.isNull { fin.gold = JS((fin.gold.optionalNumber ?? 0) * 0.8) }
        let d = r.destiny.nations[id]
        if !d.isNull { d.destiny = JS(max(0, (d.destiny.optionalNumber ?? 0) - 10)) }
        _ = People.announce(r, kind: "politics", text: "\(oldName)\(reason)，改称\(n.name.asString)",
                            reason: "\(titles[old] ?? old)政体倾覆，\(titles[polity] ?? polity)建立；国库与国运受损，新政体的加成即日起生效。", nations: [id], province: nil)
        return n.name.asString
    }
}

extension NativeEngine {
    /// Turns on the app-only rules (regime changes) for this run.
    /// 改易政体 by style (君主立宪、人民共和…): the base polity changes as a revolution would; the style
    /// sets the name ending, the head's title and the parties.
    public func setStyle(_ index: Int, style: String) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), let s = Regimes.styles.first(where: { $0.id == style }) else { return (false, "政体不存在。") }
        Regimes.enable(r)
        let id = nations[index].id.asString
        let b = Regimes.book(r, id)
        b.style = JS(style)
        if r.civilization.nations[id].polity.optionalString != s.base {
            Regimes.change(r, id, to: s.base, reason: "改制")
            Government.reconcileContinuity(r)
        } else {
            b.parties = .null
            let civ = r.civilization.nations[id]
            let culture = civ.cultureId.optionalString ?? ""
            var base = NamingCatalog.cleanStateBase(civ.name.value.optionalString ?? nations[index].name.asString)
            if b.nameTemplate.optionalString == nil && civ.name.custom.isNull {
                let adapted = NamingCatalog.adaptBaseForStyle(base: base, culture: culture, style: s, seed: "\(r.world.custom.seed.optionalString ?? "")|\(id)|\(s.id)|\(r.clock.tick.asInt)", used: NamingCatalog.usedStateKeys(r))
                if !adapted.isEmpty && adapted != base {
                    base = adapted
                    if case .object = civ.storage, case .object = civ.name.storage { civ.name.value = JS(adapted) }
                }
            }
            nations[index].name = JS(Regimes.title(r, id, base: base, style: s))
        }
        return (true, "已改行\(s.label)")
    }
    /// 外交条约：支持互不侵犯(pact)、王室联姻(marriage)、通商协定(trade)、共同防御(defense)、军事通行(access)、岁币纳贡(tribute)。
    public func treaty(_ a: Int, _ b: Int, years: Int, kind: String) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(a), nations.indices.contains(b), a != b else { return (false, "国家不存在。") }
        let x = nations[a].id.asString, y = nations[b].id.asString
        if Wars.relation(r, x, y)?.status.asString == "war" { return (false, "两国正在交战，须先议和。") }
        let validKind = DiplomacyDeep.treatyLabels[kind] != nil ? kind : "pact"
        let dur = max(1, min(30, years))
        Regimes.enable(r)
        DiplomacyDeep.upsertTreaty(r, a: x, b: y, kind: validKind, years: dur, payer: validKind == "tribute" ? x : nil)
        let an = nations[a].name.asString, bn = nations[b].name.asString
        let text: String
        let reason: String
        switch validKind {
        case "marriage":
            // 跨国联姻：尽力扣 150 金礼聘、联动双方宗室家族联姻、登记 25 年王位宣称、关系大增！
            let finA = r.finance.nations[x]
            if !finA.isNull, let g = finA.gold.optionalNumber, g >= 150 { finA.gold = JS(g - 150) }
            let ra = People.rulingFamilyId(r, x), rb = People.rulingFamilyId(r, y)
            if ra > 0 && rb > 0 && ra != rb {
                // The treaty has already settled the one royal wedding fee.
                _ = marryHouses(String(ra), with: String(rb), chargeFee: false)
            }
            DiplomacyDeep.recordThroneClaim(r, claimant: x, target: y, years: 25)
            DiplomacyDeep.recordThroneClaim(r, claimant: y, target: x, years: 25)
            DiplomacyDeep.adjustOpinionMod(r, x, y, delta: 15)
            text = "\(an)与\(bn)王室联姻"
            reason = "两国宗室结为秦晋之好，\(dur)年内互不兴兵，双边关系大增并互留二十五年王位宣称。"
        case "trade":
            DiplomacyDeep.adjustOpinionMod(r, x, y, delta: 10)
            text = "\(an)与\(bn)签署\(dur)年通商协定"
            reason = "两国互开商埠，双方每月财政额外增收 6%，邦交升温。"
        case "defense":
            DiplomacyDeep.adjustOpinionMod(r, x, y, delta: 15)
            text = "\(an)与\(bn)缔结\(dur)年共同防御条约"
            reason = "条约期内任一方遭遇第三国宣战，另一方将自动出兵协防。"
        case "access":
            DiplomacyDeep.adjustOpinionMod(r, x, y, delta: 6)
            text = "\(an)与\(bn)互予\(dur)年军事通行权"
            reason = "两国约定开放关隘通道，允许彼此军团借道通行。"
        case "tribute":
            DiplomacyDeep.adjustOpinionMod(r, x, y, delta: 8)
            text = "\(an)向\(bn)岁币纳贡\(dur)年"
            reason = "\(an)每月向\(bn)进贡 8% 岁入，换取\(dur)年免战和平。"
        default:
            DiplomacyDeep.adjustOpinionMod(r, x, y, delta: 6)
            text = "\(an)与\(bn)缔结\(dur)年互不侵犯条约"
            reason = "条约期内双方不得相互宣战。"
        }
        _ = People.announce(r, kind: "diplomacy", text: text, reason: reason, nations: [x, y], province: nil)
        return (true, text)
    }
    /// 朝廷职位: the posts with their titles (by tradition), holders and the effect each brings.
    public func posts(_ index: Int) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index) else { return nil }
        let id = nations[index].id.asString
        Regimes.enable(r)
        // Looking at the court does not change the world: the posts are filled the first time only (a
        // paused world must stay byte for byte the same while its pages are opened); vacancies left by
        // the dead are filled in the monthly pass.
        if Regimes.book(r, id).posts.isNull { Regimes.fillPosts(r, id) }
        let t = Regimes.tradition(r, id), b = Regimes.book(r, id)
        let out = JS.array()
        for p in Regimes.posts {
            let shown = b.titles[p.id].optionalString ?? p.titles[t]
            let e = JS.object(); e.id = JS(p.id); e.title = JS(shown); e.effect = JS(p.effect); e.skill = JS(p.skill)
            if let pid = b.posts[p.id].optionalNumber, let person = People.person(r, Int(pid)), person.isAlive.asBool {
                let v = personView(person, role: shown); e.holder = v; e.value = JS(Regimes.skill(person, p.skill).rounded())
            }
            out.push(e)
        }
        return Data(out.json.utf8)
    }
    /// Candidates for a post, ablest in its skill first.
    public func postCandidates(_ index: Int, post: String) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), let p = Regimes.posts.first(where: { $0.id == post }) else { return nil }
        let out = JS.array()
        for person in Regimes.adults(r, nations[index].id.asString).sorted(by: { Regimes.skill($0, p.skill) > Regimes.skill($1, p.skill) }).prefix(15) { out.push(personView(person, role: "")) }
        return Data(out.json.utf8)
    }
    public func appointPost(_ index: Int, post: String, personId: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), Regimes.posts.contains(where: { $0.id == post }) else { return (false, "职位不存在。") }
        guard let person = People.person(r, personId), person.isAlive.asBool else { return (false, "此人已不在人世。") }
        Regimes.enable(r)
        let b = Regimes.book(r, nations[index].id.asString)
        if b.posts.isNull { b.posts = JS.object() }
        b.posts[post] = JS(personId)
        return (true, "已任命\(personView(person, role: "").name.asString)")
    }

    /// 赠金: gold from one treasury to another.
    public func gift(_ from: Int, to: Int, gold: Double) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(from), nations.indices.contains(to), from != to else { return (false, "国家不存在。") }
        let a = r.finance.nations[nations[from].id.asString], b = r.finance.nations[nations[to].id.asString]
        guard !a.isNull, !b.isNull else { return (false, "国库不存在。") }
        let amount = min(max(0, gold), a.gold.optionalNumber ?? 0)
        guard amount > 0 else { return (false, "国库空虚，无金可赠。") }
        a.gold = JS((a.gold.optionalNumber ?? 0) - amount); b.gold = JS((b.gold.optionalNumber ?? 0) + amount)
        if !r.regimes.isNull {
            let gain = min(25, max(5, (amount / 40.0).rounded()))
            DiplomacyDeep.adjustOpinionMod(r, nations[from].id.asString, nations[to].id.asString, delta: gain)
        }
        let text = "\(nations[from].name.asString)赠\(nations[to].name.asString)\(Int(amount))金"
        _ = People.announce(r, kind: "diplomacy", text: text, reason: "国书往来，金帛相赠，两国邦交好感随之升温。", nations: [nations[from].id.asString, nations[to].id.asString], province: nil)
        return (true, text)
    }

    public func enableAppRules() {
        let wasAlreadyApp = !run.regimes.isNull && run.regimes.enabled.isTruthy
        Regimes.enable(run)
        let r = run
        UnitKinds.enabled = true
        // 默认开启全图列国统一自动治理（未显式关闭时默认 true，保证治国方略、大工程、基建与抉择开箱即自动运行）
        if r.regimes.world.isNull { r.regimes.world = JS.object() }
        if r.regimes.world.globalAutoGovern.isNull { r.regimes.world.globalAutoGovern = JS(true) }
        Regimes.registerCustomCultures(r)
        NameVariety.apply(r)
        NationColors.apply(r)
        // 仅在首次将经典局切入 App 规则时清理旧版全州接敌；重开已启用 App 规则的存档时绝不重置进行中的接敌与行军状态！
        if !wasAlreadyApp {
            Armies.bridge?.reconcileContacts(r)  // Drop obsolete province-wide contacts before the first volley.
        }
        // 推演帧长 (Tuning.frameTicks): set at a day's start, so every day is a whole number of frames.
        if !wasAlreadyApp && !r.frameLoop.isNull && r.clock.tick.asInt % 120 == 0 { r.frameLoop.ticks = JS(Tuning.current.frameTicks) }
        if let bridge = Armies.bridge, bridge.graph.lakeSource != nil {
            ArmyOrders.recoverLakeRoutes(r, bridge: bridge)
        }
        // Once per world: the opening fleets sail with three ships (one ship of forty hands made sea
        // battles all but invisible); hull, crew and stores follow.
        if !r.regimes.isNull && !r.regimes.navyMustered.isTruthy {
            r.regimes.navyMustered = JS(true)
            for fl in Naval.fleets(r) where fl.status.asString != "lost" && fl.ships.asInt < Tuning.current.openingShips {
                let id = fl.id.asString, old = max(1, fl.ships.asNumber)
                let condition = r.maritime.isNull ? 1 : min(1, max(0.05, (r.maritime.hulls[id].optionalNumber ?? old * 100) / (old * 100)))
                let n = Double(Tuning.current.openingShips)
                fl.ships = JS(Int(n)); fl.crew = JS(Int((40 * n * condition).rounded(.up))); fl.food = JS(max(fl.food.asNumber, 2400 * n))
                if !r.maritime.isNull { r.maritime.hulls[id] = JS((100 * n * condition).rounded()) }
            }
        }
        // Day-1 bootstrap: island & maritime powers open with an active multi-fleet navy right away.
        if !r.regimes.isNull && !r.regimes.navyBootstrapped.isTruthy && Naval.sea != nil && r.world.day.asInt <= 1 {
            r.regimes.navyBootstrapped = JS(true)
            Shipyards.expandNavies(r)
        }
        // Historical naval powers (Royal Navy / IJN / US Navy / Wu & Song fleets) bootstrap once per world.
        Naval.spawnHistoricalFleets(r)
        // Once per world: the opening armies take their era-locked culture arms (renamed to match).
        if !r.regimes.isNull && !r.regimes.armsByCulture.isTruthy {
            r.regimes.armsByCulture = JS(true)
            let era = HistoricalEra.current(r)
            for a in r.world.armies.asArray {
                let id = a.id.asString, old = UnitKinds.name(r.units[id].optionalString ?? "Infantry")
                let culture = r.civilization.nations[a.nationId.asString].cultureId.optionalString ?? ""
                let k = UnitKinds.pickForEra(era, culture: culture, id: id)
                r.units[id] = JS(k.key)
                let name = a.name.asString
                if name.hasSuffix(old) { a.name = JS(String(name.dropLast(old.count)) + k.name) }
            }
        }
        // Enforce strict era-locked military units and initialize industry/nuclear state on every open/creation.
        if !wasAlreadyApp || r.regimes.eraUnitsEnforced.optionalString != HistoricalEra.current(r).rawValue {
            EraMilitarySystem.enforceEraUnits(r)
        }
        NuclearWarfare.ensureInitialized(r)
        GrandSystems.captureBaselineIfNeeded(r)
        // Initial choices must see the created nations and the requested control mode.
        if r.world.day.asInt <= 1, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
           !r.regimes["historyOpened"].isTruthy {
            r.regimes["historyOpened"] = JS(true)
            HistoricalEvents.tickDay(r)
        }
        DeclarationEngine.nationIds = r.world.nations.asArray.map(\.id.asString)
        // Amphibious landing/sea crossing speed boost (+40% when naval tech >= 4).
        ContactMotion.amphibiousSpeedMultiplier = { index in
            let ids = DeclarationEngine.nationIds
            guard ids.indices.contains(index) else { return 1.0 }
            return Naval.amphibiousSpeedFactor(r, nation: ids[index])
        }
        // v38.5.6：战略物资（战马/燃油）供应对陆军行军机动的实时倍率（0.88x..1.06x，仅 App 规则启用）。
        ContactMotion.supplyMobilityMultiplier = { index in
            let ids = DeclarationEngine.nationIds
            guard ids.indices.contains(index) else { return 1.0 }
            return TradeGoodsCatalog.mobilityMultiplier(r, nationId: ids[index])
        }
        // A state's temper, times the world's war frequency (天下规则) and its grand strategy posture.
        DeclarationEngine.temper = { id in
            Regimes.temper(r, id) * Regimes.rule(r, "war") * Tuning.current.warEagerness * HistoricalDepthV176.grandStrategy(r, nationId: id).warTemperMultiplier
        }
        DeclarationEngine.pact = { a, b in
            let ids = DeclarationEngine.nationIds
            let nidA: String
            let nidB: String
            if ids.indices.contains(a) && ids.indices.contains(b) {
                nidA = ids[a]; nidB = ids[b]
            } else if a >= 0 && a < r.world.nations.length && b >= 0 && b < r.world.nations.length {
                nidA = r.world.nations[a].id.asString; nidB = r.world.nations[b].id.asString
            } else {
                return false
            }
            if Regimes.unconquerable(r, nidA) || Regimes.unconquerable(r, nidB) { return true }
            if HistoricalEvents.isPermanentNeutral(r, nationId: nidA) || HistoricalEvents.isPermanentNeutral(r, nationId: nidB) { return true }
            if NuclearWarfare.hasMutualNuclearDeterrence(r, a: nidA, b: nidB) { return true }
            return Regimes.treaty(r, nidA, nidB) != nil
        }
        DeclarationEngine.opinionBias = { a, b in
            guard UnitKinds.enabled else { return 1.0 }
            let ids = DeclarationEngine.nationIds
            guard ids.indices.contains(a), ids.indices.contains(b) else { return 1.0 }
            let base = DiplomacyDeep.warTemperBias(r, attacker: ids[a], defender: ids[b])
            // v15.0.0：意识形态外交阵营实效（同阵营温和克制、法西斯/共产主义/民主宿敌阵营冲突意愿真实放大）
            let aff = Regimes.ideologyAffinity(r, ids[a], ids[b])
            let ideoMult = aff < 0 ? min(1.30, 1.0 + (-aff) * 0.015) : max(0.72, 1.0 - aff * 0.018)
            return base * ideoMult
        }
        DeclarationEngine.stance = { id in Armies.stateTraits(r, id) }
        ArmyAutonomy.temper = { index in
            let ids = DeclarationEngine.nationIds
            return ids.indices.contains(index) ? Regimes.temper(r, ids[index]) : 1
        }
    }

    /// Polity history and the current polity's bonus, for the state panel.
    public func regime(_ index: Int) -> (history: [String], trait: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index) else { return ([], "") }
        let id = nations[index].id.asString, polity = r.civilization.nations[id].polity.optionalString ?? ""
        let history = r.regimes.isNull || r.regimes.nations[id].isNull ? [polity] : r.regimes.nations[id].history.asArray.map(\.asString)
        return (history.map { Regimes.titles[$0] ?? $0 }, Regimes.traits[polity] ?? "")
    }

    /// 自定义人物: base skills (charisma, military, diplomatic, administrative; 0…100) and traits.
    public func editPerson(_ id: Int, skills: [Double], traits: [String]) -> (ok: Bool, reason: String) {
        guard let p = People.person(run, id) else { return (false, "人物不存在。") }
        guard skills.count == 4 else { return (false, "属性不完整。") }
        let keys = Array(NativeEngine.traitLabels.keys)
        let chosen = traits.compactMap { t in NativeEngine.traitLabels.first { $0.value == t }?.key ?? (keys.contains(t) ? t : nil) }.filter { People.traits[$0] != nil || MonarchLore.extraByKey[$0] != nil }
        let base = p.base.isNull ? JS.object() : p.base
        for (k, v) in zip(["charisma", "military", "diplomatic", "administrative"], skills) { base[k] = JS(min(100, max(0, v.rounded()))) }
        p.base = base
        p.traits = .array(Array(chosen.prefix(4)).map { JS($0) })
        return (true, "人物属性已修改。")
    }

    /// A war command uses the enemy state's office scope, not the central court scope.
    private func officeScope(_ index: Int, _ token: String) -> (office: String, kind: Int, scope: Int)? {
        let nations = run.world.nations.asArray
        guard nations.indices.contains(index) else { return nil }
        let id = nations[index].id.asString
        if Offices.central.contains(token) { return (token, 0, Offices.stateId(run, id)) }
        let parts = token.split(separator: ":")
        // 总督: "Governor:<province index>", a province the state holds.
        if parts.count == 2, parts[0] == "Governor", let p = Int(parts[1]) {
            let provinces = run.world.provinces.asArray
            guard provinces.indices.contains(p), provinces[p].controller.asString == id else { return nil }
            return ("Governor", 1, p + 1)
        }
        guard parts.count == 2, parts[0] == "WarCommander", let enemy = Int(parts[1]), nations.indices.contains(enemy),
              let war = Offices.wars(run, id).first(where: { $0.enemy == nations[enemy].id.asString }) else { return nil }
        return ("WarCommander", 2, war.scopeId)
    }

    public func editCourt(_ index: Int, key: String, value: Double) -> (ok: Bool, reason: String) {
        guard value.isFinite, run.world.nations.asArray.indices.contains(index) else { return (false, "国家或数值无效。") }
        let id = run.world.nations[index].id.asString
        if key == "governance" {
            if run.regimes.governance.isNull { run.regimes.governance = .object() }
            if value < 0 { run.regimes.governance.delete(id) }
            else { run.regimes.governance[id] = JS(min(1, value / 100)) }
            return (true, "施政已更新。")
        }
        guard key.hasPrefix("house:"), !run.nobility.isNull else { return (false, "设置不存在。") }
        let family = String(key.dropFirst(6))
        let rid = People.rulingFamilyId(run, id)
        let ruling = rid > 0 ? String(rid) : nil
        guard run.nobility.families[family].nationId.optionalString == id, let ruling, family != ruling,
              !run.nobility.families[ruling].isNull else { return (false, "只能修改本国非宗室家族对宗室的关系。") }
        if run.nobility.relations[family].isNull { run.nobility.relations[family] = .object() }
        let row = run.nobility.relations[family]
        row[ruling] = JS(0)
        // relation() applies marriage, religion, geography and the ruler's charisma. Remove the
        // clamp by measuring its zero-offset result; the next read and monthly rules use this row.
        let base = Nobility.relation(run, family, ruling, bounded: false)
        row[ruling] = JS(min(100, max(-100, value)) - base)
        return (true, "家族关系已更新。")
    }

    /// 任命官员: the people who may hold a central office, ablest first (the engine's own ranking).
    public func officeCandidates(_ index: Int, office: String) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard let target = officeScope(index, office) else { return nil }
        let id = nations[index].id.asString
        var ctx = Offices.context(r, id)
        let list = Offices.candidates(&ctx, target.office, target.scope).prefix(15)
        let out = JS.array()
        for (p, score) in list {
            let v = personView(p, role: "")
            v.score = JS(score.rounded())
            out.push(v)
        }
        return Data(out.json.utf8)
    }
    /// 任命官员: puts a person into a central office (replacing its holder).
    public func appointOffice(_ index: Int, office: String, personId: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard let target = officeScope(index, office) else { return (false, "官职不存在，或战争已经结束。") }
        guard let p = People.person(r, personId), p.isAlive.asBool else { return (false, "此人已不在人世。") }
        let id = nations[index].id.asString, ctx = Offices.context(r, id)
        guard p.stateId.asInt == ctx.stateId else { return (false, "只能任命本国之人。") }
        Offices.appoint(ctx, target.office, target.kind, target.scope, personId)
        if target.office == "Chancellor", !r.regimes.isNull, !r.regimes.historicalHeadOfGov.isNull {
            r.regimes.historicalHeadOfGov[id] = .null
        }
        return (true, "已任命\(personView(p, role: "").name.asString)")
    }
    /// 朝廷自主任免 on or off: off keeps the player's appointments (the court no longer fills or reviews offices).
    public func setCourtManual(_ index: Int, manual: Bool) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index) else { return (false, "国家不存在。") }
        Offices.book(r, nations[index].id.asString).manual = JS(manual)
        return (true, manual ? "官员由你亲自任免" : "朝廷恢复自主任免")
    }

    /// 自定义国家: treasury, destiny and polity (the name follows the polity).
    public func editNation(_ index: Int, gold: Double?, destiny: Double?, polity: String?, culture: String? = nil, religion: String? = nil) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index) else { return (false, "国家不存在。") }
        let id = nations[index].id.asString
        if let gold, !r.finance.nations[id].isNull { r.finance.nations[id].gold = JS(max(0, gold)) }
        if let destiny, !r.destiny.nations[id].isNull { r.destiny.nations[id].destiny = JS(min(100, max(0, destiny))) }
        let civ = r.civilization.nations[id]
        if let culture, !culture.isEmpty, !civ.isNull { civ.cultureId = JS(culture) }
        if let religion, !religion.isEmpty, !civ.isNull { civ.religionId = JS(religion) }
        if let polity, Regimes.titles[polity] != nil, polity != r.civilization.nations[id].polity.optionalString {
            Regimes.change(r, id, to: polity, reason: "改制")
            Government.reconcileContinuity(r)
        }
        return (true, "国家设定已修改。")
    }

    /// 自定义军团: troop strength (1…500 000), unit type and morale (0…100).
    public func editArmy(_ armyId: String, troops: Int?, unit: String?, morale: Double?) -> (ok: Bool, reason: String) {
        let r = run
        guard let a = r.world.armies.asArray.first(where: { $0.id.asString == armyId }), a.troops.asNumber > 0 else { return (false, "这支军队不存在或已覆灭。") }
        if let troops {
            let t = min(500_000, max(1, troops))
            a.troops = JS(t)
            let force = r.tactics.forces[armyId]
            if !force.isNull && (force.fullStrength.optionalNumber ?? 0) < Double(t) { force.fullStrength = JS(t) }
        }
        if let unit, UnitKinds.byKey[unit] != nil { r.units[armyId] = JS(unit) }
        if let morale { a.morale = JS(min(100, max(0, morale.rounded()))) }
        return (true, "\(a.name.asString)已整编。")
    }

    /// 自定义国名、国色: the state's name and colour (its border line follows the colour).
    /// 同时把新国号同步写入 `civilization.nations[id].name`（保留自定义全称并更新基名），改制或套模板时不会跳回旧名。
    public func editIdentity(_ index: Int, name: String?, color: String?) -> (ok: Bool, reason: String) {
        let nations = run.world.nations.asArray
        guard nations.indices.contains(index) else { return (false, "国家不存在。") }
        let n = nations[index], id = n.id.asString
        if let name {
            let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...16).contains(t.count) else { return (false, "国名须为 1 到 16 个字。") }
            guard !nations.enumerated().contains(where: { $0.offset != index && $0.element.name.optionalString == t }) else { return (false, "已有同名国家。") }
            n.name = JS(t)
            let civ = run.civilization.nations[id]
            if case .object = civ.storage, case .object = civ.name.storage {
                let stripped = NamingCatalog.stripStateTitle(t)
                civ.name.value = JS(stripped.isEmpty ? t : stripped)
                civ.name.custom = JS(t)
            }
        }
        if let color {
            let hex = color.hasPrefix("#") ? String(color.dropFirst()) : color
            guard hex.count == 6, UInt32(hex, radix: 16) != nil else { return (false, "颜色格式不对。") }
            n.color = JS("#" + hex.uppercased())
        }
        return (true, "国号与国色已更改。")
    }
    /// 修改国家基名（{名}）：保留当前政体后缀与国名模板，自动重新拼合全称。
    public func setBaseName(_ index: Int, base: String) -> (ok: Bool, reason: String) {
        let nations = run.world.nations.asArray
        guard nations.indices.contains(index) else { return (false, "国家不存在。") }
        let t = NamingCatalog.cleanStateBase(base)
        guard (1...12).contains(t.count) else { return (false, "国名基名须为 1 到 12 个字。") }
        let n = nations[index], id = n.id.asString
        let civ = run.civilization.nations[id]
        if case .object = civ.storage, case .object = civ.name.storage {
            civ.name.value = JS(t)
            civ.name.custom = .null
        }
        let full = Regimes.title(run, id, base: t, style: Regimes.style(run, id))
        guard !nations.enumerated().contains(where: { $0.offset != index && $0.element.name.optionalString == full }) else { return (false, "已有同名国家。") }
        n.name = JS(full)
        return (true, "改称\(full)")
    }
    /// 迁都: the capital moves to a city the state controls (core distances follow).
    public func setCapital(_ index: Int, province: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray, provinces = r.world.provinces.asArray
        guard nations.indices.contains(index), provinces.indices.contains(province) else { return (false, "国家或州郡不存在。") }
        let n = nations[index], id = n.id.asString, p = provinces[province]
        guard p.controller.optionalString == id else { return (false, "只能迁都到本国实控的州郡。") }
        guard let city = r.world.cities.asArray.first(where: { $0.provinceId.asString == p.id.asString }) else { return (false, "该州郡没有城池。") }
        n.capitalId = city.id.clone()
        Wars.reconcileCore(r)
        People.announce(r, kind: "capital", text: "\(n.name.asString)迁都\(city.name.asString)", reason: "朝廷下诏迁都。", nations: [id], province: p.id.asString)
        return (true, "已迁都\(city.name.asString)。")
    }
    /// 自定义州郡: population (and the grain that feeds it), and a manual fortress (defence 3).
    public func editProvince(_ index: Int, population: Double?, fortress: Bool?) -> (ok: Bool, reason: String) {
        let r = run, provinces = r.world.provinces.asArray
        guard provinces.indices.contains(index) else { return (false, "州郡不存在。") }
        let id = provinces[index].id.asString
        if let population, let stock = r.world.statecraft.provinces.asArray.first(where: { $0.provinceId.asString == id }) {
            stock.population = JS(min(5_000_000, max(100, population.rounded())))
        }
        if let fortress {
            let d = r.upperCombat.provinces[id]
            if !d.isNull { d.manualSet = JS(true); d.manualFortress = JS(fortress); d.locked = JS(false) }
        }
        return (true, "州郡设定已修改。")
    }
    /// 好战程度 (0.6 peaceable … 1.6 warlike), or nil for the ruler's own temper.
    public func setTemper(_ index: Int, _ value: Double?) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), !r.regimes.isNull else { return (false, "国家不存在。") }
        if r.regimes.temper.isNull { r.regimes.temper = JS.object() }
        let id = nations[index].id.asString
        if let value { r.regimes.temper[id] = JS(min(1.6, max(0.6, value))) } else { r.regimes.temper.delete(id) }
        return (true, value == nil ? "好战程度随君主性情" : "好战程度已设定")
    }
    /// 国家加成 (自定义, percent): income −50…+300, attack/defense −50…+300, growth −20…+100 a
    /// year, speed −50…+150; nil clears it. Each acts on the real rules (monthly gold, battle damage,
    /// population each month, march speed).
    public func setBonus(_ index: Int, key: String, value: Double?) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), !r.regimes.isNull, Regimes.bonusKeys.contains(key) else { return (false, "无此加成。") }
        if r.regimes.bonus.isNull { r.regimes.bonus = JS.object() }
        let id = nations[index].id.asString
        if r.regimes.bonus[id].isNull { r.regimes.bonus[id] = JS.object() }
        let range: ClosedRange<Double> = key == "income" ? -50...300 : key == "growth" ? -20...100 : key == "speed" ? -50...150 : -50...300
        if let value { r.regimes.bonus[id][key] = JS(min(range.upperBound, max(range.lowerBound, value.rounded()))) } else { r.regimes.bonus[id].delete(key) }
        if key == "speed" { ForceMotion.invalidateSpeedContextCache() }
        return (true, "加成已设定。")
    }

    /// 天下规则 (自定义): sets one world rate (percent; nil restores 100).
    public func setWorldRule(_ key: String, value: Double?) -> (ok: Bool, reason: String) {
        guard let range = Regimes.ruleRanges[key] else { return (false, "无此规则。") }
        Regimes.enable(run)
        if run.regimes.world.isNull { run.regimes.world = JS.object() }
        if let value, value.isFinite { run.regimes.world[key] = JS(min(range.upperBound, max(range.lowerBound, value.rounded()))) } else { run.regimes.world.delete(key) }
        if key == "march" { ForceMotion.invalidateSpeedContextCache() }
        if key == "aiDifficulty" || key == "aiAggression" { AIProfile.clearCache() }
        return (true, "天下规则已更改。")
    }
    /// 盟友/附庸战略倾向引导（v39.1.9 预留接口，接入 L1 战略层与 L2 战役层）。
    public func setAlliedDirective(_ index: Int, directive: AIProfile.AlliedDirective) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), !r.regimes.isNull else { return (false, "国家不存在。") }
        let id = nations[index].id.asString
        AIProfile.setAlliedDirective(r, nationId: id, directive: directive)
        if !r.regimes.strategicPlans.isNull && !r.regimes.strategicPlans[id].isNull {
            r.regimes.strategicPlans[id].forceReplan = JS(true)
        }
        return (true, "已向该国下达联合作战战略引导。")
    }
    /// The world rates in percent, every key present.
    public func worldRules() -> Data? {
        let o = JS.object()
        for k in Regimes.ruleKeys { o[k] = JS((Regimes.rule(run, k) * 100).rounded()) }
        return Data(o.json.utf8)
    }

    /// 整编舰队 (自定义): a fleet's name and its ships (1…10); hull, crew and stores follow the ships.
    public func editFleet(_ fleetId: String, ships: Int?, name: String?) -> (ok: Bool, reason: String) {
        let r = run
        guard !r.navy.isNull, let fl = Naval.fleets(r).first(where: { $0.id.asString == fleetId }), fl.status.asString != "lost" else { return (false, "这支舰队不存在或已沉没。") }
        if let name {
            let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...12).contains(t.count) else { return (false, "名字须为 1 到 12 个字。") }
            fl.name = JS(t)
        }
        if let ships {
            let n = min(10, max(1, ships)), old = max(1, fl.ships.asNumber)
            let condition = min(1, max(0.05, (r.maritime.hulls[fleetId].optionalNumber ?? old * 100) / (old * 100)))
            fl.ships = JS(n)
            r.maritime.hulls[fleetId] = JS((Double(n) * 100 * condition).rounded())
            fl.crew = JS(Int((Double(n) * 40 * condition).rounded(.up)))
            fl.food = JS(max(fl.food.asNumber, Double(n) * 2400))
        }
        return (true, "\(fl.name.asString)已整编。")
    }
    /// 党派 (自定义): a party's name and seats (0…100); the largest party governs.
    public func editParty(_ index: Int, party: Int, name: String?, seats: Int?) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), !r.regimes.isNull else { return (false, "国家不存在。") }
        let b = Regimes.book(r, nations[index].id.asString)
        guard !b.parties.isNull, b.parties.asArray.indices.contains(party) else { return (false, "此国没有这个党派。") }
        let p = b.parties.asArray[party]
        if let name { let t = name.trimmingCharacters(in: .whitespaces); if !t.isEmpty { p.name = JS(String(t.prefix(10))) } }
        if let seats { p.seats = JS(min(100, max(0, seats))) }
        return (true, "党派已修改。")
    }
    /// 自定义总人口、总兵力: scales every province (or every army) of the state so the total is `value`.
    public func scaleTotal(_ index: Int, key: String, value: Double) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), value >= 0 else { return (false, "数值无效。") }
        let id = nations[index].id.asString
        if key == "population" {
            let owned = Set(r.world.provinces.asArray.filter { $0.controller.optionalString == id }.map(\.id.asString))
            let rows = r.world.statecraft.provinces.asArray.filter { owned.contains($0.provinceId.asString) }
            let total = rows.reduce(0.0) { $0 + ($1.population.optionalNumber ?? 0) }
            guard total > 0, !rows.isEmpty else { return (false, "此国没有州郡。") }
            let k = min(50, max(0.02, value / total))
            for s in rows { s.population = JS(min(5_000_000, max(100, ((s.population.optionalNumber ?? 0) * k).rounded()))) }
            return (true, "总人口已改。")
        }
        let armies = r.world.armies.asArray.filter { $0.nationId.asString == id && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }
        let total = armies.reduce(0.0) { $0 + $1.troops.asNumber }
        guard total > 0 else { return (false, "此国没有军队，可在「自定义」征兵。") }
        let k = min(50, max(0.02, value / total))
        for a in armies {
            let t = min(500_000, max(1, Int((a.troops.asNumber * k).rounded())))
            a.troops = JS(t)
            let force = r.tactics.forces[a.id.asString]
            if !force.isNull && (force.fullStrength.optionalNumber ?? 0) < Double(t) { force.fullStrength = JS(t) }
        }
        return (true, "总兵力已改。")
    }
    /// 自定义人物: name and age（同步刷新 identity、朝堂与君主史册，改名立即可见）。
    public func renamePerson(_ id: Int, first: String?, last: String?, age: Int?) -> (ok: Bool, reason: String) {
        guard let p = People.person(run, id) else { return (false, "人物不存在。") }
        var nameChanged = false
        if let first {
            let t = first.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { p.firstName = JS(String(t.prefix(8))); nameChanged = true }
        }
        if let last {
            p.lastName = JS(String(NamingCatalog.cleanSurname(last).prefix(8)))
            nameChanged = true
        }
        if nameChanged {
            let culture = p.cultureName.optionalString ?? ""
            let given = p.firstName.optionalString ?? ""
            let house = p.lastName.optionalString ?? ""
            let full = NamingCatalog.formatPerson(culture: culture, given: given, house: house, gender: p.gender.asInt)
            if case .object = p.identity.storage {
                p.identity.given = JS(given); p.identity.house = JS(house); p.identity.name = JS(full)
            } else {
                p.identity = Nobility.personName(culture, given: given, house: house, gender: p.gender.asInt)
            }
            let key = String(id)
            let court = run.people.persons[key]
            if case .object = court.storage {
                court.name = JS(full); court.family = JS(house)
                if let rulerId = court.rulerId.optionalString {
                    let rc = run.civilization.rulers[rulerId]
                    if case .object = rc.storage { rc.given = JS(given); rc.house = JS(house); rc.name = JS(full); rc.regnalName = JS(given) }
                    if let nid = court.nationId.optionalString, !run.chronicle.leaders[nid].isNull {
                        for reign in run.chronicle.leaders[nid].asArray where reign.id.optionalString == rulerId {
                            reign.name = JS(full); reign.family = JS(house); reign.regnalName = JS(given)
                        }
                    }
                }
            }
        }
        if let age {
            let a = min(110, max(0, age))
            // 生年随之移动（取所设岁数再加半年），否则下个月按生年重算年龄时改动就被冲掉了。
            let life = run.life
            if let now = life.gameTime.optionalNumber, let spd = life.secondsPerDay.optionalNumber, spd > 0, p.birthTime.optionalNumber != nil {
                p.birthTime = JS(Native.fr(now - (Double(a) + 0.5) * 365.25 * spd))
                let lp = life.persons[String(id)]
                if case .object = lp.storage { lp.birthTime = p.birthTime.clone(); lp.age = JS(a) }
            }
            p.age = JS(a)
            if !p["historicalAgeEvidence"].isNull { p["historicalAgeEvidence"] = JS("simulation") }
        }
        return (true, "人物已修改。")
    }

    /// Keep the exact point for display and movement. The nearest travel node *in this
    /// province* supplies path connectivity. The display mesh and travel mesh differ.
    private func deployment(_ point: SIMD2<Double>, in province: Int) -> (point: TravelPoint, id: Int)? {
        let scale = run.scale.asNumber
        guard let g = travelGraph, scale > 0, scale.isFinite,
              point.x >= 0, point.y >= 0, point.x.isFinite, point.y.isFinite else { return nil }
        let x = point.x * scale, y = point.y * scale
        guard x <= 1000.001, y <= 1000.001,
              !g.isLakePoint(TravelPoint(x: x, y: y)) else { return nil }
        if deploymentCells == nil {
            var buckets = [[Int32]](repeating: [], count: run.world.provinces.length)
            for i in g.provinces.indices {
                let p = Int(g.provinces[i])
                if buckets.indices.contains(p) { buckets[p].append(Int32(i)) }
            }
            deploymentCells = buckets
        }
        guard let cells = deploymentCells, cells.indices.contains(province) else { return nil }
        var best = -1, distance = Double.infinity
        for raw in cells[province] {
            let i = Int(raw), c = g.centers[i], dx = c.x - x, dy = c.y - y
            let d = dx * dx + dy * dy
            if d < distance { best = i; distance = d }
        }
        guard best >= 0 else { return nil }
        // A coastal display cell may meet an adjacent travel face. Reject unrelated
        // coordinates (including stale map commands), never teleport to the capital.
        var reach = 2.0
        for j in g.linkStart[best]..<g.linkStart[best + 1] { reach = max(reach, g.linkDistance[j]) }
        guard distance <= 4 * reach * reach else { return nil }
        return (TravelPoint(x: x, y: y), Int(g.ids[best]))
    }

    /// 添加军队: a new legion of the state raised in one of its provinces.
    public func addArmy(_ index: Int, province: Int, count: Int = 1, at point: SIMD2<Double>? = nil) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray, provinces = r.world.provinces.asArray
        guard nations.indices.contains(index), provinces.indices.contains(province) else { return (false, "国家或州郡不存在。") }
        let id = nations[index].id.asString, p = provinces[province]
        guard p.controller.optionalString == id else { return (false, "只能在本国实控的州郡征兵。") }
        guard Armies.homeCells[p.id.asString] != nil else { return (false, "该州郡无法驻军。") }
        let spawn = point.flatMap { deployment($0, in: province) }
        guard point == nil || spawn != nil else { return (false, "此处无法驻军，请点选州郡内的陆地。") }
        let home = p.id.asString
        let strength = Armies.strength(r, home)
        let city = r.world.cities.asArray.first { $0.provinceId.asString == home }?.name.asString ?? p.name.asString
        for _ in 0..<min(30, max(1, count)) {
            Armies.create(r, nation: id, home: home, kind: "emergency", preProv: p, preStrength: strength, preCityName: city, deployment: spawn)
        }
        Daily.reconcileMilitaryClock(r)
        return (true, "\(p.name.asString)征募新军 \(min(30, max(1, count))) 支。")
    }
}
