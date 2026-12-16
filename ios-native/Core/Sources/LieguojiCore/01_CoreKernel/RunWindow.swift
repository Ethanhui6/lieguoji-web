import Foundation

/// The military window on the run state (force-tick47 advanceMilitaryWindowCore47 with the real47
/// rules of civilization47-military): at each frame boundary the occupation pass, the attack clock and
/// the due volleys (with the loss, war-damage, kill and family-merit ledgers), then motion event by
/// event; captures transfer the economy, refresh the core, log, and enter the chronicle.
public enum RunWindow {
    static let f = Native.fr
    /// Port land owners after an occupation pass (reconcilePortLandOwnersOwned47), set by the engine.
    public static var afterOccupation: ((JS) -> Void)?
    /// The calendar, political tick and orders after each tick (the real47 afterTick), set by the engine.
    public static var afterTick: ((JS, _ dailyPending: Bool, _ boundary: Bool) -> Void)?
    public struct Salvo: Equatable { public let at: Double; public let due: [String]; public let hits: Int; public let losses: Int }

    static func key(_ kind: String, _ id: String) -> String { "[\"\(kind)\",\"\(id)\"]" }
    static func atWar(_ r: JS, _ a: String, _ b: String) -> Bool { a != b && Wars.relation(r, a, b)?.status.asString == "war" }
    /// militaryAccess46.
    static func access(_ r: JS, _ a: String, _ b: String) -> Bool {
        a == b || !atWar(r, a, b) && (r.alliances.records.asArray.contains { $0.endedTick.isNull && $0.members.asArray.contains { $0.asString == a } && $0.members.asArray.contains { $0.asString == b } }
            || r.vassals.records.asArray.contains { $0.endedTick.isNull && $0.overlordId.asString == a && $0.vassalId.asString == b }
            || (UnitKinds.enabled && UnitedFront.shareFront(r, a, b)))
    }
    static func provinceIndex(_ bridge: ForceBridge, _ travel: ArmyTravel) -> Int? {
        let q = Int(bridge.graph.provinces[bridge.graph.location(travel).cell]); return q >= 0 ? q : nil
    }
    static func log(_ r: JS, _ kind: String, _ text: String, _ reason: String) { Daily.event(r, kind, text, reason) }

    /// A column can besiege a city from its perimeter without engaging a
    /// distant garrison. A lake between the column and city blocks the siege.
    static func atCity(_ r: JS, _ force: Armies.Located, bridge: ForceBridge) -> Bool {
        guard let p = force.province else { return false }
        let position = bridge.graph.location(bridge.travel(force.travel))
        return atCity(r, province: p, point: position.point, cell: position.cell, bridge: bridge)
    }

    static func atCity(_ r: JS, province: JS, point: TravelPoint, cell: Int, bridge: ForceBridge) -> Bool {
        let g = bridge.graph
        guard let home = Armies.homeCells[province.fieldString("id")].flatMap({ g.cell(id: $0) }) else { return false }
        let index = Int(g.provinces[home])
        guard g.targets.indices.contains(index), !g.isSea(cell) else { return false }
        let city = g.targets[index]
        return EncounterGeometry.touching(point, city, reach: ForceBridge.siegeReach(r)) && !g.crossesLake(point, city)
    }

    // MARK: Resistance capacity (occupation resistanceCapacity — v13.0.0/v16.7.0 WeakBox 按世界缓存全图州面积，杜绝每次开围重算 835 多边形！)
    private static var areaCache: (list: WeakBox<JS>, count: Int, areas: [Double], total: Double)?
    static func area(_ p: JS) -> Double {
        let poly = p.polygon.asArray
        guard poly.count >= 3 else { return 0 }
        var s = 0.0
        for (i, a) in poly.enumerated() { let b = poly[(i + 1) % poly.count]; s = s + a.x.asNumber * b.y.asNumber - b.x.asNumber * a.y.asNumber }
        return abs(s) / 2
    }
    static func capacity(_ r: JS, _ p: JS, index idx: Int? = nil) -> Double {
        let list = r.world.provinces, all = list.asArray
        if areaCache?.list.ref !== list || areaCache?.count != all.count {
            let areas = all.map { area($0) }
            let total = areas.reduce(0.0, +)
            areaCache = (WeakBox(list), all.count, areas, total)
        }
        guard let c = areaCache else { return max(1, 400 * area(p)) }
        let a = idx.flatMap { c.areas.indices.contains($0) ? c.areas[$0] : nil } ?? area(p)
        return max(1, 400 * a * Double(c.count) / max(1, c.total))
    }

    // MARK: Attack clock
    static func reschedule(_ r: JS, _ k: String, now: Double) {
        let c = r.forceClock
        let rawRng = c.rng.asNumber
        let safeRng: UInt32 = rawRng.isFinite ? UInt32(truncatingIfNeeded: Int64(max(-9.0e18, min(9.0e18, rawRng)))) : 0
        let rng = safeRng &* 1664525 &+ 1013904223
        c.rng = JS.num(Double(rng)); c.draws = JS.num(c.draws.asNumber + 1)
        let range = f(f(1) + f(f(2) * f(Double(rng) / 4294967296)))
        let secPerTick = max(1e-4, c.secondsPerTick.asNumber)
        c.deadlines[k] = JS.num(Daily.align(now + f(f(2) * range) / secPerTick, Daily.frameTicks(r)))
    }

    // MARK: Occupation (war47-occupation advanceOwnedTacticsOccupation47)
    static func provinceCombat(_ r: JS, _ a: JS, _ index: Int, supplyCtx: inout ArmyTactics.SupplyContext?,
                               soa: WorldSoA? = nil, relief: [String: Int]? = nil) -> (efficiency: Double, damageToProvince: Double, multiplier: Int) {
        let c = CombatReader.inputs(r, a, index, supplyCtx: &supplyCtx, soa: soa, relief: relief)
        return (Efficiency.compute(c.input), c.damageToProvince, c.multiplier)
    }
    /// occupy(): skipped when there is no siege and no army holds hostile land; otherwise one pass with
    /// the due armies, then the ownership callbacks. Returns whether the pass ran.
    @discardableResult
    static func occupy(_ r: JS, now: Double, due: Set<String>, soa existingSoA: WorldSoA? = nil, capturedOut: UnsafeMutablePointer<Bool>? = nil) -> Bool {
        guard let bridge = Armies.bridge else { return false }
        // v24.0.0 零开销和平早退：无围城且全图无战争时，直接跳过 WorldSoA 构建与全军扫描！
        if r.occupation.sieges.length == 0 && !r.world.statecraft.relations.asArray.contains(where: { $0.fieldString("status") == "war" }) {
            return false
        }
        // v16.5.0/v25.0.0/v35.0.0：复用持久化共享 WorldSoA 位图交战矩阵替代逐次重建
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        @inline(__always) func war(_ a: String, _ b: String) -> Bool { soa.isAtWar(a, b) }
        let space = Profile.measure("o.space") { Armies.space(r) }
        let scratch = soa.occupationScratch ?? WorldSoA.OccupationScratch()
        soa.occupationScratch = nil
        defer {
            scratch.clear()
            soa.occupationScratch = scratch
        }
        let w = r.world, tick = now.rounded(.down)
        let provinces = w.provinces.asArray, provinceIds = soa.provIndex
        scratch.prepare(provinces: provinces.count, armies: space.count)
        let terrain = bridge.graph.provinces
        var hasHostile = false
        for row in space {
            guard let province = row.province, let nation = soa.nationIndex[row.army.fieldString("nationId")],
                  soa.hasAnyWar[nation] != 0 else { continue }
            let index = Int(terrain[row.cell])
            let controller = soa.nationIndex[province.fieldString("controller")] ?? -1
            if soa.isAtWar(nation, controller) {
                scratch.mark(index)
                if row.army.fieldString("status") != "retreating" { hasHostile = true }
            }
        }
        if !hasHostile && r.occupation.sieges.length == 0 { return false }
        var previous: [String]? = nil
        var anyCaptured = false
        r.occupation.sieges = .array(r.occupation.sieges.asArray.filter { siege in
            guard let index = provinceIds[siege.fieldString("provinceId")], provinces.indices.contains(index) else { return false }
            let controller = provinces[index].fieldString("controller")
            guard controller == siege.fieldString("controller"), war(siege.fieldString("attacker"), controller) else { return false }
            scratch.mark(index)
            if scratch.firstSiege[index] == nil { scratch.firstSiege[index] = siege }
            return true
        })
        let regimesOn = r.regimes.enabled.isTruthy
        for slot in space.indices {
            let row = space[slot]
            guard row.province != nil else { continue }
            let index = Int(terrain[row.cell])
            if scratch.heads[index] != -1 && (!regimesOn || atCity(r, row, bridge: bridge)) {
                if scratch.heads[index] < 0 { scratch.heads[index] = slot }
                else { scratch.links[scratch.tails[index]] = slot }
                scratch.tails[index] = slot
                scratch.links[slot] = -1
            }
        }
        scratch.candidates.sort()
        typealias Occupant = (army: JS, id: String, nation: Int, nationId: String)
        var group = [Occupant](), dueGroup = [Occupant](), order = [Int]()
        var attackers = [JS]()
        // v25.0.0：惰性构造 SupplyContext（非齐射轮或单敌国围城零开销跳过，仅在真正进入 provinceCombat 时按需建立！）。
        var sharedSupplyCtx: ArmyTactics.SupplyContext? = nil
        var relief: [String: Int]?
        let unopposedTakeover = r.tactics.unopposed.asString == "takeover"
        for index in scratch.candidates {
            let p = provinces[index], pid = p.fieldString("id"), ctrl = p.fieldString("controller")
            let controller = soa.nationIndex[ctrl] ?? -1
            var siege = scratch.firstSiege[index]
            group.removeAll(keepingCapacity: true)
            order.removeAll(keepingCapacity: true)
            var slot = scratch.heads[index]
            while slot >= 0 {
                let army = space[slot].army
                slot = scratch.links[slot]
                if army.fieldString("status") == "retreating" { continue }
                let nationId = army.fieldString("nationId"), nation = soa.nationIndex[nationId] ?? -1
                group.append((army, army.fieldString("id"), nation, nationId))
                if soa.isAtWar(nation, controller) && !order.contains(nation) { order.append(nation) }
            }
            // v25.0.0 逐位等价快路径：先按零开销扫描得出省内去重敌国表；0 国 -> nil、1 国 -> 必为该国（0 次 provinceCombat！），
            // 仅当 ≥2 个敌国同时争抢同一州时才计算战力总和决出主攻国，100% 数学逐字节等价并削减 ~85% `w.occupy` 耗时！
            if siege == nil && order.isEmpty { continue }
            var memo = [String: (efficiency: Double, damageToProvince: Double, multiplier: Int)]()
            func combat(_ member: Occupant) -> (efficiency: Double, damageToProvince: Double, multiplier: Int) {
                let aid = member.id, a = member.army
                if let c = memo[aid] { return c }
                if sharedSupplyCtx == nil && regimesOn && UnitKinds.enabled {
                    sharedSupplyCtx = ArmyTactics.SupplyContext(r, soa: anyCaptured ? nil : soa, space: space)
                }
                if relief == nil { relief = SiegeGarrisonEngine.reliefColumns(r, soa: soa, space: space) }
                let c = provinceCombat(r, a, index, supplyCtx: &sharedSupplyCtx, soa: anyCaptured ? nil : soa, relief: relief)
                memo[aid] = c
                return c
            }
            let attackerIndex: Int?
            if order.count <= 1 {
                attackerIndex = order.first
            } else {
                var powers = [Double](repeating: 0, count: order.count)
                for member in group {
                    guard let rank = order.firstIndex(of: member.nation) else { continue }
                    let power = combat(member)
                    powers[rank] += power.efficiency * Double(power.multiplier)
                }
                attackerIndex = order.indices.sorted { left, right in
                    if powers[left] != powers[right] { return powers[left] > powers[right] }
                    return Collate.less(soa.nationIds[order[left]], soa.nationIds[order[right]])
                }.first.map { order[$0] }
            }
            let attacker = attackerIndex.map { soa.nationIds[$0] }
            attackers.removeAll(keepingCapacity: true)
            dueGroup.removeAll(keepingCapacity: true)
            var defendersEmpty = true
            for member in group {
                if let attackerIndex {
                    if member.nation == attackerIndex { attackers.append(member.army) }
                    else if soa.isAtWar(member.nation, attackerIndex) { defendersEmpty = false }
                }
                if !due.isEmpty && due.contains(key("army", member.id)) { dueGroup.append(member) }
            }
            let appActiveHere = UnitKinds.enabled && !r.regimes.isNull && regimesOn
            let curDay = r.world.day.asInt
            let emptyCityAllowed: Bool = {
                if !appActiveHere { return defendersEmpty }
                return SiegeGarrisonEngine.isTrulyEmptyCity(r, province: p, provinceId: pid, defendersEmpty: defendersEmpty, day: curDay, soa: soa)
            }()
            let immediate = unopposedTakeover && !attackers.isEmpty && emptyCityAllowed
            if siege == nil, let attacker {
                let baseCap = capacity(r, p, index: index)
                let m = appActiveHere
                    ? max(20.0, baseCap * SiegeGarrisonEngine.initialSiegeCapacityMultiplier(r, province: p, provinceId: pid, attackerNation: attacker, day: curDay, soa: soa))
                    : baseCap
                let s = JS.object(); s.provinceId = JS.str(pid); s.controller = p.controller.clone(); s.attacker = JS.str(attacker); s.maximum = JS.num(m); s.resistance = JS.num(m); s.started = JS.num(tick); s.pulse = JS.num(tick)
                r.occupation.sieges.push(s); siege = s
                if !immediate {
                    if appActiveHere { BattleNoticeJournal.record(r, .siege, province: pid) }
                    let battleReason = appActiveHere
                        ? "对军交锋与城防守备抵抗分别结算；援军抵达时可里应外合解围，城破后须击溃占领守备军方可光复。"
                        : "对军交锋和地区抵抗分别结算；每军独立计时，守军同时回补抵抗。"
                    log(r, "battle", "\(p.name.asString)\(w.cities.asArray.contains { $0.provinceId.optionalString == pid } ? "争夺城防" : "争夺地区")", battleReason)
                }
            }
            guard let s = siege else { continue }
            if let attacker { s.attacker = JS.str(attacker) }
            var conqueror: String? = immediate ? attacker : nil
            var captor: String? = immediate ? attackers.map { $0.fieldString("id") }.sorted(by: Collate.less).first : nil
            if immediate { s.resistance = JS.int(0) }
            else if !dueGroup.isEmpty {
                dueGroup.sort { Collate.less($0.id, $1.id) }
                for member in dueGroup {
                    let a = member.army
                    let c = combat(member), base = f(c.damageToProvince * c.efficiency), damage = c.multiplier == 2 ? f(f(base) * 2) : base
                    let n = member.nationId
                    // App worlds: a siege falls faster; coastal port blockade collapses 35% faster; unopposed armored/tech breakthrough sweeps rapidly.
                    let appActive = UnitKinds.enabled && !r.regimes.isNull && regimesOn
                    let blockadeCollapse: Double = (appActive && MaritimeWarfare.isPortBlockaded(r, provinceId: pid, landOwner: ctrl)) ? 1.35 : 1.0
                    let underRelief = relief?[member.id] == index
                    let unopposedBreakthrough: Double
                    if appActive && defendersEmpty && !underRelief {
                        let doc = MilitaryDoctrines.doctrine(r, nationId: n)
                        let milT = WorldDepth.techLevel(r, nation: n, branch: .military)
                        let docBoost: Double = (doc.id == .blitzkrieg || doc.id == .deepBattle) ? 1.35 : 1.12
                        let techBoost: Double = milT >= 6 ? 1.35 : (milT >= 4 ? 1.18 : 1.05)
                        unopposedBreakthrough = min(2.25, 1.35 * docBoost * techBoost)
                    } else {
                        unopposedBreakthrough = 1.0
                    }
                    let rawAssault = UnitKinds.enabled ? damage * Tuning.current.siege * Regimes.siegeOdds(r, n, ctrl) * blockadeCollapse * unopposedBreakthrough : damage
                    let assault: Double
                    if appActive && n != ctrl && soa.isAtWar(member.nation, controller) {
                        let pulse = SiegeGarrisonEngine.applySiegePulse(
                            r, province: p, provinceId: pid,
                            attackerArmy: a, attackerNation: n,
                            rawAssault: rawAssault, defendersPresent: !defendersEmpty || underRelief,
                            day: curDay, soa: soa, reliefContact: underRelief
                        )
                        assault = rawAssault * pulse.siegeDamageScale
                    } else {
                        assault = rawAssault
                    }
                    if n == ctrl { s.resistance = JS.num(min(s.maximum.asNumber, s.resistance.asNumber + damage)) }
                    else if soa.isAtWar(member.nation, controller) {
                        s.attacker = JS.str(n)
                        s.resistance = JS.num(max(0, s.resistance.asNumber - assault))
                        if appActive && assault > 0 {
                            if s.contrib.isNull { s.contrib = JS.object() }
                            s.contrib[n] = JS.num((s.contrib[n].optionalNumber ?? 0) + assault)
                        }
                    }
                    s.pulse = JS.num(tick)
                    if s.resistance.asNumber == 0 { conqueror = n; captor = member.id; break }
                }
            }
            if s.resistance.asNumber == 0, let rawNext = conqueror {
                if previous == nil { previous = provinces.map { $0.fieldString("controller") } }
                anyCaptured = true
                let old = ctrl
                let resolution: OccupationBeneficiary.Resolution
                if UnitKinds.enabled && !r.regimes.isNull && regimesOn {
                    resolution = OccupationBeneficiary.resolveForRun(
                        r, province: p, provinceId: pid, oldController: old,
                        captorNation: rawNext, captorArmyId: captor, siege: s,
                        provinces: provinces, provIndex: provinceIds, soa: soa
                    )
                } else {
                    resolution = OccupationBeneficiary.Resolution(beneficiary: rawNext, reason: .direct)
                }
                let next = resolution.beneficiary
                PeaceBridge.transferEconomy(r, pid, old, next); p.controller = JS.str(next)
                if appActiveHere && !immediate && old != next {
                    BattleNoticeJournal.record(r, .breakthrough, province: pid)
                }
                var detachInfo: (detachedTroops: Int, consolidationDays: Int) = (0, 0)
                if appActiveHere {
                    // The army that broke the wall can differ from both the
                    // strongest besieger and the ally receiving the province.
                    let victors = rawNext == attacker ? attackers : group.compactMap { $0.nationId == rawNext ? $0.army : nil }
                    detachInfo = SiegeGarrisonEngine.onProvinceCaptured(
                        r, province: p, provinceId: pid,
                        oldController: old, newController: next,
                        capturingArmies: victors, day: curDay, soa: soa
                    )
                }
                // 领土易主后使共享补给图失效，下一州按需重建，保证 100% 精确一致
                sharedSupplyCtx = nil
                if let captor, !r.nobility.isNull { Nobility.conquestMerit(r, captor) }
                Wars.reconcileCore(r)
                let name = w.nations.asArray.first { $0.fieldString("id") == next }?.name.optionalString ?? next
                if next != rawNext {
                    let rawName = w.nations.asArray.first { $0.fieldString("id") == rawNext }?.name.optionalString ?? rawNext
                    let note: String
                    switch resolution.reason {
                    case .legalRestoration: note = "\(rawName)协助收复\(p.name.asString)，依盟战归属直接归还法理主权方\(name)。"
                    case .overlordFromVassal: note = "附庸\(rawName)在核心区外攻克\(p.name.asString)，依宗藩协定移交宗主\(name)军管。"
                    case .assistedWarLeader: note = "援军\(rawName)攻克\(p.name.asString)，依联军战区规则移交受助主战国\(name)，避免零散飞地。"
                    case .adjacentAlly: note = "\(rawName)攻克孤悬城池\(p.name.asString)，为避免飞地移交接壤友邦\(name)接管。"
                    case .highestSiegeContribution: note = "联军合围攻克\(p.name.asString)，按累计围城战功由\(name)接管。"
                    case .direct: note = "实际军队攻击耗尽地区抵抗；只改变本地区实控，法理归属保留。"
                    }
                    log(r, "occupation", "\(name)接管\(p.name.asString)（\(rawName)协同攻克）", note)
                } else if appActiveHere {
                    let garNote = detachInfo.detachedTroops > 0
                        ? "已分出 \(detachInfo.detachedTroops) 守备军留驻城防，进入 \(detachInfo.consolidationDays) 天占领巩固期。"
                        : "实际军队攻击耗尽地区抵抗；只改变本地区实控，法理归属和其他领土保留。"
                    log(r, "occupation", "\(name)\(immediate ? "接管空城" : "攻下")\(p.name.asString)",
                        immediate ? "本城已无有效守备军与野战防务，按空城规则立即易帜；\(garNote)" : garNote)
                } else {
                    log(r, "occupation", "\(name)\(immediate ? "接管" : "攻下")\(p.name.asString)",
                        immediate ? "驻军已实际抵达，本地区没有敌军，按空城接管规则立即换旗；只改变本地区实控，不吞并全国。" : "实际军队攻击耗尽地区抵抗；只改变本地区实控，法理归属和其他领土保留。")
                }
                r.occupation.sieges = .array(r.occupation.sieges.asArray.filter { $0 !== s })
            } else if attacker == nil && s.resistance.asNumber == s.maximum.asNumber {
                r.occupation.sieges = .array(r.occupation.sieges.asArray.filter { $0 !== s })
            }
        }
        capturedOut?.pointee = anyCaptured
        if anyCaptured, let prev = previous {
            Naval.reconcileLandOwners(r); afterOccupation?(r)
            politicalOccupation(r, prev)
        } else if !UnitKinds.enabled {
            Naval.reconcileLandOwners(r); afterOccupation?(r)
        }
        return true
    }
    /// recordPoliticalOccupation47.
    static func politicalOccupation(_ r: JS, _ previous: [String]) {
        var changed = false
        var nationNames = [String: String](minimumCapacity: r.world.nations.length)
        for n in r.world.nations.asArray { nationNames[n.id.asString] = n.name.asString }
        for (i, p) in r.world.provinces.asArray.enumerated() where i < previous.count && previous[i] != p.controller.asString {
            changed = true
            let oldName = nationNames[previous[i]] ?? previous[i]
            let newName = nationNames[p.controller.asString] ?? p.controller.asString
            People.recordHistory(r, kind: "occupation", text: "\(p.name.asString)被\(newName)占领", reason: "实际控制从\(oldName)转移至\(newName)；城市、地形与法理归属分别保留。",
                                 nations: [previous[i], p.controller.asString], province: p.id.asString)
        }
        if changed { Government.reconcileContinuity(r) }
    }

    /// v36.2.0 Stage B2+：单调递增行军记录替换/兵籍变更纪元（不写入 `JS` JSON，零 Golden 影响），
    /// 捕获 `reorganize` 等不递增 `revision` 的原位替换，使 `Daily.frame` / `contactsSig` / `ForceBridge.forces` 无需逐军查 `armyRecs[aid]` 即可 O(1) 校验缓存。
    public private(set) static var travelRecordEpoch: UInt64 = 0
    @inline(__always)
    public static func noteTravelRecordMutation() {
        travelRecordEpoch &+= 1
    }

    // MARK: Volley (force-accounting47 applyAccountedVolley47)
    /// reorganizeDefeatedArmy47.
    static func reorganize(_ r: JS, _ a: JS) -> Bool {
        if r.originalArmy47.isNull || r.originalArmy47.kills.isNull { return false }
        let force = r.tactics.forces[a.id.asString]
        if force.isNull || force.kind.asString == "emergency" { return false }
        let provIdxMap = provinceIndexById(r)
        let provs = r.world.provinces.asArray
        guard let hIdx = provIdxMap[force.homeId.asString], provs.indices.contains(hIdx) else { return false }
        let home = provs[hIdx]
        guard home.controller.asString == a.nationId.asString else { return false }
        if r.world.armies.asArray.contains(where: { $0.id.asString != a.id.asString && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" && r.tactics.forces[$0.id.asString].homeId.optionalString == home.id.asString && $0.nationId.asString == a.nationId.asString }) { return false }
        guard let cell = Armies.homeCells[home.id.asString] else { return false }
        let full = Armies.strength(r, home.id.asString)
        a.provinceId = home.id.clone(); a.status = JS("idle"); a.route = .array(); a.progress = JS(0); a.troops = JS(max(1, Int((Double(full) * 0.1).rounded(.down)))); a.morale = JS(100); a.supplies = JS(100)
        force.fullStrength = JS(full)
        let t = JS.object()
        t.version = JS(1); t.armyId = a.id.clone(); t.origin = home.center.clone(); t.nodes = .array([JS(cell)]); t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false); t.status = JS("arrived")
        r.armyPositions.records[a.id.asString] = t
        RunWindow.noteTravelRecordMutation()
        r.battles.plans.delete(a.id.asString); r.tactics.rounds.delete(a.id.asString)
        let o = JS.object(); o.startedTick = r.clock.tick.clone(); o.fraction = JS(0); r.reorganization.active[a.id.asString] = o
        Daily.event(r, "battle", "\(a.name.asString)在故乡重组", "兵力打光后于\(home.name.asString)以一成兵力重新集结，按原作重组时长逐步补满。")
        return true
    }
    static func volley(_ r: JS, due: [String], at instant: Double? = nil) -> (hits: Int, losses: Int) {
        guard let bridge = Armies.bridge else { return (0, 0) }
        let forces = bridge.forces(r)
        var armies = [String: JS](minimumCapacity: r.world.armies.length)
        for a in r.world.armies.asArray { armies[a.id.asString] = a }
        let nationsArr = r.world.nations.asArray
        let nCount = nationsArr.count
        var nationIdx = [String: Int](minimumCapacity: nCount)
        for (i, n) in nationsArr.enumerated() where nationIdx[n.id.asString] == nil { nationIdx[n.id.asString] = i }
        var warMat = [Bool](repeating: false, count: nCount * nCount)
        for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
            if let a = nationIdx[rel.a.asString], let b = nationIdx[rel.b.asString], a != b {
                warMat[a * nCount + b] = true
                warMat[b * nCount + a] = true
            }
        }
        // v16.0.0：全轮齐射预提 provinces / nations / fleetsById 并按州缓存地形，彻底消除每次命中反复深拷贝全图数组与除零风险！
        let provsArr = r.world.provinces.asArray
        var terrainMemo = [Int: String]()
        var fleetsById = [String: JS]()
        if !r.navy.fleets.isNull {
            for fl in r.navy.fleets.asArray { fleetsById[fl.id.asString] = fl }
        }
        let regimesActive = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        @inline(__always) func hostile(_ a: Int, _ b: Int) -> Bool {
            a >= 0 && b >= 0 && a < nCount && b < nCount && warMat[a * nCount + b]
        }
        let contacts = bridge.contacts(r)
        let forceIndex = regimesActive ? Dictionary(uniqueKeysWithValues: forces.indices.map { (forces[$0].key, $0) }) : [:]
        // Only columns facing this opponent occupy its front. Include units
        // between volleys, but never count a repeated or reversed pair twice.
        var deployed = [Int: [Int: Double]]()
        if regimesActive {
            var counted = Set<UInt64>()
            for c in contacts {
                guard let i = forceIndex[c.a], let j = forceIndex[c.b] else { continue }
                let a = forces[i], b = forces[j]
                guard a.kind == .army, b.kind == .army, !a.withdrawing, !b.withdrawing,
                      hostile(a.nation, b.nation),
                      c.area.hasPrefix("land/") || (c.area.hasPrefix("gate/") &&
                        provinceIndex(bridge, a.travel) != nil && provinceIndex(bridge, b.travel) != nil)
                else { continue }
                let pair = (UInt64(min(i, j)) << 32) | UInt64(max(i, j))
                guard counted.insert(pair).inserted else { continue }
                deployed[j, default: [:]][a.nation, default: 0] += armies[a.id]?.fieldNumber("troops") ?? 0
                deployed[i, default: [:]][b.nation, default: 0] += armies[b.id]?.fieldNumber("troops") ?? 0
            }
        }
        let upperProvsJS = regimesActive && !r.upperCombat.isNull ? r.upperCombat.provinces : JS.null
        let encDaysJS = regimesActive ? r.regimes.encircledDays : JS.null
        var volleySupplyCtx: ArmyTactics.SupplyContext? = nil
        var volleyRelief: [String: Int]?
        // Volley reads one army, then resolves each of its actual opponents.
        // Keep provisional factors out of the world until a hit is confirmed.
        let volleyTick = instant ?? r.clock.tick.asNumber
        var localFactors: (id: String, province: Int, input: BattleFactors.Local)?
        var observed = [BattleFactors.ID: BattleFactors]()
        let hits = Volley.hits(forces: forces, contacts: contacts, due: due, enemy: hostile,
                                      onLand: { provinceIndex(bridge, $0.travel) != nil }, elite: { $0.kind == .army && r.units[$0.id].optionalString == "Elite" },
                                      army: { force in
                                          localFactors = nil
                                          guard let armyObj = armies[force.id] else {
                                              return Volley.ArmyInput(efficiency: 0, damageToArmy: 0, multiplier: 1)
                                          }
                                          if volleyRelief == nil, regimesActive, r.occupation.sieges.length > 0 {
                                              let space = Armies.space(r)
                                              let supply = ArmyTactics.SupplyContext(r, space: space)
                                              volleySupplyCtx = supply
                                              volleyRelief = SiegeGarrisonEngine.reliefColumns(r, soa: supply.soa, space: space)
                                          }
                                          let province = provinceIndex(bridge, force.travel)
                                          let c = CombatReader.inputs(r, armyObj, province,
                                                                      supplyCtx: &volleySupplyCtx, relief: volleyRelief) { input in
                                              if let province { localFactors = (force.id, province, input) }
                                          }
                                          return Volley.ArmyInput(efficiency: Efficiency.compute(c.input), damageToArmy: c.damageToArmy, multiplier: Double(c.multiplier))
                                      },
                                      navy: { force in Naval.combatInput(r, nationsArr.indices.contains(force.nation) ? nationsArr[force.nation].id.asString : "") },
                                      // App rules: arms counter one another, and each state's attack and defence bonuses (自定义).
                                      counter: UnitKinds.enabled ? { a, b in
                                          let battleTerrain: String? = {
                                              guard let pidx = provinceIndex(bridge, b.travel) ?? provinceIndex(bridge, a.travel),
                                                    provsArr.indices.contains(pidx) else { return nil }
                                              if let hit = terrainMemo[pidx] { return hit }
                                              let land = r.terrainContext.provinces[provsArr[pidx].id.asString]
                                              let resolved: String
                                              if land.mountain.isTruthy { resolved = "mountain" }
                                              else {
                                                  let ratios = land.isNull || land.biomes.isNull ? [] : land.biomes.asArray.map(\.asNumber)
                                                  let main = ratios.indices.max { ratios[$0] < ratios[$1] } ?? 4
                                                  if [5, 6, 7, 8, 9].contains(main) { resolved = "forest" }
                                                  else if [1, 2].contains(main) { resolved = "desert" }
                                                  else { resolved = "plain" }
                                              }
                                              terrainMemo[pidx] = resolved
                                              return resolved
                                          }()
                                          let bonus = nationsArr.indices.contains(a.nation) && nationsArr.indices.contains(b.nation) ? Regimes.combatBonus(r, attacker: nationsArr[a.nation].id.asString, victim: nationsArr[b.nation].id.asString, terrain: battleTerrain) : 1
                                          let atkUnitKey = r.units[a.id].optionalString ?? ""
                                          let defUnitKey = r.units[b.id].optionalString ?? ""
                                          let power: Double = nationsArr.indices.contains(a.nation) ? Regimes.unitPower(r, nationsArr[a.nation].id.asString, atkUnitKey) * Regimes.armyPower(r, a.id) : 1
                                          let terrainFit = HistoricalDepthV176.terrainUnitAdaptation(unitKey: atkUnitKey, terrain: battleTerrain)
                                          let landmarkDef: Double = {
                                              guard let pidx = provinceIndex(bridge, b.travel), provsArr.indices.contains(pidx),
                                                    nationsArr.indices.contains(b.nation),
                                                    provsArr[pidx].controller.optionalString == nationsArr[b.nation].id.asString,
                                                    let lm = HistoricalDepthV176.landmark(in: r, province: provsArr[pidx]) else { return 1.0 }
                                              return 1.0 / (1.0 + lm.defenseBonusPct * 0.008)
                                          }()
                                          // v38.5.8 战场宽度（窄正面预备队轮换）+ 炮兵破城修正 + 四阶段合围断供战力衰退
                                          var tacticalScale = 1.0
                                          if regimesActive {
                                              let targetPidx = provinceIndex(bridge, b.travel)
                                              let defLevel: Double
                                              let hasRiver: Bool
                                              if let pidx = targetPidx, provsArr.indices.contains(pidx) {
                                                  let pid = provsArr[pidx].id.asString
                                                  defLevel = upperProvsJS.isNull ? 1.0 : (upperProvsJS[pid].storedDefense.optionalNumber ?? 1.0)
                                                  hasRiver = provsArr[pidx].hasRiver.isTruthy || (provsArr[pidx].riverBonus.optionalNumber ?? 0) > 0
                                              } else {
                                                  defLevel = 1.0
                                                  hasRiver = false
                                              }
                                              let width = CombatWidth.maxDeployedTroops(terrain: battleTerrain ?? "plain", defenseLevel: defLevel, riverCrossing: hasRiver)
                                              var frontage = 1.0
                                              if let target = forceIndex[b.key], let sideTotal = deployed[target]?[a.nation] {
                                                  frontage = CombatWidth.stackingEfficiency(totalSideTroops: sideTotal, maxWidth: width)
                                                  tacticalScale *= frontage
                                              }
                                              if let local = localFactors, local.id == a.id, !a.withdrawing, !b.withdrawing,
                                                 let p = targetPidx, local.province == p, provsArr.indices.contains(p),
                                                 let holder = nationIdx[provsArr[p].controller.asString] {
                                                  let item = BattleFactors(attackerID: a.id, opponentID: b.id, attackerNation: a.nation,
                                                                           opponentNation: b.nation, province: p, holder: holder,
                                                                           tick: volleyTick, terrain: battleTerrain ?? "", terrainFit: terrainFit,
                                                                           frontage: frontage, local: local.input)
                                                  if item.hasEffect { observed[item.id] = item }
                                              }
                                              tacticalScale *= CombatWidth.siegeBreakerBonus(unitKey: atkUnitKey, defenseLevel: defLevel)
                                              if !encDaysJS.isNull {
                                                  let atkEncDays = encDaysJS[a.id].safeOptionalInt ?? 0
                                                  if atkEncDays > 0 {
                                                      tacticalScale *= CombatWidth.encirclementCombatPenalty(days: atkEncDays)
                                                  }
                                                  let defEncDays = encDaysJS[b.id].safeOptionalInt ?? 0
                                                  if defEncDays >= 4 {
                                                      // 敌方陷入深度合围（≥4日）防御组织瓦解，我方打击效率显著提高
                                                      tacticalScale *= (defEncDays >= 8 ? 1.32 : 1.16)
                                                  }
                                              }
                                              // v38.6.1 自定义 6 槽兵种模板实战加成（战力/地形适应/破城）
                                              if atkUnitKey.hasPrefix("custom:"), let tmpl = CustomUnitTemplates.template(r, unitKey: atkUnitKey) {
                                                  tacticalScale *= tmpl.power * tmpl.terrainMultiplier(for: battleTerrain) * tmpl.siegeMultiplier(defenseLevel: defLevel)
                                              }
                                          }
                                          let counterMult = (atkUnitKey.hasPrefix("custom:") || defUnitKey.hasPrefix("custom:"))
                                              ? UnitKinds.counter(r, attacker: atkUnitKey, victim: defUnitKey)
                                              : UnitKinds.counter(atkUnitKey, defUnitKey)
                                          return counterMult * bonus * ArmyLedger.veterancy(r, attacker: a.id, victim: b.id) * power * terrainFit * landmarkDef * tacticalScale
                                      } : nil)
        let armyKeys = Dictionary(uniqueKeysWithValues: forces.filter { $0.kind == .army }.map { ($0.key, $0.id) })
        if regimesActive {
            bridge.battleFactors.accept(r, at: volleyTick, hits: hits, armyIDs: armyKeys, observed: observed)
        }
        // creditArmyKills47.
        if !regimesActive && !r.originalArmy47.isNull && !r.originalArmy47.kills.isNull {
            let kills = r.originalArmy47.kills
            for h in hits { guard let id = armyKeys[h.attacker], armyKeys[h.victim] != nil else { continue }; kills[id] = JS((kills[id].optionalNumber ?? 0) + h.damage * 10) }
        }
        var incoming = [String: Double]()
        var contributors = [String: [String: Double]]()
        for h in hits {
            incoming[h.victim, default: 0] += h.damage
            if regimesActive, armyKeys[h.victim] != nil, h.damage > 0 {
                contributors[h.victim, default: [:]][h.attacker, default: 0] += h.damage
            } else if !regimesActive && ArmyLedger.on, let a = armyKeys[h.attacker], let v = armyKeys[h.victim] {
                ArmyLedger.hit(r, attacker: a, victim: v, troops: h.damage * 10)
            }
        }
        let state = r.forceDamage, carryBefore = Dictionary(uniqueKeysWithValues: state.carry.objectEntries.map { ($0.0, $0.1.asNumber) })
        var casualties = [(key: String, strength: Int, crew: Int, ships: Int, fleet: Bool)]()
        var anyForceRemovedOrMoved = false
        let navyCountToHull = r.combatPersonnel.hullPerNativeCount.optionalNumber ?? 1
        for force in forces {
            let k = force.key
            guard let raw = incoming[k] else { continue }
            let total = raw * (force.kind == .army ? 10 : navyCountToHull) + (state.carry[k].optionalNumber ?? 0), whole = total.rounded(.down)
            state.carry[k] = JS(total - whole)
            if force.kind == .fleet {
                guard let fl = fleetsById[force.id] else { continue }
                let id = force.id, before = r.maritime.hulls[id].asNumber, oldCrew = fl.crew.asInt
                let strength = min(before, whole), hull = before - strength; r.maritime.hulls[id] = JS(hull)
                let ships = max(1.0, fl.ships.asNumber)
                fl.crew = JS(min(oldCrew, Int((hull / (ships * 100) * ships * 40).rounded(.up))))
                var lostShips = 0
                if hull == 0 {
                    if before > 0 && fl.fieldString("status") != "lost" {
                        Daily.recordArmyRemoval(r, army: fl, reason: "sunk", fleet: true)
                    }
                    fl.status = JS("lost"); fl.patrol = JS(false); r.maritime.retreating.delete(id); lostShips = fl.ships.asInt
                    let t = r.fleetPositions.records[id].clone(); t.status = JS("halted"); r.fleetPositions.records[id] = t
                    RunWindow.noteTravelRecordMutation()
                    anyForceRemovedOrMoved = true
                }
                state.losses[k] = JS((state.losses[k].optionalNumber ?? 0) + strength)
                casualties.append((k, Int(strength), oldCrew - fl.crew.asInt, lostShips, true))
                continue
            }
            guard let a = armies[force.id] else { continue }
            let before = a.troops.asInt
            var strength = min(before, Int(whole))
            a.troops = JS(before - strength)
            if strength > 0 { a.morale = JS(max(0, a.morale.asNumber - max(0.2, Double(strength) / Double(max(1, before)) * 46))) }
            // v5.2.1 决战溃败与骑兵乘胜追击（仅 App 模式生效，零影响网页逐字节黄金测试）：
            // 当败军士气溃散（<16）或单轮折损逾 28% 时，胜军发起乘胜追击（骑兵/合围再加码），缴获辎重并提振三军士气。
            if UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, strength > 0, a.troops.asInt > 0 {
                let moraleNow = a.morale.asNumber
                let lossFrac = Double(strength) / Double(max(1, before))
                let victimProv = provinceIndex(bridge, force.travel)
                if volleySupplyCtx == nil { volleySupplyCtx = ArmyTactics.SupplyContext(r) }
                let isEnc = ArmyTactics.isEncircled(r, army: a, provinceIndex: victimProv, ctx: &volleySupplyCtx!)
                if moraleNow < 16.0 || (lossFrac >= 0.28 && moraleNow < 42.0) {
                    let hitterIds = (contributors[k] ?? [:]).keys.sorted().compactMap { armyKeys[$0] }
                    var cavPursuit = false
                    for hid in hitterIds {
                        let role = UnitKinds.byKey[r.units[hid].optionalString ?? "Infantry"]?.role
                        if role == .cavalry || role == .heavy || role == .horseArcher { cavPursuit = true; break }
                    }
                    let pursuitRate = min(0.32, 0.14 + (cavPursuit ? 0.06 : 0.0) + (isEnc ? 0.08 : 0.0))
                    let rem = a.troops.asInt
                    let extra = min(rem, max(0, Int((Double(rem) * pursuitRate).rounded())))
                    if extra > 0 {
                        a.troops = JS(rem - extra)
                        strength += extra
                        for hid in hitterIds {
                            if let victor = armies[hid], victor.troops.asInt > 0 {
                                victor.morale = JS(min(100, (victor.morale.optionalNumber ?? 70) + 10))
                                victor.supplies = JS(min(100, (victor.supplies.optionalNumber ?? 60) + 12))
                            }
                        }
                        if before >= 2200 && (a.troops.asInt == 0 || extra >= 600),
                           let leadId = hitterIds.first, let victor = armies[leadId] {
                            let dayNow = r.world.day.asInt
                            let lastDay = r.regimes.lastPursuitDay.safeOptionalInt ?? -999
                            if dayNow - lastDay >= 45 {
                                r.regimes.lastPursuitDay = JS(dayNow)
                                let tag = isEnc ? "合围全歼" : (cavPursuit ? "铁骑追亡" : "乘胜追击")
                                Daily.event(r, "battle", "\(victor.name.asString)\(tag)，大破\(a.name.asString)（追斩 \(extra) 人）",
                                            isEnc ? "敌军深陷合围退路断绝，全线溃散缴获粮草。" : "敌军士气崩塌引发溃退，胜军乘势掩杀并缴获辎重。")
                            }
                        }
                    }
                }
            }
            if a.troops.asInt == 0 {
                anyForceRemovedOrMoved = true
                if !reorganize(r, a) {
                    let encPocket = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
                        && ((!r.regimes.encircledDays.isNull && (r.regimes.encircledDays[force.id].safeOptionalInt ?? 0) > 0)
                            || (volleySupplyCtx != nil && ArmyTactics.isEncircled(r, army: a, provinceIndex: provinceIndex(bridge, force.travel), ctx: &volleySupplyCtx!)))
                    Daily.recordArmyRemoval(r, army: a, reason: encPocket ? "encircled" : "combat")
                    if encPocket && before >= 1000 {
                        Daily.event(r, "battle", "【合围全歼】\(a.fieldString("name"))陷入包围圈全军覆没", "部队退路与补给线均遭截断，在决战围歼中全军覆没。")
                    }
                    a.status = JS("destroyed"); a.morale = JS(0); a.route = .array(); a.progress = JS(0)
                    let t = r.armyPositions.records[force.id].clone(); t.status = JS("halted"); r.armyPositions.records[force.id] = t
                    RunWindow.noteTravelRecordMutation()
                    r.battles.plans.delete(force.id)
                }
            }
            state.losses[k] = JS((state.losses[k].optionalNumber ?? 0) + Double(strength))
            casualties.append((k, strength, 0, 0, false))
        }
        // reconcileForceContactsOwned47 among the living, then fighting without contact → idle.
        // v15.0.0/v36.1.0：若本轮齐射无人全灭或回乡重组，则所有活军位置与接战对均未改变，直接跳过 O(A²) 重建；若有部队全灭或回乡重组则立即失效部队与帧缓存。
        if anyForceRemovedOrMoved || !UnitKinds.enabled {
            if anyForceRemovedOrMoved {
                bridge.invalidateForcesCache()
                Daily.clearFrameCaches()
            }
            let clean = ContactMotion(graph: bridge.graph).contacts(bridge.forces(r), bridge.contacts(r), bridge.rules(r))
            r.forceContacts.pairs = .array(clean.contacts.map(ForceBridge.json))
            for a in r.world.armies.asArray where a.status.asString == "fighting" && !clean.held.contains(key("army", a.id.asString)) { a.status = JS("idle") }
        }
        // Ledgers: raw war damage, losses by enemy, then family battle merit.
        Wars.reconcileLosses(r)
        let nationOf = Dictionary(uniqueKeysWithValues: forces.map { ($0.key, r.world.nations[$0.nation].id.asString) })
        var attackers = [String: [String]]()
        for h in hits {
            guard let a = nationOf[h.attacker], let b = nationOf[h.victim] else { continue }
            if armyKeys[h.attacker] != nil && armyKeys[h.victim] != nil { Wars.recordDamage(r, killer: a, victim: b, amount: h.damage) }
            if h.damage > 0 && !(attackers[h.victim] ?? []).contains(a) { attackers[h.victim, default: []].append(a) }
        }
        // Report both directions at the same crossing. A force can also be
        // fighting a third party on its own bank during this very volley.
        var border = [String: [String: String]]()
        if regimesActive {
            for pair in contacts where pair.area.hasPrefix("gate/") {
                border[pair.a, default: [:]][pair.b] = pair.area
                border[pair.b, default: [:]][pair.a] = pair.area
            }
        }
        var reportedContact = Set<String>()
        for c in casualties {
            guard let nat = nationOf[c.key] else { continue }
            if regimesActive, !c.fleet, let victim = armyKeys[c.key], let sources = contributors[c.key] {
                let shares = ArmyLedger.shares(c.strength, by: sources)
                let province = forceIndex[c.key].flatMap { provinceIndex(bridge, forces[$0].travel) }.flatMap {
                    provsArr.indices.contains($0) ? provsArr[$0].id.optionalString : nil
                }
                if let province, c.strength > 0, shares.contains(where: { armyKeys[$0.key] != nil }),
                   reportedContact.insert(province).inserted {
                    BattleNoticeJournal.record(r, .contact, province: province)
                }
                for share in shares {
                    let enemies = nationOf[share.key].map { [$0] } ?? []
                    Wars.recordLoss(r, nat, "combat", share.count, enemies: enemies)
                    guard let attacker = armyKeys[share.key] else { continue }
                    ArmyLedger.hit(r, attacker: attacker, victim: victim, troops: Double(share.count))
                    if !r.originalArmy47.kills.isNull {
                        let kills = r.originalArmy47.kills
                        kills[attacker] = JS((kills[attacker].optionalNumber ?? 0) + Double(share.count))
                    }
                    if let front = border[c.key]?[share.key] ?? province {
                        ArmyLedger.recordDuelLoss(r, province: front, attacker: attacker, victim: victim, count: share.count)
                    }
                }
                if !shares.isEmpty { continue }
            }
            let enemies = (carryBefore[c.key] ?? 0) > 0 ? [] : attackers[c.key] ?? []
            Wars.recordLoss(r, nat, c.fleet ? "hull" : "combat", c.strength, enemies: enemies)
            Wars.recordLoss(r, nat, "crew", c.crew, enemies: enemies); Wars.recordLoss(r, nat, "ships", c.ships, enemies: enemies)
        }
        if !r.nobility.isNull {
            for h in hits { if let id = armyKeys[h.attacker], armyKeys[h.victim] != nil { Nobility.battleMerit(r, id, h.damage) } }
        }
        return (hits.count, casualties.filter { !$0.fleet }.reduce(0) { $0 + $1.strength })
    }
    static func atWarIndex(_ r: JS, _ a: Int, _ b: Int) -> Bool { atWar(r, r.world.nations[a].id.asString, r.world.nations[b].id.asString) }

    // MARK: Motion (force-runtime47 advanceOwnedActualForces47)
    /// Province id → index; the province list never reorders, so it is built once per list (WeakBox 防 ARC 地址复用).
    private static var provinceIndexCache: (list: WeakBox<JS>, count: Int, last: String, index: [String: Int])?
    static func provinceIndexById(_ r: JS) -> [String: Int] {
        let list = r.world.provinces, items = list.asArray
        if let c = provinceIndexCache, c.list.ref === list, c.count == items.count, c.last == items.last?.id.asString ?? "", c.index[items.first?.id.asString ?? ""] == 0 { return c.index }
        let index = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($0.element.id.asString, $0.offset) })
        provinceIndexCache = (WeakBox(list), items.count, items.last?.id.asString ?? "", index)
        return index
    }
    @inline(never)
    static func motion(_ r: JS, seconds: Double, soa existingSoA: WorldSoA? = nil) -> ContactMotion.Result {
        guard let bridge = Armies.bridge else { return ContactMotion.Result(contacts: [], held: [], elapsed: 0, unused: seconds, positions: nil) }
        let g = bridge.graph
        let anchors = r.originalArmy47.isNull ? false : r.originalArmy47.paths.optionalNumber == 1
        let seconds0 = r.forceClock.secondsPerTick.asNumber
        let homeward = r.regimes.enabled.isTruthy
        // v16.5.0 / v20.0.0 / v25.0.0 / v26.0.0：先取 forces 筛出真正移动/受阻的活跃军团，仅对其构建 m.entry（跳过 70–85% 静止驻军的 effectiveAppUnitSpeed！）
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        var snapshot: WorldSoA.ForceSummary? = Daily.frameCache?.weakRun.ref === r ? .init() : nil
        var moving = Profile.measure("m.forces") { bridge.forces(r, soa: soa, snapshot: &snapshot) }
        var activeArmyIds = Set<String>()
        // v30.0.0：ContactMotion.advance 严格保持 moving 数组下标序，用紧凑索引列表取代字典与每军 "|a" 字符串拼接，m.write 仅扫活跃行军单位！
        var activeMovers = [(idx: Int, prev: ArmyTravel)]()
        for idx in moving.indices {
            let m = moving[idx]
            if m.travel.status != .arrived && m.travel.status != .halted {
                if m.kind == .army { activeArmyIds.insert(m.id) }
                activeMovers.append((idx, m.travel))
            }
        }
        let tEntry = Profile.mark()
        var entry = [String: (nationIdx: Int, anchorIdx: Int, retreating: Bool, sea: Bool, base: Double, unit: Double, army: JS)]()
        if !activeArmyIds.isEmpty {
            let speedCtx = ForceMotion.NationSpeedContext.cached(r, soa: soa)
            let unitsObj = r.units
            let forceSpeedArmies = r.forceSpeed.armies
            let reorgActive = r.reorganization.active
            let hasReorg = !reorgActive.isNull && reorgActive.objectCount > 0
            let needCount = activeArmyIds.count
            var foundCount = 0
            entry.reserveCapacity(needCount)
            for a in r.world.armies.asArray {
                let id = a.fieldString("id")
                guard activeArmyIds.contains(id) else { continue }
                guard a.fieldNumber("troops") > 0 else { continue }
                let statusStr = a.fieldString("status")
                if statusStr == "destroyed" { continue }
                let nStr = a.fieldString("nationId")
                let nIdx = soa.nationIndex[nStr] ?? -1
                let provId = a.fieldString("provinceId")
                let pIdx = soa.provIndex[provId] ?? -1
                let anchorIdx: Int = {
                    guard anchors, pIdx >= 0 && pIdx < soa.provinceCount else { return -1 }
                    return Int(soa.provController[pIdx])
                }()
                let unitKey = unitsObj[id].optionalString ?? ""
                let rawBase = forceSpeedArmies[id].base.optionalNumber ?? 0
                let safeBase = rawBase.isFinite ? rawBase : 0
                let unitMul = ForceMotion.effectiveAppUnitSpeed(
                    r,
                    armyId: id,
                    nationId: nStr,
                    unitKey: unitKey,
                    provinceId: provId,
                    provinceIndex: pIdx,
                    soa: soa,
                    speedCtx: speedCtx
                )
                entry[id] = (nIdx, anchorIdx, statusStr == "retreating",
                             !hasReorg || reorgActive[id].isNull, safeBase,
                             unitMul, a)
                foundCount += 1
                if foundCount >= needCount { break }
            }
        }
        Profile.since("m.entry", tEntry)
        let rules = bridge.rules(r, soa: soa, canEnter: { force, cell in
            guard g.provinces.indices.contains(cell) else { return false }
            let q = Int(g.provinces[cell])
            if force.kind == .fleet { return q < 0 }
            guard let a = entry[force.id] else { return false }
            if q < 0 {
                guard a.sea else { return false }
                let t = force.travel
                guard homeward, UnitKinds.enabled, t.nodes.indices.contains(t.leg),
                      !g.isSea(t.nodes[t.leg]), !CarrierTransit.inService(r, force.id) else { return true }
                // Recheck the actual departure even after loading a saved route.
                // Sailing and landing do not require a new embarkation permit.
                return ArmyOrders.canBoard(r, nation: a.army.fieldString("nationId"),
                                           from: t.nodes[t.leg], to: cell, bridge: bridge)
            }
            guard q < soa.provinceCount else { return false }
            let cIdx = Int(soa.provController[q])
            let acc = soa.hasAccess(a.nationIdx, cIdx)
            let isW = soa.isAtWar(a.nationIdx, cIdx)
            return acc || (a.anchorIdx >= 0 && cIdx == a.anchorIdx) || (!a.retreating && isW) || (a.retreating && homeward && !isW)
        }, speed: { force, cell in
            if force.kind == .fleet { return f(2.2) * ForceMotion.mapUnitsPerNativeUnit * seconds0 }
            guard let a = entry[force.id] else { return 0 }
            return ForceMotion.armySpeed(base: a.base, unitSpeed: a.unit, cell: cell, graph: g, secondsPerTick: seconds0)
        })
        let previous = Profile.measure("m.contacts") { bridge.contacts(r) }
        let out = Profile.measure("m.advance") { ContactMotion(graph: g).advance(&moving, previous: previous, seconds: seconds, rules: rules, stopAtEvent: true, known: Daily.knownFrame(r, moving.count, soa: soa, snapshot: snapshot)) }
        if !activeMovers.isEmpty {
            var wroteAnyTravel = false
            Profile.measure("m.write") {
                for item in activeMovers {
                    var m = moving[item.idx]
                    if m.kind == .army, m.travel.status == .blocked, !out.held.contains(m.key),
                       let army = entry[m.id]?.army,
                       let path = ArmyOrders.rerouteDeparture(r, army: army, travel: m.travel, bridge: bridge, soa: soa) {
                        m.travel = path
                        moving[item.idx].travel = path
                    }
                    if item.prev == m.travel { continue }
                    let book = m.kind == .army ? r.armyPositions : r.fleetPositions
                    let t = book.records[m.id].shallowClone()
                    // 行军只会改动段号、段内位置、是否过门与状态：起点、路径与终点不变时只写这四项（整条路径每次重建是多余的分配）。
                    if item.prev.origin == m.travel.origin && item.prev.nodes == m.travel.nodes && item.prev.destination == m.travel.destination {
                        bridge.writeProgress(m.travel, to: t)
                    } else {
                        bridge.write(m.travel, to: t)
                    }
                    book.records[m.id] = t
                    // The motion solver can resume a previously blocked route before
                    // this army's next council turn. A new command was not issued.
                    if m.kind == .army, item.prev.status == .blocked, m.travel.status == .moving,
                       entry[m.id]?.retreating == true, r.regimes.enabled.isTruthy {
                        let row = r.armyAutonomy.armies[m.id]
                        if row.fieldString("decision") == "no-route" {
                            ArmyOrders.cancelHomeWait(r, m.id)
                            row.decision = JS("returning")
                            row.reason = JS("当前路段已可通行，继续回撤。")
                            // Do not wait out the previous refusal timer when the
                            // old destination became inaccessible during the standstill.
                            if let start = entry[m.id], let last = m.travel.nodes.last,
                               g.provinces.indices.contains(last) {
                                let end = Int(g.provinces[last])
                                if end >= 0 && end < soa.provinceCount &&
                                    !soa.hasAccess(start.nationIdx, Int(soa.provController[end])) {
                                    row.nextTick = r.clock.tick.clone()
                                    row.delete("withdrawReview")
                                    row.reviewResumedExit = JS(true)
                                }
                            }
                        }
                    }
                    wroteAnyTravel = true
                    // 新记录的解析结果与所在格已知：先存入缓存，下一次读取不必重新解析、定位。
                    bridge.remember(t, m.travel)
                    if m.kind == .army {
                        let cell = g.location(m.travel).cell
                        Armies.spaceCache[m.id] = (t, cell)
                        // A landing can enter combat before the last leg ends. Only a real
                        // sea-to-land crossing changes the army's shore, never its origin.
                        if homeward, UnitKinds.enabled, !g.isSea(cell),
                           item.prev.crossed != m.travel.crossed || item.prev.leg != m.travel.leg,
                           g.isSea(g.location(item.prev).cell), let army = entry[m.id]?.army {
                            let province = Int(g.provinces[cell])
                            if province < r.world.provinces.length {
                                army.provinceId = r.world.provinces[province].id.clone()
                            }
                        }
                    }
                }
            }
            if wroteAnyTravel {
                noteTravelRecordMutation()
                CarrierTransit.project(r,bridge)
            }
        }
        if !out.contacts.isEmpty || r.forceContacts.pairs.length != 0 {
            r.forceContacts.pairs = .array(out.contacts.map(ForceBridge.json))
        }
        let armiesArr = r.world.armies.asArray
        let hasHeld = !out.held.isEmpty
        var hasRetreating = false
        for a in armiesArr where a.fieldNumber("troops") > 0 {
            if a.fieldString("status") == "retreating" { hasRetreating = true; break }
        }
        let needCampaigns = ArmyLedger.on && !r.regimes.isNull && (hasHeld || (!r.regimes.campaigns.isNull && r.regimes.campaigns.active.objectCount > 0))
        let space: [Armies.Located]? = (hasRetreating || needCampaigns) ? Profile.measure("m.space") { Armies.space(r) } : nil
        let tPost = Profile.mark()
        var safe = Set<String>()
        // The states standing (not retreating) in each province, read once for the retreaters' check (skip when no retreating army exists).
        if hasRetreating, let space {
            let hasStoppedRetreater = space.contains {
                $0.army.fieldString("status") == "retreating" && ($0.travel.fieldString("status") == "arrived" || $0.travel.fieldString("status") == "halted")
            }
            if hasStoppedRetreater {
                let appRules = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
                var standing = [String: [Armies.Located]]()
                for v in space where v.army.fieldString("status") != "retreating" {
                    if let pid = v.province?.fieldString("id") { standing[pid, default: []].append(v) }
                }
                for v in space where v.army.fieldString("status") == "retreating" && (v.travel.fieldString("status") == "arrived" || v.travel.fieldString("status") == "halted") {
                    if let p = v.province {
                        let mineStr = v.army.fieldString("nationId")
                        guard let mine = soa.nationIndex[mineStr], let ctrl = soa.nationIndex[p.fieldString("controller")], soa.hasAccess(mine, ctrl) else { continue }
                        let local = standing[p.fieldString("id")] ?? []
                        if appRules {
                            guard ArmyOrders.safeAtRest(r, v, mine, local, bridge, soa, rules) else { continue }
                        } else if local.contains(where: {
                            guard let other = soa.nationIndex[$0.army.fieldString("nationId")] else { return false }
                            return soa.isAtWar(mine, other)
                        }) { continue }
                        safe.insert(v.army.fieldString("id"))
                    } else if appRules {
                        // v39.1.9：海上撤退单位一旦脱离敌方接触并停航，立即解除永久撤退僵直，允许就近返港或海上合编
                        let aid = v.army.fieldString("id")
                        if !out.held.contains(Daily.key("army", aid)) {
                            safe.insert(aid)
                        }
                    }
                }
            }
        }
        let hasSafe = !safe.isEmpty
        var heldArmyIds = Set<String>()
        if hasHeld {
            heldArmyIds.reserveCapacity(out.held.count)
            for hk in out.held {
                if hk.hasPrefix("[\"army\",\"") && hk.hasSuffix("\"]") {
                    let sIdx = hk.index(hk.startIndex, offsetBy: 9)
                    let eIdx = hk.index(hk.endIndex, offsetBy: -2)
                    if sIdx <= eIdx { heldArmyIds.insert(String(hk[sIdx..<eIdx])) }
                }
            }
        }
        let hasHeldArmies = !heldArmyIds.isEmpty
        var postMotion = WorldSoA.ForceSummary()
        for a in armiesArr where a.fieldNumber("troops") > 0 {
            let was = a.fieldString("status")
            if was == "destroyed" { continue }
            let id = a.fieldString("id")
            let next: String
            if hasSafe && safe.contains(id) {
                next = "idle"
            } else if was == "retreating" {
                next = "retreating"
            } else if hasHeldArmies && heldArmyIds.contains(id) {
                next = "fighting"
            } else {
                next = "idle"
            }
            if out.positions != nil {
                postMotion.include(a)
                postMotion.alive += 1
                if next == "retreating" { postMotion.back += 1 }
            }
            if next != was {
                a.status = JS.str(next)
            }
            if ArmyLedger.on && was != "fighting" && next == "fighting" { ArmyLedger.battle(r, id) }
        }
        if needCampaigns, let space { ArmyLedger.campaigns(r, space, contacts: out.contacts) }
        Vassals.bump(r.armyPositions); Vassals.bump(r.fleetPositions)
        Profile.since("m.post", tPost)
        if let positions = out.positions {
            postMotion.includeFleets(r)
            Profile.measure("m.seed") { Daily.seedFrame(r, moving.count, (out.contacts, out.held, positions), soa: soa, snapshot: postMotion) }
        }
        return out
    }

    // MARK: The window
    /// v16.5.0/v25.0.0：零堆分配值类型占领跳过印记（带 WeakBox 世界引用，防止跨世界误命中！）
    struct OccupyStamp: Equatable {
        let aRev: Double
        let travelEpoch: UInt64
        let sieges: Int
        let armies: Int
        let nations: Int
        let wars: Int
    }
    static var occupyStamp: (run: WeakBox<JS>, stamp: OccupyStamp)? = nil
    @discardableResult
    public static func advance(_ r: JS, ticks: Int) -> (volleys: [Salvo], dailyPending: Bool) {
        let F = Daily.frameTicks(r), start = r.clock.tick.asInt, end = start + ticks, untilDay = (r.world.day.asInt + 1) * 120
        var now = Double(F.map { start / $0 * $0 } ?? start), volleys = [Salvo](), events = 0, stalled = 0
        if ticks < 1 || end > untilDay { return ([], false) }
        if F == nil || start % (F ?? 1) == 0 { CarrierTransit.review(r) }
        var tick = start + 1
        while tick <= end {
            // v20.0.0：当 frameLoop.ticks > 1 时，非帧界且非日界且非终点的中间 tick 仅重复覆盖 gameTime/lastTick，
            // 直接跳至下一帧界/日界/终点可消除 119/120 的空转 JS 分配，与逐刻循环保持 100% 逐位等价！
            if let fTicks = F, fTicks > 1 {
                let isBound = (tick % fTicks == 0)
                let isDay = (tick % 120 == 0)
                if !isBound && !isDay && tick < end {
                    let nextBound = ((tick / fTicks) + 1) * fTicks
                    let nextDay = ((tick / 120) + 1) * 120
                    let target = min(end, min(nextBound, nextDay))
                    if target > tick {
                        // 同步进入边界帧前的 `clock.tick` / `forceClock.now` / `life.lastTick` 为 `target - 1`，
                        // 保证边界帧内的占领/整编/编年史时间戳与逐刻推进 100% 逐位一致！
                        let prev = target - 1
                        let prevD = Double(prev)
                        r.clock.tick = JS.num(prevD)
                        r.forceClock.now = JS.num(prevD)
                        if afterTick != nil && !r.life.isNull {
                            r.life.gameTime = JS.num(Native.fr(prevD / 120 * r.life.secondsPerDay.asNumber))
                            r.life.lastTick = JS.int(prev)
                        }
                        tick = target
                    }
                }
            }
            let boundary: Bool
            if let fTicks = F, fTicks > 0 { boundary = tick % fTicks == 0 } else { boundary = true }
            if boundary {
                // v25.0.0：单边界循环内共享单份 WorldSoA 贯穿 occupy / frame / motion（仅在领土易主或新战争时失效重算！）
                var boundarySoA: WorldSoA? = nil
                @inline(__always) func getBoundarySoA() -> WorldSoA {
                    if let s = boundarySoA { return s }
                    let s = WorldSoA.shared(for: r)
                    boundarySoA = s
                    return s
                }
                while true {
                    events += 1; if events > 100_000 { break }
                    // App worlds: with no one moved and no volley since the last pass, occupation has nothing new to do.
                    let curStamp: OccupyStamp? = UnitKinds.enabled ? OccupyStamp(
                        aRev: r.armyPositions.revision.asNumber,
                        travelEpoch: travelRecordEpoch,
                        sieges: r.occupation.sieges.length,
                        armies: r.world.armies.length,
                        nations: r.world.nations.length,
                        wars: getBoundarySoA().warCount
                    ) : nil
                    let stampHit = (curStamp != nil && occupyStamp?.run.ref === r && occupyStamp?.stamp == curStamp)
                    if !stampHit {
                        var captured = false
                        Profile.measure("w.occupy") { occupy(r, now: now, due: [], soa: getBoundarySoA(), capturedOut: &captured) }
                        if captured { boundarySoA = nil }
                        occupyStamp = curStamp.map { (WeakBox(r), $0) }
                    }
                    Profile.measure("w.frame") { Daily.reconcileAttackClock(r, Daily.frame(r, soa: getBoundarySoA()).eligible, now: now) }
                    let due: [String] = r.forceClock.deadlines.objectCount == 0
                        ? []
                        : r.forceClock.deadlines.objectEntries.filter { $0.1.asNumber <= now }.map(\.0).sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
                    if !due.isEmpty {
                        for k in due { reschedule(r, k, now: now) }
                        let out = Profile.measure("w.volley") { volley(r, due: due, at: now) }
                        volleys.append(Salvo(at: now, due: due, hits: out.hits, losses: out.losses))
                        var capturedAfterVolley = false
                        Profile.measure("w.occupy") { occupy(r, now: now, due: Set(due), soa: getBoundarySoA(), capturedOut: &capturedAfterVolley) }
                        if capturedAfterVolley { boundarySoA = nil }
                        Profile.measure("w.frame") { Daily.reconcileAttackClock(r, Daily.frame(r, soa: getBoundarySoA()).eligible, now: now) }
                    }
                    if now == Double(tick) { break }
                    let stop = F != nil ? Double(tick) : min(Double(tick), r.forceClock.deadlines.objectValues.map(\.asNumber).min() ?? Double(tick))
                    let segment = Naval.segment(r)
                    let moved = Profile.measure("w.motion") { motion(r, seconds: stop - now, soa: getBoundarySoA()) }
                    let end = moved.unused == 0 ? stop : now + moved.elapsed
                    if let segment, end > now { Naval.settlePorts(r, segment.view, retreating: segment.retreating, hulls: segment.hulls, from: now, seconds: (end - now) * r.forceClock.secondsPerTick.asNumber) }
                    // A frame that cannot settle must not spin: a few passes without progress and time moves on.
                    stalled = end > now ? 0 : stalled + 1
                    now = UnitKinds.enabled && stalled > 16 ? stop : end
                }
            }
            if boundary && !r.maritime.retreating.isNull {
                var expired = [String]()
                r.maritime.retreating.forEachEntry { id, until in
                    if until.asNumber <= Double(tick) { expired.append(id) }
                }
                for id in expired { r.maritime.retreating.delete(id) }
            }
            r.clock.tick = JS.num(Double(tick)); r.forceClock.now = JS.num(Double(tick))
            if boundary { CarrierTransit.review(r) }
            Profile.measure("w.afterTick") { afterTick?(r, tick == untilDay, boundary) }
            if !boundary { tick += 1; continue }
            // v24.0.0：App 规则下若已到达日界（tick == untilDay），紧接着进入 Daily.settle -> finishForces，跳过此处冗余的整帧重算！
            if !(UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy && tick == untilDay) {
                Profile.measure("w.frame") { Daily.reconcileAttackClock(r, Daily.frame(r).eligible, now: Double(tick)) }
            }
            tick += 1
        }
        return (volleys, r.clock.tick.asInt == untilDay)
    }
}

extension Nobility {
    static func leaderFamily(_ r: JS, _ nation: String) -> Int? {
        let id = r.people.nations[nation].leaderId
        if id.isNull { return nil }
        let p = r.kin.persons[String(id.asInt)]
        return p.isNull ? nil : p.familyId.asInt
    }
    static func contribute(_ n: JS, _ nation: String, _ family: Int, _ v: Double) {
        if n.families[String(family)].isNull { return }
        if n.warContributions[nation].isNull { n.warContributions[nation] = .object() }
        let s = n.warContributions[nation]; s[String(family)] = JS(f((s[String(family)].optionalNumber ?? 0) + v))
    }
    static func destroyed(_ n: JS, _ family: Int, _ v: Double) {
        let fam = n.families[String(family)]; if fam.isNull { return }
        var t = f(v + fam.totalEnemyDestroyed.asNumber); if !t.isFinite || 0 > t { t = 0 }; fam.totalEnemyDestroyed = JS(t)
    }
    static func conquered(_ n: JS, _ family: Int, _ count: Int) {
        let fam = n.families[String(family)]; if !fam.isNull { fam.totalProvincesConquered = JS(fam.totalProvincesConquered.asNumber + Double(count)) }
    }
    /// recordBattleMerit47.
    static func battleMerit(_ r: JS, _ armyId: String, _ amount: Double) {
        let n = r.nobility; if n.isNull || !(amount > 0) { return }
        guard let a = r.world.armies.asArray.first(where: { $0.id.asString == armyId }), let row = army(r, armyId), let leader = leaderFamily(r, a.nationId.asString) else { return }
        let nation = a.nationId.asString, p = polities.firstIndex(of: r.civilization.nations[nation].polity.asString) ?? -1, share = f(amount * f(0.1))
        let familyId = row.familyId.asInt, central = row.central.asBool
        func whole(_ id: Int) { if id <= 0 { return }; destroyed(n, id, amount); contribute(n, nation, id, share) }
        if p <= 1 { if central && leader > 0 { whole(leader) } else if familyId > 0 { whole(familyId) } else { whole(leader) } }
        else if p <= 3 {
            if familyId > 0 {
                if leader <= 0 { return }
                let half = f(amount * f(0.5)); destroyed(n, familyId, half); destroyed(n, leader, half)
                contribute(n, nation, familyId, f(share * f(0.5))); contribute(n, nation, leader, f(share * f(0.5)))
            } else { whole(leader) }
        } else if familyId > 0 { whole(familyId) } else { whole(leader) }
    }
    /// recordConquestMerit47.
    static func conquestMerit(_ r: JS, _ armyId: String, _ count: Int = 1) {
        let n = r.nobility; if n.isNull || count <= 0 { return }
        guard let a = r.world.armies.asArray.first(where: { $0.id.asString == armyId }), let row = army(r, armyId), let leader = leaderFamily(r, a.nationId.asString) else { return }
        let nation = a.nationId.asString, p = polities.firstIndex(of: r.civilization.nations[nation].polity.asString) ?? -1, share = f(Double(count * 5))
        let familyId = row.familyId.asInt, central = row.central.asBool
        func whole(_ id: Int) { if id <= 0 { return }; conquered(n, id, count); contribute(n, nation, id, share) }
        if p <= 1 { if central && leader > 0 { whole(leader) } else if familyId > 0 { whole(familyId) } else { whole(leader) } }
        else if p <= 3 {
            if familyId > 0 { conquered(n, familyId, count); contribute(n, nation, familyId, f(share * f(0.5))); if leader > 0 { contribute(n, nation, leader, f(share * f(0.5))) } }
            else { whole(leader) }
        } else if familyId > 0 { whole(familyId) } else { whole(leader) }
    }
}
