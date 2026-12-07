import Foundation

/// 宗教（州郡信仰、教派、改宗与教乱）、政权更迭（党派夺权）和天下事件 (app rules; hash-drawn, so a world
/// replays the same).
extension Regimes {
    // MARK: 教派

    /// A faith: its family (close faiths convert into each other faster), whether the state treats it as a
    /// heresy, and what it does as a state's religion.
    public struct Creed: Sendable {
        public let name: String, family: String
        public var heresy = false
        public var temper = 1.0, income = 0.0, destiny = 0.0, attack = 0.0, defense = 0.0, growth = 0.0, corruption = 0.0
        public var text: String {
            var out = [String]()
            if temper != 1 { out.append("开战意愿 ×\(String(format: "%.2f", temper))") }
            if income != 0 { out.append("岁入 \(income > 0 ? "+" : "")\(Int(income))%") }
            if attack != 0 { out.append("进攻 +\(Int(attack))%") }
            if defense != 0 { out.append("受伤 −\(Int(defense))%") }
            if destiny != 0 { out.append("国运每年 +\(String(format: "%.1f", destiny * 12))") }
            if growth != 0 { out.append("人口年增 +\(String(format: "%.1f", growth))%") }
            if corruption != 0 { out.append("腐化 \(corruption > 0 ? "+" : "")\(Int(corruption))") }
            if heresy { out.append("信众易起事") }
            return out.isEmpty ? "无特别加成" : out.joined(separator: "，")
        }
    }
    public static let creeds: [String: Creed] = [
        // 中华诸教（大幅强化国教实效，使改宗、护教与争夺圣地成为真实战略核心）
        "confucian": Creed(name: "儒教", family: "华夏", temper: 0.88, income: 8, destiny: 0.34, defense: 8, growth: 0.8, corruption: -10),
        "chineseFolk": Creed(name: "中国民间信仰", family: "华夏", income: 6, destiny: 0.18, defense: 6, growth: 1.6),
        "daoism": Creed(name: "道教", family: "道门", temper: 0.86, destiny: 0.28, defense: 10, growth: 1.4, corruption: -6),
        "quanzhen": Creed(name: "全真道", family: "道门", temper: 0.88, destiny: 0.26, defense: 12, growth: 1.2, corruption: -8),
        "zhengyi": Creed(name: "正一道", family: "道门", income: 6, destiny: 0.32, defense: 8, corruption: -4),
        "buddhism": Creed(name: "佛教", family: "释门", temper: 0.84, income: 6, destiny: 0.30, defense: 12, growth: 1.0, corruption: -6),
        "chan": Creed(name: "禅宗", family: "释门", temper: 0.86, income: 12, destiny: 0.24, defense: 10, corruption: -8),
        "pureLand": Creed(name: "净土宗", family: "释门", temper: 0.80, destiny: 0.28, defense: 8, growth: 2.0, corruption: -4),
        "tiantai": Creed(name: "天台宗", family: "释门", temper: 0.88, income: 8, destiny: 0.30, defense: 8, corruption: -6),
        "tantric": Creed(name: "藏传密宗", family: "释门", temper: 0.92, destiny: 0.36, defense: 18, corruption: -8),
        "whiteLotus": Creed(name: "白莲教", family: "释门", heresy: true, temper: 1.25, attack: 14, growth: 1.8, corruption: -4),
        "manichean": Creed(name: "明教", family: "光明", heresy: true, temper: 1.22, income: 8, attack: 18, defense: 8),
        "nestorian": Creed(name: "景教", family: "基督", income: 14, destiny: 0.20, defense: 6, corruption: -4),
        // 世界诸教
        "shinto": Creed(name: "神道", family: "神道", destiny: 0.26, attack: 10, defense: 18, corruption: -6),
        "islam": Creed(name: "伊斯兰教", family: "天方", temper: 1.18, income: 12, destiny: 0.24, attack: 16, defense: 8),
        "catholic": Creed(name: "天主教", family: "基督", income: 10, destiny: 0.34, defense: 12, corruption: -4),
        "orthodox": Creed(name: "东正教", family: "基督", destiny: 0.30, attack: 6, defense: 18, corruption: -6),
        "protestant": Creed(name: "新教", family: "基督", income: 22, destiny: 0.22, defense: 8, corruption: -10),
        "judaism": Creed(name: "犹太教", family: "亚伯拉罕", income: 24, destiny: 0.20, defense: 12, corruption: -8),
        "hinduism": Creed(name: "印度教", family: "天竺", income: 10, destiny: 0.24, defense: 10, growth: 2.4),
        "zoroastrian": Creed(name: "祆教", family: "光明", income: 14, destiny: 0.32, attack: 10, defense: 10, corruption: -6),
        "grecoRoman": Creed(name: "希腊罗马多神信仰", family: "多神", income: 14, attack: 12, defense: 10, corruption: -4),
        "norse": Creed(name: "北欧传统信仰", family: "多神", temper: 1.30, attack: 22, defense: 6, corruption: -4),
        "tengri": Creed(name: "腾格里信仰", family: "草原", temper: 1.22, attack: 20, defense: 4, growth: 0.8),
        "kemetic": Creed(name: "古埃及信仰", family: "多神", income: 12, destiny: 0.36, defense: 12, growth: 1.6),
        "aztecFaith": Creed(name: "阿兹特克信仰", family: "美洲", temper: 1.32, attack: 22, growth: 1.2),
        "incaFaith": Creed(name: "印加太阳信仰", family: "美洲", income: 12, destiny: 0.30, defense: 14, growth: 1.8, corruption: -6),
    ]
    static func stateCreed(_ r: JS, _ id: String) -> Creed? {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy, let f = r.civilization.nations[id].religionId.optionalString else { return nil }
        return creeds[f]
    }
    /// 某国是否实际掌控本国国教圣地（掌控圣地享全军攻防 +12%、岁入 +15%、国运每月 +0.25 强力加持）。
    public static func holdsHolySite(_ r: JS, _ id: String) -> Bool {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              let creedId = r.civilization.nations[id].religionId.optionalString, !creedId.isEmpty else { return false }
        guard let h = holyProvinces(r).first(where: { $0.religion == creedId }) else { return false }
        return r.world.provinces[h.province].controller.optionalString == id
    }
    /// A province's own faith (its holder's until it has been given one).
    static func provinceFaith(_ r: JS, _ province: JS) -> String? {
        if !r.regimes.isNull, !r.regimes.faith.isNull, let f = r.regimes.faith[province.id.asString].optionalString { return f }
        return r.civilization.nations[province.controller.asString].religionId.optionalString
    }
    /// How much likelier a province is to rise for its faith (points on the rebellion check).
    static func faithUnrest(_ r: JS, _ province: JS) -> Int {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy, let f = provinceFaith(r, province),
              let state = r.civilization.nations[province.controller.asString].religionId.optionalString, f != state else { return 0 }
        if creeds[f]?.heresy == true { return 30 }
        return creeds[f]?.family == creeds[state]?.family ? 7 : 18
    }
    /// The sects of the Sinosphere, drawn once when the rules first run; provinces start with a scattering
    /// of neighbouring sects.
    static func faithSetup(_ r: JS) {
        guard r.regimes.faithReady.isNull else { return }
        r.regimes.faithReady = JS(true)
        if r.regimes.faith.isNull { r.regimes.faith = JS.object() }
        let seed = r.world.custom.seed.optionalString ?? ""
        func pick(_ list: [String], _ tag: String) -> String { list[Int(draw(seed + "|" + tag) % UInt32(list.count))] }
        let pools: [String: [String]] = [
            "chinese": ["confucian", "confucian", "chineseFolk", "daoism", "quanzhen", "zhengyi", "buddhism", "chan", "pureLand", "tiantai"],
            "korean": ["confucian", "confucian", "chan", "pureLand"],
            "vietnamese": ["confucian", "chan", "pureLand", "chineseFolk"],
            "japanese": ["shinto", "shinto", "chan", "pureLand", "tiantai"],
            "tibetan": ["tantric"],
        ]
        for n in r.world.nations.asArray {
            let id = n.id.asString, civ = r.civilization.nations[id]
            guard let culture = civ.cultureId.optionalString, let pool = pools[culture] else { continue }
            let creed = pick(pool, id + "|sect")
            civ.religionId = JS(creed)
            setHouses(r, id, creed)
        }
        let sinic = ["confucian", "chineseFolk", "daoism", "quanzhen", "zhengyi", "buddhism", "chan", "pureLand", "tiantai"]
        for p in r.world.provinces.asArray {
            let pid = p.id.asString, state = r.civilization.nations[p.controller.asString].religionId.optionalString ?? ""
            let scattered = sinic.contains(state) && chance(seed + "|" + pid + "|scatter") < 0.25
            r.regimes.faith[pid] = JS(scattered ? pick(sinic, pid + "|local") : state)
        }
    }
    /// The state's noble houses and their people follow its faith.
    static func setHouses(_ r: JS, _ id: String, _ creed: String) {
        guard !r.nobility.isNull, !r.nobility.families.isNull else { return }
        for (key, fam) in r.nobility.families.objectEntries where fam.nationId.optionalString == id {
            fam.religionId = JS(creed)
            for m in People.ids(r.kin.families[key].memberIds) { People.person(r, m)?.religionId = JS(creed) }
        }
    }
    /// 检查当前世界是否关闭叛乱 / 政变机制（v38.6.0：近现代史实剧本统一走敌后游击抵抗，严禁刷出宗教杂牌起义国）。
    private static func rebelsDisabled(_ r: JS) -> Bool {
        if rule(r, "rebel") <= 0 { return true }
        if UnitKinds.enabled && !r.regimes.isNull && Rebellion.rebelMode(r) == "historical" && HistoricalEra.current(r).isModernEra {
            return true
        }
        if !r.regimes.isNull {
            if r.regimes.rebelMode.optionalString == "off" { return true }
            if !r.regimes.world.isNull && r.regimes.world.rebelMode.optionalString == "off" { return true }
        }
        if !r.world.isNull && !r.world.custom.isNull && r.world.custom.rebelMode.optionalString == "off" { return true }
        return false
    }
    /// A province rises in the name of a cause (never the capital, a battlefield, or a state's last land).
    @discardableResult
    static func rise(_ r: JS, _ owner: String, _ p: JS) -> Bool {
        guard !rebelsDisabled(r) else { return false }
        let pid = p.id.asString
        guard !r.foundings.isNull, Rebellion.capitalProvince(r, owner) != pid, !Rebellion.provinceAtWar(r, pid),
              r.world.provinces.asArray.reduce(0, { $1.controller.optionalString == owner ? $0 + 1 : $0 }) >= 3 else { return false }
        return Rebellion.tryRebel(r, pid, force: true)
    }
    /// A month of a state's faith: its blessings, the slow conversion of its provinces, unity or discord,
    /// its holy land, heretic risings, and a ruler who gives up a faith few still hold.
    static func faithMonth(_ r: JS, _ n: JS, _ id: String, _ key: Int, addGold: (Double) -> Void, addDestiny: (Double) -> Void) {
        faithSetup(r)
        guard let creedId = r.civilization.nations[id].religionId.optionalString else { return }
        let creed = creeds[creedId], name = n.name.asString
        func say(_ text: String, _ reason: String, _ p: JS? = nil) { _ = People.announce(r, kind: "religion", text: text, reason: reason, nations: [id], province: p?.id.optionalString) }
        if let creed { if creed.income != 0 { addGold(creed.income / 100) }; if creed.destiny != 0 { addDestiny(creed.destiny) } }
        let land = r.world.provinces.asArray.filter { $0.controller.asString == id }
        guard !land.isEmpty else { return }
        var count = [String: Int]()
        for p in land {
            let pid = p.id.asString
            var f = provinceFaith(r, p) ?? creedId
            if f != creedId {
                let close = creeds[f]?.family == creed?.family, rate = creeds[f]?.heresy == true ? 0.015 : close ? 0.05 : 0.02
                if chance("\(pid)|\(key)|convert") < rate { f = creedId }
                r.regimes.faith[pid] = JS(f)
            }
            count[f, default: 0] += 1
        }
        let unity = Double(count[creedId] ?? 0) / Double(land.count)
        if unity >= 0.85 {
            addDestiny(0.18)
            addGold(0.06)
        } else if unity < 0.50 {
            addDestiny(-0.30)
            addGold(-0.12)
        }
        // 圣地: 掌控本国国教圣地获巨幅正统加持（岁入 +15%、国运每月 +0.25，战时另享攻防 +12%）
        if holdsHolySite(r, id) {
            addDestiny(0.25)
            addGold(0.15)
        }
        let isModernEra = HistoricalEra.current(r).isModernEra
        // 改宗: a faith almost no one in the realm still holds is given up (classical/pre-modern eras only).
        if !isModernEra && unity < 0.3, let top = count.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key })?.key, top != creedId, chance("\(id)|\(key)|apostasy") < 0.08 {
            r.civilization.nations[id].religionId = JS(top)
            setHouses(r, id, top)
            say("\(name)改奉\(creeds[top]?.name ?? top)", "国中信\(creed?.name ?? "旧教")者已不足三成，朝廷顺从民心，改定国教。")
            return
        }
        // 教乱: a heretic province may rise (classical/pre-modern eras only; modern eras never spawn White Lotus/Manichean cults).
        if !isModernEra {
            for p in land where (provinceFaith(r, p).flatMap { creeds[$0]?.heresy }) == true && chance("\(p.id.asString)|\(key)|heresy") < 0.012 {
                let cult = creeds[provinceFaith(r, p)!]?.name ?? "邪教"
                if rise(r, id, p) { say("\(p.name.asString)\(cult)徒揭竿而起", "教众烧香结社，聚众起事，占据\(p.name.asString)自立。", p); return }
            }
        }
    }

    // MARK: 政权更迭

    /// Every style the seizures can reach exists (a typo would silently do nothing).
    static func applyStyleProbe(_ r: JS, _ id: String) -> Bool { ["communist", "fascist", "nazi", "junta"].allSatisfy { s in styles.contains { $0.id == s } } }

    /// Sets a state's form of government: a change of base polity is a revolution (treasury and fortune suffer).
    static func applyStyle(_ r: JS, _ id: String, _ style: String, reason: String) {
        guard let s = styles.first(where: { $0.id == style }), let n = r.world.nations.asArray.first(where: { $0.id.asString == id }) else { return }
        let b = book(r, id)
        b.style = JS(style)
        if r.civilization.nations[id].polity.optionalString != s.base {
            change(r, id, to: s.base, reason: reason)
            Government.reconcileContinuity(r)
        } else {
            b.parties = .null
            n.name = JS(title(r, id, base: r.civilization.nations[id].name.value.optionalString ?? n.name.asString, style: s))
        }
    }
    /// When a state is in crisis, a strong extreme party may take it: revolution, a march on the capital, a coup.
    static func seizure(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        if !r.foundings.isNull && !r.foundings.enabled.isTruthy { return }
        guard !rebelsDisabled(r), rule(r, "event") > 0 else { return }
        // 历史剧本前 36 个月（1080 天）保护真实历史政权，除非本土沦陷过半或遭遇毁灭性惨败
        let isHistorical = !r.regimes.isNull && !r.regimes.historicalScenarioId.isNull
        if isHistorical && (r.world.day.optionalNumber ?? 0) < 36.0 * 30.0 {
            let legal = r.world.provinces.asArray.filter { $0.legalOwner.optionalString == id }
            let lost = legal.filter { $0.controller.optionalString != id }.count
            let catastrophic = (!legal.isEmpty && Double(lost) / Double(legal.count) >= 0.5)
                || (defeatPenalty(r, id) >= 0.45 && mood(r, id) < -0.65)
            guard catastrophic else { return }
        }
        let s = style(r, id), b = book(r, id)
        guard s.parties, s.single == nil, !b.parties.isNull, mood(r, id) < -0.3 else { return }
        let german = r.civilization.nations[id].cultureId.optionalString == "german"
        for (line, target, verb) in [("共产主义", "communist", "革命"), ("法西斯", german ? "nazi" : "fascist", "夺权"), ("军人派", "junta", "政变")] {
            guard let party = b.parties.asArray.first(where: { platform($0.name.asString).name == line && $0.seats.asInt >= 28 }), chance("\(id)|\(key)|seize|\(line)") < 0.06 else { continue }
            let who = party.name.asString, old = n.name.asString
            applyStyle(r, id, target, reason: who + verb)
            // The party that took the state puts its own man at its head.
            if let heir = claimant(r, id, .elected) { install(r, id, heir, cause: "usurpation") }
            _ = People.announce(r, kind: "politics", text: "\(who)在\(old)\(verb)成功", reason: "国势危殆、民怨沸腾，手握 \(party.seats.asInt) 席的\(who)推翻旧政府，改行\(styles.first { $0.id == target }?.label ?? target)。", nations: [id], province: nil)
            return
        }
    }
    /// Unions and students: strikes cost a month's taxes and fill the left's benches.
    static func unrestMonth(_ r: JS, _ n: JS, _ id: String, _ key: Int, addGold: (Double) -> Void, addDestiny: (Double) -> Void) {
        guard rule(r, "event") > 0 else { return }
        let s = style(r, id), b = book(r, id)
        guard s.parties, s.single == nil, !b.parties.isNull, mood(r, id) < 0 else { return }
        let list = b.parties.asArray, roll = chance("\(id)|\(key)|strike")
        guard let top = list.indices.max(by: { list[$0].seats.asInt < list[$1].seats.asInt }) else { return }
        if roll < 0.05, let left = list.indices.filter({ platform(list[$0].name.asString).axis < -1 && $0 != top }).first {
            let k = min(3, max(0, list[top].seats.asInt - 1))
            list[top].seats = JS(list[top].seats.asInt - k); list[left].seats = JS(list[left].seats.asInt + k)
            addGold(-1)
            _ = People.announce(r, kind: "politics", text: "\(n.name.asString)爆发总罢工", reason: "\(list[left].name.asString)号召工人罢工：损失一月岁入，议席 +\(k)。", nations: [id], province: nil)
        } else if roll < 0.08 {
            addDestiny(-1)
            _ = People.announce(r, kind: "politics", text: "\(n.name.asString)学潮四起", reason: "青年学子上街请愿，抨击\(list[top].name.asString)：国运 −1。", nations: [id], province: nil)
        }
    }

    // MARK: 天下事件

    /// One state's chance at a month's event; each changes the game, none is only words.
    static func eventsMonth(_ r: JS, _ n: JS, _ id: String, _ key: Int, addGold: (Double) -> Void, addDestiny: (Double) -> Void) {
        let tag = "\(id)|\(key)|chronicle", roll = chance(tag)
        guard roll < 0.14 * rule(r, "event") else { return }
        let which = Int(draw(tag + "|which") % 52), pick = Int(draw(tag + "|pick") >> 4), name = n.name.asString
        if which >= 26 { moreEvents(r, n, id, key, which - 26, pick, addGold: addGold, addDestiny: addDestiny); return }
        let land = r.world.provinces.asArray.filter { $0.controller.asString == id }
        guard !land.isEmpty else { return }
        let place = land[pick % land.count], pid = place.id.asString, pname = place.name.asString
        let stock = r.world.statecraft.provinces.asArray.first { $0.provinceId.asString == pid }
        let mine = Set(land.map(\.id.asString))
        func every(_ body: (JS) -> Void) { for s in r.world.statecraft.provinces.asArray where mine.contains(s.provinceId.asString) { body(s) } }
        let armies = r.world.armies.asArray.filter { $0.nationId.asString == id && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }
        func say(_ text: String, _ reason: String, _ p: JS? = nil) { _ = People.announce(r, kind: "event", text: text, reason: reason, nations: [id], province: p?.id.optionalString) }
        func corrupt(_ d: Double) { Finance.setCorruption(r, id, Finance.corruption(r, id) + d) }
        let houses = r.nobility.isNull || r.nobility.families.isNull ? [] : r.nobility.families.objectEntries.filter { $0.1.nationId.optionalString == id }
        let ruling = r.nobility.rulingFamilies[id].optionalNumber.map { String(Int($0)) }
        let isModernEra = HistoricalEra.current(r).isModernEra
        if isModernEra {
            switch which % 14 {
            case 0: every { $0.grain = JS(($0.grain.asNumber * 0.88).rounded()) }; addGold(-0.5); say("\(name)战时粮价波动", "市场囤积推高粮价，政府紧急平抑物价：全国存粮 −12%，耗半月岁入。")
            case 1: addGold(2.5); corrupt(4); say("\(name)增发战时债券与纸币", "央行超发筹措经费：国库增两月半岁入，腐化与通胀压力 +4。")
            case 2: addGold(-1); corrupt(4); say("\(name)军需采购贪墨案发", "审计揭露地方截留拨款：损失一月岁入，腐化 +4。")
            case 3: addGold(1); corrupt(-5); say("\(name)财政稽核与税制整顿", "清查隐匿税源、严打走私：国库增一月岁入，腐化 −5。")
            case 4:
                let f = r.finance.provinces[pid]
                if !f.isNull { f.maxPopulation = JS((f.maxPopulation.asNumber * 1.06).rounded()) }
                addGold(-1); say("\(pname)新建水利电站与工业区", "基础设施扩容带动城镇发展：人口上限 +6%，耗一月岁入。", place)
            case 5: place.supply = JS(min(100, (place.supply.optionalNumber ?? 0) + 6)); addDestiny(1); say("\(pname)铁路公路网扩容", "干线运输畅通：本州补给 +6，国运 +1。", place)
            case 6:
                let d = r.upperCombat.provinces[pid]
                if !d.isNull, let v = d.storedDefense.optionalNumber { d.storedDefense = JS(min(10, v + 1)) }
                addGold(-1); say("\(pname)加固现代野战筑垒", "扩建钢筋混凝土工事与防空壕：防线等级 +1，耗一月岁入。", place)
            case 7:
                stock?.population = JS(max(100, ((stock?.population.asNumber ?? 100) * 0.98).rounded()))
                say("\(pname)工业区火灾事故", "消防紧急扑救：人口微损 −2%。", place)
            case 8:
                guard !r.offices47.isNull, !r.offices47.nations[id].assignments.isNull else { return }
                for x in r.offices47.nations[id].assignments.asArray where x.officeId.optionalString != "Governor" { if let h = x.holderId.optionalNumber, let p = People.person(r, Int(h)) { p.base.administrative = JS(min(100, p.base.administrative.asNumber + 3)) } }
                addGold(-0.5); say("\(name)文官考核与高校人才选拔", "现代行政与工程人才充实内阁：官员行政 +3，耗半月岁入。")
            case 9:
                every { $0.population = JS(($0.population.asNumber * 1.005).rounded()) }
                if !r.regimes.disasters.isNull {
                    r.regimes.disasters = .array(r.regimes.disasters.asArray.filter { d in !d.provinces.asArray.contains { mine.contains($0.asString) } })
                }
                say("\(name)全国防疫医疗见效", "现代医疗防疫体系阻断疫病：境内灾疫平息，人口 +0.5%。")
            case 10: for a in armies { a.morale = JS(min(100, a.morale.asNumber + 10)) }; addGold(-1); say("\(name)慰劳前线将士", "增发战时津贴与补给物资：全军士气 +10，耗一月岁入。")
            case 11:
                guard !armies.isEmpty else { return }
                let a = armies[pick % armies.count]
                a.troops = JS((a.troops.asNumber * 1.15).rounded()); addGold(-0.5)
                say("\(a.name.asString)整训扩编", "补充新兵并强化战术演训：该部兵力 +15%，耗半月岁入。")
            case 12: addGold(1); addDestiny(1); say("\(name)外交访问与贸易签约", "多国代表签署通商互惠协定：国库增一月岁入，国运 +1。")
            default:
                guard debtLevel(r, id) >= 2 else { return }
                every { $0.grain = JS(($0.grain.asNumber * 0.92).rounded()) }; corrupt(3); say("\(name)战时通胀升温", "国债高企带动消费品涨价：存粮 −8%，腐化 +3。")
            }
            return
        }
        switch which {
        case 0: every { $0.grain = JS(($0.grain.asNumber * 0.85).rounded()) }; addGold(-0.5); say("\(name)粮价飞涨", "奸商囤积，米贵如珠：全国存粮 −15%，平抑粮价耗半月岁入。")
        case 1: addGold(3); corrupt(6); say("\(name)铸币贬值", "朝廷滥铸劣币充实国库：国库增三月岁入，腐化 +6。")
        case 2: addGold(-1); corrupt(5); say("\(name)税吏贪墨案发", "层层侵吞：损失一月岁入，腐化 +5。")
        case 3: addGold(1); corrupt(-5); say("\(name)清丈田亩", "查出隐田，赋税得实：国库增一月岁入，腐化 −5。")
        case 4:
            let f = r.finance.provinces[pid]
            if !f.isNull { f.maxPopulation = JS((f.maxPopulation.asNumber * 1.08).rounded()) }
            addGold(-1); say("\(pname)兴修水利", "开渠引灌，沃野千里：人口上限 +8%，耗一月岁入。", place)
        case 5: place.supply = JS(min(100, (place.supply.optionalNumber ?? 0) + 5)); addDestiny(1); say("\(pname)修通驿道", "邮驿四达：本州军粮补给 +5，国运 +1。", place)
        case 6:
            let d = r.upperCombat.provinces[pid]
            if !d.isNull, let v = d.storedDefense.optionalNumber { d.storedDefense = JS(min(10, v + 1)) }
            addGold(-1); say("\(pname)增筑城防", "加高城垣，广积滚木：城防 +1 级，耗一月岁入。", place)
        case 7:
            stock?.population = JS(max(100, ((stock?.population.asNumber ?? 100) * 0.97).rounded()))
            let d = r.upperCombat.provinces[pid]
            if !d.isNull, let v = d.storedDefense.optionalNumber, v > 1 { d.storedDefense = JS(v - 1) }
            say("\(pname)大火", "烈焰连烧三日：人口 −3%，城防 −1 级。", place)
        case 8:
            guard land.count >= 2, let s = stock else { return }
            let other = land[(pick + 1) % land.count], moved = (s.population.asNumber * 0.04).rounded()
            guard let t = r.world.statecraft.provinces.asArray.first(where: { $0.provinceId.asString == other.id.asString }) else { return }
            s.population = JS(max(100, s.population.asNumber - moved)); t.population = JS(t.population.asNumber + moved)
            say("\(pname)流民迁往\(other.name.asString)", "灾民扶老携幼而去：\(Int(moved)) 人迁徙。", place)
        case 9: addGold(-0.5); say("\(name)商队遇劫", "盗匪截断商路：损失半月岁入。")
        case 10:
            guard Naval.blockade(r, id).ports > 0 else { return }
            addGold(-1); say("\(name)海盗猖獗", "沿海商船屡遭劫掠：损失一月岁入。")
        case 11:
            guard mood(r, id) < 0.05 else { return }
            if rise(r, id, place) { say("\(pname)流民起事", "饥寒交迫，啸聚山林，据\(pname)自立。", place) }
        case 12:
            guard !r.offices47.isNull, !r.offices47.nations[id].assignments.isNull else { return }
            for x in r.offices47.nations[id].assignments.asArray where x.officeId.optionalString != "Governor" { if let h = x.holderId.optionalNumber, let p = People.person(r, Int(h)) { p.base.administrative = JS(min(100, p.base.administrative.asNumber + 3)) } }
            addGold(-0.5); say("\(name)开科取士", "天下英才尽入彀中：在朝官员行政 +3，耗半月岁入。")
        case 13:
            every { $0.population = JS(($0.population.asNumber * 1.005).rounded()) }
            if !r.regimes.disasters.isNull {
                r.regimes.disasters = .array(r.regimes.disasters.asArray.filter { d in !d.provinces.asArray.contains { mine.contains($0.asString) } })
            }
            say("\(name)名医济世", "妙手回春，疫病遂止：境内瘟疫饥荒平息，人口 +0.5%。")
        case 14:
            addDestiny(-3)
            if let k = ruling, r.nobility.families.has(k) { r.nobility.families[k].influence = JS((r.nobility.families[k].influence.optionalNumber ?? 0) * 0.92) }
            say("\(name)宫闱丑闻", "内廷秽闻传遍朝野：国运 −3，宗室势力 −8%。")
        case 15:
            guard let top = houses.filter({ $0.0 != ruling }).max(by: { ($0.1.influence.optionalNumber ?? 0) < ($1.1.influence.optionalNumber ?? 0) }) else { return }
            top.1.influence = JS((top.1.influence.optionalNumber ?? 0) * 1.1); corrupt(8)
            say("\(name)权臣专擅", "\(r.kin.families[top.0].surname.optionalString ?? "")氏把持朝政，卖官鬻爵：该族势力 +10%，腐化 +8。")
        case 16: for a in armies { a.morale = JS(min(100, a.morale.asNumber + 10)) }; addGold(-1); say("\(name)犒赏三军", "赐酒肉金帛：全军士气 +10，耗一月岁入。")
        case 17:
            guard (r.finance.nations[id].gold.optionalNumber ?? 0) < monthlyIncome(r, id) * 2 else { return }
            for a in armies { a.morale = JS(max(0, a.morale.asNumber - 15)) }
            say("\(name)军饷拖欠", "国库空虚，士卒怨望：全军士气 −15。")
        case 18:
            guard !armies.isEmpty else { return }
            let a = armies[pick % armies.count]
            a.troops = JS((a.troops.asNumber * 1.15).rounded()); addGold(-0.5)
            say("\(a.name.asString)整训扩编", "精选壮勇，日夜操演：该军兵力 +15%，耗半月岁入。")
        case 19: addDestiny(-2); say("\(name)童谣四起", "「天命将改」的谶语传遍街巷：国运 −2。")
        case 20: every { $0.population = JS(($0.population.asNumber * 1.005).rounded()) }; addDestiny(2); addGold(-0.5); say("\(name)大赦天下", "减免积欠，赦宥囚徒：人口 +0.5%，国运 +2，耗半月岁入。")
        case 21: addGold(1); addDestiny(1); say("\(name)万国来朝", "远邦使节携珍宝而至：国库增一月岁入，国运 +1。")
        case 22:
            guard debtLevel(r, id) >= 2 else { return }
            every { $0.grain = JS(($0.grain.asNumber * 0.9).rounded()) }; corrupt(3); say("\(name)通货膨胀", "国债压顶，物价腾贵：全国存粮 −10%，腐化 +3。")
        case 23:
            // 法难: the state strips the temples of another faith.
            let other = land.filter { provinceFaith(r, $0) != r.civilization.nations[id].religionId.optionalString }
            guard !other.isEmpty, let state = r.civilization.nations[id].religionId.optionalString else { return }
            for p in other where chance("\(p.id.asString)|\(key)|purge") < 0.5 { r.regimes.faith[p.id.asString] = JS(state) }
            addGold(3); addDestiny(-3)
            say("\(name)毁寺灭教", "朝廷勒令异教还俗，没收庙产：国库增三月岁入，国运 −3，半数异教州郡改宗。")
        case 24:
            addGold(-2); addDestiny(4)
            let state = r.civilization.nations[id].religionId.optionalString ?? ""
            r.regimes.faith[pid] = JS(state)
            say("\(name)大兴寺观", "敕建\(creeds[state]?.name ?? "")大庙于\(pname)：耗两月岁入，国运 +4，本州皈依国教。", place)
        default:
            // 白莲东传: a heresy takes root.
            let heresy = draw(tag + "|cult") % 2 == 0 ? "whiteLotus" : "manichean"
            r.regimes.faith[pid] = JS(heresy)
            say("\(creeds[heresy]?.name ?? "")传入\(pname)", "秘密结社在乡野流传，日后恐生事端（本州易起事）。", place)
        }
    }
}

extension NativeEngine {
    /// 宗教构成: the state's provinces by faith, largest first.
    func faithShares(_ id: String) -> JS {
        let r = run
        var count = [String: Int]()
        let land = r.world.provinces.asArray.filter { $0.controller.asString == id }
        for p in land { if let f = Regimes.provinceFaith(r, p) { count[f, default: 0] += 1 } }
        return .array(count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { k, v in
            let o = JS.object(); o.id = JS(k); o.name = JS(Regimes.creeds[k]?.name ?? k); o.provinces = JS(v); o.heresy = JS(Regimes.creeds[k]?.heresy == true); return o
        })
    }
}
