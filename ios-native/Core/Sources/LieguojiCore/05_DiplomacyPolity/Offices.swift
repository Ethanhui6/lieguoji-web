import Foundation

/// System.Random(int) as the original ships it (native-economy/dotnet-random): Knuth's subtractive generator.
struct DotNetRandom {
    static let mbig: Int32 = 2147483647, mseed: Int32 = 161803398
    var seed = [Int32](repeating: 0, count: 56), inext = 0, inextp = 21
    init(_ value: Int32) {
        let subtraction = value == Int32.min ? DotNetRandom.mbig : abs(value)
        var mj = DotNetRandom.mseed &- subtraction, mk: Int32 = 1
        seed[55] = mj
        for i in 1..<55 { let ii = (21 * i) % 55; seed[ii] = mk; mk = mj &- mk; if mk < 0 { mk = mk &+ DotNetRandom.mbig }; mj = seed[ii] }
        for _ in 1..<5 { for i in 1..<56 { seed[i] = seed[i] &- seed[1 + (i + 30) % 55]; if seed[i] < 0 { seed[i] = seed[i] &+ DotNetRandom.mbig } } }
    }
    mutating func nextDouble() -> Double {
        var a = inext + 1, b = inextp + 1
        if a >= 56 { a = 1 }; if b >= 56 { b = 1 }
        var v = seed[a] &- seed[b]
        if v == DotNetRandom.mbig { v -= 1 }
        if v < 0 { v = v &+ DotNetRandom.mbig }
        seed[a] = v; inext = a; inextp = b
        return Double(v) * (1 / Double(DotNetRandom.mbig))
    }
}

extension Nobility {
    // MARK: Family relations (civilization47-nobility-relations)
    static func relation(_ r: JS, _ aId: String, _ bId: String, bounded: Bool = true) -> Double {
        let n = r.nobility, a = n.families[aId], b = n.families[bId], ka = r.kin.families[aId], kb = r.kin.families[bId]
        if a.isNull || b.isNull || ka.isNull || kb.isNull || aId == bId || ka.stateId.asInt != kb.stateId.asInt { return 0 }
        let stored = n.relations[aId][bId].optionalNumber ?? 0
        var v = f(marriageConnection(r, aId, bId) + 0)
        if ka.cultureName.optionalString != kb.cultureName.optionalString { v = f(v - 20) }
        v = f(v + (a.religionId.optionalString == b.religionId.optionalString ? 10 : -15))
        var x = f(geography(r, aId, bId) + v); x = f(x + powerGap(r, aId, bId))
        if let head = People.person(r, kb.headId.asInt), head.isAlive.asBool {
            x = f(f(f(People.skills(head).charisma - 50) * f(0.5)) + x)
            for name in (head.traits.isNull ? [] : head.traits.asArray.map(\.asString)) where name == "SocialButterfly" {
                let bonus = f(trait(name)?.relationshipBonus.optionalNumber ?? 0)
                if bonus > 0 { x = f(x + bonus); break }
            }
        }
        let total = f(stored + x)
        return bounded ? (-100 > total ? -100 : total > 100 ? 100 : total) : total
    }
    static func marriageConnection(_ r: JS, _ aId: String, _ bId: String) -> Double {
        if aId == bId { return 0 }
        var best = 0.0
        for (own, other) in [(aId, bId), (bId, aId)] {
            for id in r.kin.families[own].memberIds.asArray.map(\.asInt) {
                guard let m = People.person(r, id), m.isAlive.asBool, m.spouseId.asInt != 0, let s = People.person(r, m.spouseId.asInt), s.isAlive.asBool else { continue }
                if String(s.originalFamilyId.asInt > 0 ? s.originalFamilyId.asInt : s.familyId.asInt) != other { continue }
                best = max(best, m.marriageType.asInt == 1 || s.marriageType.asInt == 1 ? 5 : 10)
            }
        }
        return f(best)
    }
    static func geography(_ r: JS, _ aId: String, _ bId: String) -> Double {
        let n = r.nobility, a = n.families[aId].controlledProvinces.asArray.map(\.asString), b = n.families[bId].controlledProvinces.asArray.map(\.asString)
        if a.isEmpty || b.isEmpty { return 0 }
        let scale = r.scale.optionalNumber ?? .nan
        let idxById = RunWindow.provinceIndexById(r)
        let provs = r.world.provinces.asArray
        var sum = 0.0, count = 0
        for p in a.prefix(3) { for q in b.prefix(3) {
            var d: Double
            if let pi = idxById[p], pi < provs.count, let qi = idxById[q], qi < provs.count {
                let u = provs[pi].center, w = provs[qi].center
                d = f(f(jsHypot(f(u.x.asNumber / scale - w.x.asNumber / scale), f(u.y.asNumber / scale - w.y.asNumber / scale))) / 5)
                d = 1 > d ? 1 : d > 20 ? 20 : d
            } else { d = 1000 }
            sum = f(sum + d); count += 1
        } }
        let mean = f(sum / Double(count))
        return mean < 10 ? 5 : mean > 30 ? -10 : 0
    }
    static func powerGap(_ r: JS, _ aId: String, _ bId: String) -> Double {
        let n = r.nobility, a = n.families[aId], b = n.families[bId]
        let sa = f(People.warMerit(a) + People.strength(a)), sb = f(People.warMerit(b) + People.strength(b))
        let ratio = f(max(sa, sb) / max(1, min(sa, sb)))
        return ratio > 10 ? -25 : ratio > 5 ? -15 : ratio > 3 ? -10 : ratio > 2 ? -5 : -3
    }
}

/// Government offices (civilization47-offices): Chancellor, Steward and Marshal, a governor per
/// province and a war commander per war, filled by the original GovernmentOfficeAI each month and
/// reviewed once a year, with their income, rebellion and leadership effects.
public enum Offices {
    static let f = Native.fr
    struct Def { let w: (Double, Double, Double, Double); let category: Int; let economic: Double; let rebellion: Double }
    static let defs: [String: Def] = [
        "Chancellor": Def(w: (0.45, 0.05, 0.3, 0.2), category: 0, economic: 0.06, rebellion: 0),
        "Steward": Def(w: (0.65, 0.05, 0.15, 0.15), category: 0, economic: 0.08, rebellion: 0),
        "Marshal": Def(w: (0.2, 0.6, 0.05, 0.15), category: 0, economic: 0, rebellion: 0),
        "Governor": Def(w: (0.5, 0.1, 0.2, 0.2), category: 1, economic: 0.08, rebellion: 0.15),
        "WarCommander": Def(w: (0.1, 0.65, 0.05, 0.2), category: 2, economic: 0, rebellion: 0),
    ]
    static let central = ["Chancellor", "Steward", "Marshal"]
    static let replacement: [String: Int] = ["Kingdom": 18, "Empire": 18, "Federation": 12, "Republic": 12, "Tribal": 15, "Theocracy": 18]
    static func fnv(_ h: UInt32, _ v: UInt32) -> UInt32 { (h ^ v) &* 0x1000193 }
    static func fnvStart(_ v: UInt32) -> UInt32 { (v ^ 0x811c9dc5) &* 0x1000193 }
    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { lo > v ? lo : v > hi ? hi : v }

    struct HolderSlot {
        let office: String
        let category: Int
        let scopeId: Int
    }
    struct Ctx {
        let r: JS
        let nationId: String
        let stateId: Int
        let governance: Double
        let leaderId: Int
        let rulingFamily: String?
        var relations = [String: Double]()
        var eligibleLoaded = false
        var eligiblePersons: [JS] = []
        var assignmentsLoaded = false
        var byHolder = [Int: [HolderSlot]]()
        var heldByFamily = [Int: Int]()
        var nationCivLoaded = false
        var nationPolity: String? = nil
        var nationCulture: String? = nil
        var nationReligion: String? = nil
        /// v39.0.8：同月同 `Ctx` 内多空缺（如 4 个 Governor）复用单人静态底座分，消除重复 skills/family/traits/fnv/JS 查表。
        struct PersonScoreBase {
            let pid: Int
            let fid: Int
            let fidStr: String?
            let fam: JS?
            let weightComp: Double
            let cr: Double
            let gov: Double
            let traits: Double
            let gender: Double
            let noise: Double
            let baseFam: Double
        }
        var scoreBaseByOffice = [String: [Int: PersonScoreBase]]()
    }
    private static func ensureAssignments(_ ctx: inout Ctx) {
        if ctx.assignmentsLoaded { return }
        ctx.assignmentsLoaded = true
        let list = book(ctx.r, ctx.nationId).assignments.asArray
        var bh = [Int: [HolderSlot]](minimumCapacity: list.count)
        var hf = [Int: Int]()
        for a in list {
            let hid = a.fieldInt("holderId")
            let oid = a.fieldString("officeId")
            let scId = a.fieldInt("scopeId")
            let cat = defs[oid]!.category
            bh[hid, default: []].append(HolderSlot(office: oid, category: cat, scopeId: scId))
            if let h = People.person(ctx.r, hid) {
                let fid = h.fieldInt("familyId")
                if fid > 0 { hf[fid, default: 0] += 1 }
            }
        }
        ctx.byHolder = bh
        ctx.heldByFamily = hf
    }
    private static func ensureNationCiv(_ ctx: inout Ctx) {
        if ctx.nationCivLoaded { return }
        ctx.nationCivLoaded = true
        let nation = ctx.r.civilization.nations[ctx.nationId]
        ctx.nationPolity = nation.polity.optionalString
        ctx.nationCulture = nation.cultureId.optionalString
        ctx.nationReligion = nation.religionId.optionalString
    }
    static func stateId(_ r: JS, _ nation: String) -> Int { r.people.nations[nation].id.safeOptionalInt ?? 0 }
    static func book(_ r: JS, _ nation: String) -> JS {
        if r.offices47.nations[nation].isNull { let b = JS.object(); b.assignments = .array(); b.reviewYear = JS(-1); r.offices47.nations[nation] = b }
        return r.offices47.nations[nation]
    }
    static func validHolder(_ p: JS?, _ stateId: Int) -> Bool { guard let p else { return false }; return p.isAlive.asBool && p.stateId.asInt == stateId }
    static func wars(_ r: JS, _ nation: String, soa existingSoA: WorldSoA? = nil) -> [(enemy: String, scopeId: Int)] {
        if let soa = existingSoA, let ni = soa.nationIndex[nation] {
            if soa.warCount == 0 || ni >= soa.hasAnyWar.count || soa.hasAnyWar[ni] == 0 { return [] }
        }
        return (r.world.statecraft.relations.isNull ? [] : r.world.statecraft.relations.asArray).filter { $0.fieldString("status") == "war" && ($0.fieldString("a") == nation || $0.fieldString("b") == nation) }
            .map { x in let enemy = x.fieldString("a") == nation ? x.fieldString("b") : x.fieldString("a"); return (enemy, stateId(r, enemy)) }.filter { $0.scopeId > 0 }
    }
    static func atWar(_ r: JS, _ nation: String, _ scopeId: Int) -> Bool { wars(r, nation).contains { $0.scopeId == scopeId } }
    static func revise(_ r: JS) { r.offices47.revision = JS(r.offices47.revision.asNumber + 1) }

    public static func governance(_ r: JS, _ nation: String) -> Double {
        if let custom = r.regimes.governance[nation].optionalNumber { return min(1, max(0, custom)) }
        let leaderId = r.people.nations[nation].leaderId
        var acumen = 25.0
        if !leaderId.isNull, let leader = People.person(r, leaderId.asInt), validHolder(leader, stateId(r, nation)) {
            let s = People.skills(leader); acumen = f(f(s.administrative * f(0.6)) + f(s.charisma * f(0.4)))
        }
        let destiny = clamp(f(f(r.destiny.nations[nation].destiny.optionalNumber ?? 0) / 100), 0, 1), a = clamp(f(acumen / 100), 0, 1)
        // App worlds: half the ruler's acumen, half the state's fortune. The original's scale reads 0 for
        // any state of ordinary fortune, which said nothing and left corruption at its worst everywhere.
        let value = r.regimes.enabled.isTruthy ? clamp(f(f(a * f(0.5)) + f(destiny * f(0.5))), 0, 1) : clamp(f(f(f(f(a * f(0.45)) + f(destiny * f(0.55))) - f(0.45)) / f(0.4)), 0, 1)
        // 变法 (app rules): a reformer's successful reform holds for his reign.
        let reform = r.regimes.reform[nation]
        if !leaderId.isNull, let bonus = reform.bonus.optionalNumber, bonus > 0, reform.leader.optionalNumber == leaderId.asNumber { return clamp(value + bonus, 0, 1) }
        return value
    }
    static func context(_ r: JS, _ nation: String) -> Ctx {
        let ruling = r.nobility.rulingFamilies[nation].safeOptionalInt ?? 0
        let leader = r.people.nations[nation].leaderId
        let sid = stateId(r, nation)
        // v27.0.0：惰性筛选本国适龄活口（仅在真正有缺额调用 candidates 时扫描 kin.persons，消除 95%+ 满编月度与年审的全图 3,000+ 人物空扫！）
        return Ctx(r: r, nationId: nation, stateId: sid, governance: governance(r, nation), leaderId: leader.isNull ? 0 : leader.asInt,
                   rulingFamily: ruling > 0 && r.nobility.families.has(String(ruling)) ? String(ruling) : nil)
    }
    private struct OfficeSlotKey: Hashable {
        let office: String
        let scopeId: Int
    }
    private struct NationAssignmentIndex {
        let listRef: WeakBox<JS>
        let count: Int
        let holders: [OfficeSlotKey: Int]
    }
    private static let holderCacheLock = NSLock()
    private static var holderCacheWorld: WeakBox<JS>? = nil
    private static var holderCacheRev: Double = -1
    private static var holderCacheByNation: [String: NationAssignmentIndex] = [:]
    /// v38.8.0：按 `(world, day, tick, personCount, nationCount, peopleRev, nobilityRev)` 单次遍历预分组各国适龄活口，
    /// 将 `ps.off` 月度空缺补员从 O(N × P) 全图人物重复扫描降至 O(P)，且与原顺序/排序结果逐字节一致。
    private static var eligibleCacheWorld: WeakBox<JS>? = nil
    private static var eligibleCacheDay: Int = -1
    private static var eligibleCacheTick: Int = -1
    private static var eligibleCacheCount: Int = -1
    private static var eligibleCacheNations: Int = -1
    private static var eligibleCachePeopleRev: Double = -1
    private static var eligibleCacheNobRev: Double = -1
    private static var eligibleCacheByState: [Int: [JS]] = [:]

    static func clearCache() {
        holderCacheLock.lock()
        holderCacheWorld = nil
        holderCacheRev = -1
        holderCacheByNation.removeAll(keepingCapacity: false)
        eligibleCacheWorld = nil
        eligibleCacheDay = -1
        eligibleCacheTick = -1
        eligibleCacheCount = -1
        eligibleCacheNations = -1
        eligibleCachePeopleRev = -1
        eligibleCacheNobRev = -1
        eligibleCacheByState.removeAll(keepingCapacity: false)
        holderCacheLock.unlock()
    }

    private static func cachedEligiblePersons(_ r: JS, stateId sid: Int) -> [JS] {
        let day = r.world.day.asInt
        let tick = r.clock.tick.asInt
        let pCount = r.kin.persons.objectCount
        let nCount = r.world.nations.length
        let pRev = r.people.revision.asNumber
        holderCacheLock.lock()
        let hit = (eligibleCacheWorld?.ref === r
                   && eligibleCacheDay == day
                   && eligibleCacheTick == tick
                   && eligibleCacheCount == pCount
                   && eligibleCacheNations == nCount
                   && eligibleCachePeopleRev == pRev)
        if hit {
            let bucket = eligibleCacheByState[sid] ?? []
            holderCacheLock.unlock()
            return bucket.filter { p in
                guard p.fieldInt("stateId") == sid && p.fieldBool("isAlive") else { return false }
                let age = p.fieldInt("age")
                return age >= 18 && age <= 75
            }
        }
        holderCacheLock.unlock()

        var grouped = [Int: [JS]]()
        r.kin.persons.forEachValue { p in
            guard p.fieldBool("isAlive") else { return }
            let age = p.fieldInt("age")
            guard age >= 18 && age <= 75 else { return }
            grouped[p.fieldInt("stateId"), default: []].append(p)
        }
        holderCacheLock.lock()
        eligibleCacheWorld = WeakBox(r)
        eligibleCacheDay = day
        eligibleCacheTick = tick
        eligibleCacheCount = pCount
        eligibleCacheNations = nCount
        eligibleCachePeopleRev = pRev
        eligibleCacheByState = grouped
        holderCacheLock.unlock()
        return grouped[sid] ?? []
    }

    public static func holder(_ r: JS, _ nation: String, _ office: String, _ scopeId: Int) -> JS? {
        let assignments = r.offices47.nations[nation].assignments
        guard !assignments.isNull else { return nil }
        let rev = r.offices47.revision.optionalNumber ?? 0
        let count = assignments.length
        guard count > 0 else { return nil }
        holderCacheLock.lock()
        if holderCacheWorld?.ref !== r || holderCacheRev != rev {
            holderCacheWorld = WeakBox(r)
            holderCacheRev = rev
            holderCacheByNation.removeAll(keepingCapacity: true)
        }
        let holderId: Int?
        if let idx = holderCacheByNation[nation], idx.listRef.ref === assignments, idx.count == count {
            holderId = idx.holders[OfficeSlotKey(office: office, scopeId: scopeId)]
            holderCacheLock.unlock()
        } else {
            holderCacheLock.unlock()
            var built = [OfficeSlotKey: Int](minimumCapacity: count)
            for a in assignments.asArray {
                let k = OfficeSlotKey(office: a.fieldString("officeId"), scopeId: a.scopeId.asInt)
                if built[k] == nil {
                    built[k] = a.holderId.asInt
                }
            }
            holderId = built[OfficeSlotKey(office: office, scopeId: scopeId)]
            holderCacheLock.lock()
            if holderCacheWorld?.ref === r && holderCacheRev == rev {
                holderCacheByNation[nation] = NationAssignmentIndex(listRef: WeakBox(assignments), count: count, holders: built)
            }
            holderCacheLock.unlock()
        }
        guard let hid = holderId else { return nil }
        let p = People.person(r, hid)
        return validHolder(p, stateId(r, nation)) ? p : nil
    }
    static func suitabilityScore(_ s: Persona.Skills, _ w: (Double, Double, Double, Double)) -> Double { f(f(f(f(w.1 * s.military) + f(w.0 * s.administrative)) + f(w.2 * s.diplomatic)) + f(s.charisma * w.3)) }
    public static func suitabilityOfHolder(_ p: JS, _ office: String) -> Double {
        clamp(f(f(suitabilityScore(People.skills(p), defs[office]!.w) - 50) / 50), -1, 1)
    }
    public static func suitability(_ r: JS, _ nation: String, _ office: String, _ scopeId: Int) -> Double {
        guard let p = holder(r, nation, office, scopeId) else { return 0 }
        return suitabilityOfHolder(p, office)
    }
    /// centralIncome47.
    public static func centralIncome(_ r: JS, _ nation: String) -> Double {
        let id = stateId(r, nation), c = f(suitability(r, nation, "Chancellor", id) * defs["Chancellor"]!.economic), s = f(suitability(r, nation, "Steward", id) * defs["Steward"]!.economic)
        return f(clamp(f(s + c), -0.12, 0.12) + 1)
    }
    /// v26.0.0：批量财政月结专用的零锁单国总督税收查表器（按国一次解析 assignments，消除 560 次 NSLock + provinceIndexById！）。
    public static func governorIncomeMap(_ r: JS, nation: String) -> [Int: Double] {
        let assignments = r.offices47.nations[nation].assignments
        guard !assignments.isNull, assignments.length > 0 else { return [:] }
        let sid = stateId(r, nation)
        let govDef = defs["Governor"]!
        var out = [Int: Double]()
        for a in assignments.asArray where a.fieldString("officeId") == "Governor" {
            let scope = a.scopeId.asInt
            if out[scope] != nil { continue }
            guard let p = People.person(r, a.holderId.asInt), validHolder(p, sid) else {
                out[scope] = 1.0
                continue
            }
            let suit = clamp(f(f(suitabilityScore(People.skills(p), govDef.w) - 50) / 50), -1, 1)
            let g = f(f(suit * govDef.economic) + 1)
            out[scope] = f(clamp(f(g - 1), -0.12, 0.12) + 1)
        }
        return out
    }
    /// localIncome47 (v15.0.0: O(1) provinceIndexById lookup, eliminating O(P²) 700K-iteration fiscal month bottleneck!).
    public static func localIncome(_ r: JS, _ province: String) -> Double {
        guard let index = RunWindow.provinceIndexById(r)[province] else { return 1 }
        let p = r.world.provinces[index], g = f(f(suitability(r, p.controller.asString, "Governor", index + 1) * defs["Governor"]!.economic) + 1)
        return f(clamp(f(g - 1), -0.12, 0.12) + 1)
    }
    /// localRebellion47 (v15.0.0: O(1) provinceIndexById lookup).
    public static func localRebellion(_ r: JS, _ province: String) -> Double {
        guard let index = RunWindow.provinceIndexById(r)[province] else { return 1 }
        return f(1 - f(suitability(r, r.world.provinces[index].controller.asString, "Governor", index + 1) * defs["Governor"]!.rebellion))
    }

    static func canHold(_ ctx: inout Ctx, _ p: JS?, _ office: String, _ scopeId: Int) -> Bool {
        guard let p, validHolder(p, ctx.stateId), p.age.asInt >= 18, p.age.asInt <= 75 else { return false }
        if p.roles.length > 0 && p.roles.asArray.contains(where: { $0.nativeKind.optionalString == "leader" && ($0.stateId.optionalNumber.map { $0 > 0 && Int($0) != ctx.stateId } ?? false) }) { return false }
        ensureAssignments(&ctx)
        let category = defs[office]!.category
        guard let slots = ctx.byHolder[p.fieldInt("id")] else { return true }
        if category == 2 {
            return !slots.contains { $0.category == 2 && $0.scopeId != scopeId }
        }
        var isCentral = false, local = 0
        for s in slots where !(s.office == office && s.scopeId == scopeId) {
            if s.category == 0 { isCentral = true } else if s.category == 1 { local += 1 }
        }
        if category == 0 && isCentral { return false }
        if category == 0 && local > 0 || category == 1 && isCentral { return false }
        if category == 1 && local >= 2 { return false }
        return true
    }
    static func nobleFamily(_ r: JS, _ p: JS) -> (String, JS)? {
        let fid = p.fieldInt("familyId")
        guard fid > 0 else { return nil }
        let fidStr = String(fid)
        let fam = r.nobility.families[fidStr]
        return fam.isNull ? nil : (fidStr, fam)
    }
    static func familyAdjustment(_ ctx: inout Ctx, _ family: (String, JS)?, _ office: String, _ scopeId: Int) -> Double {
        guard let (id, fam) = family else { return 0 }
        let r = ctx.r
        var v = clamp(f(fam.influence.asNumber / 100), 0, 10)
        if let ruling = ctx.rulingFamily {
            if ruling == id { v = f(v + 8) }
            else {
                let rel: Double
                if let cached = ctx.relations[id] { rel = cached } else { rel = clamp(f(Nobility.relation(r, id, ruling) / 10), -10, 10); ctx.relations[id] = rel }
                v = f(rel + v)
            }
        }
        if office == "Governor", scopeId - 1 < r.world.provinces.length, scopeId >= 1 {
            let p = r.world.provinces[scopeId - 1], pid = p.fieldString("id")
            if fam.controlledProvinces.length > 0 && fam.controlledProvinces.asArray.contains(where: { $0.asString == pid }) { v = f(v + 15) }
            if fam.homeProvinceId.optionalString == pid || fam.originalHomeProvinceId.optionalString == pid { v = f(v + 8) }
        }
        if office == "Marshal" { v = f(v + clamp(f(People.warMerit(fam) / 25), 0, 12)) }
        ensureAssignments(&ctx)
        let held = Int(id).flatMap { ctx.heldByFamily[$0] } ?? 0
        if held > 1 {
            ensureNationCiv(&ctx)
            let polity = ctx.nationPolity
            v = f(v - f(Double((held - 1) * (polity == "Federation" || polity == "Republic" ? 10 : 6))))
        }
        return v
    }
    static func workload(_ ctx: inout Ctx, _ p: JS, _ office: String, _ scopeId: Int) -> Double {
        ensureAssignments(&ctx)
        guard let slots = ctx.byHolder[p.fieldInt("id")] else { return 0 }
        var n = 0, gov = 0
        for s in slots where !(s.office == office && s.scopeId == scopeId) {
            n += 1; if s.office == "Governor" { gov += 1 }
        }
        return f(f(Double(n * -12)) - f(Double(gov * 6)))
    }
    static func traitAdjustment(_ p: JS, _ office: String) -> Double {
        if p.traits.isNull || p.traits.length == 0 { return 0 }
        let admin = office != "Marshal", military = office == "Marshal"
        var mask: UInt8 = 0
        for tJS in p.traits.asArray {
            switch tJS.asString {
            case "Incompetent": mask |= 1
            case "Administrator": if admin { mask |= 2 }
            case "Strategist": if military { mask |= 4 }
            case "BattleHardened": if military { mask |= 8 }
            case "Craven": if military { mask |= 16 }
            case "Ambitious": mask |= 32
            default: break
            }
        }
        var v: Double = (mask & 1) != 0 ? -15 : 0
        if (mask & 2) != 0 { v = f(v + 8) }
        if (mask & 4) != 0 { v = f(v + 10) }
        if (mask & 8) != 0 { v = f(v + 6) }
        if (mask & 16) != 0 { v = f(v - 10) }
        if (mask & 32) != 0 { v = f(v - 3) }
        return v
    }
    static func ageFactor(_ age: Int) -> Double {
        let a = Double(age)
        if age < 18 || age > 75 { return 0 }
        if age < 25 { return f(f(clamp(f(f(a - 18) / 7), 0, 1) * f(0.3)) + f(0.7)) }
        if age <= 55 { return 1 }
        return f(f(clamp(f(f(a - 55) / 20), 0, 1) * f(-0.35)) + 1)
    }
    static func score(_ ctx: inout Ctx, _ p: JS, _ office: String, _ scopeId: Int) -> Double {
        let r = ctx.r
        let pid = p.fieldInt("id")
        let base: Ctx.PersonScoreBase
        if let hit = ctx.scoreBaseByOffice[office]?[pid] {
            base = hit
        } else {
            let s = People.skills(p)
            let competence = f(suitabilityScore(s, defs[office]!.w) * ageFactor(p.fieldInt("age")))
            let fid = p.fieldInt("familyId")
            let fidStr: String? = fid > 0 ? String(fid) : nil
            let rawFam = fidStr.map { r.nobility.families[$0] }
            let fam: JS? = (rawFam != nil && !rawFam!.isNull) ? rawFam! : nil
            let kin = fidStr.map { r.kin.families[$0] } ?? JS.null
            let culture = p.optFieldString("cultureName").flatMap { $0.isEmpty ? nil : $0 } ?? kin.optFieldString("cultureName") ?? ""
            let religion = p.optFieldString("religionId").flatMap { $0.isEmpty ? nil : $0 } ?? fam?.optFieldString("religionId") ?? ""
            ensureNationCiv(&ctx)
            let polity = ctx.nationPolity
            var cr = 0.0
            if let c = ctx.nationCulture, !c.isEmpty, c == culture { cr = 8 }
            if let g = ctx.nationReligion, !g.isEmpty, g == religion { cr = f(cr + (polity == "Theocracy" ? 15 : 5)) }
            var baseFam = 0.0
            if let id = fidStr, let famObj = fam {
                var v = clamp(f(famObj.influence.asNumber / 100), 0, 10)
                if let ruling = ctx.rulingFamily {
                    if ruling == id { v = f(v + 8) }
                    else {
                        let rel: Double
                        if let cached = ctx.relations[id] { rel = cached } else { rel = clamp(f(Nobility.relation(r, id, ruling) / 10), -10, 10); ctx.relations[id] = rel }
                        v = f(rel + v)
                    }
                }
                baseFam = v
            }
            var gov = 0.0
            switch polity {
            case "Kingdom": if let famObj = fam { gov = clamp(f(famObj.influence.asNumber / 200), 0, 5) }
            case "Empire": if s.administrative >= 65 { gov = 5 }
            case "Federation": if let famObj = fam, !famObj.ruling.asBool { gov = 4 }
            case "Republic": if office != "Marshal" { if s.administrative >= 65 { gov = 4 } } else if let famObj = fam { gov = clamp(f(People.warMerit(famObj) / 40), 0, 8) }
            case "Tribal": gov = f(f(f(s.military + s.charisma) - 100) * f(0.08))
            case "Theocracy": if s.charisma >= 65 { gov = 5 }
            default: break
            }
            let traits = traitAdjustment(p, office), gender: Double = p.fieldInt("gender") == 1 ? -30 : 0
            let g = ctx.governance, weight = f(f(g * f(0.6)) + f(0.4))
            var noise = 0.0
            if g < 1 {
                let h = fnv(fnv(fnvStart(UInt32(truncatingIfNeeded: ctx.stateId)), UInt32(truncatingIfNeeded: ctx.leaderId)), UInt32(truncatingIfNeeded: pid))
                noise = f(f(f(f(Double(h % 1000)) / 999) * 30) * f(1 - g))
            }
            let built = Ctx.PersonScoreBase(
                pid: pid, fid: fid, fidStr: fidStr, fam: fam,
                weightComp: f(weight * competence), cr: cr, gov: gov,
                traits: traits, gender: gender, noise: noise, baseFam: baseFam
            )
            ctx.scoreBaseByOffice[office, default: [:]][pid] = built
            base = built
        }
        var famVal = base.baseFam
        if let famObj = base.fam {
            if office == "Governor", scopeId >= 1, scopeId - 1 < r.world.provinces.length {
                let provPid = r.world.provinces[scopeId - 1].fieldString("id")
                if famObj.controlledProvinces.length > 0 && famObj.controlledProvinces.asArray.contains(where: { $0.asString == provPid }) { famVal = f(famVal + 15) }
                if famObj.optFieldString("homeProvinceId") == provPid || famObj.optFieldString("originalHomeProvinceId") == provPid { famVal = f(famVal + 8) }
            }
            if office == "Marshal" { famVal = f(famVal + clamp(f(People.warMerit(famObj) / 25), 0, 12)) }
            ensureAssignments(&ctx)
            let held = base.fid > 0 ? (ctx.heldByFamily[base.fid] ?? 0) : 0
            if held > 1 {
                ensureNationCiv(&ctx)
                let polity = ctx.nationPolity
                famVal = f(famVal - f(Double((held - 1) * (polity == "Federation" || polity == "Republic" ? 10 : 6))))
            }
        }
        let g = ctx.governance
        let famEff = famVal > 0 ? f(f(f(f(1 - g) * f(1.5)) + 1) * famVal) : famVal
        let load = workload(&ctx, p, office, scopeId)
        return f(f(f(f(f(f(f(base.weightComp + base.cr) + famEff) + base.gov) + load) + base.traits) + base.noise) + base.gender)
    }
    static func candidates(_ ctx: inout Ctx, _ office: String, _ scopeId: Int, exclude: Int = -1) -> [(p: JS, score: Double)] {
        if !ctx.eligibleLoaded {
            ctx.eligibleLoaded = true
            ctx.eligiblePersons = cachedEligiblePersons(ctx.r, stateId: ctx.stateId)
        }
        var list = [(p: JS, score: Double)]()
        for p in ctx.eligiblePersons where p.fieldInt("id") != exclude && canHold(&ctx, p, office, scopeId) {
            list.append((p, score(&ctx, p, office, scopeId)))
        }
        return list.sorted { $0.score != $1.score ? $0.score > $1.score : $0.p.fieldInt("id") < $1.p.fieldInt("id") }
    }
    static func select(_ ctx: Ctx, _ list: [(p: JS, score: Double)], _ office: String, _ scopeKind: Int, _ scopeId: Int) -> (p: JS, score: Double)? {
        let top = Array(list.prefix(3))
        if top.count == 1 { return top[0] }
        var h = fnv(fnv(fnv(fnv(fnvStart(UInt32(truncatingIfNeeded: ctx.stateId)), UInt32(truncatingIfNeeded: scopeKind)), UInt32(truncatingIfNeeded: scopeId)), 0), UInt32(truncatingIfNeeded: ctx.r.life.currentDate.year.asInt))
        for c in office.utf16 { h = fnv(h, UInt32(c)) }
        var random = DotNetRandom(Int32(bitPattern: h))
        let low = top.map(\.score).min()!, weights = top.map { max(1, f($0.score - low) + 2) }
        var total = 0.0; for w in weights { total += w }
        var roll = random.nextDouble() * total
        for i in top.indices { roll -= weights[i]; if !(0 < roll) { return top[i] } }
        return top.first
    }
    static func appoint(_ ctx: Ctx, _ office: String, _ scopeKind: Int, _ scopeId: Int, _ holderId: Int) {
        let list = book(ctx.r, ctx.nationId).assignments
        let value = JS.object()
        value.officeId = JS(office); value.holderId = JS(holderId); value.scopeKind = JS(scopeKind); value.scopeId = JS(scopeId); value.startTime = ctx.r.life.gameTime.clone(); value.source = JS(0)
        if let a = list.asArray.first(where: { $0.officeId.asString == office && $0.scopeId.asInt == scopeId }) { for (k, v) in value.objectEntries { a[k] = v } }
        else { list.push(value) }
        revise(ctx.r)
    }
    /// v39.1.4 零排序单遍 Top-3 选优（与 `candidates(...).prefix(3)` 100% 逐位等价，省去月度填缺全数组构造与 O(N log N) 排序）。
    private static func topCandidates(_ ctx: inout Ctx, _ office: String, _ scopeId: Int, limit: Int, exclude: Int = -1) -> [(p: JS, score: Double)] {
        if !ctx.eligibleLoaded {
            ctx.eligibleLoaded = true
            ctx.eligiblePersons = cachedEligiblePersons(ctx.r, stateId: ctx.stateId)
        }
        var top = [(p: JS, score: Double, id: Int)]()
        top.reserveCapacity(limit + 1)
        for p in ctx.eligiblePersons {
            let pid = p.fieldInt("id")
            if pid == exclude { continue }
            guard canHold(&ctx, p, office, scopeId) else { continue }
            let sc = score(&ctx, p, office, scopeId)
            if top.count < limit {
                top.append((p, sc, pid))
                var i = top.count - 1
                while i > 0 {
                    let prev = top[i - 1]
                    if sc > prev.score || (sc == prev.score && pid < prev.id) {
                        top.swapAt(i, i - 1); i -= 1
                    } else { break }
                }
            } else {
                let last = top[limit - 1]
                if sc > last.score || (sc == last.score && pid < last.id) {
                    top[limit - 1] = (p, sc, pid)
                    var i = limit - 1
                    while i > 0 {
                        let prev = top[i - 1]
                        if sc > prev.score || (sc == prev.score && pid < prev.id) {
                            top.swapAt(i, i - 1); i -= 1
                        } else { break }
                    }
                }
            }
        }
        return top.map { ($0.p, $0.score) }
    }
    static func tryFill(_ ctx: inout Ctx, _ office: String, _ scopeKind: Int, _ scopeId: Int) -> Bool {
        let list = topCandidates(&ctx, office, scopeId, limit: 3)
        guard !list.isEmpty, let chosen = select(ctx, list, office, scopeKind, scopeId) else { return false }
        appoint(ctx, office, scopeKind, scopeId, chosen.p.id.asInt)
        ctx.assignmentsLoaded = false
        return true
    }
    static func reconcile(_ r: JS, _ nation: String, soa existingSoA: WorldSoA? = nil) {
        let b = book(r, nation), sid = stateId(r, nation), before = b.assignments.length
        guard before > 0 else { return }
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let myIdx = Int32(soa.nationIndex[nation] ?? -1)
        let pCtrl = soa.provController
        let pCount = pCtrl.count
        var warScopesCache: Set<Int>? = nil
        func hasWarScope(_ scopeId: Int) -> Bool {
            if let s = warScopesCache { return s.contains(scopeId) }
            let built = Set(wars(r, nation, soa: soa).map(\.scopeId))
            warScopesCache = built
            return built.contains(scopeId)
        }
        b.assignments.asArray = b.assignments.asArray.filter { a in
            let sk = a.scopeKind.asInt
            let scId = a.scopeId.asInt
            return validHolder(People.person(r, a.holderId.asInt), sid)
                && (sk == 2 ? hasWarScope(scId) : sk == 0 ? scId == sid : (myIdx >= 0 && scId >= 1 && scId <= pCount && pCtrl[scId - 1] == myIdx))
        }
        if b.assignments.length != before { revise(r) }
    }
    /// stateOfficeMonth47 (v36.0.0 Stage B2：复用持久化 WorldSoA 整型归属与交战位图，消除每月逐国 560 州字符串扫描).
    public static func month(_ r: JS, _ nation: String) {
        if r.offices47.isNull || r.people.nations[nation].isNull { return }
        let soa = WorldSoA.shared(for: r)
        guard let ni = soa.nationIndex[nation], ni < soa.nationProvCount.count, soa.nationProvCount[ni] > 0 else { return }
        let myIdx = Int32(ni)
        let pCtrl = soa.provController
        processMonthly(r, nation, soa: soa, myIdx: myIdx, pCtrl: pCtrl)
        if r.life.currentDate.month.asInt == stateId(r, nation) % 12 + 1 { reviewAnnual(r, nation, soa: soa) }
    }
    static func processMonthly(_ r: JS, _ nation: String, soa: WorldSoA, myIdx: Int32, pCtrl: ContiguousArray<Int32>) {
        reconcile(r, nation, soa: soa)
        let b = book(r, nation)
        var ctx = context(r, nation)
        var ineligible = [JS]()
        for a in b.assignments.asArray {
            if !canHold(&ctx, People.person(r, a.holderId.asInt), a.officeId.asString, a.scopeId.asInt) {
                ineligible.append(a)
            }
        }
        if !ineligible.isEmpty { b.assignments.asArray = b.assignments.asArray.filter { a in !ineligible.contains { $0 === a } }; revise(r); ctx = context(r, nation) }
        if b.manual.isTruthy { return }
        var count = 0
        for a in ineligible { if count >= 4 { return }; if tryFill(&ctx, a.officeId.asString, a.scopeKind.asInt, a.scopeId.asInt) { count += 1 } }
        var filledSlots = Set<OfficeSlotKey>(minimumCapacity: b.assignments.length + 4)
        for a in b.assignments.asArray {
            filledSlots.insert(OfficeSlotKey(office: a.fieldString("officeId"), scopeId: a.scopeId.asInt))
        }
        for office in central {
            if count >= 4 { return }
            let slot = OfficeSlotKey(office: office, scopeId: ctx.stateId)
            if !filledSlots.contains(slot) && tryFill(&ctx, office, 0, ctx.stateId) { filledSlots.insert(slot); count += 1 }
        }
        if r.offices47.wars.isTruthy {
            for w in wars(r, nation, soa: soa) {
                if count >= 4 { return }
                let slot = OfficeSlotKey(office: "WarCommander", scopeId: w.scopeId)
                if !filledSlots.contains(slot) && tryFill(&ctx, "WarCommander", 2, w.scopeId) { filledSlots.insert(slot); count += 1 }
            }
        }
        for i in 0..<pCtrl.count {
            if count >= 4 { return }
            if pCtrl[i] != myIdx { continue }
            let slot = OfficeSlotKey(office: "Governor", scopeId: i + 1)
            if !filledSlots.contains(slot) && tryFill(&ctx, "Governor", 1, i + 1) { filledSlots.insert(slot); count += 1 }
        }
    }
    static func reviewAnnual(_ r: JS, _ nation: String, soa existingSoA: WorldSoA? = nil) {
        let b = book(r, nation), year = r.life.currentDate.year.asInt
        if b.reviewYear.asInt == year { return }
        b.reviewYear = JS(year)
        if b.manual.isTruthy { return }
        reconcile(r, nation, soa: existingSoA)
        var ctx = context(r, nation)
        let threshold = Double(replacement[r.civilization.nations[nation].polity.optionalString ?? ""] ?? 15)
        let list = b.assignments.asArray.sorted { $0.scopeKind.asInt != $1.scopeKind.asInt ? $0.scopeKind.asInt < $1.scopeKind.asInt : $0.scopeId.asInt < $1.scopeId.asInt }
        var replaced = 0
        for a in list {
            if replaced >= 2 { break }
            if a.locked.isTruthy { continue }
            let spd = r.life.secondsPerDay.asNumber, s = People.start(r)
            let months = DiplomacyCalendar.wholeMonths(DiplomacyCalendar.date(a.startTime.asNumber, secondsPerDay: spd, start: s), DiplomacyCalendar.date(f(r.life.gameTime.asNumber), secondsPerDay: spd, start: s))
            if months < 48 { continue }
            guard let holder = People.person(r, a.holderId.asInt) else { continue }
            let current = score(&ctx, holder, a.officeId.asString, a.scopeId.asInt)
            guard let best = topCandidates(&ctx, a.officeId.asString, a.scopeId.asInt, limit: 1, exclude: holder.id.asInt).first, !(threshold + current > best.score) else { continue }
            appoint(ctx, a.officeId.asString, a.scopeKind.asInt, a.scopeId.asInt, best.p.id.asInt); ctx.assignmentsLoaded = false; replaced += 1
        }
    }
}
