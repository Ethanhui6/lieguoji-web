import Foundation

/// Fleets on the run state: fleet commands (fleet-commands47), the autonomous naval orders
/// (civilization47-naval-ai issueAutonomousNavalOrders47 with the native naval-roles,
/// naval-deployment and port-occupation kernels), port land reconciliation and the port interval
/// (civilization47-ports), and the daily fleet rations (civilization47-upkeep settleFleetFood47).
public enum Naval {
    static let f = Native.fr
    static let scheduleTicks = 40

    // MARK: Sea facts (native-statics seaStatic)
    public struct Port { public let id: String, provinceId: String, node: Int, center: TravelPoint }
    public struct Sea {
        public let components: [Int]
        public let ports: [Port]
        public init(_ v: JS) {
            components = v.components.asArray.map(\.asInt)
            ports = v.ports.asArray.map { Port(id: $0[0].asString, provinceId: $0[1].asString, node: $0[2].asInt, center: TravelPoint(x: $0[3].asNumber, y: $0[4].asNumber)) }
        }
        func component(_ face: Int) -> Int { components.indices.contains(face) ? components[face] : -1 }
    }
    /// The running world's sea facts (nil for a world without them: no ports, no fleets).
    public static var sea: Sea?
    static var cellsCache: (sites: WeakBox<JS>, count: Int, firstId: String, midId: String, lastId: String, value: [String: Set<Int>])?
    static func clearCaches() {
        cellsCache = nil
        shoreCache = nil
        lastFleetPathCache = nil
        seaPathCache = nil
        PortSlotSystem.clearCache()
    }
    /// harborCells46 from the harbour layout of the run (v39.2.2: O(1) WeakBox + 首中尾指纹，消除全港 ID 长串拼接).
    static func harborCells(_ r: JS) -> [String: Set<Int>] {
        guard !r.harbors.isNull, !r.harbors.sites.isNull else { return [:] }
        let sitesObj = r.harbors.sites
        let sites = sitesObj.asArray
        let cnt = sites.count
        guard cnt > 0 else { return [:] }
        let firstId = sites[0].fieldString("id")
        let midId = sites[cnt >> 1].fieldString("id")
        let lastId = sites[cnt - 1].fieldString("id")
        if let c = cellsCache, c.sites.ref === sitesObj, c.count == cnt,
           c.firstId == firstId, c.midId == midId, c.lastId == lastId {
            return c.value
        }
        var out = [String: Set<Int>](minimumCapacity: cnt)
        for s in sites { out[s.fieldString("id")] = Set(s.cells.asArray.map(\.asInt)) }
        cellsCache = (WeakBox(sitesObj), cnt, firstId, midId, lastId, out)
        return out
    }
    static func atWar(_ r: JS, _ a: String, _ b: String) -> Bool { RunWindow.atWar(r, a, b) }
    static func fleetKey(_ id: String) -> String { "[\"fleet\",\"\(id)\"]" }
    static func fleets(_ r: JS) -> [JS] { r.navy.isNull || r.navy.fleets.isNull ? [] : r.navy.fleets.asArray }

    // MARK: Presence (navalPresence47)
    struct Present { let fleet: JS; let point: TravelPoint; let cell: Int; let face: Int }
    struct Presence { let fleets: [Present]; let held: Set<String>; let cells: [String: Set<Int>]
        func atPort(_ id: String) -> [Present] { let c = cells[id] ?? []; return fleets.filter { c.contains($0.face) } }
    }
    static func presence(_ r: JS) -> Presence {
        guard let bridge = Armies.bridge else { return Presence(fleets: [], held: [], cells: [:]) }
        let g = bridge.graph
        let liveFleets = fleets(r).filter { $0.status.asString != "lost" }
        var held = Set<String>()
        if !liveFleets.isEmpty {
            let fleetKeys = Set(liveFleets.map { fleetKey($0.id.asString) })
            // v13.0.0：若本帧全图接触已由 Daily.frame/motion 缓存，直接 O(F) 提取舰队接战集，零重算全图接触（n.presence 62ms -> <1ms）！
            if UnitKinds.enabled, let cached = Daily.frameCache?.value,
               Daily.knownFrame(r, r.world.armies.asArray.reduce(0) { $0 + ($1.troops.asNumber > 0 && $1.status.asString != "destroyed" ? 1 : 0) } + liveFleets.reduce(0) { $0 + (r.maritime.hulls[$1.id.asString].asNumber > 0 ? 1 : 0) }) != nil {
                held = cached.held.intersection(fleetKeys)
            } else {
                let all = bridge.forces(r)
                if all.contains(where: { $0.kind == .fleet }) {
                    let motion = ContactMotion(graph: g), rules = bridge.rules(r), old = bridge.contacts(r)
                    // Keep the original force order and every prior contact partner.
                    // Only materialize positions for fleets and relevant contacts.
                    var areas = Set<Int>(), partners = Set<String>()
                    for f in all where f.kind == .fleet {
                        areas.insert(motion.areaKey(g.location(f.travel).cell, rules))
                    }
                    for c in old where fleetKeys.contains(c.a) || fleetKeys.contains(c.b) {
                        partners.insert(c.a); partners.insert(c.b)
                    }
                    var subset = [MovingForce]()
                    var positions = [String: ContactMotion.Position]()
                    for f in all {
                        let loc = g.location(f.travel)
                        guard f.kind == .fleet || partners.contains(f.key)
                                || areas.contains(motion.areaKey(loc.cell, rules)) else { continue }
                        subset.append(f)
                        positions[f.key] = ContactMotion.Position(point: loc.point, cell: loc.cell)
                    }
                    held = motion.contacts(subset, old, rules, positions).held.intersection(fleetKeys)
                }
            }
        }
        let list = liveFleets.map { fl -> Present in
            let loc = g.location(bridge.travel(r.fleetPositions.records[fl.id.asString]))
            let face = g.faces.indices.contains(loc.cell) ? Int(g.faces[loc.cell]) : -1
            return Present(fleet: fl, point: loc.point, cell: loc.cell, face: face)
        }
        return Presence(fleets: list, held: held, cells: harborCells(r))
    }
    static func landHolders(_ space: [Armies.Located], _ province: String) -> [JS] {
        space.filter { $0.province?.id.asString == province && $0.army.status.asString != "retreating" }.map(\.army)
    }

    // MARK: Native kernels (native-war/port-occupation, naval-roles, naval-deployment)
    static func portTarget(_ p: JS, _ actor: String, _ enemy: (String) -> Bool) -> Bool {
        p.occupierId.asString != actor && (p.landOwnerId.asString == actor ? enemy(p.occupierId.asString) : enemy(p.landOwnerId.asString))
    }
    static func portAttack(_ p: JS, _ actor: String, _ strength: Double, _ dt: Double, _ enemy: (String) -> Bool) -> Bool {
        let land = p.landOwnerId.asString, occ = p.occupierId.asString
        if actor == land && occ == actor { p.value = JS(min(100, f(p.value.asNumber + f(f(dt) * 2)))); return false }
        if !portTarget(p, actor, enemy) && occ != actor { return false }
        if actor != land && !enemy(land) { return false }
        let delta = f(f(f(f(min(1, max(0, f(strength)))) + f(0.6)) * 15) * f(dt))
        if occ == actor { p.value = JS(min(100, f(p.value.asNumber + delta))); return false }
        p.value = JS(f(p.value.asNumber - delta)); if p.value.asNumber > 0 { return false }
        p.occupierId = JS(actor); p.value = JS(UnitKinds.enabled ? 38 : 10); return true
    }
    static func portRecovery(_ p: JS, _ landOwner: String, _ holderPresent: Bool, _ otherPresent: Bool, _ dt: Double, ownerPresent: Bool = false) {
        if p.landOwnerId.asString != landOwner { p.landOwnerId = JS(landOwner); p.occupierId = JS(landOwner); p.value = JS(100); return }
        if p.occupierId.asString != landOwner {
            if holderPresent { p.value = JS(min(100, f(p.value.asNumber + f(dt * (UnitKinds.enabled ? 1.5 : 1.0))))) }
            else if UnitKinds.enabled {
                // v39.0.3 前沿海军陆战守备队：舰队暂离补给/护航后控制度仅缓慢衰减（0.18/s），不再 5 秒瞬间丢港；敌舰返港强夺时才加速衰减（1.8/s）。
                let rate: Double = ownerPresent ? 1.8 : 0.18
                p.value = JS(f(p.value.asNumber - f(f(dt) * rate)))
                if p.value.asNumber <= 0 { p.occupierId = JS(landOwner); p.value = JS(8) }
            } else {
                p.value = JS(f(p.value.asNumber - f(f(dt) * 2)))
                if p.value.asNumber <= 0 { p.occupierId = JS(landOwner); p.value = JS(5) }
            }
        } else if !otherPresent { p.value = JS(min(100, f(p.value.asNumber + f(f(dt) * 2)))) }
    }
    static func attackCount(_ count: Int) -> Int {
        if count <= 0 { return 0 }
        if UnitKinds.enabled {
            // App 模式：3 支及以下舰队战时全数出击跨海制海护航；4 支以上至少派出 78% 主力决战、保留 1 支护卫母港
            if count <= 3 { return count }
            let share = max(0.78, Tuning.current.navyAttackShare)
            let n = max(3, min(count - 1, Int(f(f(Double(count)) * f(share)).rounded(.up))))
            return n
        }
        var n = max(0, min(count, Int(f(f(Double(count)) * f(0.35)).rounded(.up))))
        if count >= 2 { n = min(n, count - 1) }
        return max(1, n)
    }
    struct Candidate { let id: String; let ordinal: Int; let frontline: Bool; let strength: Double }
    static func attackFleets(_ c: [Candidate]) -> [String] {
        let sorted = c.enumerated().sorted { x, y in
            let a = x.element, b = y.element
            if a.frontline != b.frontline { return a.frontline }
            if a.strength != b.strength { return a.strength > b.strength }
            if a.ordinal != b.ordinal { return a.ordinal < b.ordinal }
            return x.offset < y.offset
        }.map(\.element)
        return Array(sorted.prefix(attackCount(c.count))).map(\.id)
    }
    struct IdleRow { let id: String; let present: Int; let assigned: Int; var weight = 0.0; var crowded = false }
    static func idleWeights(_ ports: [IdleRow], war: Bool, preferred: String?, current: String?, home: String?) -> [IdleRow] {
        let rows = ports.map { p -> IdleRow in
            let count = max(p.present, p.assigned); var w = f(1 / f(Double(count + 1)))
            if p.id == preferred { w = f(w * f(1.35)) }; if p.id == current { w = f(w * f(1.2)) }; if p.id == home { w = f(w * f(war ? 0.95 : 1.15)) }
            let crowded = count >= (war ? 3 : 2); if crowded { w = max(f(0.05), f(w * f(0.25))) }
            var q = p; q.weight = w; q.crowded = crowded; return q
        }
        let free = rows.filter { !$0.crowded }; return free.isEmpty ? rows : free
    }
    static func chooseIdle(_ rows: [IdleRow], _ draw: () -> Double) -> IdleRow? {
        if rows.isEmpty { return nil }
        var total = 0.0; for row in rows { total = f(total + max(0, row.weight)) }
        if total <= 0 { return rows[min(rows.count - 1, Int((draw() * Double(rows.count)).rounded(.down)))] }
        let pick = f(f(draw()) * total); var sum = 0.0
        for row in rows { sum = f(sum + max(0, row.weight)); if sum >= pick { return row } }
        return rows.last
    }
    static func idleDelay(_ war: Bool, _ draw: () -> Double) -> Double { let lo = war ? 12.0 : 18, hi = war ? 20.0 : 32; return f(lo + f(f(draw()) * (hi - lo))) }
    static func draw(_ s: JS) -> Double {
        let raw = s.rng.asNumber
        var x: UInt32 = raw.isFinite ? UInt32(truncatingIfNeeded: Int64(max(-9.0e18, min(9.0e18, raw)))) : 1
        x ^= x << 13; x ^= x >> 17; x ^= x << 5; s.rng = JS.num(Double(x)); return Double(x) / 4294967296
    }
    static func ration(_ crew: Int) -> Int { Int((Double(crew) * (1.0 / 30)).rounded(.up)) }
    static func speed(_ r: JS) -> Double { f(2.2) * ForceMotion.mapUnitsPerNativeUnit * r.forceClock.secondsPerTick.asNumber }

    // MARK: Volley input (civilization47-combat combatReader47 volley.navy)
    /// 读取国家的历史海军战力加成（来自 `r.regimes.historicalFleets[nation]` 或 `r.regimes.historicalPower[nation]`）。
    public static func historicalNavalBonus(_ r: JS, nation: String) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return 0 }
        if !r.regimes.historicalFleets.isNull, let v = r.regimes.historicalFleets[nation].navalPowerBonus.optionalNumber, v.isFinite {
            return max(-0.45, min(1.45, v))
        }
        if !r.regimes.historicalPower.isNull, let v = r.regimes.historicalPower[nation].navalPowerBonus.optionalNumber, v.isFinite {
            return max(-0.45, min(1.45, v))
        }
        return 0
    }
    /// 两栖跨海登陆与渡海航速加成：航海科技 + 已占海港桥头堡最高提速至 2.0×！
    public static func amphibiousSpeedFactor(_ r: JS, nation: String) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return 1.0 }
        let navTech = WorldDepth.techLevel(r, nation: nation, branch: .naval)
        var factor = navTech >= 6 ? 1.65 : (navTech >= 4 ? 1.45 : (navTech >= 2 ? 1.15 : 1.0))
        if !r.portControl.isNull, !r.portControl.ports.isNull {
            let hasOccupiedBridgehead = r.portControl.ports.objectEntries.contains { _, pc in
                let occ = pc.occupierId.optionalString ?? ""
                let land = pc.landOwnerId.optionalString ?? ""
                return occ == nation && !land.isEmpty && land != nation
            }
            if hasOccupiedBridgehead { factor = min(2.0, factor * 1.28) }
        }
        return factor
    }

    // MARK: - v39.0.3 多路并行跨海护航与岸轰队列（每国最多同时维护 5 项独立登陆/渡海护航请求）

    public static let maxEscortRequestsPerNation = 5
    public static let escortRequestTTL = 21

    public static func enqueueEscortRequest(
        _ r: JS,
        nation: String,
        embarkProvId: String?,
        targetProvId: String,
        seaComp: Int,
        priority: Int = 1,
        capturedHarbour: Bool = false
    ) {
        guard !r.regimes.isNull, !nation.isEmpty, !targetProvId.isEmpty else { return }
        if r.regimes.navalEscortRequests.isNull { r.regimes.navalEscortRequests = JS.object() }
        let nowDay = r.world.day.safeOptionalInt ?? 0
        var existing = activeEscortRequests(r, nation: nation, seaComp: nil)
        existing.removeAll { row in
            row.seaComp.safeOptionalInt == seaComp && row.targetProvId.optionalString == targetProvId
        }
        let req = JS.object()
        req.embarkProvId = embarkProvId.map(JS.init) ?? .null
        req.targetProvId = JS(targetProvId)
        req.seaComp = JS(seaComp)
        req.day = JS(nowDay)
        req.priority = JS(priority)
        if capturedHarbour { req.capturedHarbour = JS(true) }
        existing.append(req)
        existing.sort { a, b in
            let pa = a.priority.safeOptionalInt ?? 1, pb = b.priority.safeOptionalInt ?? 1
            if pa != pb { return pa > pb }
            let da = a.day.safeOptionalInt ?? 0, db = b.day.safeOptionalInt ?? 0
            if da != db { return da > db }
            return Collate.less(a.targetProvId.optionalString ?? "", b.targetProvId.optionalString ?? "")
        }
        if existing.count > maxEscortRequestsPerNation {
            existing = Array(existing.prefix(maxEscortRequestsPerNation))
        }
        r.regimes.navalEscortRequests[nation] = .array(existing)
    }

    /// 兼容旧存档单对象格式与新版多路数组队列，返回未过期（≤ 21 天）的护航请求列表。
    public static func activeEscortRequests(_ r: JS, nation: String, seaComp: Int? = nil) -> [JS] {
        guard !r.regimes.isNull, !r.regimes.navalEscortRequests.isNull else { return [] }
        let raw = r.regimes.navalEscortRequests[nation]
        guard !raw.isNull else { return [] }
        let nowDay = r.world.day.safeOptionalInt ?? 0
        let list: [JS]
        if let arr = raw.optionalArray {
            list = arr
        } else if raw.targetProvId.optionalString != nil || raw.embarkProvId.optionalString != nil {
            list = [raw]
        } else {
            return []
        }
        return list.filter { row in
            let age = nowDay - (row.day.safeOptionalInt ?? -999)
            guard age >= -1 && age <= escortRequestTTL else { return false }
            if let sc = seaComp, row.seaComp.safeOptionalInt != sc { return false }
            if row.capturedHarbour.isTruthy {
                guard let pid = row.targetProvId.optionalString, nation != r.regimes.playerNationId.optionalString else { return false }
                if let claim = row.passageId.optionalString, !OperationalAI.validPassage(r, nation, row.fieldString("passageArmyId"), claim, pid) {
                    return false
                }
                guard let origin = row.embarkProvId.optionalString, let component = row.seaComp.safeOptionalInt,
                      let sea, let bridge = Armies.bridge else { return false }
                let soa = WorldSoA.shared(for: r)
                guard let pi = soa.provIndex[pid],
                      sea.ports.contains(where: { $0.provinceId == pid && sea.component($0.node) == component }),
                      PortSlotSystem.isProvinceCoastal(provinceIndex: pi, seaComponent: component, bridge: bridge, sea: sea),
                      OperationalAI.canEmbark(r, from: origin, by: nation, component: component,
                                              soa: soa, sea: sea, bridge: bridge) else { return false }
                let pc = r.portControl.ports[pid]
                guard pc.occupierId.optionalString == nation, (pc.value.optionalNumber ?? 0) >= 15,
                      let owner = pc.landOwnerId.optionalString, owner != nation, RunWindow.atWar(r, nation, owner) else { return false }
            }
            return true
        }
    }
    /// The fleet's national destiny, maritime livelihood, its living leader's naval modifier,
    /// historical naval power bonus, and naval tech advantage vs active naval enemies.
    static func combatInput(_ r: JS, _ nation: String) -> Volley.NavalInput {
        let id = r.people.nations[nation].leaderId
        var leader: Double?
        if !id.isNull, let p = People.person(r, id.asInt) {
            var sum = 0.0
            for name in (p.traits.isNull ? [] : p.traits.asArray.map(\.asString)) { sum = f(sum + f(Nobility.trait(name)?.navalCombatModifier.optionalNumber ?? 0)) }
            let doctrineBonus = MaritimeWarfare.navalCombatBonus(r, nation: nation)
            leader = f(sum + f(doctrineBonus))
        } else {
            let doctrineBonus = MaritimeWarfare.navalCombatBonus(r, nation: nation)
            if doctrineBonus > 0 { leader = f(doctrineBonus) }
        }
        var powerBonus = 0.0
        if UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy {
            let era = HistoricalEra.current(r)
            powerBonus += historicalNavalBonus(r, nation: nation)
            // v12.0.0 优先对比活跃海上对手（有舰队的交战敌国）的航海科技与相对制空权差，避免被陆锁弱盟友拉低均值制造虚假碾压！
            let myTech = WorldDepth.techLevel(r, nation: nation, branch: .naval)
            let myAir = NuclearWarfare.airPower(r, nationId: nation)
            var fleetEnemies = Set<String>()
            if !r.navy.isNull && !r.navy.fleets.isNull {
                for fl in r.navy.fleets.asArray where fl.status.asString != "lost" && fl.ships.asInt > 0 {
                    if let fn = fl.nationId.optionalString { fleetEnemies.insert(fn) }
                }
            }
            var enemyTechSum = 0.0, enemyAirSum = 0.0, enemyCount = 0
            var fallbackTechSum = 0.0, fallbackAirSum = 0.0, fallbackCount = 0
            if !r.world.statecraft.isNull && !r.world.statecraft.relations.isNull {
                for rel in r.world.statecraft.relations.asArray where rel.status.optionalString == "war" {
                    let other: String? = (rel.a.optionalString == nation) ? rel.b.optionalString : (rel.b.optionalString == nation ? rel.a.optionalString : nil)
                    if let other {
                        let oTech = Double(WorldDepth.techLevel(r, nation: other, branch: .naval))
                        let oAir = NuclearWarfare.airPower(r, nationId: other)
                        if fleetEnemies.contains(other) {
                            enemyTechSum += oTech; enemyAirSum += oAir; enemyCount += 1
                        } else {
                            fallbackTechSum += oTech; fallbackAirSum += oAir; fallbackCount += 1
                        }
                    }
                }
            }
            let useCount = enemyCount > 0 ? enemyCount : fallbackCount
            if useCount > 0 {
                let avgEnemyTech = Int(((enemyCount > 0 ? enemyTechSum : fallbackTechSum) / Double(useCount)).rounded())
                let techMult = Volley.navalTechGapMultiplier(attackerTech: myTech, defenderTech: avgEnemyTech, era: era)
                powerBonus += (techMult - 1.0)
                if era.isModernAirEra {
                    let avgEnemyAir = (enemyCount > 0 ? enemyAirSum : fallbackAirSum) / Double(useCount)
                    let airDiff = myAir - avgEnemyAir
                    if airDiff > 12.0 {
                        powerBonus += min(0.45, (airDiff - 12.0) / 100.0 * 0.72)
                    } else if airDiff < -12.0 {
                        powerBonus -= min(0.32, (-airDiff - 12.0) / 100.0 * 0.55)
                    }
                }
            } else if era.isModernAirEra && myAir >= 50.0 {
                powerBonus += min(0.35, (myAir - 40.0) / 100.0 * 0.55)
            }
            // v8.0.0/v18.1.0 军事学说（航母机动舰队/狼群战术）+ 国家精神海空修正 + 潜艇/反潜驱逐舰种克制战术加成
            powerBonus += (MilitaryDoctrines.navalCombatMultiplier(r, nationId: nation) - 1.0)
            powerBonus += (NationalSpirits.aggregate(r, nationId: nation).navalPct / 100.0)
            if !fleetEnemies.isEmpty {
                let activeWarFoes = Array(fleetEnemies).filter { other in
                    other != nation && Wars.relation(r, nation, other)?.status.asString == "war"
                }
                if !activeWarFoes.isEmpty {
                    powerBonus += MaritimeWarfare.navalTacticalMatchupBonus(r, nation: nation, enemies: activeWarFoes)
                }
            }
        }
        return Volley.NavalInput(destiny: r.upperCombat.nations[nation].destiny.asNumber, maritime: r.economy.nations[nation].ethnic.optionalString == "Maritime", leader: leader, powerBonus: powerBonus)
    }

    // MARK: Naval Shore Bombardment (+18% coastal battle support)
    private final class WeakRun { weak var ref: JS?; init(_ r: JS) { self.ref = r } }
    private static var shoreCache: (weakRun: WeakRun, tick: Int, map: [String: Bool])?

    /// 判断 `attacker` 的友军舰队是否控制与当前对 `victim` 沿海激战州相邻的海域，从而提供 +18% 舰炮岸轰火力支援。
    public static func hasShoreBombardment(_ r: JS, attacker: String, against victim: String) -> Bool {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              let sea, let bridge = Armies.bridge, !r.navy.isNull, !r.navy.fleets.isNull else { return false }
        let tick = r.clock.tick.asInt
        let pairKey = "\(attacker)|\(victim)"
        if shoreCache?.weakRun.ref === r && shoreCache?.tick == tick, let cached = shoreCache?.map[pairKey] {
            return cached
        }
        if shoreCache?.weakRun.ref !== r || shoreCache?.tick != tick {
            shoreCache = (WeakRun(r), tick, [:])
        }
        let g = bridge.graph
        let provinces = r.world.provinces.asArray
        var portByPid = [String: Port]()
        for pt in sea.ports { portByPid[pt.provinceId] = pt }

        // 找出攻守双方正处于陆地交锋的沿海港口州
        var battlePorts = [Port]()
        var seenPids = Set<String>()
        for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.optionalString == "fighting" {
            let nid = a.nationId.optionalString ?? ""
            guard nid == attacker || nid == victim else { continue }
            let rec = r.armyPositions.records[a.id.asString]
            guard !rec.isNull else { continue }
            let cell = g.location(bridge.travel(rec)).cell
            guard g.provinces.indices.contains(cell) else { continue }
            let q = Int(g.provinces[cell])
            guard q >= 0, provinces.indices.contains(q) else { continue }
            let pid = provinces[q].id.asString
            if let port = portByPid[pid], seenPids.insert(pid).inserted {
                battlePorts.append(port)
            }
        }
        guard !battlePorts.isEmpty else {
            shoreCache?.map[pairKey] = false
            return false
        }

        // 校验攻方（或友邦）主力舰队是否压制该沿海战区相邻海面
        var supported = false
        let liveFleets = r.navy.fleets.asArray.filter { $0.status.optionalString != "lost" && $0.ships.asInt > 0 }
        for port in battlePorts {
            let portComp = sea.component(port.node)
            var friendlyShips = 0
            var enemyShips = 0
            // 若港口已由己方舰队实控封锁，直接计入制海优势
            if !r.portControl.isNull, r.portControl.ports[port.provinceId].occupierId.optionalString == attacker {
                friendlyShips += 4
            }
            for fl in liveFleets {
                let fn = fl.nationId.asString
                let rec = r.fleetPositions.records[fl.id.asString]
                guard !rec.isNull else { continue }
                let loc = g.location(bridge.travel(rec))
                let face = g.faces.indices.contains(loc.cell) ? Int(g.faces[loc.cell]) : -1
                guard sea.component(face) == portComp else { continue }
                let dist = jsHypot(loc.point.x - port.center.x, loc.point.y - port.center.y)
                guard dist <= 155.0 else { continue }
                if fn == attacker || RunWindow.access(r, attacker, fn) {
                    friendlyShips += fl.ships.asInt
                } else if fn == victim || atWar(r, attacker, fn) {
                    enemyShips += fl.ships.asInt
                }
            }
            if friendlyShips > enemyShips && friendlyShips > 0 {
                supported = true
                break
            }
        }
        shoreCache?.map[pairKey] = supported
        return supported
    }

    // MARK: Historical Fleets Bootstrap (Royal Navy / IJN / US Navy / Wu & Song Fleets)

    private static func defaultHistoricalFleetProfile(nationName: String, culture: String, era: HistoricalEra) -> (names: [String], admirals: [String]) {
        if nationName.contains("英") || nationName.contains("不列颠") || culture == "english" {
            let names = ["皇家本土舰队", "地中海舰队", "大西洋舰队", "远东舰队", "印度洋舰队", "海峡舰队"]
            let adms: [String]
            switch era {
            case .ww2, .modern: adms = ["坎宁安", "托维", "萨默维尔", "庞德", "弗雷泽", "蒙巴顿"]
            case .ww1:          adms = ["杰利科", "贝蒂", "费舍尔", "斯特迪", "杰克逊", "凯斯"]
            default:            adms = ["纳尔逊", "德雷克", "豪勋爵", "柯林伍德", "罗德尼", "胡德"]
            }
            return (names, adms)
        }
        if nationName.contains("日") || nationName.contains("幕府") || culture == "japanese" {
            let names = ["联合舰队", "第一航空舰队", "第二舰队", "南遣舰队", "第三舰队", "镇守府警备舰队"]
            let adms: [String]
            switch era {
            case .ww2, .modern: adms = ["山本五十六", "南云忠一", "小泽治三郎", "栗田健男", "近藤信竹", "古贺峰一"]
            case .ww1:          adms = ["东乡平八郎", "秋山真之", "上村彦之丞", "加藤友三郎", "岛村速雄", "出羽重远"]
            default:            adms = ["九鬼嘉隆", "村上武吉", "藤堂高虎", "加藤嘉明", "胁坂安治", "长宗我部水军"]
            }
            return (names, adms)
        }
        if nationName.contains("美") || nationName.contains("合众国") {
            let names = ["太平洋舰队", "大西洋舰队", "第三舰队", "第五舰队", "第七舰队", "特混航母舰队"]
            let adms = (era == .ww2 || era == .modern)
                ? ["尼米兹", "哈尔西", "斯普鲁恩斯", "欧内斯特·金", "米彻尔", "金凯德"]
                : ["法拉格特", "杜威", "马汉", "辛姆斯", "琼斯", "佩里"]
            return (names, adms)
        }
        if nationName.contains("德") || nationName.contains("普鲁士") || culture == "german" {
            let names = era == .ww1 ? ["公海舰队", "波罗的海舰队", "远东巡洋舰队", "北海潜艇群"] : ["北海主力舰队", "大西洋潜艇舰队", "波罗的海舰队", "挪威舰队"]
            let adms = era == .ww1 ? ["舍尔", "希佩尔", "提尔皮茨", "施佩"] : ["雷德尔", "邓尼茨", "吕特晏斯", "马沙尔"]
            return (names, adms)
        }
        if nationName.contains("法") || culture == "french" {
            let names = ["布雷斯特舰队", "地中海舰队", "土伦主力舰队", "远东巡洋舰队"]
            let adms = era.isNuclearCapableEra ? ["达尔朗", "让苏尔", "阿布里亚尔", "穆塞利耶"] : ["维尔纳夫", "叙弗朗", "德·格拉斯", "图维尔"]
            return (names, adms)
        }
        if nationName.contains("意") || nationName.contains("威尼斯") || culture == "italian" {
            return (["皇家地中海舰队", "塔兰托主力舰队", "亚得里亚舰队"], ["亚基诺", "坎皮奥尼", "多里亚", "丹多洛"])
        }
        if nationName.contains("苏") || nationName.contains("俄") || culture == "slavic" {
            return (["波罗的海舰队", "黑海舰队", "北方舰队", "太平洋舰队"], ["库兹涅佐夫", "乌沙科夫", "纳希莫夫", "马卡罗夫"])
        }
        if culture == "chinese" || culture == "korean" {
            let names: [String]
            let adms: [String]
            if era == .antiquity || era == .medieval {
                names = ["江南主力水师", "楼船大舰队", "江海巡弋水师", "海防总兵水师"]
                adms = ["周瑜", "吕蒙", "韩世忠", "郑和", "戚继光", "俞大猷"]
            } else if era.isModernEra {
                names = ["第一舰队", "第二舰队", "东海舰队", "南海舰队", "北海舰队", "江防舰队"]
                adms = ["陈绍宽", "萨镇冰", "沈鸿烈", "陈季良", "欧阳格", "林遵"]
            } else {
                names = ["北洋水师", "南洋水师", "东海舰队", "南海舰队"]
                adms = ["邓世昌", "丁汝昌", "萨镇冰", "陈绍宽", "郑成功", "施琅"]
            }
            return (names, adms)
        }
        return (["第一主力舰队", "第二巡洋舰队", "远洋特混舰队", "近海护航舰队"], ["海上统帅", "主力提督", "巡洋提督", "海防司令"])
    }

    /// 历史剧本开局海军强国舰队编成（皇家海军、联合舰队、美国太平洋/大西洋舰队、东吴/两宋水师等）：
    /// 读取 `r.regimes.historicalFleets[nid]` 与 `r.regimes.historicalPower[nid]`，在各国海港扩编/新建多支历史主力舰队并配属真实历史海军名将。
    /// 幂等：通过 `r.regimes.historicalFleetsSpawned` 保证每局只执行一次。
    public static func spawnHistoricalFleets(_ r: JS) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              let sea, !r.navy.isNull, !r.fleetPositions.isNull, !r.maritime.isNull,
              !r.portControl.isNull, !r.navalAutonomy.isNull else { return }
        if r.regimes.historicalFleetsSpawned.isTruthy { return }
        let hasFleetTable = !r.regimes.historicalFleets.isNull
        let hasPowerTable = !r.regimes.historicalPower.isNull
        guard hasFleetTable || hasPowerTable else { return }

        r.regimes.historicalFleetsSpawned = JS(true)
        let era = HistoricalEra.current(r)

        var controllerById = [String: String]()
        for p in r.world.provinces.asArray { controllerById[p.id.asString] = p.controller.asString }
        var portsByNation = [String: [Port]]()
        for pt in sea.ports {
            if let ctrl = controllerById[pt.provinceId], !ctrl.isEmpty {
                portsByNation[ctrl, default: []].append(pt)
            }
        }
        let dockBook = Shipyards.book(r)
        if dockBook.levels.isNull { dockBook.levels = JS.object() }
        if r.regimes.fleetMeta.isNull { r.regimes.fleetMeta = JS.object() }

        for n in r.world.nations.asArray {
            let nid = n.id.asString
            guard Vassals.alive(r, nid), let myPorts = portsByNation[nid], !myPorts.isEmpty else { continue }
            let hf = hasFleetTable ? r.regimes.historicalFleets[nid] : .null
            let hp = hasPowerTable ? r.regimes.historicalPower[nid] : .null
            let rawTargetFleets = hf.fleetCount.optionalNumber ?? hp.fleetCount.optionalNumber ?? 0
            let rawShipsPerFleet = hf.shipsPerFleet.optionalNumber ?? hp.shipsPerFleet.optionalNumber ?? 0
            let targetFleets = rawTargetFleets.isFinite ? max(0, min(14, Int(rawTargetFleets.rounded()))) : 0
            let shipsPerFleet = rawShipsPerFleet.isFinite ? max(0, min(18, Int(rawShipsPerFleet.rounded()))) : 0
            let navBonus = max(0.0, hf.navalPowerBonus.optionalNumber ?? hp.navalPowerBonus.optionalNumber ?? 0.0)
            guard targetFleets > 0 || shipsPerFleet > 0 else { continue }

            let desiredShips = max(3, min(18, shipsPerFleet > 0 ? shipsPerFleet : 6))
            let desiredFleets = max(1, targetFleets)
            let culture = r.civilization.isNull ? "" : (r.civilization.nations[nid].cultureId.optionalString ?? "")
            let fallback = defaultHistoricalFleetProfile(nationName: n.name.asString, culture: culture, era: era)
            let customNames = hf.fleetNames.optionalArray?.compactMap(\.optionalString)
                ?? hp.fleetNames.optionalArray?.compactMap(\.optionalString)
                ?? fallback.names
            // 兼容 HistoricalRoster 写入的对象数组 `{name, bonus, skill}` 及纯字符串数组
            struct AdmiralSpec { let name: String; let bonus: Int?; let skill: String? }
            let parsedAdmirals: [AdmiralSpec] = {
                let rawArr = hf.admirals.optionalArray ?? hp.admirals.optionalArray ?? []
                var out = [AdmiralSpec]()
                for entry in rawArr {
                    if let s = entry.optionalString, !s.isEmpty {
                        out.append(AdmiralSpec(name: s, bonus: nil, skill: nil))
                    } else if let s = entry.name.optionalString, !s.isEmpty {
                        let b = entry.bonus.optionalNumber.flatMap { $0.isFinite ? Int($0.rounded()) : nil }
                        let sk = entry.skill.optionalString
                        out.append(AdmiralSpec(name: s, bonus: b, skill: sk))
                    }
                }
                if out.isEmpty {
                    return fallback.admirals.map { AdmiralSpec(name: $0, bonus: nil, skill: nil) }
                }
                return out
            }()

            // 升级母港船坞等级，确保历史主力舰队停泊扩编上限匹配
            let dockTier = desiredShips >= 9 ? 3 : (desiredShips >= 6 ? 2 : 1)
            for pt in myPorts {
                let curTier = dockBook.levels[pt.provinceId].safeOptionalInt ?? 1
                if dockTier > curTier { dockBook.levels[pt.provinceId] = JS(dockTier) }
            }

            func splitShips(_ total: Int) -> (h: Int, l: Int, g: Int) {
                let h = max(1, Int((Double(total) * 0.45).rounded()))
                let l = max(1, Int((Double(total) * 0.35).rounded()))
                let g = max(0, total - h - l)
                return (h, l, g)
            }

            let skills = SeaDominion.AdmiralSkill.allCases
            func applyAdmiralAndMeta(fleetId fid: String, index idx: Int, totalShips: Int) {
                let split = splitShips(totalShips)
                let meta = r.regimes.fleetMeta[fid].isNull ? JS.object() : r.regimes.fleetMeta[fid]
                meta.mission = JS(idx % 3 == 2 ? "escort" : "patrol")
                meta.heavy = JS(split.h)
                meta.light = JS(split.l)
                meta.gunboats = JS(split.g)
                meta.xp = JS(max(meta.xp.asInt, navBonus >= 0.25 ? 65 : 30))
                if !parsedAdmirals.isEmpty {
                    let adm = parsedAdmirals[idx % parsedAdmirals.count]
                    meta.admiralName = JS(adm.name)
                    let defaultBonus = min(30, max(12, Int((14.0 + navBonus * 32.0).rounded())))
                    meta.admiralBonus = JS(adm.bonus ?? defaultBonus)
                    meta.admiralSkill = JS(adm.skill ?? skills[idx % skills.count].rawValue)
                }
                r.regimes.fleetMeta[fid] = meta
            }

            // 1. 升级该国现有舰队并赋予历史舰队番号与名将
            let existing = fleets(r).filter { $0.nationId.optionalString == nid && $0.status.asString != "lost" }
            var fleetCursor = 0
            for fl in existing {
                let fid = fl.id.asString
                let curShips = max(1, fl.ships.asInt)
                let finalShips = max(curShips, desiredShips)
                fl.ships = JS(finalShips)
                fl.crew = JS(finalShips * SeaDominion.crewPerShip)
                fl.food = JS(max(fl.food.asNumber, Double(finalShips * SeaDominion.foodPerShip)))
                r.maritime.hulls[fid] = JS(Double(finalShips * 100))
                if fleetCursor < customNames.count {
                    fl.name = JS(customNames[fleetCursor])
                    if !customNames[fleetCursor].isEmpty { fl.namedFormation = JS(true) }
                }
                applyAdmiralAndMeta(fleetId: fid, index: fleetCursor, totalShips: finalShips)
                fleetCursor += 1
            }

            // 2. 补充新建其余历史主力舰队至目标支数
            let need = max(0, desiredFleets - existing.count)
            for k in 0..<need {
                let port = myPorts[(existing.count + k) % myPorts.count]
                let split = splitShips(desiredShips)
                let fname = fleetCursor < customNames.count ? customNames[fleetCursor] : nil
                if let fl = SeaDominion.launchNewFleet(r, nation: nid, port: port, heavy: split.h, light: split.l, gunboats: split.g, customName: fname) {
                    applyAdmiralAndMeta(fleetId: fl.id.asString, index: fleetCursor, totalShips: desiredShips)
                }
                fleetCursor += 1
            }
        }
        Shipyards.remember(r)
        // v38.4.5 九一八开局预置日本帝国海军第三舰队面向上海/东海的战前前沿战备部署（绝不再临战空降陆军！）
        if !r.regimes.isNull && r.regimes.historicalScenarioId.optionalString == "china_1931",
           let jp = HistoricalEvents.nationId(r, specId: "japan") {
            HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "上海", ships: 8, fleetName: "帝国海军第三舰队")
        }
    }

    // MARK: Ports (civilization47-ports)
    static func revise(_ r: JS) { Vassals.bump(r.portControl) }
    /// reconcilePortLandOwnersOwned47（v11.0.0 预建省表 O(P + Ports) 替代 O(Ports × P) 线性扫）.
    public static func reconcileLandOwners(_ r: JS) {
        _ = reconciledLand(r)
    }
    // Reuse the index only within this call. Control can change even on the same day.
    private static func reconciledLand(_ r: JS) -> [String: JS] {
        guard let sea, !r.portControl.isNull else { return [:] }
        var landById = [String: JS]()
        let provs = r.world.provinces.asArray
        landById.reserveCapacity(provs.count)
        for p in provs { landById[p.id.asString] = p }
        var changed = false
        for port in sea.ports {
            let p = r.portControl.ports[port.provinceId]
            guard !p.isNull, let land = landById[port.provinceId] else { continue }
            if p.landOwnerId.asString != land.controller.asString {
                p.landOwnerId = land.controller.clone(); p.occupierId = land.controller.clone(); p.value = JS(100); changed = true
            }
        }
        if changed { revise(r) }
        return landById
    }
    /// The port interval of one motion segment from its start presence（v11.0.0 用精确布尔脏标记彻底消灭 r.portControl.json 全表双次序列化！）.
    static func settlePorts(_ r: JS, _ view: Presence, retreating: [String: Double], hulls: [String: Double], from: Double, seconds: Double) {
        guard let sea, seconds > 0, !r.portControl.isNull else { return }
        let s = r.portControl
        var changed = false
        for port in sea.ports {
            let p = s.ports[port.provinceId]; if p.isNull { continue }
            let present = view.atPort(port.id), land = p.landOwnerId.asString, occ = p.occupierId.asString
            let prevVal = p.value.asNumber, prevOcc = occ
            portRecovery(p, land, present.contains { $0.fleet.nationId.asString == occ }, present.contains { $0.fleet.nationId.asString != land }, seconds, ownerPresent: present.contains { $0.fleet.nationId.asString == land })
            if p.value.asNumber != prevVal || p.occupierId.asString != prevOcc { changed = true }
        }
        var cityNameByProv: [String: String]?
        for v in view.fleets {
            let fl = v.fleet, id = fl.id.asString, nation = fl.nationId.asString
            if view.held.contains(fleetKey(id)) || (retreating[id] ?? -.infinity) > from { continue }
            let hull = hulls[id] ?? 0
            for port in sea.ports where view.cells[port.id]?.contains(v.face) == true {
                let p = s.ports[port.provinceId], enemy = { (x: String) in atWar(r, nation, x) }
                if !portTarget(p, nation, enemy) { continue }
                let prevVal = p.value.asNumber, prevOcc = p.occupierId.asString
                let captured = portAttack(p, nation, hull / (fl.ships.asNumber * 100), seconds, enemy)
                if p.value.asNumber != prevVal || p.occupierId.asString != prevOcc { changed = true }
                if !captured { continue }
                let order = s.fleets[id]; order.forwardBaseId = JS(port.provinceId); order.targetId = .null; changed = true
                if cityNameByProv == nil {
                    var m = [String: String]()
                    for pr in r.world.provinces.asArray { m[pr.id.asString] = pr.name.asString }
                    for ci in r.world.cities.asArray { m[ci.provinceId.asString] = ci.name.asString }
                    cityNameByProv = m
                }
                let name = cityNameByProv?[port.provinceId] ?? port.provinceId
                let w = r.world, eid = w.nextEventId.asNumber, e = JS.object()
                e.id = JS(eid); e.day = w.day.clone(); e.kind = JS("system"); e.text = JS("\(fl.name.asString)控制\(name)海港"); e.reason = JS("舰队实际处于港湾内并完成争夺；仅海港控制变化，城市和陆地不随之吞并。")
                w.nextEventId = JS(eid + 1); w.events.push(e); if w.events.length > 160 { w.events.asArray = Array(w.events.asArray.suffix(160)) }
            }
        }
        if changed { revise(r) }
    }
    /// The start state a motion segment's port interval reads.
    struct Segment { let view: Presence; let retreating: [String: Double]; let hulls: [String: Double] }
    static func segment(_ r: JS) -> Segment? {
        guard sea != nil, !fleets(r).isEmpty, Armies.bridge != nil else { return nil }
        var ret = [String: Double](), hulls = [String: Double]()
        if !r.maritime.retreating.isNull { for (k, v) in r.maritime.retreating.objectEntries { ret[k] = v.asNumber } }
        for (k, v) in r.maritime.hulls.objectEntries { hulls[k] = v.asNumber }
        return Segment(view: presence(r), retreating: ret, hulls: hulls)
    }

    // MARK: Fleet commands (fleet-commands47)
    enum Command {
        case halt
        case sail(port: String)
        case sailCell(cell: Int, point: TravelPoint, portId: String?, label: String)
    }
    struct Resolved { let fleet: JS; let travel: JS; let points: [TravelPoint]; let portId: String?; let name: String }
    static func remainingPoints(_ t: ArmyTravel, _ g: TravelGraph) -> [TravelPoint] {
        var points = [g.location(t).point]
        if t.status == .arrived || t.status == .halted { return points }
        func add(_ p: TravelPoint) { if points.last != p { points.append(p) } }
        if let d = t.destination, t.nodes.count == 1 { add(d); return points }
        var s = t
        for leg in t.leg..<(t.nodes.count - 1) { s.leg = leg; guard let part = g.segment(s) else { break }; if leg != t.leg || !t.crossed { add(part.gate) }; add(part.end) }
        return points
    }
    /// v13.0.0/v16.7.0：附带 WeakBox<JS> 缓存同一世界同一 tick 内 preview() 已算出的海上 A* 路径，避免刚 preview 完转手 issue() 又跑一遍全海 A*！
    private static var lastFleetPathCache: (world: WeakBox<JS>, tick: Double, fleetId: String, portId: String, nodes: [Int], distance: Double)?
    private static func pathDistance(_ g: TravelGraph, startPoint: TravelPoint, destination: TravelPoint, nodes: [Int]) -> Double {
        if nodes.count <= 1 { return jsHypot(startPoint.x - destination.x, startPoint.y - destination.y) }
        var d = 0.0
        var prev = startPoint
        for idx in 0..<(nodes.count - 1) {
            let a = nodes[idx], b = nodes[idx + 1]
            let endPt = (idx == nodes.count - 2) ? destination : g.centers[b]
            if let k = g.link(from: a, to: b) {
                let gate = g.gates[k]
                d += jsHypot(prev.x - gate.x, prev.y - gate.y) + jsHypot(gate.x - endPt.x, gate.y - endPt.y)
            } else {
                d += jsHypot(prev.x - endPt.x, prev.y - endPt.y)
            }
            prev = endPt
        }
        return d
    }
    static func resolve(_ r: JS, _ id: String, _ action: Command, heldOverride: Set<String>? = nil, landById: [String: JS]? = nil) -> Result<Resolved, ArmyOrders.Refused> {
        guard let bridge = Armies.bridge else { return .failure(.init(reason: "海陆路网尚未就绪。")) }
        let g = bridge.graph
        guard let fl = fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" }), fl.crew.asNumber > 0 else { return .failure(.init(reason: "舰队不存在或已经失去战斗力。")) }
        let held = heldOverride ?? ContactMotion(graph: g).contacts(bridge.forces(r), bridge.contacts(r), bridge.rules(r)).held
        if held.contains(fleetKey(id)) || (r.maritime.retreating[id].optionalNumber ?? -.infinity) > r.clock.tick.asNumber { return .failure(.init(reason: "舰队正在交锋或脱离战场，普通改令不能取消这段过程。")) }
        let record = r.fleetPositions.records[id], current = bridge.travel(record), at = g.location(current)
        switch action {
        case .halt:
            if current.status == .halted || current.status == .arrived { return .failure(.init(reason: "舰队已经停止航行。")) }
            let t = record.clone(); t.status = JS("halted")
            return .success(Resolved(fleet: fl, travel: t, points: [at.point], portId: nil, name: "当前位置"))
        case .sail(let portId):
            guard let port = sea?.ports.first(where: { $0.id == portId }) else { return .failure(.init(reason: "当前地图不存在这个海港。")) }
            let cellId = port.node * 2 + 1
            guard let cell = g.cell(id: cellId), g.isSea(cell) else { return .failure(.init(reason: "舰队目标必须位于真实海面。")) }
            guard let land = landById?[port.provinceId] ?? r.world.provinces.asArray.first(where: { $0.id.asString == port.provinceId }) else { return .failure(.init(reason: "目标海港所属州不存在。")) }
            let nation = fl.nationId.asString
            if !RunWindow.access(r, nation, land.controller.asString) && !atWar(r, nation, land.controller.asString) { return .failure(.init(reason: "中立国家尚未授予港口通行权。")) }
            let destination = port.center
            if current.status == .moving && current.destination != nil && current.nodes.last == cell && current.destination == destination { return .failure(.init(reason: "舰队正在前往这个精确目标。")) }
            if (current.status == .arrived || current.status == .halted) && at.cell == cell && at.point == destination { return .failure(.init(reason: "舰队已经抵达这个位置。")) }
            let useAStar = !r.regimes.isNull && r.regimes.enabled.isTruthy
            let nowTick = r.clock.tick.asNumber
            let pathNodes: [Int]
            if useAStar, let cached = lastFleetPathCache, cached.world.ref === r, cached.tick == nowTick, cached.fleetId == id, cached.portId == portId {
                pathNodes = cached.nodes
            } else if useAStar {
                guard let cachedNodes = cachedSeaPath(bridge, from: at.cell, to: cell) else { return .failure(.init(reason: "当前海域与目标之间没有相连的水路。")) }
                pathNodes = cachedNodes
            } else {
                guard let path = g.path(from: at.cell, to: cell, allowSea: true, canEnterProvince: { _ in false }, aStar: false) else { return .failure(.init(reason: "当前海域与目标之间没有相连的水路。")) }
                pathNodes = path.nodes
            }
            let t = JS.object()
            t.version = JS(2); t.armyId = JS(id); t.origin = ForceBridge.json(at.point); t.destination = ForceBridge.json(destination)
            t.nodes = .array(pathNodes.map { JS(Int(g.ids[$0])) }); t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false)
            t.status = JS(pathNodes.count == 1 && jsHypot(at.point.x - destination.x, at.point.y - destination.y) == 0 ? "arrived" : "moving")
            let name = (r.world.cities.asArray.first { $0.provinceId.asString == port.provinceId }?.name.asString ?? land.name.asString) + "港"
            return .success(Resolved(fleet: fl, travel: t, points: remainingPoints(bridge.travel(t), g), portId: port.id, name: name))
        case .sailCell(let cell, let destination, let portId, let label):
            guard maySail(r, fleet: fl, portID: portId, cell: cell, bridge: bridge, landById: landById) else {
                return .failure(.init(reason: "泊位不在可通行港区，或目标水域无效。"))
            }
            if current.status == .moving && current.destination != nil && current.nodes.last == cell && jsHypot(current.destination!.x - destination.x, current.destination!.y - destination.y) <= 0.5 {
                return .failure(.init(reason: "舰队正在前往这个水域槽位。"))
            }
            if (current.status == .arrived || current.status == .halted) && at.cell == cell && jsHypot(at.point.x - destination.x, at.point.y - destination.y) <= 1.0 {
                return .failure(.init(reason: "舰队已经抵达这个水域槽位。"))
            }
            let useAStar = !r.regimes.isNull && r.regimes.enabled.isTruthy
            let nowTick = r.clock.tick.asNumber
            let cacheTag = "cell:\(cell)|\(portId ?? "")"
            let pathNodes: [Int]
            if useAStar, let cached = lastFleetPathCache, cached.world.ref === r, cached.tick == nowTick, cached.fleetId == id, cached.portId == cacheTag {
                pathNodes = cached.nodes
            } else if useAStar {
                guard let cachedNodes = cachedSeaPath(bridge, from: at.cell, to: cell) else { return .failure(.init(reason: "当前海域与目标水域之间没有相连的水路。")) }
                pathNodes = cachedNodes
            } else {
                guard let path = g.path(from: at.cell, to: cell, allowSea: true, canEnterProvince: { _ in false }, aStar: false) else { return .failure(.init(reason: "当前海域与目标水域之间没有相连的水路。")) }
                pathNodes = path.nodes
            }
            let t = JS.object()
            t.version = JS(2); t.armyId = JS(id); t.origin = ForceBridge.json(at.point); t.destination = ForceBridge.json(destination)
            t.nodes = .array(pathNodes.map { JS(Int(g.ids[$0])) }); t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false)
            t.status = JS(pathNodes.count == 1 && jsHypot(at.point.x - destination.x, at.point.y - destination.y) <= 0.5 ? "arrived" : "moving")
            return .success(Resolved(fleet: fl, travel: t, points: remainingPoints(bridge.travel(t), g), portId: portId, name: label))
        }
    }
    /// previewFleetCommand47: validity and actual route length（v13.0.0/v39.1.9 App 模式下零 JS 分配直测并缓存路径供 issue() 零重算复用！）.
    static func preview(_ r: JS, _ id: String, _ action: Command, heldOverride: Set<String>? = nil, landById: [String: JS]? = nil) -> (valid: Bool, distance: Double) {
        if !r.regimes.isNull && r.regimes.enabled.isTruthy, let bridge = Armies.bridge, let sea {
            let g = bridge.graph
            switch action {
            case .sail(let portId):
                guard let fl = fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" }), fl.crew.asNumber > 0 else { return (false, 0) }
                if let held = heldOverride, held.contains(fleetKey(id)) { return (false, 0) }
                if (r.maritime.retreating[id].optionalNumber ?? -.infinity) > r.clock.tick.asNumber { return (false, 0) }
                guard let port = sea.ports.first(where: { $0.id == portId }) else { return (false, 0) }
                let cellId = port.node * 2 + 1
                guard let cell = g.cell(id: cellId), g.isSea(cell) else { return (false, 0) }
                guard let land = landById?[port.provinceId] ?? r.world.provinces.asArray.first(where: { $0.id.asString == port.provinceId }) else { return (false, 0) }
                let nation = fl.nationId.asString
                if !RunWindow.access(r, nation, land.controller.asString) && !atWar(r, nation, land.controller.asString) { return (false, 0) }
                let record = r.fleetPositions.records[id], current = bridge.travel(record), at = g.location(current)
                let destination = port.center
                if current.status == .moving && current.destination != nil && current.nodes.last == cell && current.destination == destination { return (false, 0) }
                if (current.status == .arrived || current.status == .halted) && at.cell == cell && at.point == destination { return (false, 0) }
                guard let pathNodes = cachedSeaPath(bridge, from: at.cell, to: cell) else { return (false, 0) }
                let dist = pathDistance(g, startPoint: at.point, destination: destination, nodes: pathNodes)
                lastFleetPathCache = (WeakBox(r), r.clock.tick.asNumber, id, portId, pathNodes, dist)
                return (true, dist)
            case .sailCell(let cell, let destination, let portId, _):
                guard let fl = fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" }),
                      fl.crew.asNumber > 0,
                      maySail(r, fleet: fl, portID: portId, cell: cell, bridge: bridge, landById: landById) else { return (false, 0) }
                if let held = heldOverride, held.contains(fleetKey(id)) { return (false, 0) }
                if (r.maritime.retreating[id].optionalNumber ?? -.infinity) > r.clock.tick.asNumber { return (false, 0) }
                let record = r.fleetPositions.records[id], current = bridge.travel(record), at = g.location(current)
                if current.status == .moving && current.destination != nil && current.nodes.last == cell && jsHypot(current.destination!.x - destination.x, current.destination!.y - destination.y) <= 0.5 { return (false, 0) }
                if (current.status == .arrived || current.status == .halted) && at.cell == cell && jsHypot(at.point.x - destination.x, at.point.y - destination.y) <= 1.0 { return (false, 0) }
                guard let pathNodes = cachedSeaPath(bridge, from: at.cell, to: cell) else { return (false, 0) }
                let dist = pathDistance(g, startPoint: at.point, destination: destination, nodes: pathNodes)
                lastFleetPathCache = (WeakBox(r), r.clock.tick.asNumber, id, "cell:\(cell)|\(portId ?? "")", pathNodes, dist)
                return (true, dist)
            case .halt:
                break
            }
        }
        guard case .success(let v) = resolve(r, id, action, heldOverride: heldOverride, landById: landById) else { return (false, 0) }
        var d = 0.0; for i in 1..<max(1, v.points.count) { d = d + jsHypot(v.points[i].x - v.points[i - 1].x, v.points[i].y - v.points[i - 1].y) }
        return (true, d)
    }

    /// v15.0.0：纯静态海洋航道缓存（公海网格永恒不变，两海格间最优海路首次 A* 后直接 0.0001ms 命中，weak 引用防 ARC 地址复用！）
    private final class WeakBridge { weak var ref: ForceBridge?; init(_ b: ForceBridge) { self.ref = b } }
    private static var seaPathCache: (weakBridge: WeakBridge, map: [UInt64: [Int]])?
    static func cachedSeaPath(_ bridge: ForceBridge, from start: Int, to end: Int) -> [Int]? {
        if seaPathCache?.weakBridge.ref !== bridge { seaPathCache = (WeakBridge(bridge), [:]) }
        let key = (UInt64(UInt32(bitPattern: Int32(start))) << 32) | UInt64(UInt32(bitPattern: Int32(end)))
        if let hit = seaPathCache!.map[key] { return hit.isEmpty ? nil : hit }
        let found = bridge.graph.path(from: start, to: end, allowSea: true, canEnterProvince: { _ in false }, aStar: true)?.nodes ?? []
        if seaPathCache!.map.count >= 4096 { seaPathCache!.map.removeAll(keepingCapacity: true) }
        seaPathCache!.map[key] = found
        return found.isEmpty ? nil : found
    }
    /// Use the same gated A* route and tick speed as sailCell. A straight
    /// line across land is not a safe estimate for either leg of a passage.
    static func passageDays(_ r: JS, _ b: ForceBridge, from: (point: TravelPoint, cell: Int),
                            to: (point: TravelPoint, cell: Int)) -> Double? {
        let daily = speed(r) * 120
        guard daily.isFinite, daily > 0, b.graph.faces.indices.contains(from.cell), b.graph.isSea(from.cell),
              b.graph.faces.indices.contains(to.cell), b.graph.isSea(to.cell),
              let nodes = cachedSeaPath(b,from:from.cell,to:to.cell) else { return nil }
        let d = pathDistance(b.graph,startPoint:from.point,destination:to.point,nodes:nodes)
        let days = (d / daily).rounded(.up)
        return days.isFinite && days >= 0 ? days : nil
    }
    /// issueFleetOrderOwned47.
    @discardableResult
    static func issue(_ r: JS, _ id: String, _ action: Command, player: Bool = false) -> Bool {
        guard case .success(let v) = resolve(r, id, action) else { return false }
        r.fleetPositions.records[id] = v.travel; Vassals.bump(r.fleetPositions)
        let fl = v.fleet
        fl.route = .array(); fl.progress = JS(0); fl.dockId = .null; fl.targetId = v.portId.map { JS($0) } ?? .null
        fl.status = JS(v.travel.status.asString == "moving" ? "sailing" : "anchored")
        if player {
            if UnitKinds.enabled, r.regimes.enabled.isTruthy, !r.navalAutonomy.fleets[id].isNull {
                let row = r.navalAutonomy.fleets[id]
                clearQueue(row)
                row.assignedCell = .null
                row.assignedPortId = .null
                row.activeGoalKind = .null
                row.activeScore = JS(0)
            }
            if !r.voyages.manualFleets.asArray.contains(where: { $0.asString == id }) { r.voyages.manualFleets.push(JS(id)) }
            Vassals.bump(r.voyages)
        }
        var halt = false; if case .halt = action { halt = true }
        Daily.event(r, "order", "\(fl.name.asString)\(halt ? "停止航行" : "驶往" + v.name)", "军令从实际海面位置生效，抵达码头前不提前补粮；不依赖旧港口或城市锚点。")
        return true
    }

    // MARK: Autonomous orders (issueAutonomousNavalOrders47)
    public static func issueAutonomous(_ r: JS) {
        let s = r.navalAutonomy
        guard !s.isNull else { return }
        let now = r.clock.tick.asNumber
        if now == s.lastTick.asNumber { return }
        // App worlds: fleets take their orders once a day on large maps (>=240 provinces) and three times a day on small maps.
        if !r.regimes.isNull && r.regimes.enabled.isTruthy && now > s.lastTick.asNumber {
            let minGap: Double = r.world.provinces.length >= 240 ? 120 : 40
            if now - s.lastTick.asNumber < minGap { return }
        }
        guard let sea, Armies.bridge != nil, !fleets(r).isEmpty else { s.lastTick = JS(now); s.revision = JS(s.revision.asNumber + 1); return }
        let tN = Profile.mark()
        Profile.measure("n.reconcile") { reconcileLandOwners(r) }
        let view = Profile.measure("n.presence") { presence(r) }, space = Armies.space(r)
        var portControlDirty = false
        Profile.since("n.head", tN)
        var landById = [String: JS](), stockById = [String: JS](), portById = [String: Port]()
        var cityNameByProv = [String: String]()
        for p in r.world.provinces.asArray where landById[p.id.asString] == nil { landById[p.id.asString] = p }
        for p in r.world.statecraft.provinces.asArray where stockById[p.provinceId.asString] == nil { stockById[p.provinceId.asString] = p }
        for p in sea.ports where portById[p.id] == nil { portById[p.id] = p }
        for c in r.world.cities.asArray {
            let pid = c.fieldString("provinceId")
            if !pid.isEmpty && cityNameByProv[pid] == nil {
                cityNameByProv[pid] = c.fieldString("name")
            }
        }
        // v16.6.0/v35.0.0：单遍预构建各州驻军国别索引 + 持久化 WorldSoA 位图，消除 safeIn / frontline 中 O(Ports × Armies) 嵌套扫描与强解包！
        let soa = WorldSoA.shared(for: r)
        var holdersByProv = [String: [Int]]()
        for v in space where v.army.status.asString != "retreating" {
            if let pid = v.province?.id.asString, let ni = soa.nationIndex[v.army.nationId.asString] {
                holdersByProv[pid, default: []].append(ni)
            }
        }
        @inline(__always) func hasHostileHolder(_ pid: String, nation: String) -> Bool {
            guard let ni = soa.nationIndex[nation], soa.hasAnyWar[ni] != 0, let present = holdersByProv[pid] else { return false }
            return present.contains { soa.isAtWar(ni, $0) }
        }
        let nations = r.world.nations.asArray.map(\.id.asString)
        @inline(__always) func war(_ id: String) -> Bool { soa.isNationAtWar(id) }
        struct SafePortKey: Hashable { let nation: String; let comp: Int; let low: Bool }
        var byComponent = [Int: [Port]](), safeCache = [SafePortKey: [Port]]()
        func candidatesIn(_ c: Int) -> [Port] { if let v = byComponent[c] { return v }; let v = sea.ports.filter { sea.component($0.node) == c }; byComponent[c] = v; return v }
        func safeIn(_ nation: String, _ c: Int, _ low: Bool) -> [Port] {
            let key = SafePortKey(nation: nation, comp: c, low: low); if let v = safeCache[key] { return v }
            let v = candidatesIn(c).filter { p in
                guard let land = landById[p.provinceId], let stock = stockById[p.provinceId] else { return false }
                return land.controller.asString == nation && land.legalOwner.asString == nation && r.portControl.ports[p.provinceId].occupierId.asString == nation
                    && (!UnitKinds.enabled || !r.regimes.enabled.isTruthy || !r.regimes.blockadedPorts[p.provinceId].isTruthy)
                    && !hasHostileHolder(p.provinceId, nation: nation) && (!low || stock.grain.asNumber > stock.population.asNumber * 10)
            }
            safeCache[key] = v; return v
        }
        let all = fleets(r)
        var fleetOrdinal = [String: Int](minimumCapacity: all.count)
        for (idx, fl) in all.enumerated() where fleetOrdinal[fl.id.asString] == nil { fleetOrdinal[fl.id.asString] = idx }
        if now >= s.nextRoleTick.asNumber {
            var ids = [JS]()
            for n in nations where war(n) {
                let c = view.fleets.filter { $0.fleet.nationId.asString == n }.map { v -> Candidate in
                    let fl = v.fleet, fid = fl.id.asString
                    let home = s.fleets[fid].homePortId.optionalString.flatMap { portById[$0] }, p = home.flatMap { landById[$0.provinceId] }
                    let frontline = p.map { p in hasHostileHolder(p.id.asString, nation: n) || p.neighbors.asArray.contains { nb in guard let nbLand = landById[nb.asString] else { return false }; return soa.isAtWar(n, nbLand.controller.asString) } } ?? false
                    let shipsDenom = max(1.0, fl.ships.asNumber) * 100.0
                    return Candidate(id: fid, ordinal: fleetOrdinal[fid] ?? 0, frontline: frontline, strength: f(r.maritime.hulls[fid].asNumber / shipsDenom))
                }
                ids += attackFleets(c).map { JS($0) }
            }
            let prevIds = r.portControl.attackFleetIds.asArray.map(\.asString)
            let nextIds = ids.map(\.asString)
            if prevIds != nextIds { portControlDirty = true }
            r.portControl.attackFleetIds = .array(ids)
            s.nextRoleTick = JS(now + Double(scheduleTicks))
        }
        let speed = speed(r)
        // 本作海防截击：记录各连通海域当前正在渡海的敌军坐标，供舰队主动出击封堵登陆航道。
        var seaArmiesByComp = [Int: [(nation: String, point: TravelPoint)]]()
        if UnitKinds.enabled, let bridge = Armies.bridge {
            let g = bridge.graph
            for v in space where v.province == nil && v.army.status.asString != "retreating" {
                guard g.faces.indices.contains(v.cell), !v.travel.isNull else { continue }
                let face = Int(g.faces[v.cell])
                let comp = sea.component(face)
                if comp >= 0 {
                    seaArmiesByComp[comp, default: []].append((v.army.nationId.asString, g.location(bridge.travel(v.travel)).point))
                }
            }
        }
        // v15.0.0：单遍预索引现存舰队、手操舰队与各交战国攻城港，消除 116 舰队 × 全量扫描！
        var actualById = [String: Present](minimumCapacity: view.fleets.count)
        for v in view.fleets { actualById[v.fleet.id.asString] = v }
        let manualFleetsSet = Set(r.voyages.manualFleets.asArray.map(\.asString))
        let attackFleetSet = Set(r.portControl.attackFleetIds.asArray.map(\.asString))
        var activeSiegeByNation = [String: Set<String>]()
        for sg in r.occupation.sieges.asArray {
            if let att = sg.attacker.optionalString { activeSiegeByNation[att, default: []].insert(sg.provinceId.asString) }
        }
        // v24.0.0 智能制海与破封锁解围引擎（App 模式）：
        // 检测每个连通海域内遭受敌舰封锁/占领且岛上滞留友军大军的我方港口，计算同海域我方总舰队战力 vs 封锁敌舰战力，
        // 当我方海军具备破封锁实力（单舰或合围 ≥ 0.70× 敌封锁舰力）时，第一时间调集本土/巡弋/护航主力全速驰援破封锁！
        let appNavalGlobal = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        struct BlockadedRescueTarget {
            let port: Port
            let strandedTroops: Double
            let enemyStrength: Double
            let isIsolatedIsland: Bool
        }
        var rescueTargetsByNationComp = [String: [BlockadedRescueTarget]]()
        var friendlyPowerByNationComp = [String: Double]()
        if appNavalGlobal, let bridge = Armies.bridge {
            let geo = ArmyOrders.geography(r, bridge)
            let provIdxById = RunWindow.provinceIndexById(r)
            // 统计每支在役健康舰队按「国|海域」汇总的总战力
            for vf in view.fleets {
                let fid = vf.fleet.id.asString
                let fNat = vf.fleet.nationId.asString
                let comp = sea.component(vf.face)
                guard comp >= 0 else { continue }
                let ships = max(1.0, vf.fleet.ships.asNumber)
                let hullRatio = min(1.0, max(0.15, (r.maritime.hulls[fid].optionalNumber ?? ships * 100.0) / (ships * 100.0)))
                friendlyPowerByNationComp["\(fNat)|\(comp)", default: 0] += ships * hullRatio
            }
            // 按陆地连通分块统计各国驻军总兵力 & 是否有未封锁港
            var troopsByNationFeature = [String: Double]()
            for v in space where v.army.troops.asNumber > 0 && v.army.status.asString != "destroyed" && v.province != nil {
                guard geo.cellFeature.indices.contains(v.cell) else { continue }
                let feat = geo.cellFeature[v.cell]
                guard feat >= 0 else { continue }
                troopsByNationFeature["\(v.army.nationId.asString)|\(feat)", default: 0] += v.army.troops.asNumber
            }
            var portFeatureById = [String: Int]()
            var unblockedCountByNationFeature = [String: Int]()
            for port in sea.ports {
                guard let pIdx = provIdxById[port.provinceId],
                      let tCell = bridge.graph.targetCell(province: pIdx),
                      geo.cellFeature.indices.contains(tCell) else { continue }
                let feat = geo.cellFeature[tCell]
                portFeatureById[port.id] = feat
                let landOwner = landById[port.provinceId]?.controller.asString ?? ""
                guard !landOwner.isEmpty else { continue }
                if !MaritimeWarfare.isPortBlockaded(r, provinceId: port.provinceId, landOwner: landOwner) {
                    unblockedCountByNationFeature["\(landOwner)|\(feat)", default: 0] += 1
                }
            }
            // 收集所有正遭敌舰封锁/夺控的我方港口及其紧迫度
            for port in sea.ports {
                let comp = sea.component(port.node)
                guard comp >= 0, let land = landById[port.provinceId] else { continue }
                let landOwner = land.controller.asString
                guard !landOwner.isEmpty, war(landOwner) else { continue }
                let control = r.portControl.ports[port.provinceId]
                let occ = control.occupierId.optionalString ?? landOwner
                let blockedByState = MaritimeWarfare.isPortBlockaded(r, provinceId: port.provinceId, landOwner: landOwner)
                let occupiedByFoe = (occ != landOwner && soa.isAtWar(landOwner, occ))
                let nearbyEnemyPower: Double = view.fleets.reduce(0.0) { sum, vf in
                    guard sea.component(vf.face) == comp, soa.isAtWar(landOwner, vf.fleet.nationId.asString) else { return sum }
                    let d = jsHypot(vf.point.x - port.center.x, vf.point.y - port.center.y)
                    guard d <= 96.0 else { return sum }
                    let ships = max(1.0, vf.fleet.ships.asNumber)
                    let hr = min(1.0, max(0.15, (r.maritime.hulls[vf.fleet.id.asString].optionalNumber ?? ships * 100.0) / (ships * 100.0)))
                    return sum + ships * hr
                }
                guard blockedByState || occupiedByFoe || nearbyEnemyPower > 0 else { continue }
                let feat = portFeatureById[port.id] ?? -1
                let islandTroops = feat >= 0 ? (troopsByNationFeature["\(landOwner)|\(feat)"] ?? 0) : 0
                let isolated = feat >= 0 && (unblockedCountByNationFeature["\(landOwner)|\(feat)"] ?? 0) == 0
                let target = BlockadedRescueTarget(
                    port: port,
                    strandedTroops: islandTroops,
                    enemyStrength: max(1.0, nearbyEnemyPower),
                    isIsolatedIsland: isolated
                )
                rescueTargetsByNationComp["\(landOwner)|\(comp)", default: []].append(target)
            }
            for k in rescueTargetsByNationComp.keys {
                rescueTargetsByNationComp[k]?.sort { a, b in
                    if a.isIsolatedIsland != b.isIsolatedIsland { return a.isIsolatedIsland }
                    if abs(a.strandedTroops - b.strandedTroops) > 100 { return a.strandedTroops > b.strandedTroops }
                    return a.enemyStrength < b.enemyStrength
                }
            }
        }
        var escortDispatchCursor = [String: Int]()
        let mapScale = r.scale.optionalNumber ?? 1.0
        let provIdxByIdGlobal = appNavalGlobal ? RunWindow.provinceIndexById(r) : [:]
        var occupiedSlotCells = Set<Int>()
        var invalidReservations = Set<String>()
        if appNavalGlobal, let bridge = Armies.bridge {
            observeBerths(r, view: view, bridge: bridge, sea: sea)
            (occupiedSlotCells, invalidReservations) = prepareBerths(
                r, view: view, bridge: bridge, sea: sea, byID: portById,
                manual: manualFleetsSet, soa: soa, now: now)
        }
        let dispatchOrder = appNavalGlobal ? orderedForBerths(all, rows: s.fleets) : all
        for fl in dispatchOrder {
            if CarrierTransit.owns(r,fl) { continue }
            let id = fl.id.asString, nation = fl.nationId.asString, row = s.fleets[id], order = r.portControl.fleets[id]
            let enemy = { (x: String) in atWar(r, nation, x) }, atWarNow = war(nation), actual = actualById[id]
            func note(_ d: String, _ reason: String) { row.decision = JS(d); row.reason = JS(reason) }
            func markDebug(_ stateTag: String, _ roleTag: String, _ tx: Double?, _ ty: Double?, _ lineKind: Int) {
                guard appNavalGlobal else { return }
                row.aiStateTag = JS(stateTag)
                row.aiRoleTag = JS(roleTag)
                if let tx, let ty, tx.isFinite, ty.isFinite {
                    row.aiTargetX = JS(tx); row.aiTargetY = JS(ty); row.aiLineKind = JS(lineKind)
                } else {
                    row.aiTargetX = .null; row.aiTargetY = .null; row.aiLineKind = JS(0)
                }
            }
            func setOrderBool(_ k: String, _ v: Bool) {
                if order[k].isNull || order[k].asBool != v { order[k] = JS(v); portControlDirty = true }
            }
            func clearOrderField(_ k: String) {
                if !order[k].isNull { order[k] = .null; portControlDirty = true }
            }
            func setOrderStr(_ k: String, _ v: String?) {
                if order[k].optionalString != v { order[k] = v.map(JS.init) ?? .null; portControlDirty = true }
            }
            if let fb = order.forwardBaseId.optionalString, r.portControl.ports[fb].occupierId.optionalString != nation { clearOrderField("forwardBaseId") }
            if let t = order.targetId.optionalString, r.portControl.ports[t].isNull || !portTarget(r.portControl.ports[t], nation, enemy) { clearOrderField("targetId") }
            if order.lastWar.asBool && !atWarNow {
                setOrderBool("active", false); clearOrderField("targetId"); clearOrderField("forwardBaseId")
                row.nextTick = JS(now)
                if appNavalGlobal {
                    row.stateLockUntilTick = JS(now); row.activeGoalKind = .null; row.activeScore = JS(0)
                }
            }
            setOrderBool("lastWar", atWarNow)
            guard let actual else {
                note("lost", "舰队已经损失，保留部署历史。"); row.assignedPortId = .null
                if appNavalGlobal { row.assignedCell = .null; clearQueue(row) }
                setOrderBool("active", false); clearOrderField("targetId"); continue
            }
            if manualFleetsSet.contains(id) || !fl.patrol.asBool {
                row.assignedPortId = .null
                if appNavalGlobal { row.assignedCell = .null }
                setOrderBool("active", false); clearOrderField("targetId"); note("manual", "保留玩家军令；恢复自主指挥后再重新评估。"); continue
            }
            if view.held.contains(fleetKey(id)) || (r.maritime.retreating[id].optionalNumber ?? -.infinity) > now { note("busy", "实际海战或撤离尚未结束，保留当前航向。"); continue }
            let moving = r.fleetPositions.records[id].status.asString == "moving", component = sea.component(actual.face)
            let appNaval = appNavalGlobal
            let aiCfg = appNaval ? AIConfig.current : AIConfig.defaultConfig
            let prof = appNaval ? AIProfile.evaluate(r, nationId: nation, soa: soa) : nil
            let maxHull = max(100.0, fl.ships.asNumber * 100.0)
            let curHull = r.maritime.hulls[id].optionalNumber ?? maxHull
            let fleetMetaNow = appNaval ? MaritimeWarfare.fleetMeta(r, fleet: fl) : nil
            let roleTag: String = {
                guard let m = fleetMetaNow else { return "战" }
                if m.mission == .escort || (m.light >= max(2, m.heavy + 1) && m.heavy <= 1) { return "守" }
                return "战"
            }()
            if appNaval, let initMeta = fleetMetaNow, let prof {
                if curHull < maxHull * prof.retreatThreshold && initMeta.mission != .refit && !r.regimes.fleetMeta[id].playerMission.isTruthy {
                    r.regimes.fleetMeta[id].mission = JS("refit")
                }
            }
            let activeMission: MaritimeWarfare.FleetMission = appNaval ? MaritimeWarfare.fleetMeta(r, fleet: fl).mission : .patrol
            let foodLow = fl.food.asNumber < fl.crew.asNumber * (appNaval ? 18 : 30)
            let reserveFood = fl.crew.asNumber * (appNaval ? 12 : 30)
            let refitNeed = appNaval && activeMission == .refit
            let candidates = candidatesIn(component), low = foodLow || refitNeed, safe = safeIn(nation, component, foodLow)
            let assigned = row.assignedPortId.optionalString
            let goal = assigned.flatMap { a in candidates.first { $0.id == a } }
            let goalAttack = goal.map { g in order.targetId.optionalString == g.provinceId && portTarget(r.portControl.ports[g.provinceId], nation, enemy) } ?? false
            let goalHome = goal.map { g in safe.contains { $0.id == g.id } } ?? false
            let rescueList = appNaval ? (rescueTargetsByNationComp["\(nation)|\(component)"] ?? []) : []
            let mySeaPower = appNaval ? (friendlyPowerByNationComp["\(nation)|\(component)"] ?? 0) : 0
            let urgentRescue = appNaval && !low && atWarNow && activeMission != .refit && rescueList.contains { tgt in
                (tgt.isIsolatedIsland && tgt.strandedTroops > 0 && mySeaPower >= tgt.enemyStrength * 0.65)
                    || (mySeaPower >= tgt.enemyStrength * 0.90)
            }
            let alreadyOnRescue = goal.map { g in rescueList.contains { $0.port.id == g.id } } ?? false

            // v39.1.9 根治公海 40 tick「起航→急停→起航」高频抽动死循环：
            // 识别所有合法在途任务（护航/猎杀/拦截/扼峡/炮击无港敌岛/封锁/返港补给/外环巡逻），
            // 在冷却期或最小状态锁未满前严禁中途 halt 覆盖；即便冷却到期，新目标也须高出当前评分 ≥25%（迟滞阈值）才允许切换！
            let activeGoalKind = appNaval ? (row.activeGoalKind.optionalString ?? "") : ""
            let stateLockUntil = appNaval ? (row.stateLockUntilTick.optionalNumber ?? 0) : 0
            let hasValidAppTransit: Bool = {
                guard appNaval, moving, !invalidReservations.contains(id) else { return false }
                switch activeGoalKind {
                case "rescue": return atWarNow && !low
                case "escort", "hunt", "intercept", "strait", "coastal_strike", "blockade", "port_attack":
                    return atWarNow && !low
                case "resupply":
                    return assigned != nil && (low || !atWarNow)
                case "patrol_ring", "staging":
                    return !low
                default:
                    return goalAttack || goalHome
                }
            }()

            if appNaval {
                if (low && activeGoalKind != "resupply") || (urgentRescue && !alreadyOnRescue && activeGoalKind != "rescue") {
                    row.nextTick = JS(now)
                    row.stateLockUntilTick = JS(now)
                }
                if now < row.nextTick.asNumber { continue }
                if moving && hasValidAppTransit && !urgentRescue && !(low && activeGoalKind != "resupply") && now < stateLockUntil {
                    row.nextTick = JS(now + max(60.0, aiCfg.antiJitter.fleetDecisionCooldownTicks * (prof?.decisionIntervalMult ?? 1.0)))
                    continue
                }
            } else {
                if assigned != nil && !goalAttack && !goalHome || low && row.decision.asString != "resupply" || (urgentRescue && !alreadyOnRescue) { row.nextTick = JS(now) }
                if now < row.nextTick.asNumber { continue }
            }

            let decisionGap = appNaval
                ? max(60.0, (aiCfg.antiJitter.fleetDecisionCooldownTicks * (prof?.decisionIntervalMult ?? 1.0)).rounded())
                : Double(scheduleTicks)
            row.nextTick = JS(now + decisionGap)

            if moving && (alreadyOnRescue || (goalHome && !urgentRescue) || (goalAttack && !low) || (appNaval && hasValidAppTransit && !urgentRescue && !(low && activeGoalKind != "resupply")) || (!appNaval && assigned == nil && !low && !urgentRescue)) {
                continue
            }
            if let goal, !moving, goalAttack, !low, view.atPort(goal.id).contains(where: { $0.fleet.id.asString == id }) {
                markDebug("封锁夺港", roleTag, goal.center.x, goal.center.y, 1)
                note("attacking", "已在目标港湾，按实际存在时间争夺海港。"); continue
            }
            if moving {
                guard issue(r, id, .halt) else { continue }
                if appNaval, let old = row.assignedCell.safeOptionalInt, old != actual.cell {
                    occupiedSlotCells.remove(old)
                }
                row.assignedPortId = .null
                if appNaval { row.assignedCell = .null; row.activeGoalKind = .null; row.activeScore = JS(0) }
                clearOrderField("targetId")
            }
            let moored = appNaval ? Armies.bridge.flatMap { exactBerth(row, cell: actual.cell, bridge: $0, sea: sea) } : nil
            func atAnchor(_ p: Port) -> Bool {
                if let moored, p.id != moored { return false }
                if appNaval, let bridge = Armies.bridge {
                    return PortSlotSystem.isWithinBerthTolerance(
                        point: actual.point,
                        cell: actual.cell,
                        port: p,
                        scale: mapScale,
                        harborCells: view.cells[p.id],
                        bridge: bridge,
                        sea: sea
                    )
                }
                return p.node == actual.face && jsHypot(actual.point.x - p.center.x, actual.point.y - p.center.y) <= 1e-8
            }
            func commitLock(_ kind: String, score: Double, slotCell: Int?, tx: Double, ty: Double, stateTag: String, lineKind: Int) {
                guard appNaval else { return }
                clearQueue(row)
                let lockTicks = aiCfg.antiJitter.fleetMinStateDurationTicks
                row.activeGoalKind = JS(kind)
                row.activeScore = JS(score)
                row.stateLockUntilTick = JS(now + lockTicks)
                row.assignedCell = slotCell.map(JS.init) ?? .null
                markDebug(stateTag, roleTag, tx, ty, lineKind)
            }
            @discardableResult
            func start(_ pid: String, _ d: String, _ reason: String, goalKind: String = "port_attack", score: Double = 60.0, preferOuter: Bool = false, stateTag: String = "出海巡弋", lineKind: Int = 1) -> Bool {
                if appNaval, let bridge = Armies.bridge, let port = portById[pid] {
                    let slots = PortSlotSystem.slots(for: pid, bridge: bridge, sea: sea)
                    let slot = PortSlotSystem.allocateSlot(forFleet: id, port: port, preferOuter: preferOuter,
                                                           occupiedCells: &occupiedSlotCells, bridge: bridge, sea: sea)
                    if slot.cell < 0 && !slots.isEmpty {
                        // No path or commitment while waiting. Keep the original time on a retry.
                        if row.queuePortId.optionalString != pid || row.queueSinceTick.isNull {
                            row.queueSinceTick = JS(now)
                        }
                        row.queuePortId = JS(pid)
                        row.queueKind = JS(goalKind)
                        row.assignedPortId = .null
                        row.assignedCell = .null
                        row.activeGoalKind = .null
                        row.activeScore = JS(0)
                        row.nextTick = JS(now + decisionGap)
                        markDebug("等候泊位", roleTag, nil, nil, 0)
                        note("waiting", "该港泊位已满，按到达次序候泊。")
                        return true
                    }
                    let portLabel = (cityNameByProv[port.provinceId] ?? (landById[port.provinceId]?.fieldString("name") ?? pid)) + "海域"
                    func reserve(_ candidate: PortSlotSystem.WaterSlot) -> Bool {
                        guard issue(r, id, .sailCell(cell: candidate.cell, point: candidate.point, portId: pid, label: portLabel)) else {
                            occupiedSlotCells.remove(candidate.cell)
                            return false
                        }
                        row.assignedPortId = JS(pid); row.issuedTick = JS(now)
                        commitLock(goalKind, score: score, slotCell: candidate.cell, tx: candidate.point.x, ty: candidate.point.y,
                                   stateTag: stateTag, lineKind: lineKind)
                        note(d, reason)
                        return true
                    }
                    if slot.cell >= 0 && reserve(slot) { return true }
                    for alt in slots where alt.cell != slot.cell && occupiedSlotCells.insert(alt.cell).inserted {
                        if reserve(alt) { return true }
                    }
                    clearQueue(row)
                    note("no-route", "没有可达泊位，保留当前位置。")
                    row.assignedPortId = .null
                    row.assignedCell = .null
                    row.activeGoalKind = .null
                    row.activeScore = JS.int(0)
                    return false
                }
                issue(r, id, .sail(port: pid)); row.assignedPortId = JS(pid); row.issuedTick = JS(now)
                note(d, reason)
                return true
            }
            func startCoastalCell(_ cell: Int, point: TravelPoint, label: String, decision d: String, reason: String, goalKind: String, score: Double, stateTag: String, lineKind: Int) -> Bool {
                guard appNaval else { return false }
                let ok = issue(r, id, .sailCell(cell: cell, point: point, portId: nil, label: label))
                if ok {
                    occupiedSlotCells.insert(cell)
                    row.assignedPortId = .null; row.issuedTick = JS(now)
                    commitLock(goalKind, score: score, slotCell: cell, tx: point.x, ty: point.y, stateTag: stateTag, lineKind: lineKind)
                    note(d, reason)
                }
                return ok
            }
            let here = safe.first(where: atAnchor)
            if low, let here {
                row.assignedPortId = JS(here.id); clearOrderField("targetId")
                commitLock("resupply", score: 120.0, slotCell: actual.cell, tx: here.center.x, ty: here.center.y, stateTag: refitNeed ? "在港维修" : "泊港补粮", lineKind: 3)
                note("resupply", refitNeed ? "已泊入安全船坞，加速抢修舰体与补员。" : "实际停在安全本国锚点，等待日结从当地粮储补给。"); continue
            }
            let home = candidates.first { $0.id == row.homePortId.optionalString }
            let homeLost = home.map { r.portControl.ports[$0.provinceId].occupierId.asString != nation } ?? false
            let rationNow = Double(ration(fl.crew.asInt)), food = fl.food.asNumber
            let safeSpeed = max(1e-6, speed.isFinite ? speed : 0.08)
            func days(_ d: Double) -> Double { d.isFinite && d >= 0 ? (d / safeSpeed / 120).rounded(.up) : 1e9 }
            // v24.0.0：修复旧版 `.patrol` 巡弋舰队战时被门控在港发呆的缺陷（除显式 `.refit` 修整外，战时全部舰队均可响应破封锁与制海调度）！
            // v39.0.3：读取多路并行跨海护航与岸轰队列，按舰队轮转分派至不同登陆轴线（最多 5 路并发！）
            let activeEscorts: [JS] = appNaval ? activeEscortRequests(r, nation: nation, seaComp: component) : []
            let hasEscortRequest = !activeEscorts.isEmpty
            let missionActive = appNaval && activeMission != .refit
            if !low && atWarNow && (attackFleetSet.contains(id) || homeLost || goalAttack || missionActive || urgentRescue || hasEscortRequest || (UnitKinds.enabled && (seaArmiesByComp[component]?.contains { enemy($0.nation) } ?? false))) {
                func tryBreakStrandedBlockade() -> Bool {
                    guard appNaval, !rescueList.isEmpty else { return false }
                    for tgt in rescueList {
                        // 我方同海域总舰力至少达敌封锁舰力 65%（单舰或合围可破封锁）才出击，避免零星炮舰白送
                        guard mySeaPower >= tgt.enemyStrength * 0.65 else { continue }
                        let port = tgt.port
                        let rescueScore = tgt.strandedTroops > 0 ? 108.0 : 102.0
                        if atAnchor(port) {
                            setOrderStr("targetId", port.provinceId)
                            row.assignedPortId = JS(port.id)
                            commitLock("rescue", score: rescueScore, slotCell: actual.cell, tx: port.center.x, ty: port.center.y, stateTag: "破封决战", lineKind: 2)
                            note("attacking", tgt.strandedTroops > 0 ? "就地决战破除敌舰封锁，打通孤岛大军跨海航道！" : "正在本国海港清剿封锁敌舰，重夺制海权。")
                            return true
                        }
                        let p = preview(r, id, .sail(port: port.id), heldOverride: view.held, landById: landById)
                        if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood * 0.6 {
                            if start(port.id, "attacking", tgt.strandedTroops > 0 ? "孤岛大军受困，主力舰队全速驰援破除敌舰封锁！" : "集结舰队驰援遭封锁本国海港，强行破除海上封锁。", goalKind: "rescue", score: rescueScore, preferOuter: true, stateTag: "驰援破封", lineKind: 2) {
                                setOrderStr("targetId", port.provinceId)
                                return true
                            }
                        }
                    }
                    return false
                }
                func tryIntercept() -> Bool {
                    guard UnitKinds.enabled, let threats = seaArmiesByComp[component]?.filter({ enemy($0.nation) }), !threats.isEmpty else { return false }
                    // v15.0.0：先按欧氏距离预排候选港，仅对最近的 3 座港口跑海路 A*（单舰队 40× A* → 1–3×！）
                    var ranked = [(port: Port, df: Double)]()
                    for port in candidates {
                        let landCtrl = landById[port.provinceId]?.controller.asString ?? ""
                        guard landCtrl == nation || enemy(landCtrl) else { continue }
                        let df = threats.reduce(Double.infinity) { min($0, jsHypot(port.center.x - $1.point.x, port.center.y - $1.point.y)) }
                        ranked.append((port, df))
                    }
                    ranked.sort { $0.df < $1.df }
                    var intercept: (port: Port, distToFoe: Double, sailDist: Double)?
                    for cand in ranked.prefix(3) {
                        if atAnchor(cand.port) { intercept = (cand.port, cand.df, 0); break }
                        let p = preview(r, id, .sail(port: cand.port.id), heldOverride: view.held, landById: landById)
                        if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood {
                            intercept = (cand.port, cand.df, p.distance)
                            break
                        }
                    }
                    guard let intercept else { return false }
                    if atAnchor(intercept.port) {
                        order.targetId = enemy(landById[intercept.port.provinceId]?.controller.asString ?? "") ? JS(intercept.port.provinceId) : .null; portControlDirty = true
                        row.assignedPortId = JS(intercept.port.id)
                        commitLock("intercept", score: 86.0, slotCell: actual.cell, tx: intercept.port.center.x, ty: intercept.port.center.y, stateTag: "截击守口", lineKind: 1)
                        note("attacking", activeMission == .raid ? "破交伏击敌方跨海运兵船队。" : "守株待兔，在敌军渡海登陆口截击。")
                        return true
                    }
                    if start(intercept.port.id, "attacking", activeMission == .raid ? "奉破交令全速截杀敌跨海运兵船队。" : "敌军渡海来犯，沿真实海路驰援截击登陆航道。", goalKind: "intercept", score: 86.0, preferOuter: true, stateTag: "截击运兵", lineKind: 1) {
                        order.targetId = enemy(landById[intercept.port.provinceId]?.controller.asString ?? "") ? JS(intercept.port.provinceId) : .null; portControlDirty = true
                        return true
                    }
                    return false
                }
                func tryEscort() -> Bool {
                    guard UnitKinds.enabled else { return false }
                    if let convoys = seaArmiesByComp[component]?.filter({ $0.nation == nation }), !convoys.isEmpty {
                        var ranked = [(port: Port, df: Double)]()
                        for port in candidates {
                            let df = convoys.reduce(Double.infinity) { min($0, jsHypot(port.center.x - $1.point.x, port.center.y - $1.point.y)) }
                            ranked.append((port, df))
                        }
                        ranked.sort { $0.df < $1.df }
                        var escortPick: (port: Port, distToConvoy: Double)?
                        for cand in ranked.prefix(3) {
                            if atAnchor(cand.port) { escortPick = (cand.port, cand.df); break }
                            let p = preview(r, id, .sail(port: cand.port.id), heldOverride: view.held, landById: landById)
                            if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood {
                                escortPick = (cand.port, cand.df)
                                break
                            }
                        }
                        if let escortPick {
                            if atAnchor(escortPick.port) {
                                order.targetId = enemy(landById[escortPick.port.provinceId]?.controller.asString ?? "") ? JS(escortPick.port.provinceId) : .null; portControlDirty = true
                                row.assignedPortId = JS(escortPick.port.id)
                                commitLock("escort", score: 98.0, slotCell: actual.cell, tx: escortPick.port.center.x, ty: escortPick.port.center.y, stateTag: "伴随护航", lineKind: 2)
                                note("guarding", "在渡海航道锚位护航己方运兵船队与两栖登陆。")
                                return true
                            }
                            if start(escortPick.port.id, "guarding", "驰往渡海航道为己方运兵船队护航并提供岸轰支援。", goalKind: "escort", score: 98.0, preferOuter: true, stateTag: "伴随护航", lineKind: 2) {
                                order.targetId = enemy(landById[escortPick.port.provinceId]?.controller.asString ?? "") ? JS(escortPick.port.provinceId) : .null; portControlDirty = true
                                return true
                            }
                        }
                    }
                    // v39.0.3：轮转分派多支舰队分别护航与岸轰不同登陆轴线（上海/广州/香港/青岛等同步推进）
                    if hasEscortRequest {
                        let ck = "\(nation)|\(component)"
                        let baseSlot = escortDispatchCursor[ck] ?? 0
                        for offset in 0..<activeEscorts.count {
                            let req = activeEscorts[(baseSlot + offset) % activeEscorts.count]
                            let reqTargetPid = req.targetProvId.optionalString ?? ""
                            let reqEmbarkPid = req.embarkProvId.optionalString ?? ""
                            if let pickPort = candidates.first(where: { $0.provinceId == reqTargetPid })
                                ?? candidates.first(where: { $0.provinceId == reqEmbarkPid }) {
                                let isHostileTarget = enemy(landById[pickPort.provinceId]?.controller.asString ?? "")
                                if atAnchor(pickPort) {
                                    order.targetId = isHostileTarget ? JS(pickPort.provinceId) : .null; portControlDirty = true
                                    row.assignedPortId = JS(pickPort.id)
                                    escortDispatchCursor[ck] = baseSlot + offset + 1
                                    commitLock("escort", score: 92.0, slotCell: actual.cell, tx: pickPort.center.x, ty: pickPort.center.y, stateTag: "护航压制", lineKind: 2)
                                    note("guarding", isHostileTarget ? "已就位目标敌港外海，压制岸防并掩护陆军抢滩登陆！" : "已就位于陆军渡海护航锚位，清剿敌舰掩护启航。")
                                    return true
                                }
                                let p = preview(r, id, .sail(port: pickPort.id), heldOverride: view.held, landById: landById)
                                if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood * 0.65 {
                                    order.targetId = isHostileTarget ? JS(pickPort.provinceId) : .null; portControlDirty = true
                                    escortDispatchCursor[ck] = baseSlot + offset + 1
                                    start(pickPort.id, "guarding", isHostileTarget ? "奉联合作战令全速驰往目标敌港夺港并实施岸轰支援！" : "奉陆军渡海护航请求，全速前出夺取航道制海权！", goalKind: "escort", score: 92.0, preferOuter: true, stateTag: "护航中", lineKind: 2)
                                    return true
                                }
                            } else if appNaval, let bridge = Armies.bridge, let tIdx = provIdxByIdGlobal[reqTargetPid],
                                      let coastal = PortSlotSystem.resolveCoastalWaterCell(provinceIndex: tIdx, seaComponent: component, near: actual.point, occupiedCells: occupiedSlotCells, bridge: bridge, sea: sea) {
                                let label = (landById[reqTargetPid]?.name.asString ?? reqTargetPid) + "近海"
                                if actual.cell == coastal.cell || jsHypot(actual.point.x - coastal.point.x, actual.point.y - coastal.point.y) <= aiCfg.portSlots.berthArrivalTolerance * mapScale {
                                    clearOrderField("targetId")
                                    escortDispatchCursor[ck] = baseSlot + offset + 1
                                    commitLock("escort", score: 90.0, slotCell: actual.cell, tx: coastal.point.x, ty: coastal.point.y, stateTag: "滩头掩护", lineKind: 2)
                                    note("guarding", "已就位无港敌岛近海，压制守军并掩护陆军抢滩登陆！")
                                    return true
                                }
                                let p = preview(r, id, .sailCell(cell: coastal.cell, point: coastal.point, portId: nil, label: label), heldOverride: view.held, landById: landById)
                                if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood * 0.65 {
                                    clearOrderField("targetId")
                                    escortDispatchCursor[ck] = baseSlot + offset + 1
                                    if startCoastalCell(coastal.cell, point: coastal.point, label: label, decision: "guarding", reason: "驰赴无港敌岛近海掩护陆军抢滩与岸轰压制！", goalKind: "escort", score: 90.0, stateTag: "护航抢滩", lineKind: 2) {
                                        return true
                                    }
                                }
                            }
                        }
                    }
                    return false
                }
                func tryPortAttack() -> Bool {
                    var best: (port: Port, control: JS, distance: Double)?
                    var blockedHomes = [Port]()
                    var enemyPorts = [Port]()
                    for port in candidates {
                        let control = r.portControl.ports[port.provinceId]
                        let isBlockedHome = appNaval && control.landOwnerId.asString == nation && MaritimeWarfare.isPortBlockaded(r, provinceId: port.provinceId, landOwner: nation)
                        if isBlockedHome {
                            blockedHomes.append(port)
                        } else if portTarget(control, nation, enemy) {
                            enemyPorts.append(port)
                        }
                    }
                    let px = actual.point.x, py = actual.point.y
                    let portCap = appNaval ? 6 : 12
                    if blockedHomes.count > 4 {
                        blockedHomes.sort { jsHypot($0.center.x - px, $0.center.y - py) < jsHypot($1.center.x - px, $1.center.y - py) }
                        blockedHomes = Array(blockedHomes.prefix(4))
                    }
                    if enemyPorts.count > portCap {
                        enemyPorts.sort { jsHypot($0.center.x - px, $0.center.y - py) < jsHypot($1.center.x - px, $1.center.y - py) }
                        enemyPorts = Array(enemyPorts.prefix(portCap))
                    }
                    let rankedPorts = blockedHomes + enemyPorts
                    for port in rankedPorts {
                        let control = r.portControl.ports[port.provinceId]
                        var row0: (port: Port, control: JS, distance: Double)?
                        if atAnchor(port) { row0 = (port, control, 0) }
                        else { let p = preview(r, id, .sail(port: port.id), heldOverride: view.held, landById: landById); if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood { row0 = (port, control, p.distance) } }
                        guard let c = row0 else { continue }
                        func rankOf(_ x: (port: Port, control: JS, distance: Double)) -> Int {
                            if x.control.landOwnerId.asString == nation { return activeMission == .blockade ? 1 : 0 }
                            if activeMission == .blockade {
                                let already = MaritimeWarfare.isPortBlockaded(r, provinceId: x.port.provinceId, landOwner: x.control.landOwnerId.optionalString)
                                return already ? 2 : 0
                            }
                            if UnitKinds.enabled && view.atPort(x.port.id).contains(where: { enemy($0.fleet.nationId.asString) }) { return 1 }
                            return UnitKinds.enabled ? 2 : 1
                        }
                        let rank = rankOf(c), bestRank = best.map(rankOf) ?? 3
                        if let prev = best {
                            if rank < bestRank || (rank == bestRank && c.distance < prev.distance) { best = c }
                        } else {
                            best = c
                        }
                    }
                    guard let best else { return false }
                    let isHomeRelieve = best.control.landOwnerId.asString == nation
                    let paKind = isHomeRelieve ? "rescue" : (activeMission == .blockade ? "blockade" : "port_attack")
                    let paScore = isHomeRelieve ? 96.0 : 72.0
                    let paTag = isHomeRelieve ? "驰援本港" : (activeMission == .blockade ? "封锁敌港" : "攻夺敌港")
                    if atAnchor(best.port) {
                        setOrderStr("targetId", best.port.provinceId)
                        row.assignedPortId = JS(best.port.id)
                        commitLock(paKind, score: paScore, slotCell: actual.cell, tx: best.port.center.x, ty: best.port.center.y, stateTag: paTag, lineKind: 1)
                        note("attacking", activeMission == .blockade ? "死锁敌港外海，切断海运并截夺海贸岁入。" : "在实际敌港等待争夺完成。")
                        return true
                    }
                    if start(best.port.id, "attacking", isHomeRelieve ? "驰援本国受困海港，破除敌舰封锁。" : (activeMission == .blockade ? "奉封锁令抵近敌港实施海上封锁。" : "前往可在余粮范围内抵达的敌港。"), goalKind: paKind, score: paScore, preferOuter: true, stateTag: paTag, lineKind: 1) {
                        setOrderStr("targetId", best.port.provinceId)
                        return true
                    }
                    return false
                }
                func tryHuntFleet() -> Bool {
                    guard appNaval else { return false }
                    let enemyFleets = view.fleets.filter {
                        $0.fleet.id.asString != id && enemy($0.fleet.nationId.asString) && sea.component($0.face) == component
                    }
                    guard !enemyFleets.isEmpty else { return false }
                    var ranked = [(port: Port, de: Double)]()
                    for port in candidates {
                        let landCtrl = landById[port.provinceId]?.controller.asString ?? ""
                        guard landCtrl == nation || enemy(landCtrl) || RunWindow.access(r, nation, landCtrl) else { continue }
                        let de = enemyFleets.reduce(Double.infinity) { min($0, jsHypot(port.center.x - $1.point.x, port.center.y - $1.point.y)) }
                        // v24.0.0：放宽主力寻歼半径（130 → 460），对正封锁我方海港的敌舰全海域追踪！
                        let maxRange: Double = (landCtrl == nation) ? 900.0 : 460.0
                        guard de <= maxRange else { continue }
                        ranked.append((port, de))
                    }
                    ranked.sort { $0.de < $1.de }
                    var bestPick: (port: Port, distToEnemy: Double)?
                    for cand in ranked.prefix(3) {
                        if atAnchor(cand.port) { bestPick = (cand.port, cand.de); break }
                        let p = preview(r, id, .sail(port: cand.port.id), heldOverride: view.held, landById: landById)
                        if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood {
                            bestPick = (cand.port, cand.de)
                            break
                        }
                    }
                    guard let bestPick else { return false }
                    if atAnchor(bestPick.port) {
                        order.targetId = enemy(landById[bestPick.port.provinceId]?.controller.asString ?? "") ? JS(bestPick.port.provinceId) : .null; portControlDirty = true
                        row.assignedPortId = JS(bestPick.port.id)
                        commitLock("hunt", score: 68.0, slotCell: actual.cell, tx: bestPick.port.center.x, ty: bestPick.port.center.y, stateTag: "战区寻歼", lineKind: 1)
                        note("attacking", "巡弋战区主动寻歼敌国主力舰队。")
                        return true
                    }
                    if start(bestPick.port.id, "attacking", "主动出击猎杀同海域敌国主力舰队，争夺制海权。", goalKind: "hunt", score: 68.0, preferOuter: true, stateTag: "出击寻歼", lineKind: 1) {
                        order.targetId = enemy(landById[bestPick.port.provinceId]?.controller.asString ?? "") ? JS(bestPick.port.provinceId) : .null; portControlDirty = true
                        return true
                    }
                    return false
                }
                func tryShoreSupport() -> Bool {
                    guard appNaval, let activeSiegePids = activeSiegeByNation[nation], !activeSiegePids.isEmpty else { return false }
                    var bestPort: (port: Port, dist: Double)?
                    for port in candidates where activeSiegePids.contains(port.provinceId) {
                        if atAnchor(port) { bestPort = (port, 0); break }
                        let p = preview(r, id, .sail(port: port.id), heldOverride: view.held, landById: landById)
                        if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood {
                            if let prev = bestPort { if p.distance < prev.dist { bestPort = (port, p.distance) } }
                            else { bestPort = (port, p.distance) }
                        }
                    }
                    guard let bestPort else { return false }
                    if atAnchor(bestPort.port) {
                        order.targetId = JS(bestPort.port.provinceId); portControlDirty = true
                        row.assignedPortId = JS(bestPort.port.id)
                        commitLock("coastal_strike", score: 78.0, slotCell: actual.cell, tx: bestPort.port.center.x, ty: bestPort.port.center.y, stateTag: "舰炮岸轰", lineKind: 1)
                        note("attacking", "近海舰炮岸轰，强力支援己方陆军破城！")
                        return true
                    }
                    if start(bestPort.port.id, "attacking", "驰赴友军沿海围城战区，实施近海舰炮岸轰支援。", goalKind: "coastal_strike", score: 78.0, preferOuter: true, stateTag: "驰援岸轰", lineKind: 1) {
                        order.targetId = JS(bestPort.port.provinceId); portControlDirty = true
                        return true
                    }
                    return false
                }
                func tryContestStrategicStrait() -> Bool {
                    guard appNaval else { return false }
                    let mSnap = MaritimeTerritory.evaluate(r)
                    let hotStraits = mSnap.straits.filter { st in
                        st.contested || (st.controllerId != nil && enemy(st.controllerId!))
                    }
                    guard !hotStraits.isEmpty else { return false }
                    var ranked = [(port: Port, dist: Double, straitName: String)]()
                    for port in candidates {
                        let landCtrl = landById[port.provinceId]?.controller.asString ?? ""
                        guard landCtrl == nation || enemy(landCtrl) || RunWindow.access(r, nation, landCtrl) else { continue }
                        for st in hotStraits {
                            let d = jsHypot(port.center.x - st.x, port.center.y - st.y)
                            if d <= 165.0 {
                                ranked.append((port, d, st.name))
                            }
                        }
                    }
                    guard !ranked.isEmpty else { return false }
                    ranked.sort { $0.dist < $1.dist }
                    for cand in ranked.prefix(3) {
                        if atAnchor(cand.port) {
                            order.targetId = enemy(landById[cand.port.provinceId]?.controller.asString ?? "") ? JS(cand.port.provinceId) : .null; portControlDirty = true
                            row.assignedPortId = JS(cand.port.id)
                            note("attacking", "扼守\(cand.straitName)咽喉航道，争夺海峡制海权并掩护两栖通道。")
                            return true
                        }
                        let p = preview(r, id, .sail(port: cand.port.id), heldOverride: view.held, landById: landById)
                        if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood {
                            order.targetId = enemy(landById[cand.port.provinceId]?.controller.asString ?? "") ? JS(cand.port.provinceId) : .null; portControlDirty = true
                            start(cand.port.id, "attacking", "特遣舰队驰赴\(cand.straitName)，争夺战略海峡控制权并掩护两栖登陆。")
                            return true
                        }
                    }
                    return false
                }
                func tryStagingEscort() -> Bool {
                    guard appNaval, !r.regimes.navalStaging.isNull else { return false }
                    let st = r.regimes.navalStaging[nation]
                    guard !st.isNull else { return false }
                    if let untilDay = st.untilDay.safeOptionalInt, r.world.day.asInt > untilDay { return false }
                    guard let tpId = st.targetPortId.optionalString,
                          let tp = candidates.first(where: { $0.id == tpId }),
                          let tCtrl = landById[tp.provinceId]?.controller.optionalString,
                          enemy(tCtrl) else { return false }
                    let preferredFleet = st.fleetId.optionalString
                    guard preferredFleet == nil || preferredFleet == id || activeMission == .escort else { return false }
                    if atAnchor(tp) {
                        setOrderStr("targetId", tp.provinceId)
                        row.assignedPortId = JS(tp.id)
                        note("attacking", "特遣舰队已抵目标近海，实施制海封锁与两栖登陆护航。")
                        return true
                    }
                    let p = preview(r, id, .sail(port: tp.id), heldOverride: view.held, landById: landById)
                    if p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood * 0.6 {
                        if start(tp.id, "attacking", "依战前两栖筹备令驰赴敌港外海，夺取制海权并掩护陆军抢滩登陆。", goalKind: "staging", score: 88.0, preferOuter: true, stateTag: "两栖前出", lineKind: 2) {
                            setOrderStr("targetId", tp.provinceId)
                            return true
                        }
                    }
                    return false
                }
                func tryCoastalEnemyStrike() -> Bool {
                    guard appNaval, let bridge = Armies.bridge, let myNi = soa.nationIndex[nation] else { return false }
                    let dayNow = r.world.day.asInt
                    var bestTarget: (cell: Int, pt: TravelPoint, label: String, score: Double)?
                    for pi in 0..<soa.provinceCount {
                        let ci = Int(soa.provController[pi])
                        guard ci >= 0 && ci < soa.nationCount && soa.isAtWar(myNi, ci) else { continue }
                        let pid = soa.provIds[pi]
                        guard let land = landById[pid] else { continue }
                        guard let coastal = PortSlotSystem.resolveCoastalWaterCell(
                            provinceIndex: pi,
                            seaComponent: component,
                            near: actual.point,
                            occupiedCells: occupiedSlotCells,
                            bridge: bridge,
                            sea: sea
                        ) else { continue }
                        let dist = jsHypot(coastal.point.x - actual.point.x, coastal.point.y - actual.point.y)
                        var baseScore = max(15.0, 95.0 - dist * 0.12) * (prof?.seaControlWeight ?? 1.0)
                        if activeSiegeByNation[nation]?.contains(pid) == true { baseScore += 35.0 }
                        if let prof {
                            baseScore = AIProfile.noisyUtility(baseScore: baseScore, profile: prof, seedKey: "\(id)|coast|\(pid)", day: dayNow)
                        }
                        if bestTarget == nil || baseScore > bestTarget!.score || (baseScore == bestTarget!.score && coastal.cell < bestTarget!.cell) {
                            bestTarget = (coastal.cell, coastal.point, land.name.asString + "近海", baseScore)
                        }
                    }
                    guard let best = bestTarget else { return false }
                    if actual.cell == best.cell || jsHypot(actual.point.x - best.pt.x, actual.point.y - best.pt.y) <= aiCfg.portSlots.berthArrivalTolerance * mapScale {
                        commitLock("coastal_strike", score: best.score, slotCell: actual.cell, tx: best.pt.x, ty: best.pt.y, stateTag: "近海炮击", lineKind: 1)
                        note("attacking", "已在敌方沿海阵地外海实施封锁与舰炮火力压制！")
                        return true
                    }
                    let p = preview(r, id, .sailCell(cell: best.cell, point: best.pt, portId: nil, label: best.label), heldOverride: view.held, landById: landById)
                    guard p.valid && food >= rationNow * (days(p.distance) + 3) + reserveFood * 0.7 else { return false }
                    clearOrderField("targetId")
                    return startCoastalCell(best.cell, point: best.pt, label: best.label, decision: "attacking", reason: "主力舰队前出敌方沿海岛屿近海封锁并实施炮击支援！", goalKind: "coastal_strike", score: best.score, stateTag: "封锁炮击", lineKind: 1)
                }
                let dispatched: Bool
                switch activeMission {
                case .escort:   dispatched = tryBreakStrandedBlockade() || tryStagingEscort() || tryEscort() || tryContestStrategicStrait() || tryShoreSupport() || tryIntercept() || tryPortAttack() || tryCoastalEnemyStrike()
                case .blockade: dispatched = tryBreakStrandedBlockade() || tryStagingEscort() || tryPortAttack() || tryCoastalEnemyStrike() || tryContestStrategicStrait() || tryShoreSupport() || tryIntercept() || tryEscort()
                case .raid:     dispatched = tryBreakStrandedBlockade() || tryIntercept() || tryHuntFleet() || tryPortAttack() || tryCoastalEnemyStrike() || tryEscort()
                case .patrol, .refit: dispatched = tryBreakStrandedBlockade() || tryStagingEscort() || tryIntercept() || tryContestStrategicStrait() || tryHuntFleet() || tryShoreSupport() || tryEscort() || tryPortAttack() || tryCoastalEnemyStrike()
                }
                if dispatched { continue }
            }
            // v38.4.5 和平期战前前沿港待命（如九一八后日本帝国海军第三舰队提前进驻佐世保/旅大/台北前沿军港备战东海）
            if !low && !atWarNow && appNaval && !r.regimes.navalStaging.isNull {
                let st = r.regimes.navalStaging[nation]
                if !st.isNull,
                   (st.untilDay.safeOptionalInt ?? Int.max) >= r.world.day.asInt,
                   (st.fleetId.optionalString == nil || st.fleetId.optionalString == id),
                   let fpId = st.forwardPortId.optionalString,
                   let fp = safe.first(where: { $0.id == fpId }) {
                    if !order.targetId.isNull { order.targetId = .null; portControlDirty = true }
                    if atAnchor(fp) {
                        row.assignedPortId = JS(fp.id)
                        note("guarding", "特遣舰队已按战前部署进驻前沿军港待命，随时支援两栖作战。")
                        continue
                    }
                    let p = preview(r, id, .sail(port: fp.id), heldOverride: view.held, landById: landById)
                    if p.valid && food >= rationNow * (days(p.distance) + 3) {
                        start(fp.id, "guarding", "奉战前海权集结令移驻前沿军港，为近海两栖行动预先布势。")
                        continue
                    }
                }
            }
            var available = [(port: Port, distance: Double)]()
            let safePool: [Port]
            let safeCap = appNaval ? (low ? 4 : 5) : (low ? 8 : 12)
            if safe.count > safeCap {
                let px = actual.point.x, py = actual.point.y
                safePool = Array(safe.sorted {
                    jsHypot($0.center.x - px, $0.center.y - py) < jsHypot($1.center.x - px, $1.center.y - py)
                }.prefix(safeCap))
            } else {
                safePool = safe
            }
            for port in safePool {
                if atAnchor(port) { available.append((port, 0)); continue }
                let p = preview(r, id, .sail(port: port.id), heldOverride: view.held, landById: landById)
                if p.valid && (low || food >= rationNow * (days(p.distance) + 3)) { available.append((port, p.distance)) }
            }
            var chosen: (port: Port, distance: Double)?
            if appNaval, let pid = row.queuePortId.optionalString,
               let retained = available.first(where: { $0.port.id == pid }) {
                chosen = retained
            } else if low { chosen = available.enumerated().sorted { $0.element.distance != $1.element.distance ? $0.element.distance < $1.element.distance : $0.offset < $1.offset }.first?.element }
            else {
                let rows = idleWeights(available.map { v in
                    IdleRow(id: v.port.id, present: view.atPort(v.port.id).filter { $0.fleet.nationId.asString == nation }.count,
                            assigned: view.fleets.filter { o in
                                let other = o.fleet, oid = other.id.asString
                                return other.nationId.asString == nation && other.patrol.asBool && !manualFleetsSet.contains(oid) && !view.held.contains(fleetKey(oid))
                                    && !((r.maritime.retreating[oid].optionalNumber ?? -.infinity) > now) && s.fleets[oid].decision.asString == "guarding" && s.fleets[oid].assignedPortId.optionalString == v.port.id
                            }.count)
                }, war: atWarNow, preferred: assigned, current: here?.id, home: row.homePortId.optionalString)
                let pick = chooseIdle(rows) { draw(s) }
                chosen = available.first { $0.port.id == pick?.id }
            }
            if !order.targetId.isNull { order.targetId = .null; portControlDirty = true }
            guard let chosen else {
                if appNaval { clearQueue(row); row.assignedCell = .null; row.activeGoalKind = .null; row.activeScore = JS(0) }
                row.assignedPortId = .null; note("no-route", low ? "同一海域没有有余粮且可达的安全本国海港；保留实际位置。" : "当前没有满足海路与余粮条件的敌港或本国驻泊港。"); continue }
            row.nextTick = JS(now + (idleDelay(atWarNow) { draw(s) } * Double(scheduleTicks)).rounded(.up))
            if atAnchor(chosen.port) {
                row.assignedPortId = JS(chosen.port.id)
                commitLock(low ? "resupply" : "patrol_ring", score: low ? 115.0 : 40.0, slotCell: actual.cell, tx: chosen.port.center.x, ty: chosen.port.center.y, stateTag: low ? "撤退维修" : "外环警戒", lineKind: low ? 3 : 2)
                note(low ? "resupply" : "guarding", low ? "等待实际日粮补给。" : (appNaval ? "在本国港口外环槽位警戒巡防。" : "在本国锚点驻防。"))
            } else {
                start(chosen.port.id, low ? "resupply" : "guarding", low ? "余粮不足，沿真实海路返回最近可补粮港口。" : (appNaval ? "按港口双环槽位前往外环警戒泊位驻防。" : "按原作港口拥挤权重重新部署。"), goalKind: low ? "resupply" : "patrol_ring", score: low ? 115.0 : 40.0, preferOuter: !low, stateTag: low ? "撤退维修" : "外环警戒", lineKind: low ? 3 : 2)
            }
        }
        if portControlDirty { revise(r) }
        s.lastTick = JS(now); s.revision = JS(s.revision.asNumber + 1)
    }

    // MARK: Daily rations (settleFleetFood47 — v13.0.0 全索引预建消除 O(F × A + F × Ports))
    public static func settleFleetFood(_ r: JS) {
        guard let sea, Armies.bridge != nil else { return }
        let all = fleets(r), landById = reconciledLand(r)
        let appMode = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        let day = r.world.day.asInt
        let due = all.filter { $0.fieldString("status") != "lost" && (!appMode || $0.lastRationDay.safeOptionalInt != day) }
        guard !due.isEmpty else { return }
        let view = presence(r), space = Armies.space(r)
        var presentById = [String: Present](minimumCapacity: view.fleets.count)
        for v in view.fleets { presentById[v.fleet.id.asString] = v }
        // Index current occupiers in sea.ports order, not legal owners. A
        // captured harbour still needs every forward-port and berth check.
        var portsByNode = [Int: [Port]](), portsByNation = [String: [Port]]()
        var portProvinces = Set<String>()
        for p in sea.ports {
            portProvinces.insert(p.provinceId)
            if appMode {
                if let nation = r.portControl.ports[p.provinceId].occupierId.optionalString {
                    portsByNation[nation, default: []].append(p)
                }
            } else { portsByNode[p.node, default: []].append(p) }
        }
        var stockById = [String: JS](minimumCapacity: portProvinces.count)
        for st in r.world.statecraft.provinces.asArray {
            let id = st.fieldString("provinceId")
            if portProvinces.contains(id) { stockById[id] = st }
        }
        var holdersByProv = [String: [String]]()
        for v in space where v.army.fieldString("status") != "retreating" {
            if let pid = v.province?.fieldString("id"), portProvinces.contains(pid) {
                holdersByProv[pid, default: []].append(v.army.fieldString("nationId"))
            }
        }
        var warPairs = Set<String>()
        for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
            let a = rel.a.asString, b = rel.b.asString
            warPairs.insert(a + "|" + b); warPairs.insert(b + "|" + a)
        }
        let nowTick = r.clock.tick.asNumber
        let mapScale = r.scale.optionalNumber ?? 1.0
        for fl in due {
            let id = fl.id.asString, nation = fl.nationId.asString, travel = r.fleetPositions.records[id]
            guard let at = presentById[id] else { continue }
            var port: Port?
            let st = travel.status.asString
            if (st == "arrived" || st == "halted") && !view.held.contains(fleetKey(id)) && !((r.maritime.retreating[id].optionalNumber ?? -.infinity) > nowTick) {
                let candidatePorts: [Port]
                if appMode, let bridge = Armies.bridge {
                    // Harbour footprints can overlap. A ship on a verified physical
                    // berth belongs to exactly that port, even if it is blockaded,
                    // has changed hands or has no surplus. Never draw from a neighbour.
                    if let berth = exactBerth(r.navalAutonomy.fleets[id], cell: at.cell, bridge: bridge, sea: sea) {
                        candidatePorts = sea.ports.first(where: { $0.id == berth }).map { [$0] } ?? []
                    } else {
                        candidatePorts = portsByNation[nation] ?? []
                    }
                } else {
                    candidatePorts = portsByNode[at.face] ?? []
                }
                port = candidatePorts.first { p in
                    guard let land = landById[p.provinceId] else { return false }
                    let pc = r.portControl.ports[p.provinceId]
                    let owner = land.fieldString("controller")
                    guard pc.occupierId.optionalString == nation else { return false }
                    let home = owner == nation && land.legalOwner.asString == nation
                    let forward = appMode && owner != nation && pc.landOwnerId.optionalString == owner &&
                        pc.fieldNumber("value") >= 15 && RunWindow.atWar(r, nation, owner)
                    guard home || forward else { return false }
                    if appMode && r.regimes.blockadedPorts[p.provinceId].isTruthy { return false }
                    let docked: Bool
                    if appMode, let bridge = Armies.bridge {
                        docked = PortSlotSystem.isWithinBerthTolerance(
                            point: at.point,
                            cell: at.cell,
                            port: p,
                            scale: mapScale,
                            harborCells: view.cells[p.id],
                            bridge: bridge,
                            sea: sea
                        )
                    } else {
                        docked = jsHypot(at.point.x - p.center.x, at.point.y - p.center.y) <= 1e-8
                    }
                    guard docked else { return false }
                    if !warPairs.isEmpty, let present = holdersByProv[p.provinceId], present.contains(where: { $0 != nation && warPairs.contains(nation + "|" + $0) }) { return false }
                    return true
                }
            }
            var received = 0.0
            if let port, let stock = stockById[port.provinceId] {
                let crewNum = fl.crew.asNumber, foodNum = fl.food.asNumber
                let grainNum = stock.grain.asNumber, popNum = stock.population.asNumber
                if crewNum.isFinite && foodNum.isFinite && grainNum.isFinite && popNum.isFinite {
                    let forward = landById[port.provinceId]?.controller.optionalString != nation
                    let request = forward ? min(crewNum * 4, crewNum * 32 - foodNum) : crewNum * 60 - foodNum
                    let amount = max(0, min(request, grainNum - popNum * 10))
                    if amount.isFinite && amount > 0 {
                        received = amount
                        stock.grain = JS(grainNum - amount); fl.food = JS(foodNum + amount)
                    }
                }
            }
            let crewRaw = max(0, fl.crew.asInt)
            let rr = Double(ration(crewRaw))
            let curFood = fl.food.asNumber.isFinite ? fl.food.asNumber : 0
            if appMode {
                fl.lastRationDay = r.world.day.clone()
                fl.lastRationCrewDemand = JS(rr)
                if !fl.rationPassage.isNull {
                    fl.delete("rationPassage")
                    fl.delete("rationPassengersDue")
                    fl.delete("rationPassengersPaid")
                }
                fl.lastRationReceived = JS(received)
                fl.lastRationConsumed = JS(max(0,min(curFood,rr)))
                fl.lastRationPort = port.map { JS($0.id) } ?? .null
            }
            let starving = curFood < rr
            fl.food = JS(max(0, curFood - rr))
            // Never turn a stock of crew food into free provisions. A bound
            // column draws one day's ration after the crew or uses its own pack.
            if appMode, let aid = fl.passageArmyId.optionalString,
               CarrierTransit.owns(r,fl), r.regimes.passages[aid].loaded.isTruthy,
               let passenger = space.first(where: { $0.army.id.optionalString == aid }),
               passenger.army.nationId.optionalString == nation,
               passenger.cell == at.cell, passenger.army.fieldInt("troops") > 0 {
                let claim = r.regimes.passages[aid]
                let demand = Double(ration(passenger.army.fieldInt("troops")))
                let delivered = !starving && fl.food.asNumber >= demand ? demand : 0
                fl.rationPassage = claim.id.clone()
                fl.rationPassengersDue = JS(demand)
                fl.rationPassengersPaid = JS(delivered)
                claim.provisionDay = r.world.day.clone()
                claim.provisionDemand = JS(demand)
                claim.provisionPaid = JS(delivered)
                if delivered > 0 { fl.food = JS(fl.food.asNumber - delivered) }
            }
            if !starving { continue }
            let lost = crewRaw > 0 ? min(crewRaw, max(1, Int((Double(crewRaw) * 0.05).rounded(.down)))) : 0
            fl.crew = JS(max(0, crewRaw - lost)); if lost > 0 { Wars.recordLoss(r, nation, "crew", lost) }
            if lost > 0 {
                Daily.event(r, "supply", "\(fl.name.asString)断粮损失\(lost)名船员", "在安全母港或可用前进港靠泊，港仓有余粮才能补给。不足一日粮按当前船员 5% 向下取整、至少减员 1 人。")
            }
            if fl.crew.asInt > 0 { continue }
            Wars.recordLoss(r, nation, "hull", value: r.maritime.hulls[id].asNumber); Wars.recordLoss(r, nation, "ships", fl.ships.asInt); r.maritime.hulls[id] = JS(0)
            Daily.recordArmyRemoval(r, army: fl, reason: "starved", fleet: true)
            fl.status = JS("lost"); fl.patrol = JS(false); fl.dockId = .null; fl.targetId = .null; fl.route = .array(); fl.progress = JS(0)
            let t = travel.clone(); t.status = JS("halted"); r.fleetPositions.records[id] = t; r.maritime.retreating.delete(id)
            RunWindow.noteTravelRecordMutation()
            let order = r.portControl.fleets[id]; order.active = JS(false); order.targetId = .null; order.forwardBaseId = .null
            r.portControl.attackFleetIds = .array(r.portControl.attackFleetIds.asArray.filter { $0.asString != id }); revise(r)
        }
    }
    /// 海上封锁: a state's ports, and how many of them an enemy fleet holds now.
    static func blockade(_ r: JS, _ id: String) -> (ports: Int, held: Int) {
        guard !r.portControl.isNull, !r.portControl.ports.isNull else { return (0, 0) }
        var ports = 0, held = 0
        for (_, c) in r.portControl.ports.objectEntries where c.landOwnerId.optionalString == id {
            ports += 1
            if let o = c.occupierId.optionalString, o != id, atWar(r, id, o) { held += 1 }
        }
        return (ports, held)
    }

    // MARK: - v39.1.9 碎小舰队自动合编（仅 App 模式，100% 确定性）

    /// 将同国、同海域、距离较近的碎小或受损舰队自动合编为整编主力舰队（上限 `AIConfig.autoMerge.fleetMergeMaxShips` 艘），
    /// 守恒总舰数、船体、船员、粮秣与舰种构成，保留更高提督加成，彻底消灭港口外碎船扎堆与寻路拥堵。
    @discardableResult
    public static func consolidateFleets(_ r: JS) -> Int {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              let sea, Armies.bridge != nil else { return 0 }
        guard Regimes.rule(r, "autoConsolidate") >= 0.5 else { return 0 }
        let all = fleets(r)
        guard all.count >= 2 else { return 0 }
        let cfg = AIConfig.current.autoMerge
        let mapScale = max(0.25, r.scale.optionalNumber ?? 1.0)
        let maxDist = cfg.fleetMergeProximity * mapScale
        let maxShips = min(12, cfg.fleetMergeMaxShips)
        let smallLimit = cfg.fleetMergeSmallShipThreshold
        let manual = r.voyages.manualFleets.length == 0 ? Set<String>() : Set(r.voyages.manualFleets.asArray.map(\.asString))
        let nowTick = r.clock.tick.asNumber
        let view = presence(r)
        var byIdPresent = [String: Present](minimumCapacity: view.fleets.count)
        for v in view.fleets { byIdPresent[v.fleet.id.asString] = v }

        // A partially restored manifest can still reserve the ship from the
        // passenger side. Keep both directions and legacy voyages protected.
        var reserved = Set(r.regimes.passages.objectEntries.compactMap { $0.1.carrierFleetId.optionalString })
        reserved.formUnion(r.transports.cargo.asArray.compactMap { $0.fleetId.optionalString })
        reserved.formUnion(r.voyages.missions.objectEntries.compactMap { $0.1.fleetId.optionalString })
        reserved.formUnion(r.portControl.attackFleetIds.asArray.compactMap { $0.optionalString })
        let day = r.world.day.asInt

        struct FleetCand {
            let fl: JS
            let id: String
            let nation: String
            let ships: Int
            let comp: Int
            let pt: TravelPoint
            let hullRatio: Double
            let admiralBonus: Int
        }
        var groups = [String: [FleetCand]]()
        for fl in all where fl.status.asString != "lost" && fl.ships.asInt > 0 && fl.crew.asInt > 0 {
            let id = fl.id.asString
            let row = r.navalAutonomy.fleets[id], order = r.portControl.fleets[id]
            let goal = row.activeGoalKind.optionalString ?? ""
            let travel = r.fleetPositions.records[id]
            // 玩家下达护航、封锁等战略任务会主动交回航行控制，不能仅查 manualFleets。
            guard !id.isEmpty, !fl.nationId.asString.isEmpty, !reserved.contains(id),
                  fl.passageId.isNull, fl.passageArmyId.isNull,
                  !MotionSmoothingV178.protectedFormation(fl, manual: manual),
                  !r.regimes.fleetMeta[id].fieldBool("playerMission"),
                  (r.regimes.fleetMeta[id].mission.optionalString ?? "patrol") == "patrol",
                  row.queuePortId.isNull, goal.isEmpty || goal == "patrol_ring",
                  !order.active.isTruthy, order.targetId.isNull, fl.targetId.isNull,
                  travel.nodes.length > 0, travel.status.asString == "arrived" || travel.status.asString == "halted",
                  fl.lastRationDay.safeOptionalInt != day || fl.rationPassage.isNull,
                  fl.patrol.asBool,
                  !view.held.contains(fleetKey(id)),
                  !((r.maritime.retreating[id].optionalNumber ?? -.infinity) > nowTick),
                  let pres = byIdPresent[id] else { continue }
            let comp = sea.component(pres.face)
            guard comp >= 0, fl.ships.asInt <= maxShips,
                  let stock = fl.food.optionalNumber, stock.isFinite, stock >= 0 else { continue }
            let ships = fl.ships.asInt
            let maxHull = max(100.0, Double(ships) * 100.0)
            guard let curHull = r.maritime.hulls[id].optionalNumber,
                  curHull > 0, curHull <= maxHull else { continue }
            let meta = MaritimeWarfare.fleetMeta(r, fleet: fl)
            let key = "\(fl.nationId.asString)|\(comp)"
            groups[key, default: []].append(FleetCand(
                fl: fl, id: id, nation: fl.nationId.asString, ships: ships, comp: comp,
                pt: pres.point, hullRatio: curHull / maxHull, admiralBonus: meta.admiralBonus
            ))
        }

        var merged = 0
        var removedIds = Set<String>()
        for key in groups.keys.sorted() {
            guard var list = groups[key], list.count >= 2 else { continue }
            list.sort { a, b in
                if a.admiralBonus != b.admiralBonus { return a.admiralBonus > b.admiralBonus }
                if a.ships != b.ships { return a.ships > b.ships }
                return a.id < b.id
            }
            var absorbed = Set<String>()
            for i in 0..<list.count {
                let anchor = list[i]
                if absorbed.contains(anchor.id) { continue }
                for j in (i + 1)..<list.count {
                    let donor = list[j]
                    if absorbed.contains(donor.id) { continue }
                    let anchorShips = anchor.fl.ships.asInt
                    let donorShips = donor.fl.ships.asInt
                    guard donorShips <= smallLimit || donor.hullRatio < 0.55 || anchorShips <= smallLimit else { continue }
                    guard anchorShips + donorShips <= maxShips else { continue }
                    let dist = jsHypot(anchor.pt.x - donor.pt.x, anchor.pt.y - donor.pt.y)
                    guard dist <= maxDist else { continue }

                    let settled = anchor.fl.lastRationDay.safeOptionalInt == day
                    guard settled == (donor.fl.lastRationDay.safeOptionalInt == day),
                          !settled || anchor.fl.lastRationPort.optionalString == donor.fl.lastRationPort.optionalString,
                          anchor.fl.crew.asInt <= Int.max - donor.fl.crew.asInt,
                          (anchor.fl.food.asNumber + donor.fl.food.asNumber).isFinite else { continue }
                    // fleetMeta normalizes against the current ship count. Reading
                    // it after extending the roster would add the new ships twice.
                    let am = MaritimeWarfare.fleetMeta(r, fleet: anchor.fl)
                    let dm = MaritimeWarfare.fleetMeta(r, fleet: donor.fl)
                    let aHull = r.maritime.hulls[anchor.id].optionalNumber ?? (Double(anchorShips) * 100.0)
                    let dHull = r.maritime.hulls[donor.id].optionalNumber ?? (Double(donorShips) * 100.0)
                    let newShips = anchorShips + donorShips
                    anchor.fl.ships = JS(newShips)
                    anchor.fl.crew = JS(anchor.fl.crew.asInt + donor.fl.crew.asInt)
                    anchor.fl.food = JS(anchor.fl.food.asNumber + donor.fl.food.asNumber)
                    r.maritime.hulls[anchor.id] = JS(min(Double(newShips) * 100.0, aHull + dHull))

                    if !r.regimes.fleetMeta.isNull {
                        let targetMeta = r.regimes.fleetMeta[anchor.id].isNull ? JS.object() : r.regimes.fleetMeta[anchor.id]
                        let ax = targetMeta.xp.optionalNumber ?? 0
                        let dx = r.regimes.fleetMeta[donor.id].xp.optionalNumber ?? 0
                        targetMeta.xp = JS((ax * Double(anchorShips) + dx * Double(donorShips)) / Double(newShips))
                        targetMeta.heavy = JS(am.heavy + dm.heavy)
                        targetMeta.light = JS(am.light + dm.light)
                        targetMeta.gunboats = JS(am.gunboats + dm.gunboats)
                        if dm.admiralBonus > am.admiralBonus {
                            targetMeta.admiralBonus = JS(dm.admiralBonus)
                            if let dAdm = dm.admiralName, !dAdm.isEmpty { targetMeta.admiralName = JS(dAdm) }
                        }
                        r.regimes.fleetMeta[anchor.id] = targetMeta
                        r.regimes.fleetMeta.delete(donor.id)
                    }
                    if settled {
                        for field in ["lastRationCrewDemand", "lastRationReceived", "lastRationConsumed"] {
                            anchor.fl[field] = JS(anchor.fl.fieldNumber(field) + donor.fl.fieldNumber(field))
                        }
                    }

                    Daily.recordArmyRemoval(r, army: donor.fl, reason: "merged",
                                            targetName: anchor.fl.name.optionalString ?? anchor.id,
                                            targetId: anchor.id, fleet: true)
                    r.maritime.hulls[donor.id] = JS(0)
                    // A merged hull is not a sinking. Do not let the shipyard
                    // rebuild the retired identifier or retain a berth for it.
                    r.regimes.shipyard.home.delete(donor.id)
                    r.regimes.shipyard.progress.delete(donor.id)
                    r.navalAutonomy.fleets.delete(donor.id)
                    r.maritime.retreating.delete(donor.id)
                    donor.fl.ships = JS(0); donor.fl.crew = JS(0); donor.fl.food = JS(0)
                    donor.fl.status = JS("lost"); donor.fl.patrol = JS(false)
                    donor.fl.dockId = .null; donor.fl.targetId = .null; donor.fl.route = .array(); donor.fl.progress = JS(0)
                    if !r.fleetPositions.records[donor.id].isNull {
                        let halted = r.fleetPositions.records[donor.id].clone()
                        halted.status = JS("halted")
                        r.fleetPositions.records[donor.id] = halted
                        RunWindow.noteTravelRecordMutation()
                        Vassals.bump(r.fleetPositions)
                    }
                    let dOrder = r.portControl.fleets[donor.id]
                    if !dOrder.isNull {
                        dOrder.active = JS(false); dOrder.targetId = .null; dOrder.forwardBaseId = .null
                    }
                    absorbed.insert(donor.id)
                    removedIds.insert(donor.id)
                    merged += 1
                }
            }
        }
        if !removedIds.isEmpty {
            Vassals.bump(r.navalAutonomy)
            Armies.bridge?.invalidateForcesCache()
            Daily.clearFrameCaches()
            r.portControl.attackFleetIds = .array(r.portControl.attackFleetIds.asArray.filter { !removedIds.contains($0.asString) })
            revise(r)
        }
        return merged
    }
}
