import Foundation

/// Government continuity and the state records of the political tick (civilization47-political-owner,
/// civilization47-capitals, civilization47-combat-state, leader-history47, state-traits47): a state that
/// loses all land ends its reign, one that regains land restores its ruler or a known candidate, lost
/// capitals move, the leader's per-enemy combat modifier is refreshed, and each reign's start/end
/// counts and each state's traits are kept.
public enum Government {
    static let f = Native.fr
    static let combatTraits = ["WellTrained", "CoreDefense", "HomelandDefense", "Conqueror", "StrengthenCore"]
    /// The original's names and descriptions (I2 localization).
    static let stateTraitText: [String: (String, String)] = [
        "FightToTheEnd": ("奋战至死", "永远不会投降，直到最后一兵一卒"), "StrengthenCore": ("强化核心", "核心省份上限占比增加"),
        "ManifestDestiny": ("天命昭昭", "命由天定，一往无前，天赋荣光，唯我独尊"), "BullyTheWeak": ("欺凌弱小", "选择最弱小的国家发动进攻"),
        "DefyTheStrong": ("不畏强权", "选择最强大的国家发动攻击"), "TotalWar": ("全面战争", "与每一个接触的国家发生战争"),
        "WellTrained": ("训练有素", "无视负面地形对军队战斗力的削弱"), "CoreDefense": ("核心守卫", "在核心领土上战斗力增加"),
        "CavalryTradition": ("骑兵传统", "军队移动速度增加"), "HomelandDefense": ("国土防卫", "在防守的时候战斗力增加"),
        "Conqueror": ("我来，我见，我征服", "在进攻时战斗力增加"), "SiegeCapture": ("攻城略地", "能够快速的占领地方行省"),
        "FieldCombatElite": ("野战精英", "能够快速的击败敌人的军队"),
    ]
    static let stateTraits = ["FightToTheEnd", "StrengthenCore", "ManifestDestiny", "BullyTheWeak", "DefyTheStrong", "TotalWar", "WellTrained", "CoreDefense", "CavalryTradition", "HomelandDefense", "Conqueror", "SiegeCapture", "FieldCombatElite"]

    // MARK: Leader combat (refreshLeaderCombat47)
    static func enemyIds(_ r: JS, _ id: String) -> [String] {
        let state = r.people.nations[id].id.asInt
        var result = Set<String>()
        for war in r.nativeWars.campaigns.asArray where war.endedTick.isNull {
            guard let own = war.participants.asArray.first(where: { $0.stateId.asInt == state }) else { continue }
            for m in war.participants.asArray where m.side.asInt != own.side.asInt { result.insert(Wars.nationOf(r.nativeWars, m.stateId.asInt)) }
        }
        return result.sorted { Array($0.utf16).lexicographicallyPrecedes(Array($1.utf16)) }
    }
    public static func refreshLeaderCombat(_ r: JS) {
        for n in r.world.nations.asArray {
            let id = n.id.asString, leaderId = r.people.nations[id].leaderId
            let person = leaderId.isNull ? nil : People.person(r, leaderId.asInt)
            let enemies = enemyIds(r, id)
            var modifier = 0.0
            for t in (person.map { $0.traits.isNull ? [] : $0.traits.asArray.map(\.asString) } ?? []) {
                let v = f(Nobility.trait(t)?.combatModifierPerEnemy.optionalNumber ?? 0)
                if v != 0 { modifier = max(f(-0.5), min(f(0.5), f(f(Double(enemies.count)) * v))); break }
            }
            let l = JS.object()
            l.leaderId = person.map { $0.id.clone() } ?? .null; l.traitNames = person.map { $0.traits.isNull ? .array() : $0.traits.clone() } ?? .array()
            l.enemyIds = .array(enemies.map { JS($0) }); l.refreshedTick = r.clock.tick.clone(); l.modifier = JS(modifier)
            r.combatPersonnel.nations[id].leader = l
        }
    }

    // MARK: Capitals (relocateLostCapitals47)
    public static func relocateLostCapitals(_ r: JS) {
        let soa = WorldSoA.shared(for: r)
        let cityProvIdx = soa.cityToProvinceIndex(r)
        let pCtrl = soa.provController
        let pCount = soa.provinceCount
        let nationsArr = r.world.nations.asArray
        var needRelocate = [Int]()
        for (ni, nation) in nationsArr.enumerated() {
            guard ni < soa.nationProvCount.count, soa.nationProvCount[ni] > 0 else { continue }
            guard let capId = nation.optFieldString("capitalId"), let capProv = cityProvIdx[capId], capProv >= 0 && capProv < pCount else { continue }
            if Int(pCtrl[capProv]) != ni { needRelocate.append(ni) }
        }
        guard !needRelocate.isEmpty else { return }
        var provinces = [String: JS](minimumCapacity: pCount); for p in r.world.provinces.asArray { provinces[p.fieldString("id")] = p }
        var changed = false
        for ni in needRelocate {
            let nation = nationsArr[ni]
            let id = nation.fieldString("id")
            guard let previous = r.world.cities.asArray.first(where: { $0.id.optionalString == nation.capitalId.optionalString }), provinces[previous.provinceId.asString]?.controller.asString != id else { continue }
            let owned = r.world.provinces.asArray.filter { $0.controller.asString == id }
            if owned.isEmpty { continue }
            var sizes = [String: Int](), seen = Set<String>()
            for p in owned where !seen.contains(p.id.asString) {
                var component = [p]; seen.insert(p.id.asString); var i = 0
                while i < component.count {
                    for nb in component[i].neighbors.asArray.map(\.asString) { if let q = provinces[nb], q.controller.asString == id, !seen.contains(nb) { seen.insert(nb); component.append(q) } }
                    i += 1
                }
                for q in component { sizes[q.id.asString] = component.count }
            }
            var population = [String: Double](); for p in r.world.statecraft.provinces.asArray { population[p.provinceId.asString] = p.population.asNumber }
            func distance(_ c: JS) -> Double { let dx = c.position.x.asNumber - previous.position.x.asNumber, dy = c.position.y.asNumber - previous.position.y.asNumber; return dx * dx + dy * dy }
            let candidates = stableSorted(r.world.cities.asArray.filter { provinces[$0.provinceId.asString]?.controller.asString == id }) { a, b in
                let pa = a.provinceId.asString, pb = b.provinceId.asString
                let sa = sizes[pa] ?? 0, sb = sizes[pb] ?? 0
                if sa != sb { return sa > sb }
                let la = provinces[pa]?.legalOwner.optionalString == id, lb = provinces[pb]?.legalOwner.optionalString == id
                if la != lb { return la }
                let popA = population[pa] ?? 0, popB = population[pb] ?? 0
                if popA != popB { return popA > popB }
                if distance(a) != distance(b) { return distance(a) < distance(b) }
                return Collate.less(a.id.asString, b.id.asString)
            }
            guard let next = candidates.first else { continue }
            let captor = provinces[previous.provinceId.asString]?.controller.optionalString ?? ""
            nation.capitalId = next.id.clone(); changed = true
            People.announce(r, kind: "capital", text: "\(nation.name.asString)迁都\(next.name.asString)", reason: "旧首都\(previous.name.asString)现由\(Vassals.name(r, captor))控制，改以\(next.name.asString)为首都。优先选择最大连片控制区内的本土城市，再依人口和距离择址。", nations: captor.isEmpty ? [id] : [id, captor], province: next.provinceId.asString)
        }
        if changed { Wars.reconcileCore(r) }
    }

    // MARK: Continuity (reconcileGovernmentContinuity47)
    static func closeLeaderRole(_ r: JS, _ nationId: String, _ reason: String) {
        let id = r.people.nations[nationId].leaderId
        if id.isNull { return }
        guard let p = People.person(r, id.asInt), !p.roles.isNull else { return }
        let roles = p.roles.asArray.filter { $0.nativeKind.optionalString == "leader" && $0.stateId.asInt == p.stateId.asInt }
        guard let first = roles.first else { return }
        if p.pastRoles.isNull { p.pastRoles = .array() }
        p.pastRoles.push(People.pastRole(first, time: r.life.gameTime.asNumber, reason: reason))
        p.roles.asArray = p.roles.asArray.filter { role in !roles.contains { $0 === role } }
    }
    public static func reconcileContinuity(_ r: JS) {
        var changed = false
        let appMode = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        // v39.0.8：零字典分配复读持久化 WorldSoA 整型实控州数与法理归属，消灭每帧 3–8 次 560 州字符串分桶！
        let soa = WorldSoA.shared(for: r)
        let nCount = soa.nationCount
        let pCtrl = soa.provController
        let pLegal = soa.provLegalOwner
        let nProvCnt = soa.nationProvCount
        let chronEnded = r.chronicle.ended
        let chronLeaders = r.chronicle.leaders
        let nationsArr = r.world.nations.asArray
        for (ni, n) in nationsArr.enumerated() {
            let hasLand = ni < nProvCnt.count ? (nProvCnt[ni] > 0) : false
            let id = n.fieldString("id")
            let ended = chronEnded.has(id)
            if hasLand && !ended { continue }
            if !hasLand && ended { continue }
            let history = chronLeaders[id]
            guard !history.isNull, let last = history.asArray.last else { continue }
            if !hasLand && !ended {
                // App 模式修复：战时全境暂被占领但仍握有法理州郡且尚在交战时，暂不提前判定“覆亡”，
                // 待和约正式割地或全吞后再定存亡，彻底杜绝“战时判亡 → 和谈归还占领地 → 第二XX国”无限死循环。
                if appMode {
                    let ni32 = Int32(ni)
                    var hasLegalLand = false
                    for leg in pLegal { if leg == ni32 { hasLegalLand = true; break } }
                    if hasLegalLand && Wars.activeCampaignCount(r, for: id) > 0 { continue }
                }
                closeLeaderRole(r, id, "extinction"); chronEnded[id] = r.world.day.clone()
                clearCollapsedArmies(r, id)
                if last.endedDay.isNull { last.endedDay = r.world.day.clone() }
                r.people.nations[id].leaderId = .null; r.people.revision = JS(r.people.revision.asNumber + 1); r.kin.lifecycle.vacancies.delete(id); r.kin.revision = JS(r.kin.revision.asNumber + 1); changed = true
                People.announce(r, kind: "extinction", text: "\(n.name.asString)失去全部领土，国家覆亡", reason: "实控领土归零，结束当前任期；人物、家族、城市与历史保留。", nations: [id], province: nil, people: [last])
            } else if hasLand && ended {
                var firstLandPid = ""
                let ni32 = Int32(ni)
                for pi in 0..<pCtrl.count where pCtrl[pi] == ni32 {
                    firstLandPid = soa.provIds[pi]
                    break
                }
                let endedDay = chronEnded[id].optionalNumber ?? -9999
                let peaceReturned = appMode && !r.sovereignty.peaceReturn.isNull && !r.sovereignty.peaceReturn[id].isNull
                let briefOccupation = appMode && (peaceReturned || (r.world.day.asNumber - endedDay) < 360)
                if peaceReturned { r.sovereignty.peaceReturn.delete(id) }
                let prevKey = r.sovereignty.reigns[last.id.asString].asInt.description
                let previous = r.kin.persons[prevKey], polity = r.civilization.nations[id].polity.optionalString ?? "Kingdom"
                chronEnded.delete(id)
                if !previous.isNull && previous.isAlive.asBool && (!["Republic", "Federation"].contains(polity) || previous.age.asInt >= 25) && (polity != "Tribal" || previous.age.asInt >= 12) {
                    People.appointKnownPerson(r, id, previous, cause: briefOccupation ? "treaty_return" : "restoration", requestedName: last.regnalName.optionalString)
                } else if !previous.isNull { People.resolveKnownSuccession(r, id, previous, cause: briefOccupation ? "treaty_return" : "restoration") }
                changed = true
                if !briefOccupation {
                    r.sovereignty.restorations[id] = JS((r.sovereignty.restorations[id].optionalNumber ?? 0) + 1); r.sovereignty.revision = JS(r.sovereignty.revision.asNumber + 1)
                    Regimes.retitleRestored(r, id)
                    let reign = history.asArray.last ?? last, active = reign.endedDay.isNull
                    let tail = active ? "，\(reign.name.asString)\(!previous.isNull && r.sovereignty.reigns[reign.id.asString].asInt == previous.id.asInt ? "复位" : "接任")" : "，领袖暂缺"
                    People.announce(r, kind: "restoration", text: "\(n.name.asString)重获领土\(tail)", reason: "故国亡后经年光复，符合本政体年龄资格的在世前任复位；否则按政体选已知候选，没有合法候选则保持空位。", nations: [id], province: firstLandPid, people: active ? [reign] : [])
                } else {
                    let reign = history.asArray.last ?? last, active = reign.endedDay.isNull
                    People.announce(r, kind: "diplomacy", text: "\(n.name.asString)依和约收回失地、重理国政", reason: "战时沦陷州郡随和约归还，国祚延续未断，不另起复国序数。", nations: [id], province: firstLandPid, people: active ? [reign] : [])
                }
            }
        }
        if changed { refreshLeaderCombat(r) }
        relocateLostCapitals(r)
    }

    /// Armies of a state that already has no provinces. App rules only, so web-parity runs keep their armies.
    /// Clears follow this client's existing destroyed-army write (SIMPLIFIED_ next to the original component list).
    static func clearCollapsedArmies(_ r: JS, _ nationId: String) {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard !r.world.provinces.asArray.contains(where: { $0.controller.asString == nationId }) else { return }
        for a in r.world.armies.asArray where a.nationId.asString == nationId && a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            let id = a.id.asString
            Daily.recordArmyRemoval(r, army: a, reason: "annexed")
            a.troops = JS(0); a.status = JS("destroyed"); a.morale = JS(0); a.supplies = JS(0); a.route = .array(); a.progress = JS(0)
            if !r.armyPositions.isNull {
                let t = r.armyPositions.records[id]
                if !t.isNull { t.status = JS("halted") }
            }
            if !r.battles.isNull { r.battles.plans.delete(id) }
            if !r.reorganization.isNull { r.reorganization.active.delete(id) }
            if !r.tactics.isNull { r.tactics.rounds.delete(id) }
        }
    }

    // MARK: Records (recordReigns47, recordStateTraits47)
    public static func recordReigns(_ r: JS) {
        let ledger = r.reigns47
        if ledger.isNull { return }
        let app = !r.regimes.isNull && r.regimes.enabled.isTruthy
        let soa = WorldSoA.shared(for: r)
        var vassalCounts = [String: Int]()
        for v in r.vassals.records.asArray where v.endedTick.isNull { if let o = v.optFieldString("overlordId") { vassalCounts[o, default: 0] += 1 } }
        func provCount(_ nationId: String) -> Int {
            guard let ni = soa.nationIndex[nationId], ni >= 0 && ni < soa.nationProvCount.count else { return 0 }
            return Int(soa.nationProvCount[ni])
        }
        func counts(_ nationId: String) -> JS {
            .array([JS.int(provCount(nationId)), JS.int(vassalCounts[nationId] ?? 0)])
        }
        var capitalByNation = [String: String](), nameByNation = [String: String]()
        if app {
            let cityProvIdx = soa.cityToProvinceIndex(r)
            for n in r.world.nations.asArray {
                let nid = n.fieldString("id")
                nameByNation[nid] = n.optFieldString("name") ?? ""
                if let cid = n.optFieldString("capitalId"), let pi = cityProvIdx[cid], pi >= 0 && pi < soa.provIds.count {
                    capitalByNation[nid] = soa.provIds[pi]
                }
            }
        }
        let civNations = r.civilization.nations
        r.chronicle.leaders.forEachEntry { nationId, reigns in
            let curLand = provCount(nationId)
            for reign in reigns.asArray {
                let rid = reign.fieldString("id")
                let row = ledger[rid]
                if row.isNull {
                    if reign.endedDay.isNull {
                        let o = JS.object(); o.start = counts(nationId); o.end = .null
                        if app {
                            o.peak = JS.int(curLand)
                            if let cp = capitalByNation[nationId] { o.capital = JS(cp) }
                            if let sn = nameByNation[nationId], !sn.isEmpty { o.stateName = JS(sn) }
                            if let pol = civNations[nationId].optFieldString("polity") { o.polity = JS(pol) }
                        }
                        ledger[rid] = o
                    }
                } else {
                    if app && reign.endedDay.isNull {
                        let prevPeak = row.peak.safeOptionalInt ?? (row.start[0].safeOptionalInt ?? 0)
                        if curLand > prevPeak { row.peak = JS.int(curLand) }
                        if row.capital.isNull, let cp = capitalByNation[nationId] { row.capital = JS(cp) }
                        if row.stateName.isNull, let sn = nameByNation[nationId], !sn.isEmpty { row.stateName = JS(sn) }
                        if row.polity.isNull, let pol = civNations[nationId].optFieldString("polity") { row.polity = JS(pol) }
                    }
                    if row.end.isNull && !reign.endedDay.isNull { row.end = counts(nationId) }
                }
            }
        }
    }
    static func generateStateTraits(_ seed: String, _ nationId: String) -> [String] {
        var s = People.nameSeed("\(seed)/state-traits47/\(nationId)")
        func next() -> Double { s = s &* 1664525 &+ 1013904223; return Double(s) / 4294967296 }
        let count = 2 + Int((next() * 4).rounded(.down))
        var pool = stateTraits, out = [String]()
        while out.count < count && !pool.isEmpty { out.append(pool.remove(at: Int((next() * Double(pool.count)).rounded(.down)))) }
        return out
    }
    public static func recordStateTraits(_ r: JS) {
        let ledger = r.stateTraits47
        if ledger.isNull { return }
        let upperNations = r.upperCombat.nations
        let persNations = r.combatPersonnel.nations
        let dstNations = r.destiny.nations
        var seedStr: String? = nil
        for n in r.world.nations.asArray {
            let id = n.fieldString("id")
            var entry = ledger[id]
            if entry.isNull {
                let seed = seedStr ?? { let s = r.world.custom.seed.asString; seedStr = s; return s }()
                entry = .array(generateStateTraits(seed, id).map { JS($0) })
                ledger[id] = entry
            }
            let combat = upperNations[id]
            if combat.isNull { continue }
            let rawArr = entry.asArray
            var hasField = false, hasSiege = false, manifest = false
            var wantCount = 0
            var combatMask: UInt8 = 0
            for item in rawArr {
                switch item.asString {
                case "WellTrained":      combatMask |= 1
                case "CoreDefense":      combatMask |= 2
                case "HomelandDefense":  combatMask |= 4
                case "Conqueror":        combatMask |= 8
                case "StrengthenCore":   combatMask |= 16
                case "FieldCombatElite": hasField = true
                case "SiegeCapture":     hasSiege = true
                case "ManifestDestiny":  manifest = true
                default: break
                }
            }
            for bit in 0..<5 where (combatMask & (1 << bit)) != 0 { wantCount += 1 }
            let curCombatArr = combat.traits.asArray
            var combatMatches = (curCombatArr.count == wantCount)
            if combatMatches && wantCount > 0 {
                var idx = 0
                for bit in 0..<5 where (combatMask & (1 << bit)) != 0 {
                    if curCombatArr[idx].asString != combatTraits[bit] { combatMatches = false; break }
                    idx += 1
                }
            }
            if !combatMatches {
                var want = [JS]()
                want.reserveCapacity(wantCount)
                for bit in 0..<5 where (combatMask & (1 << bit)) != 0 { want.append(JS(combatTraits[bit])) }
                combat.traits = .array(want)
            }
            let personnel = persNations[id]
            if !personnel.isNull {
                let wantDmgCount = (hasField ? 1 : 0) + (hasSiege ? 1 : 0)
                let curDmg = personnel.damageTraits.asArray
                var dmgMatches = (curDmg.count == wantDmgCount)
                if dmgMatches {
                    var idx = 0
                    if hasField { if curDmg[idx].asString != "FieldCombatElite" { dmgMatches = false }; idx += 1 }
                    if dmgMatches && hasSiege { if curDmg[idx].asString != "SiegeCapture" { dmgMatches = false } }
                }
                if !dmgMatches {
                    var out = [JS]()
                    if hasField { out.append(JS("FieldCombatElite")) }
                    if hasSiege { out.append(JS("SiegeCapture")) }
                    personnel.damageTraits = .array(out)
                }
            }
            let destiny = dstNations[id]
            if !destiny.isNull && destiny.manifest.asBool != manifest {
                destiny.manifest = JS.bool(manifest)
                if manifest {
                    var rng = Destiny.Random(seed: UInt32(truncatingIfNeeded: Int64(destiny.seed.asNumber)))
                    destiny.manifestCount = JS.int(rng.intRange(2, 5)); destiny.seed = JS.num(Double(rng.seed))
                }
                r.destiny.revision = JS.num(r.destiny.revision.asNumber + 1)
            }
        }
    }
}
