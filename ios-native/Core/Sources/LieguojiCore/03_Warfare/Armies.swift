import Foundation

/// Armies on the run state: where each live army stands (army-space47), new armies with every record
/// they need (civilization47-monthly-muster createForce47) and the monthly muster (musterMonth47).
public enum Armies {
    static let f = Native.fr
    /// The force bridge (travel graph) of the running world.
    public static var bridge: ForceBridge?
    /// The travel cell under each province centre (locateTravelCell47 of the province's centre).
    public static var homeCells = [String: Int]()

    // MARK: Army space (readArmySpace47)
    public struct Located { public let army: JS; public let travel: JS; public let province: JS?; public let cell: Int }
    public static func space(_ r: JS) -> [Located] {
        guard let bridge else { return [] }
        var out = [Located]()
        // Each army's cell, kept per travel record: every move writes a new record object (positions are
        // never edited in place), so a record seen before stands where it stood. The record is held, so
        // its identity cannot be reused. The world is read several times a tick; decoding every army's
        // path each time was the largest share of a day on maps of a few hundred armies.
        if spaceWorld?.ref !== r { spaceCache = [:]; spaceWorld = WeakBox(r) }
        let provinces = r.world.provinces
        let armiesArr = r.world.armies.asArray
        out.reserveCapacity(armiesArr.count)
        let records = r.armyPositions.records
        for a in armiesArr where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
            let id = a.fieldString("id"), t = records[id]
            let cell: Int
            if let c = spaceCache[id], c.record === t { cell = c.cell }
            else { cell = bridge.graph.location(bridge.travel(t)).cell; spaceCache[id] = (t, cell) }
            let q = bridge.graph.provinces.indices.contains(cell) ? Int(bridge.graph.provinces[cell]) : -1
            out.append(Located(army: a, travel: t, province: (q >= 0 && q < provinces.length) ? provinces[q] : nil, cell: cell))
        }
        if spaceCache.count > out.count * 2 + 64 {
            let live = Set(out.map { $0.army.id.asString })
            spaceCache = spaceCache.filter { live.contains($0.key) }
        }
        return out
    }
    static var spaceCache = [String: (record: JS, cell: Int)]()
    static var spaceWorld: WeakBox<JS>?
    /// landHolders47: armies standing on the province's land, retreaters excluded.
    public static func landHolders(_ space: [Located], _ province: String) -> [JS] {
        space.filter { $0.province?.id.asString == province && $0.army.status.asString != "retreating" }.map(\.army)
    }

    // MARK: New armies (createForce47)
    /// 军号: a second army raised under the same name is 第二团, 第三团… (app worlds).
    static func armyName(_ r: JS, _ base: String) -> String {
        guard UnitKinds.enabled else { return base }
        let used = Set(r.world.armies.asArray.filter { $0.troops.asNumber > 0 }.compactMap { $0.name.optionalString })
        if !used.contains(base) { return base }
        let digits = Array("零一二三四五六七八九")
        for k in 2..<100 {
            let n = k < 10 ? String(digits[k]) : (k >= 20 ? String(digits[k / 10]) : "") + "十" + (k % 10 == 0 ? "" : String(digits[k % 10]))
            let name = base + "第" + n + "团"
            if !used.contains(name) { return name }
        }
        return base
    }
    static func stateTraits(_ r: JS, _ id: String) -> [String] {
        if r.stateTraits47.isNull { return [] }
        let l = r.stateTraits47[id]
        return l.isNull ? Government.generateStateTraits(r.world.custom.seed.asString, id) : l.asArray.map(\.asString)
    }
    static func damageTraits(_ r: JS, _ id: String) -> [String] {
        if !r.stateTraits47.isNull { let t = stateTraits(r, id); return ["FieldCombatElite", "SiegeCapture"].filter { t.contains($0) } }
        let d = r.combatPersonnel.nations[id].damageTraits
        return d.isNull ? [] : d.asArray.map(\.asString)
    }
    static func speed(seed: String, armyId: String, nationId: String, tick: Int, cavalry: Bool) -> Double {
        func json(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let h = People.nameSeed("[\(json(seed)),\(json(armyId)),\(json(nationId)),\(tick),\"army-speed47\"]")
        let draw = f(Double(h) / 4294967296), ordinary = f(f(f(0.7) + f(f(f(1.1) - f(0.7)) * draw)) * f(1.5))
        return cavalry ? f(1.9499999284744263) : ordinary
    }
    static func median(_ r: JS) -> Double {
        let values = r.world.statecraft.provinces.asArray.map(\.population.asNumber).sorted()
        guard !values.isEmpty else { return 10_000 }
        let mid = values.count >> 1
        return values.count % 2 == 1 ? values[mid] : (values[mid - 1] + values[mid]) / 2
    }
    private struct TerrainHarshInfo {
        let harsh: Bool
        let isTundra11: Bool
        let mountain: Bool
    }
    private static var terrainHarshCache: (provinces: WeakBox<JS>, map: [String: TerrainHarshInfo])?
    private static func terrainHarshInfo(_ r: JS, provinceId: String) -> TerrainHarshInfo? {
        let tc = r.terrainContext
        guard !tc.isNull else { return nil }
        let provs = tc.provinces
        guard !provs.isNull else { return nil }
        if let hit = terrainHarshCache, hit.provinces.ref === provs {
            return hit.map[provinceId]
        }
        var built = [String: TerrainHarshInfo](minimumCapacity: provs.objectCount)
        provs.forEachEntry { pid, land in
            if land.isNull { return }
            var main = 4
            if !land.biomes.isNull {
                let arr = land.biomes.asArray
                if !arr.isEmpty {
                    var bestIdx = 0
                    var bestVal = arr[0].asNumber
                    for i in 1..<arr.count {
                        let v = arr[i].asNumber
                        if v > bestVal { bestVal = v; bestIdx = i }
                    }
                    main = bestIdx
                }
            }
            let harsh = (main == 1 || main == 2 || main == 10 || main == 11)
            built[pid] = TerrainHarshInfo(harsh: harsh, isTundra11: main == 11, mountain: land.mountain.isTruthy)
        }
        terrainHarshCache = (WeakBox(provs), built)
        return built[provinceId]
    }
    /// 州郡地理与人口密度权重（用于遏制西伯利亚/撒哈拉/青藏等广袤低密度地带仅靠面积无限爆兵）。
    private static func provinceDensityFactor(_ r: JS, provinceId: String, population: Double, medianPop: Double) -> Double {
        let popRatio = population / max(1.0, medianPop)
        var factor = max(0.55, min(1.28, 0.72 + popRatio * 0.28))
        if let info = terrainHarshInfo(r, provinceId: provinceId) {
            if info.harsh && popRatio < 1.1 {
                factor *= (info.isTundra11 ? 0.58 : 0.68)
            } else if info.mountain && popRatio < 0.85 {
                factor *= 0.82
            }
        }
        return max(0.35, min(1.32, factor))
    }
    /// v25.0.0：接收月结预建的 `land`/`medianPop`/`scById`，彻底消除 `muster()` 对 27+ 国重复全图筛选、排序与地形扫描的月结卡顿！
    private static func maxArmiesCapFast(
        _ r: JS,
        nationId id: String,
        land: [JS],
        medianPop med: Double,
        scById: [String: JS],
        totalProvinces: Int
    ) -> Int {
        guard !land.isEmpty else { return 0 }
        let app = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        if !app {
            return max(1, Int((Double(land.count) * f(2.0 / 3.0)).rounded(.down)))
        }
        // 若历史剧本显式给出该国军团编制上限，按动员法弹性缩放后直接采用
        if !r.regimes.historicalPower.isNull, let explicitCap = r.regimes.historicalPower[id].maxArmies.optionalNumber, explicitCap > 0 {
            let mobMult = NuclearWarfare.mobilization(r, nationId: id).milProdMult
            return max(1, Int((explicitCap * mobMult).rounded()))
        }
        var effectiveLand = 0.0
        for p in land {
            let pid = p.fieldString("id")
            let pop = scById[pid]?.fieldNumber("population") ?? med
            effectiveLand += provinceDensityFactor(r, provinceId: pid, population: pop, medianPop: med)
        }
        // 广土递减收益：超过 14 个等效州后边际增幅折减 55%，确保稠密工业国质量与规模不输广袤荒原大国
        let dampedLand = effectiveLand <= 14.0 ? effectiveLand : (14.0 + (effectiveLand - 14.0) * 0.45)
        let indIdx = NuclearWarfare.industryIndex(r, nationId: id)
        let mpScale = NuclearWarfare.manpowerScale(r, nationId: id)
        let mobMult = NuclearWarfare.mobilization(r, nationId: id).milProdMult
        let greatPowerBoost = indIdx >= 1.8 ? 1.20 : (indIdx >= 1.35 ? 1.10 : 1.0)
        let powerFactor = max(0.45, min(1.60, (0.55 + 0.45 * indIdx) * mpScale * mobMult * greatPowerBoost))
        let scale = min(1, (80 / Double(max(80, totalProvinces))).squareRoot())
        let effPerProv = min(1.05, Tuning.current.armiesPerProvince)
        return max(1, Int((dampedLand * f(effPerProv * scale) * powerFactor).rounded(.down)))
    }
    /// 核算某国常备军团编制上限（App 模式以工业指数、人口密度与动员法案取代纯领土面积，彻底避免俄/苏西伯利亚面积碾压）。
    public static func maxArmiesCap(_ r: JS, nationId id: String) -> Int {
        let allProvs = r.world.provinces.asArray
        let land = allProvs.filter { $0.controller.optionalString == id && $0.legalOwner.optionalString == id }
        guard !land.isEmpty else { return 0 }
        let app = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        if !app {
            return max(1, Int((Double(land.count) * f(2.0 / 3.0)).rounded(.down)))
        }
        if !r.regimes.historicalPower.isNull, let explicitCap = r.regimes.historicalPower[id].maxArmies.optionalNumber, explicitCap > 0 {
            let mobMult = NuclearWarfare.mobilization(r, nationId: id).milProdMult
            return max(1, Int((explicitCap * mobMult).rounded()))
        }
        let med = median(r)
        let scProvs = r.world.statecraft.provinces.asArray
        var scById = [String: JS](minimumCapacity: scProvs.count)
        for s in scProvs { scById[s.fieldString("provinceId")] = s }
        return maxArmiesCapFast(r, nationId: id, land: land, medianPop: med, scById: scById, totalProvinces: allProvs.count)
    }
    public static func strength(_ r: JS, _ home: String) -> Int {
        let med = median(r)
        let pop = r.world.statecraft.provinces.asArray.first { $0.provinceId.asString == home }?.population.asNumber ?? med
        let prov = r.world.provinces.asArray.first { $0.id.asString == home }
        return strengthFast(r, home, pop: pop, medianPop: med, prov: prov)
    }
    /// v10.0.0 O(1) 兵力核算快路径：接收预索引字典与中位人口，彻底消除 300–800 州大图月结时的 O(P²) 线性遍历瓶颈。
    private static func strengthFast(_ r: JS, _ home: String, pop: Double, medianPop med: Double, prov: JS?) -> Int {
        let base = Muster.legionStrength(pop, median: med)
        guard UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy else { return base }
        let owner = prov?.controller.optionalString ?? ""
        let indIdx = owner.isEmpty ? 1.0 : NuclearWarfare.industryIndex(r, nationId: owner)
        let mpScale = owner.isEmpty ? 1.0 : NuclearWarfare.manpowerScale(r, nationId: owner)
        let density = provinceDensityFactor(r, provinceId: home, population: pop, medianPop: med)
        let bigMapCorpsBoost = r.world.provinces.length >= 300 ? 1.30 : 1.0
        let mult = max(0.45, min(2.85, indIdx.squareRoot() * mpScale * (0.65 + 0.35 * density) * bigMapCorpsBoost))
        return max(500, Int((Double(base) * mult / 100.0).rounded() * 100.0))
    }
    @discardableResult
    public static func create(_ r: JS, nation: String, home: String, kind: String, preProv: JS? = nil, preStrength: Int? = nil, preCityName: String? = nil, deployment: (point: TravelPoint, id: Int)? = nil) -> Int {
        let t = r.tactics
        var id: String
        repeat { id = "force-\(t.nextArmyId.asInt)"; t.nextArmyId = JS(t.nextArmyId.asNumber + 1) } while t.forces.has(id)
        guard let p = preProv ?? r.world.provinces.asArray.first(where: { $0.id.asString == home }), let cell = homeCells[home] else { return 0 }
        // 天下规则: the world's levy size scales new armies (app rules only).
        let baseStr = preStrength ?? strength(r, home)
        let troops = UnitKinds.enabled ? max(1, Int((Double(baseStr) * Regimes.rule(r, "levy")).rounded())) : baseStr
        let rawUnitIdx = t.nextArmyId.asInt - 2
        let unitCount = max(1, Muster.units.count)
        var unit = Muster.units[((rawUnitIdx % unitCount) + unitCount) % unitCount]
        // App rules: strict era-locked arms by HistoricalEra & culture!
        if UnitKinds.enabled {
            let era = HistoricalEra.current(r)
            let culture = r.civilization.isNull ? "" : (r.civilization.nations[nation].cultureId.optionalString ?? "")
            let k: UnitKinds.Kind
            if era.isColdWeaponEra {
                let candidate = Regimes.pickUnit(r, nation, id: id)
                k = UnitKinds.isAllowed(candidate.key, in: era) ? candidate : UnitKinds.pickForEra(era, culture: culture, id: id)
            } else {
                k = UnitKinds.pickForEra(era, culture: culture, id: id)
            }
            unit = Muster.Unit(key: k.key, name: Regimes.unitName(r, nation, k))
            Regimes.noteExtraUnit(r, army: id, k)
        }
        let name = preCityName ?? r.world.cities.asArray.first { $0.provinceId.asString == home }?.name.asString ?? p.name.asString
        let finalArmyName: String
        if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy {
            finalArmyName = Regimes.assignArmyBranchAndName(r, nation: nation, armyId: id, home: home, unitKey: unit.key, unitName: unit.name, kind: kind).name
        } else {
            finalArmyName = armyName(r, name + (kind == "emergency" ? "动员" : "") + unit.name)
        }
        let a = JS.object()
        a.id = JS(id); a.name = JS(finalArmyName); a.nationId = JS(nation); a.provinceId = JS(home); a.originId = JS(home)
        a.troops = JS(troops); a.morale = JS(80); a.supplies = JS(100); a.status = JS("idle"); a.route = .array(); a.progress = JS(0)
        r.world.armies.push(a)
        r.units[id] = JS(unit.key)
        let force = JS.object(); force.homeId = JS(home); force.kind = JS(kind); force.fullStrength = JS(troops); t.forces[id] = force
        let travel = JS.object()
        travel.version = JS(1); travel.armyId = JS(id); travel.origin = deployment.map { ForceBridge.json($0.point) } ?? p.center.clone(); travel.nodes = .array([JS(deployment?.id ?? cell)]); travel.leg = JS(0); travel.offset = JS(0); travel.crossed = JS(false); travel.status = JS("arrived")
        r.armyPositions.records[id] = travel
        RunWindow.noteTravelRecordMutation()
        let tick = r.clock.tick.asInt, cavalry = stateTraits(r, nation).contains("CavalryTradition")
        let s = JS.object(); s.nationAtInitialization = JS(nation); s.initializedTick = JS(tick); s.cavalryTradition = JS(cavalry)
        s.base = JS(speed(seed: r.world.custom.seed.asString, armyId: id, nationId: nation, tick: tick, cavalry: cavalry)); r.forceSpeed.armies[id] = s
        let traits = damageTraits(r, nation)
        let c = JS.object(); c.nationAtInitialization = JS(nation); c.initializedTick = JS(tick); c.command = JS("central"); c.damageTraitsAtInitialization = .array(traits.map { JS($0) })
        c.damageToArmy = JS(f((traits.contains("FieldCombatElite") ? f(1.5) : 1) * 40)); c.damageToProvince = JS(f((traits.contains("SiegeCapture") ? f(1.5) : 1) * 10)); r.combatPersonnel.armies[id] = c
        let d = JS.object(); d.targetId = .null; d.garrisonId = .null; d.campaignId = .null; d.decision = JS("waiting"); d.nextTick = JS(0); d.issuedTick = .null; d.reason = JS("等待自主军令评估。")
        r.armyAutonomy.armies[id] = d
        let u = JS.object(); u.base = JS(f(f(1) * 1.25)); u.initializedTick = JS(tick); r.upperCombat.armies[id] = u
        return troops
    }

    // MARK: Monthly muster (musterMonth47)
    public static func muster(_ r: JS, soa existingSoA: WorldSoA? = nil) {
        let day = r.world.day.asInt, month = day / 30
        if day % 30 != 0 || r.dailyEconomy.lastMusterMonth.asInt >= month { return }
        Wars.reconcileCore(r)
        // v16.5.0/v25.0.0/v35.0.0：复用持久化 WorldSoA + 预分桶全图州属、在世常备军与驻军索引，将 40 国 × 835 州 × 400 军 O(N·P·A) 降至 O(P + A)！
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        @inline(__always) func atWar(_ a: String, _ b: String) -> Bool { soa.isAtWar(a, b) }
        func alive(_ a: JS) -> Bool { a.troops.asNumber > 0 && a.status.asString != "destroyed" }
        let allProvinces = r.world.provinces.asArray
        var provById = [String: JS](minimumCapacity: allProvinces.count)
        var ownedByNation = [String: [JS]]()
        var legalOwnedByNation = [String: [JS]]()
        for pr in allProvinces {
            let pid = pr.id.asString
            let ctrl = pr.controller.asString
            provById[pid] = pr
            ownedByNation[ctrl, default: []].append(pr)
            if pr.legalOwner.asString == ctrl {
                legalOwnedByNation[ctrl, default: []].append(pr)
            }
        }
        let allStatecraftProvs = r.world.statecraft.provinces.asArray
        var scById = [String: JS](minimumCapacity: allStatecraftProvs.count)
        for sp in allStatecraftProvs { scById[sp.provinceId.asString] = sp }
        let medPop = median(r)
        let initialSpace = space(r)
        var holdersByProv = [String: [Int]]()
        var idleEmergByNation = [String: [Located]]()
        for v in initialSpace {
            let st = v.army.status.asString
            if st != "retreating", let pid = v.province?.id.asString, let ni = soa.nationIndex[v.army.nationId.asString] {
                holdersByProv[pid, default: []].append(ni)
            }
            if st == "idle", let p = v.province,
               p.controller.asString == v.army.nationId.asString,
               r.tactics.forces[v.army.id.asString].kind.asString == "emergency",
               ["arrived", "halted"].contains(v.travel.status.asString) {
                idleEmergByNation[v.army.nationId.asString, default: []].append(v)
            }
        }
        var standingByNation = [String: Int]()
        var emergCountByNation = [String: Int]()
        var atHomeGlobal = [String: Int]()
        for a in r.world.armies.asArray where alive(a) {
            let aid = a.id.asString
            let nid = a.nationId.asString
            let fk = r.tactics.forces[aid].kind.asString
            if fk == "emergency" {
                emergCountByNation[nid, default: 0] += 1
            } else {
                standingByNation[nid, default: 0] += 1
            }
            atHomeGlobal[r.tactics.forces[aid].homeId.asString, default: 0] += 1
        }
        @inline(__always) func safeProv(_ province: String, nationIdx: Int) -> Bool {
            guard nationIdx >= 0, soa.hasAnyWar[nationIdx] != 0 else { return true }
            guard let present = holdersByProv[province] else { return true }
            return !present.contains { soa.isAtWar(nationIdx, $0) }
        }

        let app = UnitKinds.enabled
        let regimesOn = app && !r.regimes.isNull && r.regimes.enabled.isTruthy
        let bigAppMap = regimesOn && allProvinces.count >= 240
        var totalArmies = r.world.armies.length
        var cityNameByProvCache: [String: String]? = nil
        func cityNameFor(_ pid: String) -> String? {
            if let m = cityNameByProvCache { return m[pid] }
            var built = [String: String](minimumCapacity: r.world.cities.length)
            for c in r.world.cities.asArray {
                let cpid = c.fieldString("provinceId")
                if built[cpid] == nil { built[cpid] = c.fieldString("name") }
            }
            cityNameByProvCache = built
            return built[pid]
        }
        var anyRosterChanged = false

        for n in r.world.nations.asArray {
            let id = n.id.asString
            let nIdx = soa.nationIndex[id] ?? -1
            let owned = ownedByNation[id] ?? []
            let land = legalOwnedByNation[id] ?? []
            let warNow = soa.isNationAtWar(id)
            let isIndPower = bigAppMap && NuclearWarfare.industryIndex(r, nationId: id) >= 1.65
            let perHome = bigAppMap ? ((warNow && isIndPower) ? 2 : 1) : (app ? min(2, Tuning.current.armiesAtHome) : 1)
            let appHardCap = bigAppMap ? 320 : min(340, max(160, allProvinces.count * 2))
            let baseGlobalCap = app ? min(Tuning.current.armyCap, appHardCap) : 500
            let globalCap = (bigAppMap && warNow) ? min(Tuning.current.armyCap, baseGlobalCap + 90) : baseGlobalCap
            let cap: Int
            if regimesOn {
                cap = maxArmiesCapFast(r, nationId: id, land: land, medianPop: medPop, scById: scById, totalProvinces: allProvinces.count)
            } else {
                let scale = app ? min(1, (80 / Double(max(80, allProvinces.count))).squareRoot()) : 1
                cap = land.isEmpty ? 0 : max(1, Int((Double(land.count) * f(app ? Tuning.current.armiesPerProvince * scale : 2.0 / 3.0)).rounded(.down)))
            }
            var formed = 0, cost = 0
            var standing = standingByNation[id] ?? 0
            for p in land {
                if Regimes.isBlank(r, id) || standing >= cap || totalArmies >= globalCap { break }
                let pid = p.id.asString
                if !safeProv(pid, nationIdx: nIdx) || (atHomeGlobal[pid] ?? 0) >= perHome { continue }
                guard let data = scById[pid] else { continue }
                let pop = data.population.asNumber
                let strVal = strengthFast(r, pid, pop: pop, medianPop: medPop, prov: p)
                let required = Int((Double(strVal) / 10 + 0.5).rounded(.down))
                if pop < Double(required) { continue }
                create(r, nation: id, home: pid, kind: "regular", preProv: p, preStrength: app ? strVal : nil, preCityName: cityNameFor(pid) ?? p.name.asString)
                data.population = JS.num(pop - Double(required)); formed += 1; cost += required; anyRosterChanged = true
                standing += 1; atHomeGlobal[pid, default: 0] += 1; totalArmies += 1
            }
            standingByNation[id] = standing
            if formed > (UnitKinds.enabled ? 3 : 0) { People.announce(r, kind: UnitKinds.enabled ? "regular" : "diplomacy", text: "\(n.name.asString)新编\(formed)支常备军", reason: "按故乡编制征集，本次扣内部人口\(cost)；每支新军同时建立真实位置、速度和基础战力记录。", nations: [id], province: nil) }
            if !warNow {
                let emergTotal = emergCountByNation[id] ?? 0
                let eligible = idleEmergByNation[id] ?? []
                let limit = Int((Double(emergTotal) * 0.1).rounded(.up))
                for v in eligible.prefix(limit) {
                    let a = v.army
                    Daily.recordArmyRemoval(r, army: a, reason: "disbanded")
                    a.troops = JS.int(0); a.status = JS.str("destroyed"); a.morale = JS.int(0); a.supplies = JS.int(0); a.route = .array(); a.progress = JS.int(0)
                    let t = v.travel.clone(); t.status = JS.str("halted"); r.armyPositions.records[a.id.asString] = t
                    RunWindow.noteTravelRecordMutation()
                    r.battles.plans.delete(a.id.asString); r.reorganization.active.delete(a.id.asString); r.tactics.rounds.delete(a.id.asString)
                    anyRosterChanged = true
                }
                let count = min(eligible.count, limit)
                if count > 0 { People.announce(r, kind: "diplomacy", text: "\(n.name.asString)遣散\(count)支应急军", reason: "和平月结，仅遣散实际回到本国陆地停驻的应急军；海上、在途或尚未归国者保留。不记作战死。", nations: [id], province: nil) }
                continue
            }
            let history = r.tactics.mobilizations[id]
            if !history.lastMonth.isNull && month - history.lastMonth.asInt < 12 || history.recent.length == 3 && month - history.recent[0].asInt < 60 { continue }
            let threshold = r.upperCombat.nations[id].coreThreshold.asNumber
            let cores = owned.filter { r.upperCombat.provinces[$0.id.asString].distance.asNumber <= threshold }, ids = Set(cores.map(\.id.asString))
            if !cores.contains(where: { c in c.neighbors.asArray.contains { nb in let nid = nb.asString; return !ids.contains(nid) && atWar(id, provById[nid]?.controller.asString ?? "") } }) { continue }
            let leaderId = r.people.nations[id].leaderId
            let traits: [Muster.Trait]? = leaderId.isNull ? nil : r.people.persons[leaderId.asInt.description].traits.asArray.map { t in
                let x = Nobility.trait(t.asString); return Muster.Trait(modifier: x?.emergencyMobilizationModifier.optionalNumber ?? 0, allowed: x?.canEmergencyMobilization.optionalBool != false)
            }
            let q = Muster.emergencyQuantity(destiny: r.destiny.nations[id].destiny.asNumber, traits: traits)
            let places = (cores.isEmpty ? owned : cores).filter { safeProv($0.id.asString, nationIdx: nIdx) }
            let emergencyCap = app ? globalCap : 500
            if !q.allowed || q.count < 0 || places.isEmpty || totalArmies + q.count > emergencyCap { continue }
            history.lastMonth = JS.int(month); history.recent = .array(Array((history.recent.asArray.map(\.asInt) + [month]).suffix(3)).map { JS.int($0) })
            for _ in 0..<q.count {
                if Regimes.isBlank(r, id) { break }
                let rawSeed = t(r).seed.asNumber
                let baseSeed: UInt32 = rawSeed.isFinite ? UInt32(truncatingIfNeeded: Int64(max(-9.0e18, min(9.0e18, rawSeed)))) : 1
                let seed = baseSeed &* 1664525 &+ 1013904223
                t(r).seed = JS.num(Double(seed))
                let targetP = places[Int(seed % UInt32(places.count))]
                let tpid = targetP.id.asString
                let tPop = scById[tpid]?.population.asNumber ?? medPop
                let eStr = app ? strengthFast(r, tpid, pop: tPop, medianPop: medPop, prov: targetP) : 0
                create(r, nation: id, home: tpid, kind: "emergency", preProv: targetP, preStrength: app ? eStr : nil, preCityName: cityNameFor(tpid) ?? targetP.name.asString)
                totalArmies += 1; anyRosterChanged = true
            }
            if q.count > 0 { People.announce(r, kind: UnitKinds.enabled ? "emergency" : "diplomacy", text: "\(n.name.asString)进行一次紧急动员，征招\(q.count)个军团", reason: "原月检国运与君主特性决定数量；网页按安全核心集结、保留年度与五年冷却，不扣常备兵源或粮储。", nations: [id], province: nil) }
        }
        r.dailyEconomy.lastMusterMonth = JS.int(month)
        if regimesOn {
            consolidateCorps(r, existingSpace: anyRosterChanged ? nil : initialSpace)
        }
    }

    /// Old voyages store the passenger separately from today's carrier claim.
    /// A one-sided reference still reserves the unit until the voyage is reconciled.
    static func passengers(_ r: JS) -> Set<String> {
        var ids = Set(Naval.fleets(r).compactMap { $0.fieldString("status") == "lost" ? nil : $0.passageArmyId.optionalString })
        for (_, mission) in r.voyages.missions.objectEntries {
            if let id = mission.armyId.optionalString { ids.insert(id) }
        }
        for cargo in r.transports.cargo.asArray {
            if let id = cargo.army.id.optionalString ?? cargo.armyId.optionalString { ids.insert(id) }
        }
        return ids
    }

    static func heldForMeeting(_ r: JS) -> Set<String> {
        Set(r.forceContacts.pairs.asArray.flatMap { [$0.fieldString("a"), $0.fieldString("b")] })
    }

    /// Recheck the same live protections when choosing a pair and when a march ends.
    static func protectedCorps(_ r: JS, army: JS, manual: Set<String>) -> Bool {
        let id = army.fieldString("id"), rules = r.regimes
        if id.isEmpty || MotionSmoothingV178.protectedFormation(army, manual: manual) ||
            !rules.manualArmies[id].isNull || !rules.manualOrders[id].isNull ||
            rules.armyWaypoints[id].optionalArray?.isEmpty == false || !r.reorganization.active[id].isNull ||
            CarrierTransit.inService(r, id) { return true }
        let order = rules.campaignOrders[id]
        return !order.passage.isNull || (order.untilDay.safeOptionalInt ?? -1) >= r.world.day.asInt
    }

    /// Force only bypasses the scheduling and size filters. A meeting still
    /// requires real contact and both formations must be free for reassignment.
    @discardableResult
    public static func consolidateCorps(_ r: JS, force: Bool = false, existingSpace: [Located]? = nil) -> Int {
        guard UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy else { return 0 }
        if !force && Regimes.rule(r, "autoConsolidate") < 0.5 { return 0 }
        let provCount = r.world.provinces.length
        let maxCorpsTroops: Double = provCount >= 600 ? 65_000.0 : (provCount >= 300 ? 45_000.0 : 32_000.0)
        var manual = Set(r.voyages.manualArmies.asArray.map(\.asString))
        manual.formUnion(passengers(r))
        let held = heldForMeeting(r)
        let pending = r.regimes.mergingInto
        // Receiving troops need their identity, not an exclusive lock on the
        // whole formation. Count valid inbound reservations and allow another
        // donor when there is room. A broken reference must first be reconciled.
        var inbound = [String: Double]()
        var unresolved = Set<String>()
        if pending.objectCount > 0 {
            let live = Dictionary(r.world.armies.asArray.map { ($0.fieldString("id"), $0) },
                                  uniquingKeysWith: { _, _ in JS.null })
            for (id, target) in pending.objectEntries.sorted(by: { $0.0 < $1.0 }) {
                guard let to = target.optionalString, !to.isEmpty else { continue }
                guard id != to, let source = live[id], let receiver = live[to],
                      let count = source.troops.optionalNumber, count.isFinite, count > 0,
                      let nation = source.nationId.optionalString, nation == receiver.nationId.optionalString,
                      source.fieldString("status") != "destroyed" else {
                    unresolved.insert(to)
                    continue
                }
                inbound[to, default: 0] += count
            }
        }
        let sp = existingSpace ?? space(r)
        guard sp.count >= 2 else { return 0 }
        // A caller may hold a pre-retirement snapshot, including a previous
        // world with reused identifiers. Only accept live objects and records.
        let roster = existingSpace.map { _ in Set(r.world.armies.asArray.map { ObjectIdentifier($0) }) }

        let mergeCfg = AIConfig.current.autoMerge
        let mapScale = r.scale.optionalNumber ?? 1.0
        let seaProximity = mergeCfg.seaMergeProximity * max(0.25, mapScale)
        let smallLandThreshold = mergeCfg.minExpeditionaryArmyTroops
        let tinySeaThreshold = mergeCfg.seaTinyTransportTroops

        var buckets = [String: [Located]]()
        buckets.reserveCapacity(sp.count)
        var seaSmallByNation = [String: [Located]]()
        let bridge = Armies.bridge
        let g = bridge?.graph
        let portProvIds: Set<String> = Set((Naval.sea?.ports ?? []).map(\.provinceId))

        for v in sp {
            let a = v.army
            let id = a.id.asString
            let st = a.status.asString
            let troops = a.troops.asNumber
            guard troops.isFinite, troops > 0, !a.fieldString("nationId").isEmpty,
                  st != "destroyed", st != "fighting", st != "retreating",
                  (held.isEmpty || !held.contains(Daily.key("army", id))),
                  !unresolved.contains(id), pending[id].isNull,
                  !protectedCorps(r, army: a, manual: manual),
                  roster?.contains(ObjectIdentifier(a)) != false,
                  r.armyPositions.records[id] === v.travel, v.travel.nodes.length > 0,
                  v.travel.status.optionalString == "arrived" || v.travel.status.optionalString == "halted"
            else { continue }

            if let prov = v.province {
                let isSmallAtPort = troops < smallLandThreshold && portProvIds.contains(prov.id.asString)
                // 大图常规整编 + 任意尺寸地图港口/同州碎小部队整编（彻底解决岛屿 8 港口陆军扎堆与小图不合编问题）
                guard force || provCount >= 100 || isSmallAtPort || troops < smallLandThreshold else { continue }
                let bucketKey = a.nationId.asString + "\u{1F}" + prov.id.asString
                buckets[bucketKey, default: []].append(v)
            } else {
                // Only legacy independent transports qualify. A missing province
                // does not prove that this is a valid water cell.
                guard let g, g.provinces.indices.contains(v.cell), g.isSea(v.cell) else { continue }
                guard inbound[id] == nil, troops < tinySeaThreshold || force else { continue }
                seaSmallByNation[a.nationId.asString, default: []].append(v)
            }
        }

        var mergedCount = 0
        // 1) 陆地与港口合编（按排序键遍历保证 100% 确定性；v39.3.8 预提取将领标记，消除排序比较器内 O(k log k) JS 查表）
        for bucketKey in buckets.keys.sorted() {
            guard let group = buckets[bucketKey], group.count >= 2 else { continue }
            let sorted = group.map { item -> (item: Located, hasCmd: Bool, troops: Double, id: String) in
                let id = item.army.id.asString
                return (item, inbound[id] != nil || MilitaryDoctrines.commander(r, armyId: id) != nil, item.army.troops.asNumber, id)
            }.sorted { lhs, rhs in
                if lhs.hasCmd != rhs.hasCmd { return lhs.hasCmd }
                if lhs.troops != rhs.troops { return lhs.troops > rhs.troops }
                return lhs.id < rhs.id
            }

            var anchors = [Located]()
            anchors.reserveCapacity(sorted.count)
            for entry in sorted {
                let item = entry.item
                let donor = item.army
                let donorId = entry.id
                let donorTroops = entry.troops
                let donorHasCmd = entry.hasCmd

                var targetIdx: Int? = nil
                if !donorHasCmd {
                    for i in anchors.indices {
                        let at = anchors[i].army.troops.asNumber + (inbound[anchors[i].army.fieldString("id")] ?? 0)
                        guard at + donorTroops <= maxCorpsTroops else { continue }
                        if targetIdx == nil { targetIdx = i }
                        if MotionSmoothingV178.canMergePhysically(r, donorId: donorId, anchorId: anchors[i].army.id.asString) {
                            targetIdx = i; break
                        }
                    }
                }
                guard let idx = targetIdx else {
                    anchors.append(item)
                    continue
                }

                let anchor = anchors[idx].army
                let anchorId = anchor.id.asString
                if !MotionSmoothingV178.canMergePhysically(r, donorId: donorId, anchorId: anchorId) {
                    if MotionSmoothingV178.startConvergenceMarch(r, donorId: donorId, anchorId: anchorId) {
                        inbound[anchorId, default: 0] += donorTroops
                    } else {
                        anchors.append(item)
                    }
                    continue
                }
                if MotionSmoothingV178.executePhysicalMerge(r, donor: donor, anchor: anchor, maxCorpsTroops: maxCorpsTroops) {
                    mergedCount += 1
                }
            }
        }

        // 2) 海上碎小运输船自动合编（按距离聚簇，同国同海域直接合并成整编运兵编队）
        if let bridge, let g, !seaSmallByNation.isEmpty {
            let sea = Naval.sea
            for nid in seaSmallByNation.keys.sorted() {
                guard let list = seaSmallByNation[nid], list.count >= 2 else { continue }
                let sorted = list.sorted { a, b in
                    let ta = a.army.troops.asNumber, tb = b.army.troops.asNumber
                    if ta != tb { return ta > tb }
                    return a.army.id.asString < b.army.id.asString
                }
                var seaAnchors = [(item: Located, pt: TravelPoint, comp: Int)]()
                for item in sorted {
                    let donor = item.army
                    let donorId = donor.id.asString
                    let donorTroops = donor.troops.asNumber
                    guard donorTroops > 0 else { continue }
                    let pt = g.location(bridge.travel(item.travel)).point
                    let face = g.faces.indices.contains(item.cell) ? Int(g.faces[item.cell]) : -1
                    let comp = sea?.component(face) ?? -1
                    guard comp >= 0 else { continue }
                    let donorHasCmd = MilitaryDoctrines.commander(r, armyId: donorId) != nil

                    var matchedAnchor: JS? = nil
                    if !donorHasCmd {
                        for cand in seaAnchors {
                            guard cand.comp == comp else { continue }
                            guard cand.item.army.troops.asNumber + donorTroops <= maxCorpsTroops else { continue }
                            if jsHypot(cand.pt.x - pt.x, cand.pt.y - pt.y) <= seaProximity &&
                                MotionSmoothingV178.canMergePhysically(r, donorId: donorId, anchorId: cand.item.army.id.asString) {
                                matchedAnchor = cand.item.army
                                break
                            }
                        }
                    }
                    if let anchor = matchedAnchor {
                        if MotionSmoothingV178.executePhysicalMerge(r, donor: donor, anchor: anchor, maxCorpsTroops: maxCorpsTroops) {
                            mergedCount += 1
                        }
                    } else {
                        seaAnchors.append((item, pt, comp))
                    }
                }
            }
        }

        if mergedCount > 0 {
            Daily.retire(r)
        }
        return mergedCount
    }
    static func t(_ r: JS) -> JS { r.tactics }
}
