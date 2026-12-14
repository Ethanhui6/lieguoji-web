import Foundation

/// The daily settlement on the run state (civilization47-daily settleCivilizationDayCore47): the day
/// advances; month starts age people and refresh the leader's enemy modifier; grain is produced and
/// eaten, armies refilled; armies stay fed, rebuild at home, retire and recover; month ends collect
/// taxes; the autonomous orders run; then muster and destiny; contacts and attack clocks are settled.
public enum Daily {
    static let f = Native.fr
    static let dayFactor = 1.0 / 30
    /// The autonomous army orders of the day (issueAutonomousArmyOrders47), set by the engine.
    public static var dailyOrders: ((JS) -> Void)?

    // MARK: Contacts and attack clocks (force-tick47 frame / reconcileMilitaryClock47)
    static func key(_ kind: String, _ id: String) -> String { "[\"\(kind)\",\"\(id)\"]" }
    /// frame(): contacts reconciled into the run, and the forces eligible to attack.
    /// Which forces exist, not only how many: one lost and another raised in the same frame leaves the
    /// count alone, and a frame cached for the old set then undid every contact the new set made.
    /// v36.0.0/v36.2.0：纯对象指针指纹 + `RunWindow.travelRecordEpoch`（零 `armyRecs[aid]` 字符串字典查表，O(1) 捕获 `reorganize` 等原位替换）。
    static func forceStamp(_ r: JS) -> UInt64 {
        var h: UInt64 = 1469598103934665603 ^ RunWindow.travelRecordEpoch
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 {
            if a.fieldString("status") == "destroyed" { continue }
            h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(a).hashValue))) &* 1099511628211
        }
        if !r.navy.isNull && !r.navy.fleets.isNull && r.navy.fleets.length > 0 {
            for f in r.navy.fleets.asArray where f.fieldString("status") != "lost" {
                h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(f).hashValue))) &* 1099511628211
            }
        }
        return h
    }
    final class WeakRun { weak var ref: JS?; init(_ r: JS) { self.ref = r } }
    /// v16.0.0/v36.2.0 零堆分配值类型帧指纹（含 `warSig` 与 `travelEpoch`，零逐军字典查表，全模式通用）。
    struct WholeFrameSig: Equatable {
        let aRev: Double
        let fRev: Double
        let travelEpoch: UInt64
        let pairs: Int
        let wars: Int
        let warSig: UInt64
        let alive: Int
        let back: Int
        let ships: Int
        let away: Int
        let provHash: UInt64
        let forceHash: UInt64
    }
    struct ContactsFrameSig: Equatable {
        let aRev: Double
        let fRev: Double
        let travelEpoch: UInt64
        let pairs: Int
        let wars: Int
        let warSig: UInt64
        let back: Int
        let forces: Int
        let forceHash: UInt64
    }
    static func clearFrameCaches() {
        wholeCache = nil
        frameCache = nil
    }
    /// What a frame's contacts depend on: the forces' places and number, the contacts, the wars, who is retreating.
    static func contactsSig(_ r: JS, _ forces: Int, soa existingSoA: WorldSoA? = nil) -> ContactsFrameSig {
        let wars: Int
        let wSig: UInt64
        if let soa = existingSoA {
            wars = soa.warCount
            wSig = soa.warSig
        } else {
            let soa = WorldSoA.shared(for: r)
            wars = soa.warCount
            wSig = soa.warSig
        }
        var back = 0
        var fHash: UInt64 = 1469598103934665603
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 {
            let st = a.fieldString("status")
            if st == "destroyed" { continue }
            if st == "retreating" { back += 1 }
            fHash = (fHash ^ UInt64(bitPattern: Int64(ObjectIdentifier(a).hashValue))) &* 1099511628211
        }
        if !r.navy.isNull && !r.navy.fleets.isNull && r.navy.fleets.length > 0 {
            let tick = r.clock.tick.asNumber
            let hullsObj = r.maritime.hulls
            let retObj = r.maritime.retreating
            for f in r.navy.fleets.asArray where f.fieldString("status") != "lost" {
                let fid = f.fieldString("id")
                fHash = (fHash ^ UInt64(bitPattern: Int64(ObjectIdentifier(f).hashValue))) &* 1099511628211
                if hullsObj.fieldNumber(fid) > 0 && (retObj[fid].optionalNumber ?? 0) > tick {
                    back += 1
                }
            }
        }
        return ContactsFrameSig(
            aRev: r.armyPositions.revision.asNumber,
            fRev: r.fleetPositions.revision.asNumber,
            travelEpoch: RunWindow.travelRecordEpoch,
            pairs: r.forceContacts.pairs.length,
            wars: wars,
            warSig: wSig,
            back: back,
            forces: forces,
            forceHash: fHash
        )
    }
    typealias FrameValue = (contacts: [ForceContact], held: Set<String>, positions: [String: ContactMotion.Position])
    /// The frame already worked out for this very state of the world, if there is one.
    static func knownFrame(_ r: JS, _ forces: Int, soa existingSoA: WorldSoA? = nil) -> FrameValue? {
        guard let c = frameCache, c.weakRun.ref === r, c.key == contactsSig(r, forces, soa: existingSoA) else { return nil }
        return c.value
    }
    /// A march ends knowing the contacts and places the next frame would otherwise rebuild.
    static func seedFrame(_ r: JS, _ forces: Int, _ value: FrameValue, soa existingSoA: WorldSoA? = nil) {
        frameCache = (WeakRun(r), contactsSig(r, forces, soa: existingSoA), value)
    }
    static var frameCache: (weakRun: WeakRun, key: ContactsFrameSig, value: (contacts: [ForceContact], held: Set<String>, positions: [String: ContactMotion.Position]))?
    @discardableResult
    public static func frame(_ r: JS, soa existingSoA: WorldSoA? = nil) -> (eligible: Set<String>, held: Set<String>) {
        guard let bridge = Armies.bridge else { return ([], []) }
        // v16.0.0/v36.0.0：全模式（App 与原版/基准）零分配值类型 WholeFrameSig + 与 seedFrame 同源的 ContactsFrameSig！
        let tKey = Profile.mark()
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        var alive = 0, back = 0
        var fHash: UInt64 = 1469598103934665603
        func mixStr(_ h: inout UInt64, _ s: String) {
            for u in s.utf8 { h = (h ^ UInt64(u)) &* 1099511628211 }
            h = (h ^ 0x2c) &* 1099511628211
        }
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 {
            let st = a.fieldString("status")
            if st == "destroyed" { continue }
            alive += 1
            if st == "retreating" { back += 1 }
            fHash = (fHash ^ UInt64(bitPattern: Int64(ObjectIdentifier(a).hashValue))) &* 1099511628211
        }
        var ships = 0, away = 0
        let tick = r.clock.tick.asNumber
        if !r.navy.isNull && !r.navy.fleets.isNull && r.navy.fleets.length > 0 {
            let hullsObj = r.maritime.hulls
            let retObj = r.maritime.retreating
            for f in r.navy.fleets.asArray where f.fieldString("status") != "lost" {
                let fid = f.fieldString("id")
                fHash = (fHash ^ UInt64(bitPattern: Int64(ObjectIdentifier(f).hashValue))) &* 1099511628211
                if hullsObj.fieldNumber(fid) > 0 {
                    ships += 1
                    if (retObj[fid].optionalNumber ?? 0) > tick { away += 1 }
                }
            }
        }
        var h: UInt64 = soa.provControllerHash
        if r.occupation.sieges.length > 0 {
            for sg in r.occupation.sieges.asArray where sg.fieldNumber("resistance") < sg.fieldNumber("maximum") {
                mixStr(&h, sg.fieldString("provinceId"))
                mixStr(&h, sg.fieldString("controller"))
            }
        }
        let wars = soa.warCount
        let wSig = soa.warSig
        let aRev = r.armyPositions.revision.asNumber
        let fRev = r.fleetPositions.revision.asNumber
        let tEpoch = RunWindow.travelRecordEpoch
        let pairs0 = r.forceContacts.pairs.length
        let whole = WholeFrameSig(aRev: aRev, fRev: fRev, travelEpoch: tEpoch, pairs: pairs0, wars: wars, warSig: wSig, alive: alive, back: back, ships: ships, away: away, provHash: h, forceHash: fHash)
        Profile.since("f.key", tKey)
        if let c = wholeCache, c.weakRun.ref === r, c.key == whole { return c.value }
        let preSig = ContactsFrameSig(aRev: aRev, fRev: fRev, travelEpoch: tEpoch, pairs: pairs0, wars: wars, warSig: wSig, back: back + away, forces: alive + ships, forceHash: fHash)
        let out = computeWholeFrame(r, bridge, preSig: preSig, soa: soa)
        let postWhole = WholeFrameSig(aRev: aRev, fRev: fRev, travelEpoch: RunWindow.travelRecordEpoch, pairs: r.forceContacts.pairs.length, wars: wars, warSig: wSig, alive: alive, back: back, ships: ships, away: away, provHash: h, forceHash: fHash)
        wholeCache = (WeakRun(r), postWhole, out)
        return out
    }
    static var wholeCache: (weakRun: WeakRun, key: WholeFrameSig, value: (eligible: Set<String>, held: Set<String>))?
    static func computeWholeFrame(_ r: JS, _ bridge: ForceBridge, preSig: ContactsFrameSig? = nil, soa existingSoA: WorldSoA? = nil) -> (eligible: Set<String>, held: Set<String>) {
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let forces = Profile.measure("f.forces") { bridge.forces(r, soa: soa) }
        func computeFrame() -> (contacts: [ForceContact], held: Set<String>, positions: [String: ContactMotion.Position]) {
            let motion = ContactMotion(graph: bridge.graph), rules = bridge.rules(r, soa: soa), old = bridge.contacts(r)
            // Nothing standing and no hostile forces sharing an area — no contact can form.
            if old.isEmpty {
                let p = motion.positions(forces)
                if !motion.hostileShare(p, forces, rules) { return ([], [], p) }
                return motion.contacts(forces, old, rules, p)
            }
            return motion.contacts(forces, old, rules)
        }
        let sig: ContactsFrameSig = preSig ?? contactsSig(r, forces.count, soa: soa)
        var frameHit = false
        let result = Profile.measure("f.contacts") { () -> (contacts: [ForceContact], held: Set<String>, positions: [String: ContactMotion.Position]) in
            if let c = frameCache, c.weakRun.ref === r, c.key == sig {
                frameHit = true
                return c.value
            }
            let v = computeFrame()
            frameCache = (WeakRun(r), sig, v)
            return v
        }
        if !frameHit && !(result.contacts.isEmpty && r.forceContacts.pairs.length == 0) {
            Profile.measure("f.write") { r.forceContacts.pairs = .array(result.contacts.map(ForceBridge.json)) }
        }
        let postSig = ContactsFrameSig(aRev: sig.aRev, fRev: sig.fRev, travelEpoch: RunWindow.travelRecordEpoch, pairs: r.forceContacts.pairs.length, wars: sig.wars, warSig: sig.warSig, back: sig.back, forces: forces.count, forceHash: sig.forceHash)
        frameCache = (WeakRun(r), postSig, result)
        var eligible = Set<String>()
        // Read once per frame: active sieges keyed by packed (provIdx << 32 | nationIdx) with zero String allocations!
        var sieging = Set<Int64>()
        if r.occupation.sieges.length > 0 {
            for sg in r.occupation.sieges.asArray where sg.fieldNumber("resistance") < sg.fieldNumber("maximum") {
                if let qi = soa.provIndex[sg.fieldString("provinceId")], let ni = soa.nationIndex[sg.fieldString("controller")] {
                    sieging.insert((Int64(qi) << 32) | Int64(UInt32(bitPattern: Int32(ni))))
                }
            }
        }
        let hasSieging = !sieging.isEmpty
        let hasHeld = !result.held.isEmpty
        let hasAnyWar = soa.warCount > 0
        if hasHeld || hasAnyWar || hasSieging {
            let requireCity = UnitKinds.enabled && r.regimes.enabled.isTruthy
            for force in forces where !force.withdrawing {
                let k = force.key
                if hasHeld && result.held.contains(k) { eligible.insert(k); continue }
                guard force.kind == .army, hasAnyWar || hasSieging else { continue }
                let position = result.positions[k]
                let cell = position?.cell ?? bridge.graph.location(force.travel).cell
                guard bridge.graph.provinces.indices.contains(cell) else { continue }
                let q = Int(bridge.graph.provinces[cell])
                guard q >= 0 && q < soa.provinceCount && force.nation >= 0 && force.nation < soa.nationCount else { continue }
                let ctrlIdx = Int(soa.provController[q])
                if (ctrlIdx >= 0 && soa.isAtWar(force.nation, ctrlIdx))
                    || (hasSieging && sieging.contains((Int64(q) << 32) | Int64(UInt32(bitPattern: Int32(force.nation))))) {
                    // Field contacts already qualified above. Only armies in actual
                    // siege range can start a fresh attack or repair clock without one.
                    if requireCity {
                        let point = position?.point ?? bridge.graph.location(force.travel).point
                        guard RunWindow.atCity(r, province: r.world.provinces[q], point: point, cell: cell, bridge: bridge) else { continue }
                    }
                    eligible.insert(k)
                }
            }
        }
        return (eligible, result.held)
    }
    static func frameTicks(_ r: JS) -> Int? { r.frameLoop.isNull ? nil : r.frameLoop.ticks.optionalNumber.map { max(1, Int($0)) } ?? 20 }
    static func align(_ at: Double, _ frame: Int?) -> Double { guard let frame, frame > 0 else { return at }; return (at / Double(frame)).rounded(.up) * Double(frame) }
    public static func reconcileAttackClock(_ r: JS, _ eligible: Set<String>, now: Double) {
        let c = r.forceClock, frame = frameTicks(r)
        let secPerTick = max(1e-4, c.secondsPerTick.asNumber)
        for k in c.deadlines.objectKeys where !eligible.contains(k) { c.deadlines.delete(k) }
        for k in eligible.sorted(by: { $0.utf16.lexicographicallyPrecedes($1.utf16) }) where !c.deadlines.has(k) {
            c.deadlines[k] = JS.num(align(now + 2 / secPerTick, frame))
        }
    }
    public static func reconcileMilitaryClock(_ r: JS) { reconcileAttackClock(r, frame(r).eligible, now: r.clock.tick.asNumber) }
    /// finishDailyForces47（v13.0.0/v25.0.0：单次 frame() 复用于 held 与 attackClock，并共享 WorldSoA）。
    static func finishForces(_ r: JS, commit: Bool = false, soa existingSoA: WorldSoA? = nil) {
        let f = frame(r, soa: existingSoA)
        let held = f.held
        for a in r.world.armies.asArray where a.status.asString == "fighting" && !held.contains(key("army", a.id.asString)) { a.status = JS("idle") }
        reconcileAttackClock(r, f.eligible, now: r.clock.tick.asNumber)
        let missionEntries = r.voyages.missions.objectEntries
        if !missionEntries.isEmpty {
            var liveFleetIds = Set<String>()
            if !r.navy.fleets.isNull {
                for fl in r.navy.fleets.asArray where fl.status.asString != "lost" {
                    if let fid = fl.id.optionalString { liveFleetIds.insert(fid) }
                }
            }
            var liveArmyIds = Set<String>()
            for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" {
                if let aid = a.id.optionalString { liveArmyIds.insert(aid) }
            }
            for (id, m) in missionEntries {
                let fleetAlive = m.fleetId.optionalString.map { liveFleetIds.contains($0) } ?? false
                let armyAlive = m.armyId.optionalString.map { liveArmyIds.contains($0) } ?? false
                if fleetAlive && armyAlive { continue }
                r.voyages.missions.delete(id); r.voyages.nextCheck[id] = JS(r.clock.tick.asNumber + 1200)
                let d = JS.object(); d.atTick = r.clock.tick.clone(); d.text = JS("远征部队已损失，保留历史，等待重新评估。"); r.voyages.decisions[id] = d; Vassals.bump(r.voyages)
            }
        }
        if commit { Vassals.bump(r.armyPositions); Vassals.bump(r.fleetPositions) }
    }

    // MARK: Grain (war47-economy advanceEconomy)
    static func rationPoints(_ v: Armies.Located) -> Double {
        let st = v.army.fieldString("status")
        if st == "fighting" { return 8 * dayFactor }
        if st == "retreating" { return 5 * dayFactor }
        let s = v.travel.fieldString("status")
        return (s == "moving" || s == "blocked" ? 6 : 4) * dayFactor
    }
    static func canRefill(_ v: Armies.Located) -> Bool {
        guard v.province != nil, v.army.fieldString("status") == "idle" else { return false }
        let ts = v.travel.fieldString("status")
        return ts == "arrived" || ts == "halted"
    }
    public static func economy(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) {
        let w = r.world, space = existingSpace ?? Armies.space(r), management = w.statecraft
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let provsArr = w.provinces.asArray
        let pCount = soa.provinceCount, nCount = soa.nationCount
        let soaProvIndex = soa.provIndex
        let soaProvCtrl = soa.provController
        let soaNationIndex = soa.nationIndex
        let soaNationIds = soa.nationIds
        let nationPolicies = management.nations.asArray
        // v36.0.0 Stage B2：全整型扁平化日粮结算（移除 provinces/located/priority/ledgers 字符串字典与每日 560 次 finProvs/terrain 查表）。
        var priorityByIdx = ContiguousArray<Int8>(repeating: -1, count: nCount) // -1=none, 0=balanced, 1=military, 2=civilian
        for p in nationPolicies {
            if let ni = soaNationIndex[p.fieldString("nationId")], ni >= 0 && ni < nCount {
                let pr = p.fieldString("priority")
                priorityByIdx[ni] = pr == "military" ? 1 : pr == "civilian" ? 2 : 0
            }
        }
        var locatedIdx = [[Armies.Located]](repeating: [], count: pCount)
        let graphProvs = Armies.bridge?.graph.provinces
        for v in space {
            let pi: Int
            if let gp = graphProvs, v.cell >= 0 && v.cell < gp.count {
                pi = Int(gp[v.cell])
            } else if let pid = v.province?.fieldString("id"), let q = soaProvIndex[pid] {
                pi = q
            } else {
                pi = -1
            }
            if pi >= 0 && pi < pCount {
                locatedIdx[pi].append(v)
            }
        }
        func contested(_ pIdx: Int, _ ctrlIdx: Int) -> Bool {
            let list = locatedIdx[pIdx]
            if list.isEmpty { return false }
            return list.contains {
                if $0.army.fieldString("status") == "retreating" { return false }
                if let aNi = soaNationIndex[$0.army.fieldString("nationId")] {
                    return soa.isAtWar(aNi, ctrlIdx)
                }
                return false
            }
        }
        let appEconomy = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        let (finProvRefs, terrainMults) = soa.ensureFinanceRefs(r)
        let regimesObj = r.regimes
        let infraObj = (appEconomy && !regimesObj.isNull && !regimesObj.infra.isNull && regimesObj.infra.objectCount > 0) ? regimesObj.infra : JS.null
        let customSpecObj = (appEconomy && !regimesObj.isNull && !regimesObj.specialty.isNull && regimesObj.specialty.objectCount > 0) ? regimesObj.specialty : JS.null
        let terrProvsObj = (appEconomy && !r.terrainContext.isNull) ? r.terrainContext.provinces : JS.null
        for v in space {
            let cur = v.army.fieldNumber("supplies")
            let next = max(0, cur - rationPoints(v))
            if next != cur { v.army.supplies = JS.num(next) }
        }
        // v20.0.0/v36.0.0：纯整型数组 ContiguousArray<LedgerAcc> 累加每日粮账，汇总后每国原位写回 lastLedger（零 JS.object 分配）！
        struct LedgerAcc {
            var openingGrain = 0.0
            var production = 0.0
            var civilianConsumed = 0.0
            var militaryConsumed = 0.0
            var territoryTransfer = 0.0
            var closingGrain = 0.0
            var starvationDeaths = 0.0
        }
        var ledgersIdx = ContiguousArray<LedgerAcc>(repeating: LedgerAcc(), count: nCount)
        for economy in management.provinces.asArray {
            let pid = economy.fieldString("provinceId")
            guard let pIdx = soaProvIndex[pid], pIdx >= 0 && pIdx < pCount && pIdx < provsArr.count else { continue }
            let ctrlIdx = Int(soaProvCtrl[pIdx])
            guard ctrlIdx >= 0 && ctrlIdx < nCount else { continue }
            let priorityCode = priorityByIdx[ctrlIdx]
            guard priorityCode >= 0 else { continue }
            let province = provsArr[pIdx]
            let ctrl = soaNationIds[ctrlIdx]
            var acc = ledgersIdx[ctrlIdx]
            let rawPop = economy.fieldNumber("population")
            let population = rawPop.isFinite ? max(0.0, rawPop) : 0.0
            let occupied = contested(pIdx, ctrlIdx)
            let rawGrain0 = economy.fieldNumber("grain")
            let grain0 = rawGrain0.isFinite ? max(0.0, rawGrain0) : 0.0
            acc.openingGrain += grain0
            let capPop = finProvRefs[pIdx].fieldNumber("maxPopulation")
            let baseProd = min(population, capPop) * terrainMults[pIdx] * (occupied ? 0.5 : 1.0)
            let boost: Double
            if appEconomy {
                let irr = infraObj.isNull ? 0 : min(5, max(0, infraObj[pid]["irrigation"].safeOptionalInt ?? 0))
                var mult = 1.0 + Double(irr) * 0.14
                if Trade.ofFast(provinceId: pid, customSpec: customSpecObj, terrProvs: terrProvsObj) == 0 { mult *= 1.15 }
                boost = mult
            } else {
                boost = 1.0
            }
            let produced = max(0.0, min(1_000_000_000_000 - grain0, (baseProd * boost).rounded(.down)))
            var curGrain = grain0 + produced
            acc.production += produced
            func refill(_ reserve: Double) {
                if occupied { return }
                let hereList = locatedIdx[pIdx]
                if hereList.isEmpty { return }
                let local = hereList.filter { canRefill($0) && $0.army.fieldString("nationId") == ctrl }
                if local.isEmpty { return }
                let ordered = local.count > 1 ? local.sorted(by: { Collate.less($0.army.fieldString("id"), $1.army.fieldString("id")) }) : local
                let provSupply = province.fieldNumber("supply")
                for v in ordered {
                    let army = v.army, strength = max(0.1, army.fieldNumber("troops") / 10)
                    let curSup = army.fieldNumber("supplies")
                    let points = max(0, min(provSupply, 100 - curSup, max(0, curGrain - reserve) * 6 / strength).rounded(.down))
                    let consumed = (points * strength / 6).rounded(.up)
                    curGrain = max(0.0, curGrain - consumed)
                    acc.militaryConsumed += consumed
                    let nextSup = min(100.0, curSup + points)
                    if nextSup != curSup { army.supplies = JS.num(nextSup) }
                }
            }
            if priorityCode == 1 { refill(0) }
            let consumed = min(curGrain, population)
            curGrain = max(0.0, curGrain - consumed)
            acc.civilianConsumed += consumed
            let shortage = max(0.0, population - consumed)
            let rawDeaths = shortage > 0 ? min(population, (shortage * 0.002).rounded(.up)) : 0
            // v17.1.0 App 人口真实度守护：单日饥荒折损温和封顶，且和平丰粮时期战后受损人口可按合理速率自然恢复，避免短暂战火清空整州人口！
            let deaths = appEconomy ? min(rawDeaths, max(1.0, (population * 0.0035).rounded(.up))) : rawDeaths
            let popAfterDeath = max(appEconomy ? min(population, 100.0) : 0.0, population - deaths)
            acc.starvationDeaths += deaths
            if shortage == 0 && popAfterDeath < capPop {
                let growthRate = (appEconomy && !occupied) ? 0.00018 : 0.0001
                economy.population = JS.num(min(capPop, popAfterDeath + (popAfterDeath * growthRate).rounded(.down)))
            } else {
                economy.population = JS.num(popAfterDeath)
            }
            if priorityCode != 1 { refill(population * (priorityCode == 2 ? 3 : 1)) }
            economy.grain = JS.num(curGrain)
            acc.closingGrain += curGrain
            ledgersIdx[ctrlIdx] = acc
        }
        let dayVal = w.day.asInt
        let nationsArr = w.nations.asArray
        for p in nationPolicies {
            let nid = p.fieldString("nationId")
            let ni = soaNationIndex[nid] ?? -1
            let acc = (ni >= 0 && ni < nCount) ? ledgersIdx[ni] : LedgerAcc()
            let l: JS
            if !p.lastLedger.isNull {
                l = p.lastLedger
            } else {
                l = JS.object()
                p.lastLedger = l
            }
            l.day = JS.int(dayVal)
            l.openingGrain = JS.num(acc.openingGrain)
            l.production = JS.num(acc.production)
            l.civilianConsumed = JS.num(acc.civilianConsumed)
            l.militaryConsumed = JS.num(acc.militaryConsumed)
            l.territoryTransfer = JS.num(acc.territoryTransfer)
            l.closingGrain = JS.num(acc.closingGrain)
            l.starvationDeaths = JS.num(acc.starvationDeaths)
        }
        for policy in nationPolicies {
            let nid = policy.fieldString("nationId")
            guard let ni = soaNationIndex[nid], ni >= 0 && ni < nCount && ni < nationsArr.count else { continue }
            let acc = ledgersIdx[ni]
            let deaths = acc.starvationDeaths
            if deaths != 0 || dayVal % 7 == 0 {
                let nation = nationsArr[ni]
                event(r, "economy", "\(nation.fieldString("name"))日粮结算\(deaths != 0 ? "：饥荒死亡 \(jsNumber(deaths))" : "")",
                      "期初 \(jsNumber(acc.openingGrain)) + 生产 \(jsNumber(acc.production)) − 民用 \(jsNumber(acc.civilianConsumed)) − 军用 \(jsNumber(acc.militaryConsumed)) = 期末 \(jsNumber(acc.closingGrain)) 人日粮。陆地粮库只补给实际停驻部队；海上部队消耗随身口粮。")
            }
        }
    }
    /// dailyEvent47.
    static func event(_ r: JS, _ kind: String, _ text: String, _ reason: String) {
        let w = r.world, id = w.nextEventId.asNumber
        let e = JS.object(); e.id = JS(id); e.day = w.day.clone(); e.kind = JS(kind); e.text = JS(text); e.reason = JS(reason)
        w.nextEventId = JS(id + 1); w.events.push(e)
        if w.events.length > 160 { w.events.asArray = Array(w.events.asArray.suffix(160)) }
    }

    // MARK: Armies of the day
    /// settleOriginalArmyDay47 (with progressOriginalReorganization47).
    static func originalArmyDay(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) -> Bool {
        if r.originalArmy47.isNull { return false }
        let spd = r.life.secondsPerDay.asNumber
        let reorgEntries = r.reorganization.active.objectEntries
        if !reorgEntries.isEmpty {
            var armyById = [String: JS](minimumCapacity: r.world.armies.length)
            for a in r.world.armies.asArray { armyById[a.id.asString] = a }
            var stockById = [String: JS](minimumCapacity: r.world.statecraft.provinces.length)
            for sp in r.world.statecraft.provinces.asArray { stockById[sp.provinceId.asString] = sp }
            for (id, state) in reorgEntries {
                let a = armyById[id], force = r.tactics.forces[id]
                guard let a, a.troops.asNumber > 0, a.status.asString != "destroyed", !force.isNull else { r.reorganization.active.delete(id); continue }
                let homeId = force.homeId.asString
                let stock = stockById[homeId]
                let pop = max(0, min(25000, stock?.population.asNumber ?? 0))
                let mobMult: Double = (UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy)
                    ? max(0.50, NationalSpirits.aggregate(r, nationId: a.fieldString("nationId")).mobilizationSpeedMult)
                    : 1.0
                let full = Double(Armies.strength(r, homeId)), duration = max(1.0, (20 - 10 * pop / 25000) / mobMult)
                let amount = full * spd / duration + state.fraction.asNumber, whole = amount.rounded(.down)
                state.fraction = JS.num(amount - whole); a.troops = JS.num(min(full, a.troops.asNumber + whole)); force.fullStrength = JS.num(full)
                if a.troops.asNumber >= full { r.reorganization.active.delete(id); r.reorganization.completed[id] = JS.num((r.reorganization.completed[id].optionalNumber ?? 0) + 1) }
            }
        }
        let appTerrain = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        if appTerrain, let bridge = Armies.bridge {
            // v15.0.0/v16.5.0：直接复用 WorldSoA 位图交战矩阵 + Armies.space(r) 缓存格位，零字符串拼接与重复查表！
            let g = bridge.graph
            let soa = existingSoA ?? WorldSoA(r)
            let season = WorldSeason.of(month: r.life.currentDate.month.asInt)
            var spiritCache = [String: NationalSpirits.Aggregate](minimumCapacity: soa.nationCount)
            @inline(__always) func spirit(_ nid: String) -> NationalSpirits.Aggregate {
                if let hit = spiritCache[nid] { return hit }
                let m = NationalSpirits.aggregate(r, nationId: nid)
                spiritCache[nid] = m
                return m
            }
            for v in (existingSpace ?? Armies.space(r)) {
                let a = v.army, id = a.fieldString("id")
                let rawSup0 = a.supplies.optionalNumber ?? 100
                let rawMor0 = a.morale.optionalNumber ?? 100
                var supplies = rawSup0.isFinite ? max(0, min(100, rawSup0)) : 100
                var morale = rawMor0.isFinite ? max(0, min(100, rawMor0)) : 100
                if !v.travel.isNull, v.travel.nodes.length > 0 {
                    let cell = v.cell
                    let q = g.provinces.indices.contains(cell) ? Int(g.provinces[cell]) : -1
                    if q >= 0 && q < soa.provinceCount {
                        let ctrlIdx = Int(soa.provController[q])
                        let nid = a.fieldString("nationId")
                        let nationIdx = soa.nationIndex[nid] ?? -1
                        let faceIdx = g.faces.indices.contains(cell) ? Int(g.faces[cell]) : -1
                        let bi = (faceIdx >= 0 && g.faceBiomes.indices.contains(faceIdx)) ? Int(g.faceBiomes[faceIdx]) : 4
                        let isMtn = g.mountain.indices.contains(q) && g.mountain[q]
                        let prof = ForceMotion.terrainProfile(biome: bi, mountain: isMtn)
                        let hostile = ctrlIdx >= 0 && nationIdx >= 0 && soa.isAtWar(nationIdx, ctrlIdx)
                        let mySpirit = spirit(nid)
                        if hostile {
                            // 深入敌境：地形 × 节气 × 高纬/高原严寒 × 双方国家精神联动消耗随军粮秣；
                            // v39.0.9：隆冬深入高纬北境（纬度比 < 0.28）或高山冻原将触发真实冬季冻伤减员（1.5%–3.5%/日），防止严冬无视补给线长驱直入。
                            let enemyCtrlId = (ctrlIdx >= 0 && ctrlIdx < soa.nationIds.count) ? soa.nationIds[ctrlIdx] : ""
                            let enemyDrain = enemyCtrlId.isEmpty ? 1.0 : spirit(enemyCtrlId).enemySupplyDrainMult
                            let mapH = max(1.0, r.world.custom.height.optionalNumber ?? 1000.0)
                            let latRatio = (q < soa.provCenterY.count) ? max(0.0, min(1.0, soa.provCenterY[q] / mapH)) : 0.5
                            let isHighLat = (latRatio < 0.28 || latRatio > 0.82)
                            let isPlat = g.plateau.indices.contains(q) && g.plateau[q]
                            let winterHarshMul = (season == .winter && (isHighLat || isMtn || isPlat)) ? 1.32 : 1.0
                            let totalDrain = prof.supplyDrain * season.supplyDrainMultiplier * winterHarshMul * mySpirit.supplyDrainMult * enemyDrain
                            supplies = max(0, supplies - totalDrain)
                            let extraHighLatCold = (season == .winter && (isHighLat || isPlat)) ? 0.015 : 0.0
                            let effAttrition = min(0.035, (prof.attrition + season.winterColdBonus(biome: bi, mountain: isMtn) + extraHighLatCold) * mySpirit.attritionMult)
                            let coldTrigger = (season == .winter && (isHighLat || isMtn || isPlat)) ? 42.0 : 26.0
                            if supplies < coldTrigger && effAttrition > 0 && a.status.asString != "retreating" {
                                let cur = a.troops.asNumber
                                let full = max(cur, r.tactics.forces[id].fullStrength.optionalNumber ?? cur)
                                let floorTroops = max(80, (full * 0.22).rounded(.down))
                                if cur > floorTroops {
                                    let loss = max(1, (cur * effAttrition).rounded(.down))
                                    a.troops = JS.num(max(floorTroops, cur - loss))
                                }
                                morale = max(20, morale - (season == .winter ? 2.6 : 1.5))
                            }
                        } else {
                            // 己方或友邦境内：春耕与秋收季节恢复显著加快，隆冬略缓，并受国家精神士气恢复与上限约束。
                            let refill = (prof.attrition > 0 ? 7.0 : 14.0) * season.friendlyRecoveryMultiplier
                            supplies = min(100, supplies + refill)
                            if a.status.asString != "fighting" {
                                let mDelta = max(0.5, 4.0 * season.friendlyRecoveryMultiplier + mySpirit.moraleRecoveryDelta)
                                morale = min(mySpirit.moraleCap, morale + mDelta)
                            }
                        }
                    } else {
                        // 渡海航行：隆冬风浪更大、随船口粮消耗略增
                        let trip = r.regimes.passages[id]
                        let served = trip.loaded.isTruthy && trip.provisionDay.safeOptionalInt == r.world.day.asInt &&
                            trip.fieldNumber("provisionPaid") > 0 && trip.provisionPaid.optionalNumber == trip.provisionDemand.optionalNumber
                        if !served { supplies = max(20, supplies - (season == .winter ? 2.1 : 1.5)) }
                    }
                } else {
                    supplies = min(100, supplies + 12 * season.friendlyRecoveryMultiplier)
                    if a.status.asString != "fighting" { morale = min(100, morale + 4 * season.friendlyRecoveryMultiplier) }
                }
                if supplies != rawSup0 { a.supplies = JS.num(supplies) }
                if morale != rawMor0 { a.morale = JS.num(morale) }
            }
        } else {
            for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" { a.supplies = JS.int(100); a.morale = JS.int(100) }
        }
        return true
    }
    /// A unit's registered province can outlive a crossing. Freeze only the
    /// current cell for the report, before retire() removes the travel row.
    private static func battleProvince(_ r: JS, id: String, legacy: String) -> String {
        if !r.regimes.passages.isNull, r.regimes.passages[id].loaded.isTruthy { return "" }
        guard !r.armyPositions.isNull, !r.armyPositions.records.isNull else { return legacy }
        let record = r.armyPositions.records[id]
        guard !record.isNull, let bridge = Armies.bridge else { return legacy }
        guard record.armyId.optionalString == id,
              record.version.optionalNumber == 1 || record.version.optionalNumber == 2,
              let nodes = record.nodes.optionalArray, !nodes.isEmpty,
              let leg = record.leg.optionalNumber.flatMap(Int.init(exactly:)),
              nodes.indices.contains(leg), case .bool = record.crossed.storage,
              nodes.allSatisfy({ $0.optionalNumber.flatMap(Int32.init(exactly:)) != nil }) else { return "" }
        let travel = bridge.travel(record)
        let graph = bridge.graph
        guard travel.nodes.count == nodes.count,
              !travel.crossed || (leg + 1 < nodes.count && graph.segment(travel) != nil) else { return "" }
        let cell = graph.location(travel).cell
        guard graph.provinces.indices.contains(cell) else { return "" }
        let index = Int(graph.provinces[cell])
        guard index >= 0, index < r.world.provinces.length else { return "" }
        return r.world.provinces[index].id.optionalString ?? ""
    }

    /// v38.9.9 记录军团离场真实原因（仅 App 模式启用，保持网页 Golden Tests 零差异）。
    static func recordArmyRemoval(_ r: JS, army: JS, reason: String, targetName: String? = nil,
                                  targetId: String? = nil, fleet: Bool = false) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let id = army.id.asString
        guard !id.isEmpty else { return }
        if r.regimes.armyRemovalTags.isNull { r.regimes.armyRemovalTags = .object() }
        if !fleet && !r.regimes.armyRemovalTags[id].isNull { return }
        if fleet, r.regimes.armyRemovals.asArray.contains(where: {
            $0.fieldString("unit") == "Fleet" && $0.fieldString("id") == id &&
            $0.fieldString("nationId") == army.fieldString("nationId") && $0.day.asInt == r.world.day.asInt &&
            $0.fieldString("reason") == reason && $0.targetId.optionalString == targetId
        }) { return }
        let day = r.world.day.asInt
        let entry = JS.object()
        entry.id = JS(id)
        entry.name = JS(army.name.optionalString ?? id)
        entry.nationId = JS(army.nationId.optionalString ?? "")
        entry.unit = JS(fleet ? "Fleet" : (r.units[id].optionalString ?? "Infantry"))
        let registered = army.provinceId.optionalString ?? ""
        let battle = !fleet && (reason == "combat" || reason == "encircled")
        entry.provinceId = JS(battle ? battleProvince(r, id: id, legacy: registered) : registered)
        entry.day = JS(day)
        entry.reason = JS(reason)
        if let targetName, !targetName.isEmpty { entry.targetName = JS(targetName) }
        if let targetId, !targetId.isEmpty { entry.targetId = JS(targetId) }
        if reason == "merged" {
            entry.strength = JS(max(0, (fleet ? army.ships : army.troops).asInt))
        }
        recordTransfer(r, entry: entry, important: army.fieldBool("watchedByPlayer") || army.fieldBool("namedFormation"))
        // 舰队从海军名册直接退役，不进入陆军 retire 的二次死亡去重表。
        if !fleet { r.regimes.armyRemovalTags[id] = JS(reason) }
        if r.regimes.armyRemovals.isNull { r.regimes.armyRemovals = .array() }
        var list = r.regimes.armyRemovals.asArray
        list.append(entry)
        let cutoff = day - 14
        if list.count > 48 {
            list = list.filter { $0.day.asInt >= cutoff }
            if list.count > 48 { list = Array(list.suffix(48)) }
        }
        r.regimes.armyRemovals = .array(list)
    }

    // Kept separately from the short departure tail. Compact only on a
    // transfer or the departure of a recipient, never during map rendering.
    static let transferLimit = 192
    private static func recordTransfer(_ r: JS, entry: JS, important: Bool) {
        let rules = r.regimes
        let merged = entry.fieldString("reason") == "merged"
        guard merged || rules.mergeHistory.length > 0 else { return }
        let fleet = entry.fieldString("unit") == "Fleet"
        let id = entry.fieldString("id"), nation = entry.fieldString("nationId")
        var rows = rules.mergeHistory.asArray
        if merged {
            guard let target = entry.targetId.optionalString, !target.isEmpty, target != id else { return }
        } else {
            guard rows.contains(where: { $0.targetId.optionalString == id &&
                ($0.fieldString("unit") == "Fleet") == fleet && $0.fieldString("nationId") == nation }) else { return }
        }
        // Retirement and the original transfer may both be observed on one day.
        guard !rows.contains(where: { $0.fieldString("id") == id &&
            ($0.fieldString("unit") == "Fleet") == fleet && $0.fieldString("nationId") == nation &&
            $0.day.asInt == entry.day.asInt }) else { return }
        let row = entry.clone()
        if important { row.pinned = JS(true) }
        rows.append(row)
        if rows.count > transferLimit {
            // Prefer recent reports and explicit names. Evict a chain from
            // its oldest source, never discard a link still needed by it.
            var referenced = Set<String>()
            func key(_ v: JS, _ id: String) -> String {
                (v.fieldString("unit") == "Fleet" ? "F" : "A") + v.fieldString("nationId") + "\u{1F}" + id
            }
            for v in rows {
                if let target = v.targetId.optionalString { referenced.insert(key(v, target)) }
            }
            let roots = rows.indices.filter { !referenced.contains(key(rows[$0],rows[$0].fieldString("id"))) }
            let cited = Set(rules.campaigns.list.asArray.suffix(24).flatMap { $0.armies.asArray.compactMap(\.optionalString) })
            let ordinary = roots.filter {
                !rows[$0].fieldBool("pinned") && (rows[$0].fieldString("unit") == "Fleet" || !cited.contains(rows[$0].fieldString("id")))
            }
            let i = ordinary.first { rows[$0].day.asInt < entry.day.asInt - 10 } ?? ordinary.first
                ?? roots.first { !rows[$0].fieldBool("pinned") } ?? roots.first ?? 0
            let evicted = rows.remove(at: i)
            rules.mergeArchiveThroughDay = JS(max(rules.mergeArchiveThroughDay.safeOptionalInt ?? 0, evicted.day.asInt))
        }
        rules.mergeHistory = .array(rows)
    }

    /// retireArmiesOwned47.
    static func retire(_ r: JS) {
        let s = r.armyRetirement
        if s.isNull { return }
        let retired = r.world.armies.asArray.filter { $0.status.asString == "destroyed" && $0.troops.asNumber == 0 }
        if retired.isEmpty { return }
        let ids = Set(retired.map(\.id.asString))
        let manual = r.voyages.manualArmies.asArray.filter { !ids.contains($0.asString) }, manualChanged = manual.count != r.voyages.manualArmies.length
        for army in retired {
            recordArmyRemoval(r, army: army, reason: "combat")
            let id = army.id.asString, k = key("army", id)
            let rec = JS.object()
            rec.army = army; rec.unit = r.units[id]; rec.formation = r.tactics.forces[id]; rec.travel = r.armyPositions.records[id]; rec.speed = r.forceSpeed.armies[id]
            rec.personnel = r.combatPersonnel.armies[id]; rec.combat = r.upperCombat.armies[id]
            rec.combatLosses = JS(r.forceDamage.losses[k].optionalNumber ?? 0); rec.damageCarry = JS(r.forceDamage.carry[k].optionalNumber ?? 0)
            rec.completedReorganizations = JS(r.reorganization.completed[id].optionalNumber ?? 0); rec.archivedTick = r.clock.tick.clone(); rec.archivedDay = r.world.day.clone()
            s.records[id] = rec.clone()
            for table in [r.units, r.tactics.forces, r.tactics.rounds, r.armyPositions.records, r.forceSpeed.armies, r.combatPersonnel.armies, r.upperCombat.armies, r.armyAutonomy.armies, r.reorganization.completed, r.battles.plans] { table.delete(id) }
            if !r.regimes.isNull && !r.regimes.armyRemovalTags.isNull { r.regimes.armyRemovalTags.delete(id) }
            r.forceDamage.losses.delete(k); r.forceDamage.carry.delete(k); r.forceClock.deadlines.delete(k)
        }
        let keys = Set(retired.map { key("army", $0.id.asString) })
        r.world.armies.asArray = r.world.armies.asArray.filter { !ids.contains($0.id.asString) }
        r.voyages.manualArmies = .array(manual); if manualChanged { Vassals.bump(r.voyages) }
        r.forceContacts.pairs.asArray = r.forceContacts.pairs.asArray.filter { !keys.contains($0.a.asString) && !keys.contains($0.b.asString) }
        Vassals.bump(r.armyPositions); Vassals.bump(r.armyAutonomy)
    }
    /// recoverArmiesOwned47（v13.0.0/v16.5.0/v25.0.0/v28.0.0：先筛缺编正规军再按需建表与排序，满编和平日零字典分配、零全军排序！）。
    static func recover(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) {
        if r.armyRecovery.isNull { return }
        let space = existingSpace ?? Armies.space(r)
        let tacticsForces = r.tactics.forces
        var needy = [(v: Armies.Located, id: String, formation: JS, province: JS)]()
        for v in space {
            guard canRefill(v), let province = v.province else { continue }
            let a = v.army, nation = a.fieldString("nationId")
            guard province.fieldString("controller") == nation, province.fieldString("legalOwner") == nation else { continue }
            let id = a.fieldString("id")
            let formation = tacticsForces[id]
            guard !formation.isNull, formation.fieldString("kind") == "regular" else { continue }
            if formation.fieldNumber("fullStrength") > a.fieldNumber("troops") {
                needy.append((v, id, formation, province))
            }
        }
        if needy.isEmpty { return }
        let soa = existingSoA ?? WorldSoA(r)
        var stock = [String: JS](minimumCapacity: r.world.statecraft.provinces.length)
        for p in r.world.statecraft.provinces.asArray { stock[p.fieldString("provinceId")] = p }
        var ledgerByNation = [String: JS](minimumCapacity: r.world.statecraft.nations.length)
        for n in r.world.statecraft.nations.asArray { ledgerByNation[n.fieldString("nationId")] = n.lastLedger }
        var holdersByProv = [String: [Int]]()
        for v in space where v.army.fieldString("status") != "retreating" {
            if let pid = v.province?.fieldString("id"), let ni = soa.nationIndex[v.army.fieldString("nationId")] {
                holdersByProv[pid, default: []].append(ni)
            }
        }
        let appRecover = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        let encDaysObj = (appRecover && !r.regimes.encircledDays.isNull && r.regimes.encircledDays.objectCount > 0) ? r.regimes.encircledDays : JS.null
        let maxDailyRecruits: Double = appRecover ? 1800 : 120
        let minDailyRecruits: Double = appRecover ? 80 : 40
        for item in needy.sorted(by: { $0.id.utf16.lexicographicallyPrecedes($1.id.utf16) }) {
            let a = item.v.army, formation = item.formation, province = item.province
            let nation = a.fieldString("nationId"), pid = province.fieldString("id")
            // v39.0.9：合围断粮口袋内的孤军严禁凭空补员，须突围或打通补给线后方可整补
            if !encDaysObj.isNull && (encDaysObj[item.id].safeOptionalInt ?? 0) > 0 { continue }
            if let ni = soa.nationIndex[nation], soa.hasAnyWar[ni] != 0,
               let present = holdersByProv[pid], present.contains(where: { soa.isAtWar(ni, $0) }) { continue }
            let missing = max(0, formation.fieldNumber("fullStrength") - a.fieldNumber("troops"))
            if missing == 0 { continue }
            guard let resource = stock[pid], let ledger = ledgerByNation[nation] else { continue }
            let available = max(0, resource.grain.asNumber - resource.population.asNumber * 10)
            let limit = max(minDailyRecruits, min(maxDailyRecruits, (formation.fieldNumber("fullStrength") * 0.06).rounded(.up)))
            let recruits = min(missing, limit, resource.population.asNumber * 10, available)
            if recruits < 1 { continue }
            resource.population = JS.num(resource.population.asNumber - (recruits / 10).rounded(.up)); resource.grain = JS.num(resource.grain.asNumber - recruits)
            ledger.militaryConsumed = JS.num(ledger.militaryConsumed.asNumber + recruits); ledger.closingGrain = JS.num(ledger.closingGrain.asNumber - recruits)
            let before = a.troops.asNumber
            a.troops = JS.num(before + recruits)
            if before <= 180 && a.troops.asNumber > 180 {
                event(r, "system", "\(a.name.asString)补员后恢复出征能力", "在\(province.name.asString)实际停驻；补入\(jsNumber(recruits))人，扣本地人口\(jsNumber((recruits / 10).rounded(.up)))、粮储\(jsNumber(recruits))人日粮。未从其他地区或海上凭空补员。")
            }
        }
    }

    // MARK: Month end (settleFiscalMonth47, settleDestinyMonth)
    static let goldProduction: [String: Double] = ["Kingdom": 1, "Empire": 1, "Federation": Native.fr(1.05), "Republic": Native.fr(1.1), "Tribal": Native.fr(0.9), "Theocracy": Native.fr(0.95)]
    private struct FiscalProvinceInfo {
        let id: Int
        let owner: String?
        let land: Bool
        let distance: Int
        let neighbors: [Int]
    }
    /// v14.0.0：全图月度军费共享上下文（一次遍历构建 835 州表 + 548 军团按国分组，消灭旧版 40 国 × 全图重扫！）
    private struct FiscalArmyContext {
        let byId: [Int: FiscalProvinceInfo]
        let armiesByNation: [String: [Int]]
        init(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) {
            let soa = existingSoA ?? WorldSoA(r)
            let provs = r.world.provinces.asArray
            let pCount = provs.count
            let upperProvs = r.upperCombat.provinces
            var map = [Int: FiscalProvinceInfo](minimumCapacity: pCount + 32)
            for i in 0..<pCount {
                let pidStr = soa.provIds[i]
                let d = upperProvs[pidStr].distance.asInt
                let lo = Int(soa.adjOffsets[i])
                let hi = Int(soa.adjOffsets[i + 1])
                var nbs = [Int]()
                nbs.reserveCapacity(hi - lo)
                for k in lo..<hi { nbs.append(Int(soa.adjList[k]) + 1) }
                let cIdx = Int(soa.provController[i])
                let ctrl: String? = (cIdx >= 0 && cIdx < soa.nationIds.count) ? soa.nationIds[cIdx] : provs[i].fieldString("controller")
                map[i + 1] = FiscalProvinceInfo(id: i + 1, owner: ctrl, land: true, distance: d == 2147483647 ? 0 : d, neighbors: nbs)
            }
            var grouped = [String: [Int]]()
            guard let bridge = Armies.bridge else {
                self.byId = map; self.armiesByNation = grouped; return
            }
            let held = Set(r.forceContacts.pairs.asArray.flatMap { [$0.fieldString("a"), $0.fieldString("b")] })
            let reorgActive = r.reorganization.active
            var seaIds = [Int: Int]()
            for v in (existingSpace ?? Armies.space(r)) {
                let a = v.army
                let aid = a.fieldString("id")
                let nation = a.fieldString("nationId")
                let ts = v.travel.fieldString("status")
                let moving = ts == "moving" || ts == "blocked"
                let q = Int(bridge.graph.provinces[v.cell])
                let hostileLand: Bool
                if q >= 0 && q < pCount {
                    let cIdx = Int(soa.provController[q])
                    let nIdx = soa.nationIndex[nation] ?? -1
                    hostileLand = cIdx >= 0 && nIdx >= 0 && cIdx != nIdx && soa.isAtWar(nIdx, cIdx)
                } else {
                    hostileLand = false
                }
                let active = moving || held.contains(key("army", aid)) || hostileLand
                let reorganizing = reorgActive.has(aid)
                if !reorganizing && !(a.fieldString("status") != "retreating" && active) { continue }
                let pid: Int
                if q >= 0 && q < pCount {
                    pid = q + 1
                } else {
                    let face = Int(bridge.graph.faces[v.cell])
                    if let s = seaIds[face] {
                        pid = s
                    } else {
                        pid = pCount + 1 + face
                        seaIds[face] = pid
                        map[pid] = FiscalProvinceInfo(id: pid, owner: nil, land: false, distance: 0, neighbors: [])
                    }
                }
                grouped[nation, default: []].append(pid)
            }
            self.byId = map
            self.armiesByNation = grouped
        }
        func fees(_ r: JS, _ nation: String) -> (cost: Int, suspended: Bool) {
            var cost = 0
            if let armies = armiesByNation[nation] {
                for pid in armies {
                    guard let p = byId[pid] else { continue }
                    if p.owner == nation {
                        if p.distance > 4 { cost = Native.iadd(cost, Native.idiv(Native.imul(p.distance, min(p.distance, 12)), 2)) }
                    } else if !p.land {
                        cost = Native.iadd(cost, 420)
                    } else if let n = p.neighbors.lazy.compactMap({ byId[$0] }).first(where: { $0.owner == nation }), n.id != 0 {
                        cost = Native.iadd(cost, Native.imul(n.distance, 60))
                    }
                }
            }
            let suspended = r.upperCombat.nations[nation].provinceOrder.asArray.contains { !r.upperCombat.provinces[$0.asString].connected.isTruthy }
            return (cost, suspended)
        }
    }
    static func armyFees(_ r: JS, _ nation: String) -> (cost: Int, suspended: Bool) {
        FiscalArmyContext(r).fees(r, nation)
    }
    static func taxMultiplier(_ r: JS, _ nation: String) -> Double {
        let n = r.people.nations[nation]
        // 实际掌权者 (本作规则): the taxes are gathered by whoever governs.
        if let g = Regimes.governor(r, nation) {
            var total = 0.0
            for t in (g.traits.isNull ? [] : g.traits.asArray) { total = f(total + f(Nobility.trait(t.asString)?.taxEfficiencyModifier.optionalNumber ?? 0)) }
            return f(1 + total)
        }
        if n.isNull || n.leaderId.isNull { return 1 }
        let leader = r.people.persons[n.leaderId.asInt.description]
        guard !leader.isNull, leader.id.asInt > 0, leader.alive.isTruthy, leader.stateId.asInt == n.id.asInt else { return 1 }
        var total = 0.0
        for t in leader.traits.asArray { total = f(total + f(Nobility.trait(t.asString)?.taxEfficiencyModifier.optionalNumber ?? 0)) }
        return f(1 + total)
    }
    /// v25.0.0：按世界缓存不变的月度财政州元数据（资源表、单元格数、静态地形税率因子），彻底消灭 560 州月结 50ms 瞬时卡顿！
    private struct StaticFiscalProvMeta {
        let resources: [Treasury.Resource]
        let cellCount: Int
        let terrainTax: Double
    }
    private static var staticFiscalCache: (finProvs: WeakBox<JS>, appTerrain: Bool, map: [String: StaticFiscalProvMeta])?
    private static func fiscalProvMeta(_ r: JS, appTerrain: Bool) -> [String: StaticFiscalProvMeta] {
        let finProvs = r.finance.provinces
        if let hit = staticFiscalCache, hit.finProvs.ref === finProvs, hit.appTerrain == appTerrain {
            return hit.map
        }
        var built = [String: StaticFiscalProvMeta](minimumCapacity: finProvs.objectCount)
        let terrProvs = (appTerrain && !r.terrainContext.isNull) ? r.terrainContext.provinces : JS.null
        finProvs.forEachEntry { pid, p in
            let res = p.resources.asArray.map { Treasury.Resource(base: $0.fieldInt("baseValue"), probability: $0.fieldNumber("probability"), affectedBy: $0.affectedBy.asArray.map(\.asString)) }
            let cells = p.cellBiomes.length
            var tTax = 1.0
            if appTerrain && !terrProvs.isNull {
                let land = terrProvs[pid]
                var main = 4
                if !land.isNull && !land.biomes.isNull {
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
                tTax = ForceMotion.terrainProfile(biome: main, mountain: land.mountain.isTruthy).tax
            }
            built[pid] = StaticFiscalProvMeta(resources: res, cellCount: cells, terrainTax: tTax)
        }
        staticFiscalCache = (WeakBox(finProvs), appTerrain, built)
        return built
    }
    static func fiscalMonth(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) {
        if r.world.day.asInt % 30 != 0 { return }
        Wars.reconcileCore(r)
        let month = r.world.day.asInt / 30
        let scProvs = r.world.statecraft.provinces.asArray
        var stockById = [String: JS](minimumCapacity: scProvs.count)
        for s in scProvs { stockById[s.fieldString("provinceId")] = s }
        let appTerrain = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        let seasonTax = appTerrain ? WorldSeason.of(month: r.life.currentDate.month.asInt).taxMultiplier : 1.0
        let fiscalCtx = FiscalArmyContext(r, soa: existingSoA, space: existingSpace)
        let staticMeta = fiscalProvMeta(r, appTerrain: appTerrain)
        let finProvs = r.finance.provinces
        let hasOffices = !r.offices47.isNull
        let provsArr = r.world.provinces.asArray
        let totalProvs = provsArr.count
        let provIdxMap = existingSoA?.provIndex ?? RunWindow.provinceIndexById(r)
        var cityByProv = [String: [JS]]()
        if appTerrain && !r.world.cities.isNull {
            let citiesArr = r.world.cities.asArray
            cityByProv.reserveCapacity(citiesArr.count)
            for c in citiesArr {
                if let pid = c.provinceId.optionalString {
                    cityByProv[pid, default: []].append(c)
                }
            }
        }
        let civNations = r.civilization.nations
        // v38.3.4：月结财政单次预聚合各国人口/海权/商路/纯值军力表，彻底消除 `MacroEconomy.evaluate` 逐国重复扫 560 州 O(N·P) 尖刺！
        let fiscalSoA: WorldSoA? = appTerrain ? (existingSoA ?? WorldSoA.shared(for: r)) : existingSoA
        let fiscalStore: NativeWorldStore? = appTerrain ? NativeWorldStore.shared(for: r, soa: fiscalSoA) : nil
        let fiscalMaritimeSnap: MaritimeTerritory.WorldMaritimeSnapshot? = appTerrain ? MaritimeTerritory.evaluate(r, soa: fiscalSoA) : nil
        let fiscalTradeSnap: TradeRoutes.WorldTradeSnapshot? = appTerrain ? TradeRoutes.evaluate(r, soa: fiscalSoA) : nil
        var popByNationIdx = ContiguousArray<Double>()
        if appTerrain, let soa = fiscalSoA {
            popByNationIdx = ContiguousArray<Double>(repeating: 0, count: soa.nationCount)
            let pCtrl = soa.provController
            for (pid, s) in stockById {
                if let pi = provIdxMap[pid], pi >= 0 && pi < soa.provinceCount {
                    let ci = Int(pCtrl[pi])
                    if ci >= 0 && ci < soa.nationCount {
                        popByNationIdx[ci] += max(0.0, s.population.optionalNumber ?? 0)
                    }
                }
            }
        }
        for nation in r.world.nations.asArray {
            let id = nation.fieldString("id"), n = r.finance.nations[id], u = r.upperCombat.nations[id]
            let orderArr = u.provinceOrder.asArray
            if n.lastMonth.asInt >= month || orderArr.isEmpty { continue }
            let ethnic = r.economy.nations[id].ethnic.asString, fees = fiscalCtx.fees(r, id), openingGold = n.gold.asInt
            let nationDestiny = r.destiny.nations[id].destiny.asNumber
            let nationProvCount = orderArr.count
            let govMap = hasOffices ? Offices.governorIncomeMap(r, nation: id) : [:]
            let stateCulture = appTerrain ? (civNations[id].cultureId.optionalString ?? "") : ""
            let gsMult = appTerrain ? HistoricalDepthV176.grandStrategy(r, nationId: id).taxMultiplier : 1.0
            let incomes = orderArr.map { pidJS -> Int in
                let pid = pidJS.asString, p = finProvs[pid]
                guard let data = stockById[pid] else { return 0 }
                let meta = staticMeta[pid]
                let resources = meta?.resources ?? p.resources.asArray.map { Treasury.Resource(base: $0.baseValue.asInt, probability: $0.probability.asNumber, affectedBy: $0.affectedBy.asArray.map(\.asString)) }
                let cellCount = meta?.cellCount ?? p.cellBiomes.length
                let pIdx = provIdxMap[pid]
                let provObj: JS? = (pIdx != nil && pIdx! < provsArr.count) ? provsArr[pIdx!] : nil
                let ctrl = provObj?.fieldString("controller") ?? ""
                var local: Double
                if hasOffices {
                    if let pIdx, ctrl == id {
                        local = govMap[pIdx + 1] ?? 1.0
                    } else {
                        local = Offices.localIncome(r, pid)
                    }
                } else {
                    local = 1
                }
                if appTerrain {
                    local *= (meta?.terrainTax ?? 1.0) * seasonTax
                    local *= WorldDepth.provinceTaxMultiplier(r, provinceId: pid, province: provObj, grandStrategyMult: (ctrl == id ? gsMult : nil), cityByProv: cityByProv, stateCultureOverride: (ctrl == id ? stateCulture : nil))
                    local *= CultureDoctrines.provinceTaxFactor(r, nationId: id, provinceId: pid, cityByProv: cityByProv, stateCultureOverride: stateCulture)
                }
                return Treasury.provinceIncome(Treasury.ProvinceInput(population: data.population.asInt, capacity: p.maxPopulation.asInt, cells: cellCount, resources: resources,
                                                                      local: local),
                                               ethnic: ethnic, destiny: nationDestiny, nationProvinces: nationProvCount, worldProvinces: totalProvs)
            }
            let l = JS.object()
            if appTerrain {
                // v38.0.8：App 模式启用真实四维宏观经济结算（农业+工业+实体商路+海疆海峡，废除旧版 20,000 金 95% 没收陷阱）
                var rawSum = 0.0
                for inc in incomes { rawSum += Double(inc) }
                let taxScaled = rawSum * taxMultiplier(r, id) * (hasOffices ? Offices.centralIncome(r, id) : 1.0)
                let prePop: Double? = fiscalSoA?.nationIndex[id].flatMap { $0 < popByNationIdx.count ? popByNationIdx[$0] : nil }
                let macro = MacroEconomy.evaluate(
                    r,
                    nationId: id,
                    baseLandTax: taxScaled,
                    rawArmyCost: fees.cost,
                    openingGold: openingGold,
                    production: goldProduction[u.polity.asString] ?? 1.0,
                    ethnic: ethnic,
                    updateInflation: true,
                    precomputedPop: prePop,
                    soa: fiscalSoA,
                    store: fiscalStore,
                    tradeSnap: fiscalTradeSnap,
                    maritimeSnap: fiscalMaritimeSnap
                )
                n.gold = JS.num(Double(macro.finalGold))
                n.goldPerMonth = JS.num(Double(macro.netBeforeArmy))
                n.armyCostGold = JS.num(Double(macro.adjustedArmyCost))
                n.goldBattleModifier = JS.num(macro.battleModifier)
                n.lastMonth = JS.int(month)
                l.gold = JS.num(Double(macro.finalGold))
                l.goldPerMonth = JS.num(Double(macro.netBeforeArmy))
                l.armyCostGold = JS.num(Double(macro.adjustedArmyCost))
                l.goldBattleModifier = JS.num(macro.battleModifier)
                l.baseIncome = JS.num(macro.grossIncome)
                l.inventoryFactor = JS.num(macro.purchasingPowerFactor)
                l.goldBeforeArmyCost = JS.num(Double(openingGold + macro.netBeforeArmy))
                l.agriculture = JS.num(macro.agricultureIncome)
                l.industry = JS.num(macro.industryIncome)
                l.commerce = JS.num(macro.commerceIncome)
                l.maritime = JS.num(macro.maritimeIncome)
                l.straitTolls = JS.num(macro.straitTollIncome)
                l.raidingPrize = JS.num(macro.raidingPrizeIncome)
                l.priceIndex = JS.num(macro.inflationPct)
                l.workforceEff = JS.num(macro.workforceEfficiency)
                l.mobilizationPct = JS.num(macro.mobilizationPct)
                l.creditRating = JS(macro.creditRating)
                l.industrialMode = JS(macro.industrialMode.rawValue)
            } else {
                let out = Treasury.settle(gold: openingGold, incomes: incomes, tax: taxMultiplier(r, id), central: hasOffices ? Offices.centralIncome(r, id) : 1,
                                          armyCost: fees.cost, production: goldProduction[u.polity.asString] ?? 1.0, ethnic: ethnic)
                n.gold = JS.num(Double(out.gold)); n.goldPerMonth = JS.num(Double(out.goldPerMonth)); n.armyCostGold = JS.num(Double(fees.cost)); n.goldBattleModifier = JS.num(out.goldBattleModifier); n.lastMonth = JS.int(month)
                l.gold = JS.num(Double(out.gold)); l.goldPerMonth = JS.num(Double(out.goldPerMonth)); l.armyCostGold = JS.num(Double(fees.cost)); l.goldBattleModifier = JS.num(out.goldBattleModifier)
                l.baseIncome = JS.num(Double(out.baseIncome)); l.inventoryFactor = JS.num(out.inventoryFactor); l.goldBeforeArmyCost = JS.num(Double(out.goldBeforeArmyCost))
            }
            l.day = r.world.day.clone(); l.openingGold = JS.num(Double(openingGold)); l.reorganizationCost = JS.int(0); l.distanceSuspended = JS.bool(fees.suspended)
            n.ledger = l
        }
    }
    static func destinyMonth(_ r: JS, soa existingSoA: WorldSoA? = nil) {
        let day = r.world.day.asInt
        if day % 30 != 0 { return }
        let month = day / 30
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let pCount = soa.provinceCount
        let nCount = soa.nationCount
        let provIndex = soa.provIndex
        var popByProv = ContiguousArray<Double>(repeating: 0, count: pCount)
        for s in r.world.statecraft.provinces.asArray {
            if let pi = provIndex[s.fieldString("provinceId")], pi >= 0 && pi < pCount {
                popByProv[pi] = s.fieldNumber("population")
            }
        }
        var popByNation = ContiguousArray<Double>(repeating: 0, count: nCount)
        var capByNation = ContiguousArray<Double>(repeating: 0, count: nCount)
        var hasNationTotal = ContiguousArray<Bool>(repeating: false, count: nCount)
        let finProvs = r.finance.provinces
        let provsArr = r.world.provinces.asArray
        for pi in 0..<min(pCount, provsArr.count) {
            let ci = Int(soa.provController[pi])
            guard ci >= 0 && ci < nCount else { continue }
            popByNation[ci] += popByProv[pi]
            capByNation[ci] += finProvs[soa.provIds[pi]].fieldNumber("maxPopulation")
            hasNationTotal[ci] = true
        }
        for n in r.world.nations.asArray {
            let id = n.fieldString("id"), v = r.destiny.nations[id]
            guard !v.isNull, v.lastMonth.asInt < month,
                  let ni = soa.nationIndex[id], ni >= 0 && ni < nCount, hasNationTotal[ni] else { continue }
            let total = (population: popByNation[ni], capacity: capByNation[ni])
            let ratio = total.capacity > 0 ? f(f(total.population) / f(total.capacity)) : 0
            let leaderId = r.people.nations[id].leaderId
            let leader: JS? = Regimes.governor(r, id) ?? (leaderId.isNull ? nil : r.people.persons[leaderId.asInt.description])
            var administrative: Double? = v.destiny.asNumber >= 30 ? 50 : nil
            let rawSeed = v.seed.asNumber
            let safeSeed: UInt32 = rawSeed.isFinite ? UInt32(truncatingIfNeeded: Int64(max(-9.0e18, min(9.0e18, rawSeed)))) : 1
            var s = Destiny.State(destiny: v.destiny.asNumber, decrease: v.decrease.asNumber, manifestCount: v.manifestCount.asInt, manifest: v.manifest.asBool, seed: safeSeed, lastMonth: v.lastMonth.asInt)
            let before = s.destiny, rawGold = r.finance.nations[id].gold.asNumber
            let safeGold = rawGold.isFinite ? Int(max(-9.0e15, min(9.0e15, rawGold))) : 0
            var lazy: Double? = nil
            if let leader, !leader.isNull, s.destiny >= f(30) { let a = People.skills(leader).administrative; administrative = a; lazy = a }
            let result = Destiny.month(&s, populationRatio: ratio, gold: safeGold, leaderAdministrative: lazy)
            v.destiny = JS.num(s.destiny); v.decrease = JS.num(s.decrease); v.manifestCount = JS.int(s.manifestCount); v.manifest = JS.bool(s.manifest); v.seed = JS.num(Double(s.seed))
            r.upperCombat.nations[id].destiny = JS.num(s.destiny)
            if result.cleared { r.tactics.mobilizations[id].recent = .array() }
            v.lastMonth = JS.int(month); if result.reset { v.resets = JS.num(v.resets.asNumber + 1) }
            let l = JS.object()
            l.day = JS.int(day); l.before = JS.num(before); l.after = JS.num(s.destiny); l.populationRatio = JS.num(ratio); l.gold = JS.num(rawGold.isFinite ? rawGold : 0)
            l.administrative = administrative.map { JS.num($0) } ?? .null; l.reset = JS.bool(result.reset); l.clearedRecent = JS.bool(result.cleared)
            v.ledger = l; Vassals.bump(r.destiny)
        }
    }

    /// settleCivilizationDayCore47（v16.5.0：单日共享单份 WorldSoA 位图快照贯穿战术/经济/补给/补员四大热点阶段）。
    public static func settle(_ r: JS) {
        r.world.day = JS.num(r.world.day.asNumber + 1)
        if Profile.measure("d.people", { People.month(r) }) || r.world.day.asInt % 30 == 0 { Government.refreshLeaderCombat(r) }
        // App fleets draw from today's open berths after the blockade check.
        let dockService = UnitKinds.enabled && r.regimes.enabled.isTruthy && Armies.bridge != nil
        if !dockService { Profile.measure("d.fleets") { Naval.settleFleetFood(r) } }
        let daySoA = WorldSoA.shared(for: r)
        var daySpace = Armies.space(r)
        let spaceRevision = r.armyPositions.revision.asNumber
        let spaceCount = r.world.armies.length
        Profile.measure("d.maritime") { MaritimeWarfare.dailyTick(r, soa: daySoA, space: daySpace, settleFood: dockService) }
        Profile.measure("d.tactics") { ArmyTactics.dailyTick(r, soa: daySoA, space: daySpace) }
        Profile.measure("d.economy") { economy(r, soa: daySoA, space: daySpace) }
        _ = Profile.measure("d.armyDay") { originalArmyDay(r, soa: daySoA, space: daySpace) }
        let appFast = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        let aRevBefore = r.armyPositions.revision.asNumber
        let armiesBefore = r.world.armies.length
        Profile.measure("d.forces") { finishForces(r, soa: daySoA); retire(r); recover(r, soa: daySoA, space: daySpace) }
        Profile.measure("d.fiscal") { fiscalMonth(r, soa: daySoA, space: daySpace) }
        dailyOrders?(r)
        Profile.measure("d.muster") { Armies.muster(r, soa: daySoA) }; Profile.measure("d.destiny") { destinyMonth(r, soa: daySoA) }
        if appFast {
            Profile.measure("d.garrison") { SiegeGarrisonEngine.dailyTick(r, soa: daySoA) }
            Profile.measure("d.merge") { _ = MotionSmoothingV178.advancePendingMerges(r) }
            // 退役、募兵、调令和合编可能已替换行军记录。仅在发生变动时更新一次，
            // 避免后续合围判断与各级指挥继续读取日初的名册和位置。
            if r.armyPositions.revision.asNumber != spaceRevision || r.world.armies.length != spaceCount {
                daySpace = Armies.space(r)
            }
            Profile.measure("d.encircle") { AuthoritativeWorldKernel.applyDailyEncirclementAttrition(r, soa: daySoA, space: daySpace) }
            // v39.1.9 三层指挥体系：L1 国家战略层 → L2 战区战役层（两栖/空海协同）→ 空军 6 态 FSM → 看门狗防卡死
            Profile.measure("d.stratAI") { StrategicAI.dailyTick(r, soa: daySoA) }
            Profile.measure("d.opAI") { OperationalAI.dailyTick(r, soa: daySoA, space: daySpace) }
            Profile.measure("d.air") { AirForceKernel.dailyBridgeTick(r, soa: daySoA) }
            Profile.measure("d.trade9") { TradeGoodsCatalog.dailyBridgeTick(r, soa: daySoA) }
            Profile.measure("d.theater") { TheaterCommandAI.dailyBridgeTick(r, soa: daySoA, space: daySpace) }
            // v39.2.1 兵法天枢 V2：55 模块全栈确定性军事智能中枢（分帧限速，零 Golden 副作用）
            Profile.measure("d.milV2") { GrandMilitaryCoordinatorV2.dailyTick(r, soa: daySoA, space: daySpace) }
            Profile.measure("d.watchdog") { _ = AIWatchdog.dailyTick(r, soa: daySoA, space: daySpace) }
            Profile.measure("d.dynasty") { DynastyLineageEngine.monthlyBridgeTick(r, soa: daySoA) }
            Profile.measure("d.atlas") { HistoricalChronicleAtlas.dailyBridgeTick(r, soa: daySoA) }
            Profile.measure("d.guerrilla") { HistoricalEvents.applyOccupiedGuerrillaResistance(r, soa: daySoA) }
        }
        if appFast {
            let provsCount = r.world.provinces.length
            let mergeCfg = AIConfig.current.autoMerge
            let dayNow = r.world.day.asInt
            if dayNow % 10 == 0 {
                UnifiedMilitaryDirector.pruneExpiredLocks(r, day: dayNow)
            }
            let cadence = provsCount >= 400
                ? max(3, mergeCfg.mergeCadenceDays)
                : min(4, max(1, mergeCfg.mergeCadenceDays))
            let threshold = provsCount >= 600 ? 150 : 210
            if dayNow % cadence == 0 {
                var liveCount = 0
                var fragmentedCount = 0
                for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
                    liveCount += 1
                    if a.fieldNumber("troops") < mergeCfg.minExpeditionaryArmyTroops {
                        fragmentedCount += 1
                    }
                }
                if liveCount > threshold || fragmentedCount >= 2 {
                    let reusableSpace: [Armies.Located]? = (r.armyPositions.revision.asNumber == aRevBefore && r.world.armies.length == armiesBefore) ? daySpace : nil
                    Profile.measure("d.corps") { _ = Armies.consolidateCorps(r, force: false, existingSpace: reusableSpace) }
                }
                Profile.measure("d.fleetMerge") { _ = Naval.consolidateFleets(r) }
            }
            // 学说双向权衡（Trade-offs）：陆权闪击在敌境快速突进时承受额外补给消耗，避免无代价平推（按国家下标单日缓存 AIProfile）。
            if dayNow % 3 == 0 && daySoA.warCount > 0 {
                var burnMultByNation = ContiguousArray<Double>(repeating: -1.0, count: daySoA.nationCount)
                for v in daySpace where v.province != nil && v.army.fieldNumber("troops") > 0 && v.army.fieldString("status") != "destroyed" {
                    let nid = v.army.fieldString("nationId")
                    guard let ni = daySoA.nationIndex[nid], ni >= 0 && ni < daySoA.nationCount, daySoA.hasAnyWar[ni] != 0,
                          let p = v.province, let pi = daySoA.provIndex[p.fieldString("id")] else { continue }
                    let ctrl = Int(daySoA.provController[pi])
                    guard ctrl >= 0 && daySoA.isAtWar(ni, ctrl) else { continue }
                    var burnMult = burnMultByNation[ni]
                    if burnMult < 0 {
                        burnMult = AIProfile.evaluate(r, nationId: nid, soa: daySoA).supplyBurnMult
                        burnMultByNation[ni] = burnMult
                    }
                    if burnMult > 1.03 {
                        let extraBurn = (burnMult - 1.0) * 6.0
                        let curSup = v.army.supplies.optionalNumber ?? 50.0
                        v.army.supplies = JS.num(max(0.0, curSup - extraBurn))
                    }
                }
            }
        }
        if !appFast || r.armyPositions.revision.asNumber != aRevBefore || r.world.armies.length != armiesBefore {
            Profile.measure("d.forces") { finishForces(r, commit: true, soa: daySoA); retire(r) }
        } else {
            Vassals.bump(r.armyPositions); Vassals.bump(r.fleetPositions)
        }
        if appFast { CarrierTransit.releaseInvalidApproaches(r) }
        r.dailyEconomy.lastDay = r.world.day.clone()
    }
}
