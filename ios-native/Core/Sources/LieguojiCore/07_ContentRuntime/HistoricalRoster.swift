import Foundation

// MARK: - 历史剧本真实人物、家族、党派与国力编制模型（v6.0.0）

/// 历史人物精确规格（纯 Foundation，兼容 iOS 17+ 与 Linux Swift 5.10）。
public struct HistoricalPersonSpec: Codable, Sendable {
    public var name: String
    public var surname: String
    public var given: String
    public var title: String
    public var age: Int
    /// 负数表示公元前。旧名录仅有开局岁数，继续按原值读取。
    public var birthYear: Int?
    public var birthMonth: Int?
    public var birthDay: Int?
    /// 来源只影响呈现。待考、估龄与合并政权仍使用原有推演时钟。
    public var ageEvidence: String?
    /// 队列按在位前的姓名匹配本人，仅在实际继位时改用王号。
    public var accessionName: String?
    public var accessionTitle: String?
    /// 只限制从未出场的人物。推演中已在场的人物沿用本局生死。
    public var deathYear: Int?
    /// 史实继任队列最早可用年，防止早亡连锁提前生成下一代。
    public var earliestYear: Int?
    public var earliestMonth: Int?
    public var earliestDay: Int?
    public var gender: Int // 0 = 男, 1 = 女
    public var military: Int
    public var administrative: Int
    public var diplomatic: Int
    public var charisma: Int
    public var traits: [String]
    public var role: String // "Ruler", "Successor", "WarCommander", "Admiral", "Chancellor", "Treasurer", "Diplomat", "Regent", "Heir"
    public var relationNote: String

    public init(
        name: String,
        surname: String,
        given: String,
        title: String,
        age: Int,
        gender: Int = 0,
        military: Int,
        administrative: Int,
        diplomatic: Int,
        charisma: Int,
        traits: [String] = [],
        role: String = "Ruler",
        relationNote: String = ""
    ) {
        self.name = name
        self.surname = surname
        self.given = given
        self.title = title
        self.age = age
        self.gender = gender
        self.military = military
        self.administrative = administrative
        self.diplomatic = diplomatic
        self.charisma = charisma
        self.traits = traits
        self.role = role
        self.relationNote = relationNote
    }
}

/// 历史世家 / 宗室 / 政治派系家族规格。
public struct HistoricalFamilySpec: Codable, Sendable {
    public var surname: String
    public var label: String
    public var influence: Int
    public var relationToRuler: Int
    public var isRuling: Bool

    public init(
        surname: String,
        label: String,
        influence: Int,
        relationToRuler: Int = 45,
        isRuling: Bool = false
    ) {
        self.surname = surname
        self.label = label
        self.influence = influence
        self.relationToRuler = relationToRuler
        self.isRuling = isRuling
    }
}

/// 历史真实党派 / 朝堂派系席位规格。
public struct HistoricalPartySpec: Codable, Sendable {
    public var name: String
    public var seats: Int

    public init(name: String, seats: Int) {
        self.name = name
        self.seats = seats
    }
}

/// 历史国家工业实力、人力、四线科技代差、海军编制、国家特性、任期与核武起点规格。
public struct HistoricalPowerSpec: Codable, Sendable {
    public var industryIndex: Double
    public var manpowerScale: Double
    public var techMil: Int
    public var techEco: Int
    public var techSta: Int
    public var techNav: Int
    public var fleetCount: Int
    public var shipsPerFleet: Int
    public var navalPowerBonus: Double
    public var stateTraits: [String]
    public var isLifetimeRuler: Bool
    public var termYears: Int
    public var startingNukes: Int
    public var nuclearProgress: Double
    public var startingReactors: Int
    public var warSupport: Double
    /// v10.0.0：史实开局常备军团数（按国情而非省份数，杜绝广土荒原开局爆兵）。
    public var startingArmies: Int?
    /// v10.0.0：史实常备军团编制上限（供 `Armies.maxArmiesCap` 弹性动员缩放）。
    public var maxArmies: Int?

    public init(
        industryIndex: Double,
        manpowerScale: Double,
        techMil: Int,
        techEco: Int,
        techSta: Int,
        techNav: Int,
        fleetCount: Int = 0,
        shipsPerFleet: Int = 4,
        navalPowerBonus: Double = 0.0,
        stateTraits: [String] = [],
        isLifetimeRuler: Bool = true,
        termYears: Int = 4,
        startingNukes: Int = 0,
        nuclearProgress: Double = 0.0,
        startingReactors: Int = 0,
        warSupport: Double = 55.0,
        startingArmies: Int? = nil,
        maxArmies: Int? = nil
    ) {
        self.industryIndex = industryIndex
        self.manpowerScale = manpowerScale
        self.techMil = techMil
        self.techEco = techEco
        self.techSta = techSta
        self.techNav = techNav
        self.fleetCount = fleetCount
        self.shipsPerFleet = shipsPerFleet
        self.navalPowerBonus = navalPowerBonus
        self.stateTraits = stateTraits
        self.isLifetimeRuler = isLifetimeRuler
        self.termYears = termYears
        self.startingNukes = startingNukes
        self.nuclearProgress = nuclearProgress
        self.startingReactors = startingReactors
        self.warSupport = warSupport
        self.startingArmies = startingArmies
        self.maxArmies = maxArmies
    }
}

/// 历史世家 / 现代政治派系之间的既定关系（如二战日本陆军统制派 vs 海军舰队派宿敌 −48）。
public struct HistoricalFamilyRelationSpec: Codable, Sendable {
    public var surnameA: String
    public var surnameB: String
    public var relation: Int

    public init(_ surnameA: String, _ surnameB: String, _ relation: Int) {
        self.surnameA = surnameA
        self.surnameB = surnameB
        self.relation = relation
    }
}

/// 单个历史国家完整名录编制。
public struct HistoricalNationRoster: Codable, Sendable {
    public var nationIndex: Int
    public var founder: HistoricalPersonSpec
    public var successors: [HistoricalPersonSpec]
    public var notables: [HistoricalPersonSpec]
    public var families: [HistoricalFamilySpec]
    public var parties: [HistoricalPartySpec]
    public var power: HistoricalPowerSpec
    public var familyRelations: [HistoricalFamilyRelationSpec]
    /// 史实君主固定年号（如日本昭和天皇锁定「昭和」、大正天皇锁定「大正」，避免随机抽取错误年号）。
    public var fixedEraName: String?

    public init(
        nationIndex: Int,
        founder: HistoricalPersonSpec,
        successors: [HistoricalPersonSpec],
        notables: [HistoricalPersonSpec],
        families: [HistoricalFamilySpec],
        parties: [HistoricalPartySpec],
        power: HistoricalPowerSpec,
        familyRelations: [HistoricalFamilyRelationSpec] = [],
        fixedEraName: String? = nil
    ) {
        self.nationIndex = nationIndex
        self.founder = founder
        self.successors = successors
        self.notables = notables
        self.families = families
        self.parties = parties
        self.power = power
        self.familyRelations = familyRelations
        self.fixedEraName = fixedEraName
    }
}

// MARK: - 十大官方历史剧本真实名录与引擎接入

public enum HistoricalRoster {
    /// 全部 12 个官方历史剧本的真实历史名录与国力设定（v38.2.4：已迁出至 SHA-256 校验离线包 `historical_roster_v1.lgcp`，按需懒加载并自动合并玩家 Mod 覆写）。
    public static var scenarios: [String: [HistoricalNationRoster]] {
        ContentPackRuntime.loadOfficialRosterPack()
    }

    public static func roster(scenarioId: String) -> [HistoricalNationRoster] {
        scenarios[scenarioId] ?? []
    }

    public static func nationRoster(scenarioId: String, nationIndex: Int) -> HistoricalNationRoster? {
        roster(scenarioId: scenarioId).first { $0.nationIndex == nationIndex }
    }

    // MARK: - 任期保护与历史继任队列辅助（供 People.swift 调用）

    /// 查询该国任期政策（是否终身制及合法届期年限）。
    public static func termPolicy(_ r: JS, nationId: String) -> (isLifetime: Bool, termYears: Int)? {
        guard !r.regimes.isNull else { return nil }
        if !r.regimes.historicalTermPolicy.isNull {
            let p = r.regimes.historicalTermPolicy[nationId]
            if !p.isNull {
                let life = p.isLifetimeRuler.optionalBool ?? false
                let yrs = max(4, p.termYears.safeOptionalInt ?? 4)
                return (life, yrs)
            }
        }
        if !r.regimes.historicalPower.isNull {
            let p = r.regimes.historicalPower[nationId]
            if !p.isNull {
                let life = p.isLifetimeRuler.optionalBool ?? false
                let yrs = max(4, p.termYears.safeOptionalInt ?? 4)
                return (life, yrs)
            }
        }
        return nil
    }

    /// 计算新任统治者的任期截止日（终身制为 40 年，选举制至少 4 年，杜绝开局/短期被异常换人）。
    public static func termEndDay(_ r: JS, nationId: String, fromDay day: Double, fallbackSeed: UInt32) -> Double {
        if let pol = termPolicy(r, nationId: nationId) {
            let years = pol.isLifetime ? 40 : max(4, pol.termYears)
            return day + Double(years) * 365.0
        }
        if !r.regimes.isNull && !r.regimes.historicalScenarioId.isNull {
            let polity = r.civilization.isNull ? "Kingdom" : (r.civilization.nations[nationId].polity.optionalString ?? "Kingdom")
            let styleId = Regimes.style(r, nationId).id
            let isLife = (polity != "Republic" && polity != "Federation")
                || ["communist", "fascist", "nazi", "junta", "absolute", "autocracy"].contains(styleId)
            return day + Double(isLife ? 40 : 4) * 365.0
        }
        return day + Double((12 + Int(fallbackSeed % 14)) * 365)
    }

    /// 判断某历史国家的现任在世领袖是否受任期保护（终身制领袖或任期尚未届满者，严禁被定期选举提前顶替）。
    public static func isTermProtected(_ r: JS, nationId: String) -> Bool {
        guard !r.regimes.isNull else { return false }
        let isHistorical = !r.regimes.historicalScenarioId.isNull || termPolicy(r, nationId: nationId) != nil
        guard isHistorical else { return false }
        let lid = r.people.isNull ? 0 : (r.people.nations[nationId].leaderId.safeOptionalInt ?? 0)
        guard lid > 0, let leader = People.person(r, lid), leader.isAlive.asBool else { return false }
        let day = r.world.day.optionalNumber ?? 0
        if let pol = termPolicy(r, nationId: nationId) {
            if pol.isLifetime { return true }
            let minSpan = Double(max(4, pol.termYears)) * 365.0
            let reign = (!r.chronicle.isNull && !r.chronicle.leaders[nationId].isNull) ? r.chronicle.leaders[nationId].asArray.last : nil
            let asc = reign?.ascendedDay.optionalNumber ?? 0
            let recordedEnd = reign?.termEndDay.optionalNumber ?? (asc + minSpan)
            let effectiveEnd = max(recordedEnd, asc + minSpan)
            return day < effectiveEnd
        }
        let styleId = Regimes.style(r, nationId).id
        if ["communist", "fascist", "nazi", "junta"].contains(styleId) { return true }
        let reign = (!r.chronicle.isNull && !r.chronicle.leaders[nationId].isNull) ? r.chronicle.leaders[nationId].asArray.last : nil
        let asc = reign?.ascendedDay.optionalNumber ?? 0
        let recordedEnd = reign?.termEndDay.optionalNumber ?? (asc + 4.0 * 365.0)
        return day < max(recordedEnd, asc + 4.0 * 365.0)
    }

    /// 预览下一位真实历史继任者（用于定期换届大选返回真实候选人，不重复建人，正式就职时再出队）。
    public static func peekNextSuccessor(_ r: JS, nationId: String, excludingPersonId: Int) -> JS? {
        resolveQueueSuccessor(r, nationId: nationId, excludingPersonId: excludingPersonId, consume: false)
    }

    /// 弹出并返回下一位真实历史继任者（供 `People.knownSuccessor` 优先调用）。
    public static func popNextSuccessor(_ r: JS, nationId: String, excludingPersonId: Int) -> JS? {
        resolveQueueSuccessor(r, nationId: nationId, excludingPersonId: excludingPersonId, consume: true)
    }

    private static func applyAccession(_ r: JS, person: JS, entry: JS) {
        if let title = entry["accessionTitle"].optionalString ?? entry.title.optionalString, !title.isEmpty {
            person.historicalTitle = JS(title)
            person.identity.titleAtAccession = JS(title)
        }
        guard let name = entry["accessionName"].optionalString, !name.isEmpty else { return }
        person.identity.name = JS(name)
        person.identity.regnalName = JS(name)
        person.identity.titleAtAccession = person.historicalTitle.clone()
        let record = r.people.persons[String(person.id.asInt)]
        if !record.isNull { record.name = JS(name) }
    }

    /// 若新就职人物正好对应队列首位历史继任者，则将其移出队列避免重复继任。
    public static func consumeIfQueueHead(_ r: JS, nationId: String, person: JS) {
        guard matchesQueueHead(r, nationId: nationId, person: person) else { return }
        let queue = r.regimes.historicalSuccessors[nationId]
        applyAccession(r, person: person, entry: queue[0])
        r.regimes.historicalSuccessors[nationId] = .array(Array(queue.asArray.dropFirst()))
    }

    /// 亲属表记录在世与现属。旧档可能没有朝廷条目，若有则不能与本人身份冲突。
    private static func belongsToCourt(_ r: JS, _ person: JS, nationId: String, stateId: Int) -> Bool {
        guard let id = person.id.safeOptionalInt, id > 0, person.isAlive.isTruthy,
              person.stateId.safeOptionalInt == stateId, People.person(r, id) === person else { return false }
        let record = r.people.persons[String(id)]
        if let pid = record.id.safeOptionalInt, pid != id { return false }
        if let sid = record.stateId.safeOptionalInt, sid != stateId { return false }
        if let nation = record.nationId.optionalString, nation != nationId { return false }
        return record.alive.optionalBool != false
    }

    /// 判断某人是否为历史继任队列的首位候选。
    public static func matchesQueueHead(_ r: JS, nationId: String, person: JS) -> Bool {
        guard !r.regimes.isNull, !r.regimes.historicalSuccessors.isNull else { return false }
        let queue = r.regimes.historicalSuccessors[nationId]
        guard queue.isArray, queue.length > 0 else { return false }
        let head = queue[0]
        guard eligible(r, head), let sid = r.people.nations[nationId].id.safeOptionalInt, sid > 0,
              belongsToCourt(r, person, nationId: nationId, stateId: sid) else { return false }
        if let id = head.personId.safeOptionalInt, id > 0 { return person.id.safeOptionalInt == id }
        guard let name = head.name.optionalString, !name.isEmpty else { return false }
        return person.identity.name.optionalString == name
    }

    static func eligible(_ r: JS, _ spec: JS) -> Bool {
        if HistoricalWudai.blocksSuccession(r, spec: spec) { return false }
        let year = HistoricalEra.displayYear(r)
        if let first = spec.earliestYear.safeOptionalInt {
            guard first <= year else { return false }
            if first == year, let month = spec["earliestMonth"].safeOptionalInt,
               (1...12).contains(month) {
                let day = spec["earliestDay"].safeOptionalInt ?? 1
                let startDay = (1...DiplomacyCalendar.monthLength(first, month)).contains(day) ? day : 1
                let now = r.life.currentDate
                guard (now.month.safeOptionalInt ?? 1, now.day.safeOptionalInt ?? 1) >= (month, startDay) else { return false }
            }
        }
        guard let birth = spec.birthYear.safeOptionalInt else { return true }
        if birth != year { return birth < year }
        let now = r.life.currentDate
        return (spec.birthMonth.safeOptionalInt ?? 1, spec.birthDay.safeOptionalInt ?? 1)
            <= (now.month.safeOptionalInt ?? 1, now.day.safeOptionalInt ?? 1)
    }

    private static func resolveQueueSuccessor(_ r: JS, nationId: String, excludingPersonId: Int, consume: Bool) -> JS? {
        guard !r.regimes.isNull, !r.regimes.historicalSuccessors.isNull else { return nil }
        let queue = r.regimes.historicalSuccessors[nationId]
        guard queue.isArray, queue.length > 0 else { return nil }

        let stateId = r.people.isNull ? 0 : (r.people.nations[nationId].id.safeOptionalInt ?? 0)
        guard stateId > 0 else { return nil }
        let civN = r.civilization.isNull ? JS.null : r.civilization.nations[nationId]
        let culture = civN.cultureId.optionalString ?? "chinese"
        let religion = civN.religionId.optionalString ?? "confucian"
        let polity = civN.polity.optionalString ?? "Kingdom"

        var arr = queue.asArray
        while !arr.isEmpty {
            let entry = arr[0]
            if let end = entry.deathYear.safeOptionalInt, HistoricalEra.displayYear(r) > end,
               (entry.personId.safeOptionalInt ?? 0) == 0 {
                arr.removeFirst()
                continue
            }
            // 保留尚未到期的队首，不能越过它提前调用后代或将它永久出队。
            guard eligible(r, entry) else {
                if arr.count != queue.length { r.regimes.historicalSuccessors[nationId] = .array(arr) }
                return nil
            }
            let targetName = entry.name.optionalString ?? ""
            let linkedId = entry.personId.safeOptionalInt ?? 0

            // 已入册者沿用存档中的本人，包括本局合法改名。失踪、身故或移籍后
            // 不得重新按旧名寻人，更不能落到下方的首次建档流程。
            let existing: JS?
            if linkedId > 0 {
                guard let linked = People.person(r, linkedId), linked.id.safeOptionalInt == linkedId else {
                    arr.removeFirst()
                    continue
                }
                existing = linked
            } else {
                // 只在尚未绑定时按本国姓名衔接名臣。先查人、再排除前任，
                // 否则唯一同名者恰好在任时会被误认成从未入档。
                existing = targetName.isEmpty ? nil : r.kin.persons.objectValues.first {
                    $0.stateId.safeOptionalInt == stateId && $0.identity.name.optionalString == targetName
                }
            }
            if let existing {
                guard existing.id.safeOptionalInt != excludingPersonId,
                      belongsToCourt(r, existing, nationId: nationId, stateId: stateId) else {
                    arr.removeFirst()
                    continue
                }
                if linkedId == 0 { entry.personId = existing.id.clone() }
                if consume {
                    applyAccession(r, person: existing, entry: entry)
                    arr.removeFirst()
                }
                r.regimes.historicalSuccessors[nationId] = .array(arr)
                return existing
            }

            // 尚未入档，创建完整的人物、年龄与朝廷记录。
            let surname = entry.surname.optionalString ?? ""
            let familyId = notableFamily(r, nationId: nationId, stateId: stateId, surname: surname,
                                         candidate: entry.rosterFamilyId.safeOptionalInt)
            let created = materializePerson(
                r,
                specJS: entry,
                nationId: nationId,
                stateId: stateId,
                familyId: familyId,
                culture: culture,
                religion: religion,
                polity: polity
            )
            entry.personId = created.id.clone()
            if consume {
                applyAccession(r, person: created, entry: entry)
                arr.removeFirst()
            }
            r.regimes.historicalSuccessors[nationId] = .array(arr)
            return created
        }

        r.regimes.historicalSuccessors[nationId] = .array([])
        return nil
    }

    // MARK: - 整局历史名录与国力写入入口

    /// 将指定历史剧本的全部真实领袖、历史继任队列、名将名臣、海军提督、世家大族、真实党派、
    /// 工业与人力修正、四线科技代差、国家特性、核武起点与舰队编制一次性写入 `run`。
    public static func apply(run r: JS, scenarioId: String) {
        let entries = roster(scenarioId: scenarioId)
        guard !entries.isEmpty, !r.world.isNull, r.world.nations.isArray else { return }

        Regimes.enable(r)
        r.regimes.historicalScenarioId = JS(scenarioId)
        r.regimes.historicalAppliedDay = r.world.day.clone()
        if r.regimes.historicalSuccessors.isNull { r.regimes.historicalSuccessors = .object() }
        if r.regimes.historicalPower.isNull { r.regimes.historicalPower = .object() }
        if r.regimes.historicalTermPolicy.isNull { r.regimes.historicalTermPolicy = .object() }
        if r.regimes.historicalFleets.isNull { r.regimes.historicalFleets = .object() }
        if r.regimes.nuclear.isNull { r.regimes.nuclear = .object() }
        if r.regimes.tech.isNull { r.regimes.tech = .object() }
        if r.regimes.fleetMeta.isNull { r.regimes.fleetMeta = .object() }

        let nations = r.world.nations.asArray
        let provinces = r.world.provinces.isArray ? r.world.provinces.asArray : []
        let nowDay = r.world.day.optionalNumber ?? 0

        for entry in entries {
            guard entry.nationIndex >= 0 && entry.nationIndex < nations.count else { continue }
            let nation = nations[entry.nationIndex]
            guard let nid = nation.id.optionalString, !nid.isEmpty else { continue }
            let stateId = r.people.isNull ? 0 : (r.people.nations[nid].id.safeOptionalInt ?? 0)
            guard stateId > 0 else { continue }

            let civN = r.civilization.isNull ? JS.null : r.civilization.nations[nid]
            let culture = civN.cultureId.optionalString ?? "chinese"
            let religion = civN.religionId.optionalString ?? "confucian"
            let polity = civN.polity.optionalString ?? "Kingdom"
            let book = Regimes.book(r, nid)

            // 1. 写入任期政策（终身制 / 真实任期年限），保障开局与后续绝无首月卸任
            let termPol = JS.object()
            termPol.isLifetimeRuler = JS(entry.power.isLifetimeRuler)
            termPol.termYears = JS(max(4, entry.power.termYears))
            r.regimes.historicalTermPolicy[nid] = termPol

            // 2. 写入工业能力、人力规模、海战加成、科技起点、核武与战争支持度
            let hp = JS.object()
            hp.industryIndex = JS(entry.power.industryIndex)
            hp.manpowerScale = JS(entry.power.manpowerScale)
            hp.navalPowerBonus = JS(entry.power.navalPowerBonus)
            hp.techMil = JS(entry.power.techMil)
            hp.techEco = JS(entry.power.techEco)
            hp.techSta = JS(entry.power.techSta)
            hp.techNav = JS(entry.power.techNav)
            hp.fleetCount = JS(entry.power.fleetCount)
            hp.shipsPerFleet = JS(entry.power.shipsPerFleet)
            hp.isLifetimeRuler = JS(entry.power.isLifetimeRuler)
            hp.termYears = JS(max(4, entry.power.termYears))
            hp.startingNukes = JS(entry.power.startingNukes)
            hp.nuclearProgress = JS(entry.power.nuclearProgress)
            hp.startingReactors = JS(entry.power.startingReactors)
            hp.warSupport = JS(entry.power.warSupport)
            let fallbackStartRaw = Int((0.8 + entry.power.industryIndex * 2.1 + entry.power.manpowerScale * 1.4 + Double(entry.power.techMil) * 0.4 + (entry.power.warSupport - 55.0) * 0.03).rounded())
            let fallbackStart: Int
            if entry.power.industryIndex < 0.9 && entry.power.manpowerScale < 0.65 {
                fallbackStart = max(1, min(2, fallbackStartRaw))
            } else {
                fallbackStart = max(2, min(16, fallbackStartRaw))
            }
            let resolvedStartArmies = entry.power.startingArmies ?? fallbackStart
            let resolvedMaxArmies = entry.power.maxArmies
                ?? max(resolvedStartArmies + 1, min(30, Int((Double(resolvedStartArmies) * 1.80 + 1.5).rounded())))
            hp.startingArmies = JS(resolvedStartArmies)
            hp.maxArmies = JS(resolvedMaxArmies)
            r.regimes.historicalPower[nid] = hp

            let indCap = (entry.power.industryIndex * 100.0).rounded()
            book.industrialCapacity = JS(indCap)
            book.industryIndex = JS(entry.power.industryIndex)
            book.manpowerScale = JS(entry.power.manpowerScale)
            book.warSupport = JS(entry.power.warSupport)
            book.nukes = JS(entry.power.startingNukes)
            book.reactors = JS(entry.power.startingReactors)
            book.nuclearProgress = JS(entry.power.nuclearProgress)
            book.navalPowerBonus = JS(entry.power.navalPowerBonus)

            let nuc = JS.object()
            nuc.nukes = JS(entry.power.startingNukes)
            nuc.reactors = JS(entry.power.startingReactors)
            nuc.progress = JS(entry.power.nuclearProgress)
            r.regimes.nuclear[nid] = nuc

            // 3. 写入四线科技初始阶数（拉开真实时代与强弱科技代差）
            let techObj = WorldDepth.techBook(r, nation: nid)
            techObj["military"].level = JS(max(1, min(6, entry.power.techMil)))
            techObj["military"].progress = JS(0)
            techObj["economy"].level = JS(max(1, min(6, entry.power.techEco)))
            techObj["economy"].progress = JS(0)
            techObj["statecraft"].level = JS(max(1, min(6, entry.power.techSta)))
            techObj["statecraft"].progress = JS(0)
            techObj["naval"].level = JS(max(1, min(6, entry.power.techNav)))
            techObj["naval"].progress = JS(0)

            // 4. 写入国家特性（全部校验为 Government.stateTraits 合法键）
            let validStateTraits = entry.power.stateTraits.filter { Government.stateTraits.contains($0) }
            if !validStateTraits.isEmpty && !r.stateTraits47.isNull {
                r.stateTraits47[nid] = .array(validStateTraits.map { JS($0) })
            }

            // 5. 替换/重命名本国世家大族与宗室（彻底清除多余随机异族世家，100% 本土文化化并注入真实派系对立关系）
            let (rulingFamId, familyIdBySurname) = applyFamilies(
                r,
                nationId: nid,
                stateId: stateId,
                culture: culture,
                religion: religion,
                specs: entry.families,
                relations: entry.familyRelations,
                provinces: provinces
            )

            // 6. 覆写开国真实领袖（真实姓名、头衔、年龄、四维、特质及安全任期 termEndDay）
            let founderId = applyFounder(
                r,
                nationId: nid,
                stateId: stateId,
                rulingFamilyId: rulingFamId,
                culture: culture,
                religion: religion,
                polity: polity,
                spec: entry.founder,
                power: entry.power,
                nowDay: nowDay,
                fixedEraName: entry.fixedEraName
            )

            // 7. 植入真实历史党派 / 朝堂派系（归一化至 100 席并锁定防随机覆写）
            applyParties(r, nationId: nid, book: book, specs: entry.parties)

            // 8. 植入名将、名相、重臣、外交家与海军提督，并直接任职到 r.offices47 与 posts
            let (notableByName, admiralEntries) = applyNotablesAndOffices(
                r,
                nationId: nid,
                stateId: stateId,
                familyIdBySurname: familyIdBySurname,
                culture: culture,
                religion: religion,
                polity: polity,
                book: book,
                notables: entry.notables,
                provinces: provinces,
                preserveDiplomats: preservesForeignOffice(scenarioId, entry.nationIndex)
            )

            // 9. 写入海军舰队开局编制（供海军系统生成舰队，并立即为已有舰队挂载历史提督）
            let fleetSpec = JS.object()
            fleetSpec.fleetCount = JS(entry.power.fleetCount)
            fleetSpec.shipsPerFleet = JS(entry.power.shipsPerFleet)
            fleetSpec.navalPowerBonus = JS(entry.power.navalPowerBonus)
            fleetSpec.admirals = .array(admiralEntries)
            r.regimes.historicalFleets[nid] = fleetSpec
            attachAdmiralsToExistingFleets(r, nationId: nid, admirals: admiralEntries)

            // 10. 序列化历史继任链队列（君主制顺手将首位同姓储君预先入族谱，避免首月无储君且永不重复建档）
            var serializedSuccessors = [JS]()
            for (sIdx, succ) in entry.successors.enumerated() {
                let sObj = serializePerson(succ)
                let candidate = notableFamily(r, nationId: nid, stateId: stateId, surname: succ.surname,
                                              candidate: familyIdBySurname[succ.surname] ?? 0)
                sObj.rosterFamilyId = JS(candidate)
                let firstHeir = sIdx == 0 && eligible(r, sObj) && (polity == "Kingdom" || polity == "Empire")
                if let existingPid = notableByName[succ.name] {
                    sObj.personId = JS(existingPid)
                } else if firstHeir && candidate > 0 && candidate == rulingFamId {
                    let heir = materializePerson(r, specJS: sObj, nationId: nid, stateId: stateId,
                                                 familyId: candidate, culture: culture, religion: religion, polity: polity)
                    sObj.personId = heir.id.clone()
                }
                if firstHeir, let pid = sObj.personId.safeOptionalInt, pid > 0, pid != founderId,
                   let heir = People.person(r, pid), let founder = People.person(r, founderId) {
                    if candidate > 0 && candidate == rulingFamId && heir.familyId.asInt == candidate {
                        r.kin.families[String(candidate)].heirId = JS(pid)
                    }
                    if establishesParent(succ.relationNote, name: entry.founder.name, title: entry.founder.title) {
                        let mother = founder.gender.asInt == 1
                        let parent = mother ? heir.motherId.asInt : heir.fatherId.asInt
                        if parent == 0 || parent == founderId {
                            if mother { heir.motherId = JS(founderId) }
                            else { heir.fatherId = JS(founderId) }
                            if founder.childrenIds.isNull { founder.childrenIds = .array() }
                            if !founder.childrenIds.asArray.contains(where: { $0.asInt == pid }) {
                                founder.childrenIds.push(JS(pid))
                            }
                        }
                    }
                }
                serializedSuccessors.append(sObj)
            }
            r.regimes.historicalSuccessors[nid] = .array(serializedSuccessors)
        }

        // 同步国家特性至战斗与国运账本
        Government.recordStateTraits(r)
        Government.refreshLeaderCombat(r)
        if !r.people.isNull { r.people.revision = JS(r.people.revision.asNumber + 1) }
        if !r.kin.isNull { r.kin.revision = JS(r.kin.revision.asNumber + 1) }
        if !r.life.isNull { r.life.revision = JS(r.life.revision.asNumber + 1) }
    }

    // MARK: - 内部构建与写入辅助

    static func serializePerson(_ spec: HistoricalPersonSpec) -> JS {
        let o = JS.object()
        o.name = JS(spec.name)
        o.surname = JS(spec.surname)
        o.given = JS(spec.given)
        o.title = JS(spec.title)
        o.age = JS(spec.age)
        if let evidence = spec.ageEvidence { o["ageEvidence"] = JS(evidence) }
        if let name = spec.accessionName { o["accessionName"] = JS(name) }
        if let title = spec.accessionTitle { o["accessionTitle"] = JS(title) }
        if let year = spec.birthYear { o.birthYear = JS(year) }
        if let month = spec.birthMonth { o.birthMonth = JS(month) }
        if let day = spec.birthDay { o.birthDay = JS(day) }
        if let year = spec.deathYear { o.deathYear = JS(year) }
        if let year = spec.earliestYear {
            o.earliestYear = JS(year)
            if let month = spec.earliestMonth { o["earliestMonth"] = JS(month) }
            if let day = spec.earliestDay { o["earliestDay"] = JS(day) }
        }
        o.gender = JS(spec.gender)
        o.military = JS(spec.military)
        o.administrative = JS(spec.administrative)
        o.diplomatic = JS(spec.diplomatic)
        o.charisma = JS(spec.charisma)
        o.traits = .array(spec.traits.map { JS($0) })
        o.role = JS(spec.role)
        o.relationNote = JS(spec.relationNote)
        o.personId = JS(0)
        return o
    }

    static func setBirthForAge(_ r: JS, _ p: JS, age: Int, spec: JS = .null) {
        // 只保护异常 Mod 数据。幼主、高龄大臣与延后登场者均保留实际年龄。
        let ageAtEntry = min(130, max(0, age))
        p.delete("rosterBirthYear")
        if !spec.isNull {
            // 年龄值也用于人物寿命，不能把推演参数反推成确切生年。
            let evidence: String
            switch spec["ageEvidence"].optionalString {
            case "collective", "unknown", "estimated": evidence = spec["ageEvidence"].asString
            default:
                if let year = spec.birthYear.safeOptionalInt, year != 0, (-9998...9999).contains(year) {
                    let month = spec.birthMonth.safeOptionalInt ?? 0
                    let day = spec.birthDay.safeOptionalInt ?? 0
                    let dated = (1...12).contains(month) && day > 0 && day <= DiplomacyCalendar.monthLength(year, month)
                    evidence = dated ? "recorded" : "year"
                } else {
                    evidence = age == 44 ? "unknown" : "simulation"
                }
            }
            p["historicalAgeEvidence"] = JS(evidence)
            if evidence == "recorded" || evidence == "year",
               let year = spec.birthYear.safeOptionalInt, year != 0, (-9998...9999).contains(year),
               spec.birthYear.optionalNumber == Double(year) {
                p["rosterBirthYear"] = JS(year)
            }
        }
        // 角色时钟每个游戏日仅 0.1 秒。取整到 1 秒会把全体人物年龄放大十倍。
        let seconds = r.life.secondsPerDay.optionalNumber ?? 0
        let spd = seconds.isFinite && seconds > 0 ? Native.fr(seconds) : Native.fr(0.1)
        let nowTime = r.life.gameTime.optionalNumber ?? 0.0
        let birth: Double
        if let year = spec.birthYear.safeOptionalInt, (-9998...9999).contains(year) {
            let start = People.start(r)
            let current = DiplomacyCalendar.date(nowTime, secondsPerDay: spd, start: start)
            let display = HistoricalEra.displayYear(r)
            let elapsed = display - year - (year < 0 && display > 0 ? 1 : 0)
            let localYear = current.year - min(130, max(0, elapsed))
            let month = max(1, min(12, spec.birthMonth.safeOptionalInt ?? 1))
            let day = max(1, min(DiplomacyCalendar.monthLength(localYear, month), spec.birthDay.safeOptionalInt ?? 1))
            let offset = DiplomacyCalendar.dayNumber((localYear, month, day)) - DiplomacyCalendar.dayNumber(start)
            // 角色时钟使用 Float 秒，向远离零的方向补半日以免截断到相邻日。
            birth = Native.fr((Double(offset) + (offset < 0 ? -0.5 : 0.5)) * spd)
        } else {
            birth = Native.fr(nowTime - (Double(ageAtEntry) * 365.25 + 60.0) * spd)
        }
        p.birthTime = JS(birth)
        p.age = JS(max(0, People.yearSince(r, birth)))
        p.initialAge = p.age.clone()
        let key = String(p.id.asInt)
        if !r.life.isNull && !r.life.persons.isNull {
            let lp = r.life.persons[key]
            if lp.isNull {
                let nl = JS.object()
                nl.source = JS("historical-roster")
                nl.birthTime = p.birthTime.clone()
                nl.age = p.age.clone()
                nl.initialAge = p.age.clone()
                nl.updatedMonth = r.life.lastAgeMonth.isNull ? JS(0) : r.life.lastAgeMonth.clone()
                r.life.persons[key] = nl
            } else {
                lp.birthTime = p.birthTime.clone()
                lp.age = p.age.clone()
                lp.initialAge = p.age.clone()
                lp.source = JS("historical-roster")
            }
        }
    }

    private static func allocatePersonId(_ r: JS) -> Int {
        var next = r.people.isNull ? 1 : max(1, r.people.nextPersonId.asInt)
        if !r.kin.isNull && !r.kin.persons.isNull {
            while !r.kin.persons[String(next)].isNull { next += 1 }
        }
        if !r.people.isNull { r.people.nextPersonId = JS(next + 1) }
        return next
    }

    private static func allocateFamilyId(_ r: JS) -> Int {
        var maxId = 0
        if !r.kin.isNull && !r.kin.families.isNull {
            for (k, v) in r.kin.families.objectEntries {
                maxId = max(maxId, max(Int(k) ?? 0, v.id.asInt))
            }
        }
        let next = maxId + 1
        if !r.people.isNull && r.people.nextStateId.asInt <= next {
            r.people.nextStateId = JS(next + 1)
        }
        return next
    }

    /// 储位、宗室、侄嗣和收养不能单独证明亲生关系。只认明确的子女记载。
    static func establishesParent(_ note: String, name: String, title: String) -> Bool {
        // A surname such as 孙 or a middle dot in a full name is not a kinship term.
        let relation = String(note.prefix { !"，（、".contains($0) })
        let child = ["嫡长子", "嫡子", "长子", "次子", "三子", "四子", "四男", "少子", "长女", "次女"]
        let words = child + ["之子", "之女"]
        if child.contains(String(relation.prefix { $0 != "·" })) { return true }
        return [name, title].contains { parent in
            guard parent.count > 1, relation.hasPrefix(parent) else { return false }
            let tail = relation.dropFirst(parent.count).prefix { $0 != "·" }
            return words.contains(String(tail))
        }
    }

    static func materializePerson(
        _ r: JS,
        specJS: JS,
        nationId: String,
        stateId: Int,
        familyId: Int,
        culture: String,
        religion: String,
        polity: String
    ) -> JS {
        let pid = allocatePersonId(r)
        let rawSurname = specJS.surname.optionalString ?? ""
        let rawGiven = specJS.given.optionalString ?? ""
        let rawName = specJS.name.optionalString ?? ""
        let gender = specJS.gender.safeOptionalInt ?? 0
        let name = !rawName.isEmpty ? rawName : NamingCatalog.formatPerson(culture: culture, given: rawGiven, house: rawSurname, gender: gender)
        let surname = rawSurname
        let given = !rawGiven.isEmpty ? rawGiven : name
        let title = specJS.title.optionalString ?? ""
        let age = specJS.age.safeOptionalInt ?? 35
        let mil = max(10, min(100, specJS.military.safeOptionalInt ?? 65))
        let adm = max(10, min(100, specJS.administrative.safeOptionalInt ?? 65))
        let dip = max(10, min(100, specJS.diplomatic.safeOptionalInt ?? 65))
        let cha = max(10, min(100, specJS.charisma.safeOptionalInt ?? 65))
        let traitsArr = specJS.traits.isArray ? specJS.traits.asArray.compactMap(\.optionalString) : []
        let relNote = specJS.relationNote.optionalString ?? ""

        let p = JS.object()
        p.id = JS(pid)
        p.firstName = JS(given)
        p.lastName = JS(surname)
        p.cultureName = JS(culture)
        p.gender = JS(gender)
        p.age = JS(age)
        p.birthTime = JS(0)
        p.deathTime = JS(0)
        p.isAlive = JS(true)
        p.isHistoricallyImportant = JS(true)
        p.familyId = JS(familyId)
        p.originalFamilyId = JS(familyId)
        p.stateId = JS(stateId)
        p.religionId = JS(religion)
        p.fatherId = JS(0)
        p.motherId = JS(0)
        p.spouseId = JS(0)
        p.marriageType = JS(0)
        p.source = JS("historical-roster")
        p.initialAge = JS(age)
        if !title.isEmpty { p.historicalTitle = JS(title) }
        if !relNote.isEmpty { p.relationNote = JS(relNote) }

        let base = JS.object()
        base.military = JS(mil)
        base.administrative = JS(adm)
        base.diplomatic = JS(dip)
        base.charisma = JS(cha)
        p.base = base
        p.traits = .array(traitsArr.map { JS($0) })
        p.childrenIds = .array()
        p.roles = .array()
        p.pastRoles = .array()

        let ident = JS.object()
        ident.cultureId = JS(culture)
        ident.given = JS(given)
        ident.house = JS(surname)
        ident.gender = JS(gender)
        ident.name = JS(name)
        ident.regnalName = JS(given)
        ident.polityAtAccession = JS(polity)
        ident.religionId = JS(religion)
        if !title.isEmpty { ident.titleAtAccession = JS(title) }
        ident.mode = JS("historical-roster")
        ident.sourceKey = JS("person/\(culture)/historical/\(pid)")
        p.identity = ident

        setBirthForAge(r, p, age: age, spec: specJS)

        let key = String(pid)
        if !r.kin.isNull && !r.kin.persons.isNull {
            r.kin.persons[key] = p
        }
        if !r.people.isNull && !r.people.persons.isNull {
            let pp = JS.object()
            pp.id = JS(pid)
            pp.stateId = JS(stateId)
            pp.nationId = JS(nationId)
            pp.rulerId = .null
            pp.name = JS(name)
            pp.family = JS(surname)
            pp.alive = JS(true)
            pp.recordedDay = r.world.day.clone()
            pp.base = base.clone()
            pp.traits = p.traits.clone()
            r.people.persons[key] = pp
        }
        if familyId > 0, !r.kin.isNull, !r.kin.families[String(familyId)].isNull {
            let fam = r.kin.families[String(familyId)]
            if fam.memberIds.isNull { fam.memberIds = .array() }
            if !fam.memberIds.asArray.contains(where: { $0.asInt == pid }) {
                fam.memberIds.push(JS(pid))
            }
        }
        return p
    }

    private static func applyFounder(
        _ r: JS,
        nationId: String,
        stateId: Int,
        rulingFamilyId: Int,
        culture: String,
        religion: String,
        polity: String,
        spec: HistoricalPersonSpec,
        power: HistoricalPowerSpec,
        nowDay: Double,
        fixedEraName: String? = nil
    ) -> Int {
        let lid = r.people.isNull ? 0 : (r.people.nations[nationId].leaderId.safeOptionalInt ?? 0)
        var person = lid > 0 ? People.person(r, lid) : nil
        if person == nil {
            let created = materializePerson(
                r,
                specJS: serializePerson(spec),
                nationId: nationId,
                stateId: stateId,
                familyId: rulingFamilyId > 0 ? rulingFamilyId : stateId,
                culture: culture,
                religion: religion,
                polity: polity
            )
            person = created
            if !r.people.isNull { r.people.nations[nationId].leaderId = created.id.clone() }
        }
        guard let p = person else { return 0 }
        let pid = p.id.asInt
        let pidKey = String(pid)

        p.firstName = JS(spec.given)
        p.lastName = JS(spec.surname)
        p.gender = JS(spec.gender)
        p.cultureName = JS(culture)
        p.religionId = JS(religion)
        p.isAlive = JS(true)
        p.isHistoricallyImportant = JS(true)
        p.historicalTitle = JS(spec.title)
        if !spec.relationNote.isEmpty { p.relationNote = JS(spec.relationNote) }
        if rulingFamilyId > 0 {
            p.familyId = JS(rulingFamilyId)
            p.originalFamilyId = JS(rulingFamilyId)
            let rFam = r.kin.families[String(rulingFamilyId)]
            if !rFam.isNull {
                rFam.headId = JS(pid)
                if !rFam.memberIds.asArray.contains(where: { $0.asInt == pid }) {
                    rFam.memberIds.push(JS(pid))
                }
            }
        }

        if p.base.isNull { p.base = .object() }
        p.base.military = JS(spec.military)
        p.base.administrative = JS(spec.administrative)
        p.base.diplomatic = JS(spec.diplomatic)
        p.base.charisma = JS(spec.charisma)
        p.traits = .array(spec.traits.map { JS($0) })
        setBirthForAge(r, p, age: spec.age, spec: serializePerson(spec))

        let ident = p.identity.isNull ? JS.object() : p.identity
        ident.cultureId = JS(culture)
        ident.given = JS(spec.given)
        ident.house = JS(spec.surname)
        ident.gender = JS(spec.gender)
        ident.name = JS(spec.name)
        ident.regnalName = JS(spec.given)
        ident.polityAtAccession = JS(polity)
        ident.religionId = JS(religion)
        ident.titleAtAccession = JS(spec.title)
        ident.mode = JS("historical-roster")
        p.identity = ident

        if p.roles.isArray {
            var updated = false
            for role in p.roles.asArray where role.nativeKind.optionalString == "leader" {
                role.title = JS(spec.title)
                role.stateId = JS(stateId)
                updated = true
            }
            if !updated {
                p.roles.push(People.leaderRole(r, p, title: spec.title))
            }
        } else {
            p.roles = .array([People.leaderRole(r, p, title: spec.title)])
        }

        if !r.people.isNull && !r.people.persons.isNull {
            let pp = r.people.persons[pidKey]
            if !pp.isNull {
                pp.name = JS(spec.name)
                pp.family = JS(spec.surname)
                pp.alive = JS(true)
                pp.base = p.base.clone()
                pp.traits = p.traits.clone()
            }
        }

        let termDays = Double(power.isLifetimeRuler ? 40 : max(4, power.termYears)) * 365.0
        if !r.chronicle.isNull && !r.chronicle.leaders.isNull {
            let hist = r.chronicle.leaders[nationId]
            if hist.isArray, let reign = hist.asArray.last {
                reign.name = JS(spec.name)
                reign.family = JS(spec.surname)
                reign.regnalName = JS(spec.given)
                reign.endedDay = .null
                reign.termEndDay = JS(nowDay + termDays)
                if let rid = reign.id.optionalString, !r.civilization.isNull && !r.civilization.rulers.isNull {
                    r.civilization.rulers[rid] = ident.clone()
                    if !r.sovereignty.isNull && !r.sovereignty.reigns.isNull {
                        r.sovereignty.reigns[rid] = JS(pid)
                    }
                    if let eraName = fixedEraName, !eraName.isEmpty, !r.regimes.isNull {
                        if r.regimes.reignLore.isNull { r.regimes.reignLore = .object() }
                        let loreKey = "\(nationId)|\(rid)"
                        let lore = r.regimes.reignLore[loreKey].isNull ? JS.object() : r.regimes.reignLore[loreKey]
                        lore.era = JS(eraName)
                        r.regimes.reignLore[loreKey] = lore
                    }
                }
            }
        }

        // 同步开篇史册条目的领袖姓名
        if !r.chronicle.isNull && r.chronicle.entries.isArray {
            for e in r.chronicle.entries.asArray where e.kind.optionalString == "founding" {
                if e.nationIds.isArray && e.nationIds.asArray.contains(where: { $0.optionalString == nationId }) {
                    if e.people.isArray && e.people.length > 0 {
                        e.people[0].name = JS(spec.name)
                        e.people[0].regnalName = JS(spec.given)
                    }
                }
            }
        }

        return pid
    }

    /// 将非史实随机生成的家族/旁系/配偶成员 100% 重塑为本国纯正文化姓名，彻底根治「日本派系里混进外国人」与「日本皇室全员无外姓皇后」问题。
    private static func relocalizeMember(
        _ r: JS,
        personId mid: Int,
        culture: String,
        religion: String,
        familySurname: String,
        isImperialNoSurname: Bool,
        isMarriedInSpouse: Bool = false,
        isCollateral: Bool = false,
        seed: String
    ) {
        guard let m = People.person(r, mid) else { return }
        if m.source.optionalString == "historical-roster" || m.isHistoricallyImportant.isTruthy {
            m.cultureName = JS(culture)
            m.religionId = JS(religion)
            return
        }
        let gender = m.gender.asInt == 1 ? 1 : 0
        let givenPool = NamingCatalog.givenNames(r, culture: culture, gender: gender)
        let housePool = (isImperialNoSurname && culture == "japanese")
            ? NamingCatalog.japaneseImperialConsortHouses
            : NamingCatalog.houseNames(r, culture: culture)
        let h1 = Opening.hash("\(seed)|g|\(mid)")
        let h2 = Opening.hash("\(seed)|h|\(mid)")
        let spouseFlag = isMarriedInSpouse || !m.natalSurname.isNull
        let newGiven: String = {
            if isImperialNoSurname && culture == "japanese" && !spouseFlag {
                return MonarchLore.japaneseImperialGivenName(seed: "\(seed)|imp|\(mid)", female: gender == 1)
            }
            if !givenPool.isEmpty { return givenPool[Int(h1 % UInt32(givenPool.count))] }
            return m.firstName.optionalString ?? "明"
        }()
        let nativeHouse: String = {
            if spouseFlag {
                let filtered = housePool.filter { $0 != familySurname }
                let pickPool = filtered.isEmpty ? housePool : filtered
                if !pickPool.isEmpty { return pickPool[Int(h2 % UInt32(pickPool.count))] }
                return familySurname
            }
            if isImperialNoSurname { return "" }
            if !familySurname.isEmpty { return familySurname }
            return housePool.isEmpty ? "" : housePool[Int(h2 % UInt32(housePool.count))]
        }()
        let fullName = (isImperialNoSurname && !spouseFlag)
            ? newGiven
            : NamingCatalog.formatPerson(culture: culture, given: newGiven, house: nativeHouse, gender: gender)
        m.firstName = JS(newGiven)
        m.lastName = JS(nativeHouse)
        if spouseFlag && !nativeHouse.isEmpty { m.natalSurname = JS(nativeHouse) }
        if isImperialNoSurname && isCollateral && !spouseFlag {
            let miyake = NamingCatalog.japaneseImperialMiyake
            m.imperialBranch = JS(miyake[Int(h2 % UInt32(miyake.count))])
        }
        m.cultureName = JS(culture)
        m.religionId = JS(religion)
        let ident = m.identity.isNull ? JS.object() : m.identity
        ident.cultureId = JS(culture)
        ident.given = JS(newGiven)
        ident.house = JS(nativeHouse)
        ident.gender = JS(gender)
        ident.name = JS(fullName)
        ident.religionId = JS(religion)
        m.identity = ident
        if !r.people.isNull && !r.people.persons.isNull {
            let pp = r.people.persons[String(mid)]
            if !pp.isNull {
                pp.name = JS(fullName)
                pp.family = JS(nativeHouse)
            }
        }
    }

    private static func applyFamilies(
        _ r: JS,
        nationId: String,
        stateId: Int,
        culture: String,
        religion: String,
        specs: [HistoricalFamilySpec],
        relations: [HistoricalFamilyRelationSpec] = [],
        provinces: [JS]
    ) -> (rulingId: Int, bySurname: [String: Int]) {
        guard !r.nobility.isNull, !r.nobility.families.isNull, !r.kin.isNull, !r.kin.families.isNull else {
            return (stateId, [:])
        }
        let rulingId = People.rulingFamilyId(r, nationId)
        let rulingKey = String(rulingId)
        let ownedProvIds = provinces.filter { $0.controller.optionalString == nationId }.map(\.id.asString)
        let fallbackHome = ownedProvIds.first ?? "p-0"
        let seed = r.world.custom.seed.optionalString ?? nationId

        let existingNonRuling = r.nobility.families.objectEntries
            .filter { $0.1.nationId.optionalString == nationId && $0.0 != rulingKey && !r.kin.families[$0.0].isNull }
            .sorted { ($0.1.influence.optionalNumber ?? 0) > ($1.1.influence.optionalNumber ?? 0) }
            .map { $0.0 }

        var bySurname = [String: Int]()
        var byLabel = [String: String]()
        var keyBySurname = [String: String]()
        var assignedRelations = [(String, Int)]()

        let rulingSpec = specs.first(where: { $0.isRuling }) ?? specs.first
        if rulingId > 0, !r.kin.families[rulingKey].isNull, let rs = rulingSpec {
            let kf = r.kin.families[rulingKey]
            let isJPImperial = culture == "japanese" && (rs.surname.isEmpty || rs.label.contains("皇室"))
            kf.surname = JS(isJPImperial ? "" : rs.surname)
            kf.label = JS(isJPImperial && rs.label.isEmpty ? "日本皇室" : rs.label)
            kf.isImperialNoSurname = JS(isJPImperial)
            kf.cultureName = JS(culture)
            if !r.nobility.families[rulingKey].isNull {
                let nf = r.nobility.families[rulingKey]
                nf.influence = JS(max(35, rs.influence))
                nf.ruling = JS(true)
                nf.religionId = JS(religion)
                nf.label = JS(rs.label)
            }
            r.nobility.rulingFamilies[nationId] = JS(rulingId)
            if !rs.surname.isEmpty {
                bySurname[rs.surname] = rulingId
                keyBySurname[rs.surname] = rulingKey
            }
            if !rs.label.isEmpty { byLabel[rs.label] = rulingKey }
            // 识别外娶/外嫁配偶（无本族父母、非家主、配偶在族内），确保日本皇室的皇后与亲王妃保留真实公卿/华族外姓！
            let headId = kf.headId.asInt
            let directIds = People.ids(kf.memberIds)
            let directSet = Set(directIds)
            var marriedInSet = Set<Int>()
            for pid in directIds {
                guard pid != headId, !marriedInSet.contains(pid), let p = People.person(r, pid) else { continue }
                let sid = p.spouseId.asInt
                guard sid > 0, directSet.contains(sid), p.fatherId.asInt == 0, p.motherId.asInt == 0 else { continue }
                if sid == headId || (sid < pid && !marriedInSet.contains(sid)) {
                    marriedInSet.insert(pid)
                }
            }
            // 100% 清洗并本土文化化宗室全部直系、配偶与旁系成员，绝不残留任何异族名字
            for mid in directIds {
                relocalizeMember(r, personId: mid, culture: culture, religion: religion, familySurname: rs.surname, isImperialNoSurname: isJPImperial, isMarriedInSpouse: marriedInSet.contains(mid), isCollateral: false, seed: "\(seed)/\(rulingKey)")
            }
            for mid in People.ids(kf.collateralMemberIds) {
                relocalizeMember(r, personId: mid, culture: culture, religion: religion, familySurname: rs.surname, isImperialNoSurname: isJPImperial, isMarriedInSpouse: false, isCollateral: true, seed: "\(seed)/\(rulingKey)")
            }
        }

        let nonRulingSpecs = specs.filter { !$0.isRuling }
        for (idx, fs) in nonRulingSpecs.enumerated() {
            let famKey: String
            let famId: Int
            if idx < existingNonRuling.count {
                famKey = existingNonRuling[idx]
                famId = Int(famKey) ?? 0
            } else {
                famId = allocateFamilyId(r)
                famKey = String(famId)
                let kf = JS.object()
                kf.id = JS(famId)
                kf.surname = JS(fs.surname)
                kf.label = JS(fs.label)
                kf.cultureName = JS(culture)
                kf.nationId = JS(nationId)
                kf.stateId = JS(stateId)
                kf.headId = JS(0)
                kf.heirId = JS(0)
                kf.allowFemaleInheritance = JS(false)
                kf.memberIds = .array()
                kf.collateralMemberIds = .array()
                r.kin.families[famKey] = kf

                let homeProv = ownedProvIds.isEmpty ? fallbackHome : ownedProvIds[idx % ownedProvIds.count]
                let nf = JS.object()
                nf.nationId = JS(nationId)
                nf.ruling = JS(false)
                nf.homeProvinceId = JS(homeProv)
                nf.originalHomeProvinceId = JS(homeProv)
                nf.controlledProvinces = .array()
                nf.influence = JS(max(18, fs.influence))
                nf.wealth = JS(120)
                nf.extendedMembers = JS(35)
                nf.religionId = JS(religion)
                nf.foundingTime = JS(0)
                nf.updateDay = JS(1)
                nf.totalEnemyDestroyed = JS(0)
                nf.totalProvincesConquered = JS(0)
                nf.rallyCooldown = JS(0)
                nf.historicalClaims = .object()
                nf.historicalStateIds = .array()
                nf.lastRulingTime = .object()
                nf.rulingDuration = .object()
                nf.stateResidenceMonths = .object()
                nf.label = JS(fs.label)
                r.nobility.families[famKey] = nf
            }

            let kf = r.kin.families[famKey]
            let nf = r.nobility.families[famKey]
            if !kf.isNull {
                kf.surname = JS(fs.surname)
                kf.label = JS(fs.label)
                kf.cultureName = JS(culture)
                let fHead = kf.headId.asInt
                let fDirect = People.ids(kf.memberIds)
                let fSet = Set(fDirect)
                var fSpouses = Set<Int>()
                for pid in fDirect {
                    guard pid != fHead, !fSpouses.contains(pid), let p = People.person(r, pid) else { continue }
                    let sid = p.spouseId.asInt
                    guard sid > 0, fSet.contains(sid), p.fatherId.asInt == 0, p.motherId.asInt == 0 else { continue }
                    if sid == fHead || (sid < pid && !fSpouses.contains(sid)) { fSpouses.insert(pid) }
                }
                for mid in fDirect {
                    relocalizeMember(r, personId: mid, culture: culture, religion: religion, familySurname: fs.surname, isImperialNoSurname: false, isMarriedInSpouse: fSpouses.contains(mid), isCollateral: false, seed: "\(seed)/\(famKey)")
                }
                for mid in People.ids(kf.collateralMemberIds) {
                    relocalizeMember(r, personId: mid, culture: culture, religion: religion, familySurname: fs.surname, isImperialNoSurname: false, isMarriedInSpouse: false, isCollateral: true, seed: "\(seed)/\(famKey)")
                }
            }
            if !nf.isNull {
                nf.influence = JS(max(18, fs.influence))
                nf.ruling = JS(false)
                nf.religionId = JS(religion)
                nf.label = JS(fs.label)
            }
            if famId > 0 {
                if !fs.surname.isEmpty {
                    // 名录存在两个同姓世家时，不能按排列顺序选一个。
                    bySurname[fs.surname] = bySurname[fs.surname] == nil ? famId : 0
                    keyBySurname[fs.surname] = famKey
                }
                if !fs.label.isEmpty { byLabel[fs.label] = famKey }
                assignedRelations.append((famKey, fs.relationToRuler))
            }
        }

        // 彻底清除多余的随机生成家族及其孤立成员，并把封地归还宗室（根治历史大国凭空冒出陌生异族家族的问题）
        if nonRulingSpecs.count < existingNonRuling.count {
            let rulingNoble = r.nobility.families[rulingKey]
            let leaderPid = r.people.isNull ? -1 : (r.people.nations[nationId].leaderId.safeOptionalInt ?? -1)
            for extraKey in existingNonRuling[nonRulingSpecs.count...] {
                if let nf = r.nobility.families[extraKey].isNull ? nil : r.nobility.families[extraKey], !rulingNoble.isNull {
                    for prov in nf.controlledProvinces.asArray {
                        if !rulingNoble.controlledProvinces.asArray.contains(where: { $0.asString == prov.asString }) {
                            rulingNoble.controlledProvinces.push(prov.clone())
                        }
                    }
                }
                let kf = r.kin.families[extraKey]
                if !kf.isNull {
                    for mid in People.ids(kf.memberIds) + People.ids(kf.collateralMemberIds) where mid != leaderPid {
                        let mKey = String(mid)
                        if let person = People.person(r, mid), person.isHistoricallyImportant.isTruthy { continue }
                        r.kin.persons.delete(mKey)
                        if !r.people.isNull && !r.people.persons.isNull { r.people.persons.delete(mKey) }
                        if !r.life.isNull && !r.life.persons.isNull { r.life.persons.delete(mKey) }
                    }
                }
                r.kin.families.delete(extraKey)
                r.nobility.families.delete(extraKey)
                if !r.nobility.relations.isNull {
                    r.nobility.relations.delete(extraKey)
                    for (_, row) in r.nobility.relations.objectEntries {
                        row.delete(extraKey)
                    }
                }
            }
        }

        // 设置与宗室/中央的对称家族关系，并写入历史剧本专属的派系宿怨与同盟（如二战日本陆海对立 −48）
        if r.nobility.relations.isNull { r.nobility.relations = .object() }
        if rulingId > 0 {
            if r.nobility.relations[rulingKey].isNull { r.nobility.relations[rulingKey] = .object() }
            for (fk, relVal) in assignedRelations where fk != rulingKey {
                let safeRel = Double(max(20, min(90, relVal)))
                if r.nobility.relations[fk].isNull { r.nobility.relations[fk] = .object() }
                r.nobility.relations[fk][rulingKey] = JS(safeRel)
                r.nobility.relations[rulingKey][fk] = JS(safeRel)
            }
        }
        for pair in relations {
            guard let ka = keyBySurname[pair.surnameA] ?? byLabel[pair.surnameA],
                  let kb = keyBySurname[pair.surnameB] ?? byLabel[pair.surnameB],
                  ka != kb else { continue }
            let val = Double(max(-85, min(90, pair.relation)))
            if r.nobility.relations[ka].isNull { r.nobility.relations[ka] = .object() }
            if r.nobility.relations[kb].isNull { r.nobility.relations[kb] = .object() }
            r.nobility.relations[ka][kb] = JS(val)
            r.nobility.relations[kb][ka] = JS(val)
        }
        let curMonth = r.nobility.month.isNull ? JS(0) : r.nobility.month.clone()
        if r.nobility.lastFamilyRebellion.isNull { r.nobility.lastFamilyRebellion = .object() }
        if r.nobility.lastCivilWar.isNull { r.nobility.lastCivilWar = .object() }
        r.nobility.lastFamilyRebellion[nationId] = curMonth
        r.nobility.lastCivilWar[nationId] = curMonth

        return (rulingId, bySurname)
    }

    private static func applyParties(_ r: JS, nationId: String, book: JS, specs: [HistoricalPartySpec]) {
        guard !specs.isEmpty else { return }
        let rawSum = specs.reduce(0) { $0 + max(1, $1.seats) }
        var normalized = specs.map { (name: $0.name, seats: max(1, Int((Double(max(1, $0.seats)) / Double(max(1, rawSum)) * 100.0).rounded()))) }
        let diff = 100 - normalized.reduce(0) { $0 + $1.seats }
        if !normalized.isEmpty {
            normalized[0].seats = max(1, normalized[0].seats + diff)
        }
        book.parties = .array(normalized.map { item in
            let o = JS.object()
            o.name = JS(item.name)
            o.seats = JS(item.seats)
            return o
        })
        book.historicalPartiesLocked = JS(true)
    }

    // The event-to-state map is initialized later in creation. Resolve the
    // canonical roster index here without depending on generated nation IDs.
    private static func preservesForeignOffice(_ scenarioID: String, _ index: Int) -> Bool {
        guard scenarioID == "cuban_1962", let scenario = HistoricalScenarios.scenario(id: scenarioID),
              scenario.nations.indices.contains(index) else { return false }
        let id = scenario.nations[index].id
        return id == "poland_1962" || id == "turkey_1962"
    }

    private static func applyNotablesAndOffices(
        _ r: JS,
        nationId: String,
        stateId: Int,
        familyIdBySurname: [String: Int],
        culture: String,
        religion: String,
        polity: String,
        book: JS,
        notables: [HistoricalPersonSpec],
        provinces: [JS],
        preserveDiplomats: Bool
    ) -> (byName: [String: Int], admirals: [JS]) {
        var byName = [String: Int]()
        var admirals = [JS]()
        var createdList = [(spec: HistoricalPersonSpec, person: JS)]()

        for spec in notables {
            let entry = serializePerson(spec)
            if let end = spec.deathYear, HistoricalEra.displayYear(r) > end { continue }
            // 官职和效忠对象独立于亲属关系。无对应家族也照常入职。
            let famId = notableFamily(r, nationId: nationId, stateId: stateId, surname: spec.surname,
                                      candidate: familyIdBySurname[spec.surname] ?? 0)
            guard eligible(r, entry) else {
                // 0 也是有效的开局结果，不让后来建立的同姓家族吸收旧名册。
                entry.rosterFamilyId = JS(famId)
                queueNotable(r, entry, nationId: nationId, stateId: stateId)
                continue
            }
            let p = materializePerson(
                r,
                specJS: entry,
                nationId: nationId,
                stateId: stateId,
                familyId: famId,
                culture: culture,
                religion: religion,
                polity: polity
            )
            let pid = p.id.asInt
            byName[spec.name] = pid
            // 摄政储君通过继任队列与政府记录关联，不能再补任地方总督或内阁大臣。
            if spec.role != "Regent" && spec.role != "Heir" { createdList.append((spec, p)) }
        }

        // 写入朝堂 posts 与合法的 r.offices47 官职（仅使用 Offices.defs 的 5 个合法键）
        if book.posts.isNull { book.posts = .object() }
        let officeBook = r.offices47.isNull ? JS.null : Offices.book(r, nationId)
        if !officeBook.isNull {
            officeBook.assignments = .array()
        }
        let ctx = Offices.context(r, nationId)
        let activeWars = Offices.wars(r, nationId)
        let ownedProvIndices = provinces.enumerated().compactMap { $0.element.controller.optionalString == nationId ? $0.offset + 1 : nil }

        // 城濮各军将佐与告急使按任务入列，不把其他军将挪作地方官。
        let scenarioID = r.regimes.historicalScenarioId.optionalString ?? ""
        let keepMilitaryRoles = ["chunqiu_632bce", "hanwu_133bce", "zhanguo_260bce",
                                 "jiawu_1894", "china_1931", "ww1_1914", "ww2_eve_1936",
                                 "ww2_europe_1939"].contains(scenarioID)
        let preserveSpecialists = keepMilitaryRoles || scenarioID == "napoleon_1812"
        var chancellorFilled = false
        var stewardFilled = false
        var marshalFilled = false
        var centralHolders = Set<Int>()
        var governorHolders = Set<Int>()
        var warCmdIndex = 0
        var govProvIndex = 0
        var extraGuardSet = false
        var extraFrontierSet = false

        func assignCentral(_ office: String, _ pid: Int) -> Bool {
            guard !officeBook.isNull, !centralHolders.contains(pid), !governorHolders.contains(pid) else { return false }
            Offices.appoint(ctx, office, 0, stateId, pid)
            centralHolders.insert(pid)
            return true
        }
        func assignGovernor(_ pid: Int) {
            guard !officeBook.isNull, !centralHolders.contains(pid), !governorHolders.contains(pid), govProvIndex < ownedProvIndices.count else { return }
            let scopeId = ownedProvIndices[govProvIndex]
            govProvIndex += 1
            Offices.appoint(ctx, "Governor", 1, scopeId, pid)
            governorHolders.insert(pid)
        }

        // 第一轮：优先就位中央三公（Chancellor / Steward / Marshal）与战区统帅（WarCommander）与提督
        for (spec, p) in createdList {
            let pid = p.id.asInt
            switch spec.role {
            case "Chancellor":
                if !chancellorFilled && assignCentral("Chancellor", pid) {
                    chancellorFilled = true
                    book.posts["personnel"] = JS(pid)
                    book.premierSeen = JS(pid)
                } else if !stewardFilled && assignCentral("Steward", pid) {
                    stewardFilled = true
                    book.posts["revenue"] = JS(pid)
                } else {
                    assignGovernor(pid)
                }
            case "Treasurer":
                if !stewardFilled && assignCentral("Steward", pid) {
                    stewardFilled = true
                    book.posts["revenue"] = JS(pid)
                    book.posts["treasury"] = JS(pid)
                } else if !chancellorFilled && assignCentral("Chancellor", pid) {
                    chancellorFilled = true
                    book.posts["personnel"] = JS(pid)
                } else {
                    assignGovernor(pid)
                }
            case "WarCommander":
                if !marshalFilled && assignCentral("Marshal", pid) {
                    marshalFilled = true
                    book.posts["war"] = JS(pid)
                } else {
                    if !extraGuardSet { book.posts["guard"] = JS(pid); extraGuardSet = true }
                    else if !extraFrontierSet { book.posts["frontier"] = JS(pid); extraFrontierSet = true }
                    if !keepMilitaryRoles { assignGovernor(pid) }
                }
                if !officeBook.isNull && warCmdIndex < activeWars.count {
                    Offices.appoint(ctx, "WarCommander", 2, activeWars[warCmdIndex].scopeId, pid)
                    warCmdIndex += 1
                }
            case "Admiral":
                let skill = SeaDominion.AdmiralSkill.pick(traits: spec.traits, military: Double(spec.military), seed: pid)
                let bonus = max(10, min(35, Int((Double(spec.military) - 55.0) * 0.65 + 14.0)))
                let adm = JS.object()
                adm.name = JS(spec.name)
                adm.personId = JS(pid)
                adm.military = JS(spec.military)
                adm.skill = JS(skill.rawValue)
                adm.bonus = JS(bonus)
                adm.title = JS(spec.title)
                admirals.append(adm)
                if book.posts["admiral"].isNull { book.posts["admiral"] = JS(pid) }
                if preserveSpecialists { continue }
                if !marshalFilled && assignCentral("Marshal", pid) {
                    marshalFilled = true
                    book.posts["war"] = JS(pid)
                } else {
                    assignGovernor(pid)
                }
            case "Diplomat":
                if book.posts["rites"].isNull { book.posts["rites"] = JS(pid) }
                if book.posts["envoy"].isNull { book.posts["envoy"] = JS(pid) }
                if preserveSpecialists || preserveDiplomats { continue }
                if !chancellorFilled && assignCentral("Chancellor", pid) {
                    chancellorFilled = true
                    book.posts["personnel"] = JS(pid)
                } else if !stewardFilled && assignCentral("Steward", pid) {
                    stewardFilled = true
                    book.posts["revenue"] = JS(pid)
                } else {
                    assignGovernor(pid)
                }
            default:
                assignGovernor(pid)
            }
        }

        // 第二轮：若中央三公仍有空位，从未任中央官的名臣中按适配度补齐
        if preserveSpecialists || preserveDiplomats {
            createdList.removeAll {
                (preserveSpecialists && $0.spec.role == "Admiral") || $0.spec.role == "Diplomat" || (keepMilitaryRoles && $0.spec.role == "WarCommander")
            }
        }
        if !chancellorFilled, let cand = createdList.first(where: { !centralHolders.contains($0.person.id.asInt) && !governorHolders.contains($0.person.id.asInt) }) {
            if assignCentral("Chancellor", cand.person.id.asInt) {
                chancellorFilled = true
                book.posts["personnel"] = cand.person.id.clone()
            }
        }
        if !stewardFilled, let cand = createdList.first(where: { !centralHolders.contains($0.person.id.asInt) && !governorHolders.contains($0.person.id.asInt) }) {
            if assignCentral("Steward", cand.person.id.asInt) {
                stewardFilled = true
                book.posts["revenue"] = cand.person.id.clone()
            }
        }
        if !marshalFilled, let cand = createdList.first(where: { !centralHolders.contains($0.person.id.asInt) && !governorHolders.contains($0.person.id.asInt) }) {
            if assignCentral("Marshal", cand.person.id.asInt) {
                marshalFilled = true
                book.posts["war"] = cand.person.id.clone()
            }
        }

        return (byName, admirals)
    }

    private static func attachAdmiralsToExistingFleets(_ r: JS, nationId: String, admirals: [JS]) {
        guard !admirals.isEmpty else { return }
        let fleets = Naval.fleets(r).filter { $0.nationId.optionalString == nationId && $0.status.optionalString != "lost" }
        guard !fleets.isEmpty else { return }
        for (idx, fl) in fleets.enumerated() {
            let adm = admirals[idx % admirals.count]
            _ = MaritimeWarfare.fleetMeta(r, fleet: fl)
            let fid = fl.id.asString
            let rec = r.regimes.fleetMeta[fid]
            if !rec.isNull {
                rec.admiralName = adm.name.clone()
                rec.admiralBonus = adm.bonus.clone()
                rec.admiralSkill = adm.skill.clone()
            }
        }
    }

}
