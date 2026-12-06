import Foundation

/// Province rebellions (civilization47-rebellion): conquest stamps, monthly random update days and core
/// months per province, the ordinary rebellion chance on even months, and a weakened superpower's own
/// rebellion check in its monthly step. The success path (a new or restored state, its war and rebel
/// armies) is the founding module's (`onRebel`).
public enum Rebellion {
    static let f = Native.fr
    static let never = -10000.0
    /// The rebellion that happens once a province's check succeeds (founding/restoration, war, armies).
    public static var onRebel: ((JS, String, Bool) -> Bool)?
    /// Rebel reinforcement army creation (createForce47 emergency) in a province.
    public static var spawnArmy: ((JS, String, String) -> Void)?

    static func value(_ s: JS) -> Double { let x = JSMath.lcg(s.random.state.asNumber); s.random.state = JS(x); s.random.draws = JS(s.random.draws.asNumber + 1); return x / 4294967296 }
    static func range(_ s: JS, _ lo: Int, _ hi: Int) -> Int { lo + Int((value(s) * Double(hi - lo)).rounded(.down)) }
    static func alive(_ r: JS, _ id: String) -> Bool { Vassals.alive(r, id) }
    /// 当前世界的叛乱模式："off"（关闭）/ "historical"（历史克制）/ "classic"（经典）。
    /// 网页逐字节对照测试（`r.regimes.isNull`）一律返回 "classic"，零影响旧测试。
    public static func rebelMode(_ r: JS) -> String {
        guard !r.regimes.isNull else { return "classic" }
        if !r.regimes.world.isNull, let m = r.regimes.world.rebelMode.optionalString, !m.isEmpty {
            return m
        }
        if Regimes.rule(r, "rebel") <= 0 { return "off" }
        if !r.regimes.historicalScenarioId.isNull { return "historical" }
        return "classic"
    }
    /// 是否已度过开局太平期（App 模式按真实已过月数 `day / 30`，彻底修复 `monthsSince(r, never)` 开局首日即放行 bug；网页对照保留原式）。
    static func pastCalmPeriod(_ r: JS) -> Bool {
        if UnitKinds.enabled {
            return (r.world.day.asNumber / 30.0) >= Double(Tuning.current.calmMonths)
        }
        return monthsSince(r, never) >= 24
    }
    static func monthsSince(_ r: JS, _ t: Double) -> Int {
        let spd = r.life.secondsPerDay.asNumber, s = People.start(r)
        return DiplomacyCalendar.wholeMonths(DiplomacyCalendar.date(t, secondsPerDay: spd, start: s), DiplomacyCalendar.date(f(r.life.gameTime.asNumber), secondsPerDay: spd, start: s))
    }
    static func capitalProvince(_ r: JS, _ id: String) -> String? {
        let capitalId = r.world.nations.asArray.first { $0.id.asString == id }?.capitalId.optionalString
        return r.world.cities.asArray.first { $0.id.optionalString == capitalId }?.provinceId.asString
    }
    static func isCore(_ r: JS, _ province: String, _ owner: String) -> Bool { r.upperCombat.provinces[province].distance.asNumber <= r.upperCombat.nations[owner].coreThreshold.asNumber }
    static func manifest(_ r: JS, _ id: String) -> Int { r.destiny.nations[id].manifestCount.safeOptionalInt ?? 0 }
    static func destiny(_ r: JS, _ id: String) -> Double { r.destiny.nations[id].destiny.asNumber }
    static func bornTime(_ r: JS, _ id: String) -> Double { r.foundings.records.asArray.first { $0.nationId.asString == id }?.gameTime.asNumber ?? 0 }
    static func roundHalfEven(_ v: Double) -> Int {
        let rounded = (v + 0.5).rounded(.down)
        return abs(v.truncatingRemainder(dividingBy: 1)) == 0.5 && Int(rounded) % 2 != 0 ? Int(rounded) - 1 : Int(rounded)
    }
    /// superSuperPower47.
    public static func superSuperPower(_ r: JS, _ id: String) -> Bool {
        let living = r.world.nations.asArray.filter { alive(r, $0.id.asString) }.map { ($0.id.asString, PeaceBridge.strength(r, $0.id.asString)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : Collate.less($0.0, $1.0) }
        if living.isEmpty { return false }
        if living.count == 1 { return living[0].0 == id }
        let sum = living.reduce(0.0) { f($0 + $1.1) }
        guard let own = living.prefix(2).first(where: { $0.0 == id }) else { return false }
        return own.1 > f(sum * f(0.3))
    }
    static func maxRecent(_ r: JS, _ id: String) -> Int {
        let m = manifest(r, id)
        if m == 0 { return 10000 }
        let d = destiny(r, id), base = d < 13 ? 12 : d < 20 ? 7 : d < 25 ? 5 : 4
        return max(1, base - m)
    }
    @discardableResult
    static func pruneRecent(_ r: JS, _ s: JS, _ id: String) -> [Double] {
        var q = s.recent[id].isNull ? [] : s.recent[id].asArray.map(\.asNumber)
        while let first = q.first, monthsSince(r, first) > 26 { q.removeFirst() }
        if q.isEmpty { s.recent.delete(id) } else { s.recent[id] = .array(q.map { JS($0) }) }
        return q
    }
    static func canAllowNew(_ r: JS, _ s: JS, _ id: String) -> Bool { pruneRecent(r, s, id).count < maxRecent(r, id) }
    static func recordNew(_ r: JS, _ s: JS, _ id: String) {
        var q = pruneRecent(r, s, id)
        q.append(r.life.gameTime.asNumber)
        let m = maxRecent(r, id)
        while q.count > m { q.removeFirst() }
        s.recent[id] = .array(q.map { JS($0) }); s.lastRebel[id] = r.life.gameTime.clone()
    }
    static func canProvinceRebel(_ r: JS, _ s: JS, _ id: String, _ province: String) -> Bool {
        if !pastCalmPeriod(r) || !canAllowNew(r, s, id) { return false }
        let threshold = (r.upperCombat.provinces[province].connected.isTruthy ? s.destinyToRebelConnected.asNumber : s.destinyToRebel.asNumber) - Double(manifest(r, id)) + 5
        if destiny(r, id) > threshold { return false }
        if r.world.provinces.asArray.filter({ $0.controller.asString == id }).count < (UnitKinds.enabled ? Tuning.current.rebelMinProvinces : 30) { return false }
        var interval = f(s.minMonths.asNumber)
        if destiny(r, id) < 15 && superSuperPower(r, id) { interval = f(interval / 6) }
        if interval > Double(monthsSince(r, s.lastRebel[id].optionalNumber ?? 0)) { return false }
        return monthsSince(r, bornTime(r, id)) >= 15
    }
    private static var provLookupCache: (world: WeakBox<JS>, count: Int, map: [String: JS])?
    private static func provinceById(_ r: JS, _ pid: String) -> JS? {
        let list = r.world.provinces.asArray
        if provLookupCache?.world.ref !== r || provLookupCache?.count != list.count {
            var m = [String: JS](); m.reserveCapacity(list.count)
            for p in list { m[p.id.asString] = p }
            provLookupCache = (WeakBox(r), list.count, m)
        }
        return provLookupCache?.map[pid]
    }
    static func provinceAtWar(_ r: JS, _ province: String) -> Bool {
        guard let p = provinceById(r, province) else { return false }
        if r.occupation.sieges.asArray.contains(where: { $0.provinceId.asString == province }) { return true }
        return p.neighbors.asArray.contains { n in
            guard let q = provinceById(r, n.asString) else { return false }
            return q.controller.asString != p.controller.asString && Wars.relation(r, p.controller.asString, q.controller.asString)?.status.asString == "war"
        }
    }
    /// tryRebel47's checks; true when the province rebels (the rebellion itself is `onRebel`).
    @discardableResult
    public static func tryRebel(_ r: JS, _ province: String, force: Bool) -> Bool {
        let s = r.foundings
        guard let p = provinceById(r, province) else { return false }
        let owner = p.controller.asString
        if !force {
            if !s.enabled.isTruthy || capitalProvince(r, owner) == province { return false }
            let mode = rebelMode(r)
            if mode == "off" || (!r.regimes.isNull && Regimes.rule(r, "rebel") <= 0) { return false }
            if mode == "historical" {
                // v38.5.4 史实剧本防杂牌分裂国泛滥：
                // ① 近现代史实剧本（一战/抗战/二战/冷战）严禁凭空刷出无关起义国与杂牌政府；
                // ② 战时占领地仅转化为敌后游击补给消耗，不凭空裂出与史实无关的新独立国家；
                // ③ 古代史实剧本仅在四年后国运彻底崩盘（destiny < 10）且非交战时才允许极低概率起事。
                let isModern = !r.regimes.isNull && HistoricalEra.current(r).isModernEra
                if isModern { return false }
                let isOccupiedLand = (p.legalOwner.optionalString != nil && p.legalOwner.optionalString != owner)
                if isOccupiedLand {
                    // 战时敌后游击抵抗：损耗占领军补给与士气，但不凭空裂变杂牌国
                    for a in r.world.armies.asArray where a.provinceId.optionalString == province && a.nationId.optionalString == owner && a.status.asString != "destroyed" {
                        let sup = a.supplies.optionalNumber ?? 80
                        a.supplies = JS(max(18.0, sup - 8.0))
                    }
                    return false
                }
                let extremeCollapse = destiny(r, owner) < 10 && r.world.day.asInt > 1440
                if !extremeCollapse { return false }
            }
            let c = r.upperCombat.provinces[province]
            if c.distance.asNumber <= r.upperCombat.nations[owner].coreThreshold.asNumber && manifest(r, owner) > 1 { return false }
            if !canProvinceRebel(r, s, owner, province) { return false }
            if monthsSince(r, s.conquered[province].time.asNumber) < 8 { return false }
            if provinceAtWar(r, province) { return false }
            var chance = min(80, Native.imul(Native.i32(c.distance.asInt + 2), 5))
            if monthsSince(r, never) < 18 { chance = Int((Double(chance) * f(0.1)).rounded(.towardZero)) }
            if !r.offices47.isNull { chance = roundHalfEven(f(Double(chance) * Offices.localRebellion(r, province))) }
            chance += Regimes.faithUnrest(r, p) + CultureDoctrines.provinceUnrest(r, p)
            if mode == "historical" { chance = Int((Double(chance) * 0.45).rounded(.towardZero)) }
            chance = max(0, min(100, chance))
            if !(range(s, 0, 100) < chance) { return false }
        }
        guard let onRebel else { return false }
        return onRebel(r, province, force)
    }
    static func updateCoreMonths(_ r: JS, _ s: JS, _ province: String) {
        guard let p = provinceById(r, province) else { return }
        let owner = p.controller.asString, core = isCore(r, province, owner)
        let m = s.coreMonths[province].isNull ? JS.object() : s.coreMonths[province]
        if core { m[owner] = JS(f((m[owner].optionalNumber ?? 0) + 1)) }
        let decay = f(core ? 0.7 : 0.3)
        for id in m.objectKeys where id != owner { let v = f(m[id].asNumber - decay); if 0 > v { m.delete(id) } else { m[id] = JS(v) } }
        if m.objectKeys.isEmpty { s.coreMonths.delete(province) } else { s.coreMonths[province] = m }
    }
    /// processRebellion47 (State.ProcessRebellion for a weakened superpower).
    static func process(_ r: JS, _ id: String) {
        let s = r.foundings
        if s.isNull || !s.enabled.isTruthy || !alive(r, id) { return }
        let mode = rebelMode(r)
        if mode == "off" || (!r.regimes.isNull && Regimes.rule(r, "rebel") <= 0) { return }
        let d = destiny(r, id)
        if !pastCalmPeriod(r) || d > 30 || !superSuperPower(r, id) || !canAllowNew(r, s, id) { return }
        let capital = capitalProvince(r, id)
        let owned = r.upperCombat.nations[id].provinceOrder.asArray.map(\.asString).filter { pid in r.world.provinces.asArray.first { $0.id.asString == pid }?.controller.asString == id }
        var list = owned.filter { d > 13 ? !isCore(r, $0, id) && !provinceAtWar(r, $0) : !provinceAtWar(r, $0) && $0 != capital }
        if mode == "historical" {
            // v38.5.4 近现代史实剧本严禁大国衰落随机裂出杂牌政权；古代史实剧本仅在 4 年后国运跌破 10 时才允许崩溃
            if !r.regimes.isNull && HistoricalEra.current(r).isModernEra { return }
            let extremeCollapse = d < 10 && r.world.day.asInt > 1440
            if !extremeCollapse { return }
        }
        if list.isEmpty { return }
        var chance = f(f(f(min(1, max(0, f(f(30 - d) / 20)))) * f(0.3)) + f(0.35)); chance = f(chance / 2)
        let leaderId = r.people.nations[id].leaderId
        if !leaderId.isNull {
            let leader = r.people.persons[leaderId.asInt.description]
            if !leader.isNull && leader.alive.isTruthy {
                var resistance = 0.0
                for t in leader.traits.asArray.map(\.asString) { resistance = f(resistance + f(Nobility.trait(t)?.rebellionResistanceModifier.optionalNumber ?? 0)) }
                chance = f(f(1 - resistance) * chance)
            }
        }
        let offices = !r.offices47.isNull
        if offices { var sum = 0.0; for pid in list { sum = f(sum + Offices.localRebellion(r, pid)) }; chance = f(chance * f(sum / Double(list.count))) }
        if monthsSince(r, never) < 18 { chance = f(chance * f(0.1)) }
        if value(s) > chance { return }
        var pick: String
        if !offices { pick = list[min(list.count - 1, Int((value(s) * Double(list.count)).rounded(.down)))] }
        else {
            let weights = list.map { Offices.localRebellion(r, $0) }
            var total = 0.0; for w in weights { total = f(total + w) }
            pick = list[0]
            if total > 0 {
                var roll = f(value(s) * total); pick = list[list.count - 1]
                for i in list.indices { roll = f(roll - weights[i]); if !(0 < roll) { pick = list[i]; break } }
            }
        }
        if tryRebel(r, pick, force: true) { recordNew(r, s, id) }
    }
    static func rebelWar(_ r: JS, _ id: String) -> JS? {
        let state = Wars.stateNumber(r, id)
        return r.nativeWars.campaigns.asArray.first { $0.endedTick.isNull && $0.internal.casusBelliId.optionalNumber == 14 && $0.internal.rebelStateId.optionalNumber == Double(state) }
    }
    /// stateRebellionMonth47: rebel reinforcements, then the superpower check.
    public static func stateMonth(_ r: JS, _ id: String) {
        let s = r.foundings
        if !s.isNull && alive(r, id), let war = rebelWar(r, id) {
            let months = monthsSince(r, war.startTime.optionalNumber ?? f(war.openedTick.asNumber / 120 * r.life.secondsPerDay.asNumber))
            if months <= 36 && months % 3 == 0 {
                let owned = r.world.provinces.asArray.filter { $0.controller.asString == id }
                if !owned.isEmpty && r.world.armies.length < 500 { spawnArmy?(r, id, owned[range(s, 0, owned.count)].id.asString) }
            }
        }
        process(r, id)
    }
    /// v38.3.7：按世界缓存 `conquered` 领土哈希与当月 `updateDays` 按日分桶（100% 保持 Golden 原省序与随机数调用序列，免除每日 2×全图 560–835 州 JS 字典扫描！）。
    private static var conqueredSyncCache: (world: WeakBox<JS>, provHash: UInt64, count: Int)?
    private static var updateDaysBucketCache: (world: WeakBox<JS>, updatesObj: WeakBox<JS>, month: Int, provCount: Int, byDay: [[String]])?

    public static func clearCache() {
        conqueredSyncCache = nil
        updateDaysBucketCache = nil
        provLookupCache = nil
    }

    /// advanceRebellion47 (daily).
    public static func advance(_ r: JS) {
        let s = r.foundings
        if s.isNull { return }
        let soa = WorldSoA.shared(for: r)
        let provsArr = r.world.provinces.asArray
        let pHash = soa.provControllerHash
        if conqueredSyncCache?.world.ref !== r || conqueredSyncCache?.provHash != pHash || conqueredSyncCache?.count != provsArr.count {
            let conqueredObj = s.conquered
            for p in provsArr {
                let pid = p.fieldString("id")
                let ctrl = p.fieldString("controller")
                let c = conqueredObj[pid]
                if c.isNull || c.fieldString("controller") != ctrl {
                    let o = JS.object(); o.controller = JS.str(ctrl); o.time = r.life.gameTime.clone(); conqueredObj[pid] = o
                }
            }
            conqueredSyncCache = (WeakBox(r), pHash, provsArr.count)
        }
        let date = r.life.currentDate, month = date.year.asInt * 12 + date.month.asInt - 1
        if month != s.month.asInt {
            s.month = JS.int(month)
            if People.yearSince(r, s.recalTime.asNumber) > 10 {
                s.recalTime = r.life.gameTime.clone(); s.destinyToRebelConnected = JS(range(s, 5, 10)); s.destinyToRebel = JS(s.destinyToRebelConnected.asNumber + 10)
            }
            let days = DiplomacyCalendar.monthLength(date.year.asInt, date.month.asInt)
            let updates = JS.object()
            var buckets = [[String]](repeating: [], count: 33)
            for p in provsArr {
                let pid = p.fieldString("id")
                let d = range(s, 1, days + 1)
                updates[pid] = JS.int(d)
                if d >= 0 && d < buckets.count { buckets[d].append(pid) }
            }
            s.updateDays = updates
            updateDaysBucketCache = (WeakBox(r), WeakBox(updates), month, provsArr.count, buckets)
        }
        let updatesObj = s.updateDays
        let byDay: [[String]]
        if let c = updateDaysBucketCache, c.world.ref === r, c.updatesObj.ref === updatesObj, c.month == month, c.provCount == provsArr.count {
            byDay = c.byDay
        } else {
            var buckets = [[String]](repeating: [], count: 33)
            for p in provsArr {
                let pid = p.fieldString("id")
                let d = updatesObj[pid].asInt
                if d >= 0 && d < buckets.count { buckets[d].append(pid) }
            }
            updateDaysBucketCache = (WeakBox(r), WeakBox(updatesObj), month, provsArr.count, buckets)
            byDay = buckets
        }
        let day = date.day.asInt, even = date.month.asInt % 2 == 0
        if day >= 0 && day < byDay.count {
            for pid in byDay[day] {
                updateCoreMonths(r, s, pid)
                if even && tryRebel(r, pid, force: false) { Wars.reconcileLosses(r); Vassals.reconcileAlliances(r); DiplomacyBridge.reconcile(r) }
            }
        }
    }
}

extension Rebellion {
    /// 叛乱形势 (read-only): why a state's provinces can or cannot rise this month, and the provinces most
    /// likely to — the same checks as `tryRebel` without drawing or pruning anything.
    static func outlook(_ r: JS, _ id: String) -> JS {
        let o = JS.object(), s = r.foundings
        o.provinces = .array()
        guard !s.isNull, s.enabled.isTruthy, alive(r, id) else { o.status = JS("本世界未开启行省叛乱"); o.open = JS(false); return o }
        if rebelMode(r) == "off" || (!r.regimes.isNull && Regimes.rule(r, "rebel") <= 0) { o.status = JS("叛乱规则已关闭"); o.open = JS(false); return o }
        let owned = r.world.provinces.asArray.filter { $0.controller.asString == id }
        let minProvinces = UnitKinds.enabled ? Tuning.current.rebelMinProvinces : 30
        let recent = (s.recent[id].isNull ? [] : s.recent[id].asArray.map(\.asNumber)).filter { monthsSince(r, $0) <= 26 }.count
        var interval = f(s.minMonths.asNumber)
        if destiny(r, id) < 15 && superSuperPower(r, id) { interval = f(interval / 6) }
        let since = monthsSince(r, s.lastRebel[id].optionalNumber ?? 0)
        o.destiny = JS(destiny(r, id).rounded())
        var status: String?
        if !pastCalmPeriod(r) { status = "开局太平期，暂无叛乱" }
        else if owned.count < minProvinces { status = "州郡不足\(minProvinces)，难以生乱" }
        else if monthsSince(r, bornTime(r, id)) < 15 { status = "立国未满十五月" }
        else if recent >= maxRecent(r, id) { status = "近两年叛乱已多，暂时平息" }
        else if interval > Double(since) { status = "距上次叛乱仅\(since)月，尚需\(Int(interval) - since)月" }
        let capital = capitalProvince(r, id)
        var list = [(String, Int)]()
        for p in owned where p.id.asString != capital {
            if let chance = provinceChance(r, id, p.id.asString), chance > 0 { list.append((p.name.asString, chance)) }
        }
        if status == nil && list.isEmpty { status = "天命稳固，各州安定" }
        list.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        o.open = JS(status == nil)
        o.status = JS(status ?? "有\(list.count)州可能起事（逢双月检定）")
        o.provinces = .array(list.prefix(5).map { let e = JS.object(); e.name = JS($0.0); e.chance = JS($0.1); return e })
        return o
    }
    /// One province's chance (0…100) to rise at a bimonthly check, once the state may see rebellions at
    /// all; nil when this province itself is exempt (core land of a manifest state, high destiny, newly
    /// conquered, a battlefield).
    static func provinceChance(_ r: JS, _ id: String, _ pid: String) -> Int? {
        let s = r.foundings, c = r.upperCombat.provinces[pid]
        guard !s.isNull, !c.isNull, capitalProvince(r, id) != pid else { return nil }
        if c.distance.asNumber <= r.upperCombat.nations[id].coreThreshold.asNumber && manifest(r, id) > 1 { return nil }
        let threshold = (c.connected.isTruthy ? s.destinyToRebelConnected.asNumber : s.destinyToRebel.asNumber) - Double(manifest(r, id)) + 5
        if destiny(r, id) > threshold { return nil }
        if monthsSince(r, s.conquered[pid].time.asNumber) < 8 || provinceAtWar(r, pid) { return nil }
        var chance = min(80, (c.distance.asInt + 2) * 5)
        if !r.offices47.isNull { chance = roundHalfEven(f(Double(chance) * Offices.localRebellion(r, pid))) }
        if let p = r.world.provinces.asArray.first(where: { $0.id.asString == pid }) { chance += Regimes.faithUnrest(r, p) + CultureDoctrines.provinceUnrest(r, p) }
        return max(0, min(100, chance))
    }
}
