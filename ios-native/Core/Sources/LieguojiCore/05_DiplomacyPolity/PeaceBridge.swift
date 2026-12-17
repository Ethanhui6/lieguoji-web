import Foundation

/// JavaScript Number → string for the integral and ordinary values the chronicle prints.
/// v16.7.0：收紧至 Int64 安全上界 `abs(d) < 9e18` 并校验 `d.isFinite`，修复原 `< 1e21` 在 `1e19...1e21` 区间触发 `Int64(d)` Fatal Overflow 崩溃。
func jsNumber(_ d: Double) -> String { d.isFinite && d == d.rounded() && abs(d) < 9e18 ? String(Int64(d)) : "\(d)" }

/// War settlement on the run state (civilization47-war-settlement settleWar47 / advancePeace47): the
/// peace AI and treaty execution are the typed ports (PeaceAI, Settlement) fed from the run; their
/// transfers and reparations are written back province by province, the opposed pairs make peace with
/// a ten-day truce, and the war is closed with its chronicle entry.
private extension Settlement.Effect {
    var isEffective: Bool { status == 0 || status == 1 }
}

public enum PeaceBridge {
    static let f = Native.fr
    static let lossThreshold: [String: Double] = ["Kingdom": 0.5, "Empire": Native.fr(0.45), "Federation": Native.fr(0.55), "Republic": 0.5, "Tribal": Native.fr(0.6), "Theocracy": 0.5]
    /// Follow-up reconciliation after a settlement (reconcileDiplomaticForces47), set by the engine.
    public static var reconcileForces: ((JS, Set<String>) -> Void)?

    /// war26Strength.
    public static func strength(_ r: JS, _ nation: String) -> Double {
        var army = 0.0, navy = 0.0
        let cargo = r.transports.cargo.isNull ? [] : r.transports.cargo.asArray.map(\.army)
        for a in r.world.armies.asArray + cargo where a.nationId.asString == nation && a.status.asString != "destroyed" { army = f(army + f(f(max(0, a.troops.asNumber)) / f(2000))) }
        for n in (r.navy.fleets.isNull ? [] : r.navy.fleets.asArray) where n.nationId.asString == nation && n.status.asString != "lost" { navy = f(navy + f(f(max(0, min(5, n.ships.asNumber))) / f(5))) }
        let land = Double(r.world.provinces.asArray.filter { $0.controller.asString == nation }.count)
        return f(f(f(f(navy + navy) + f(army + army)) + f(f(land) * f(5))) + f(1))
    }
    static func pairs(_ list: JS) -> [[Int]] { list.asArray.map { [$0[0].asInt, $0[1].asInt] } }
    /// nativeWar46 as the typed peace war.
    static func war(_ c: JS) -> PeaceWar {
        let all = c.coalition.isNull ? c.participants.asArray + c.destroyedParticipants.asArray : c.coalition.members.asArray
        func primary(_ side: Int) -> Int {
            (all.first { $0.side.asInt == side && (!$0.has("isPrimary") || $0.isPrimary.asBool) }
                ?? all.first { $0.side.asInt == side })?.stateId.asInt ?? 0
        }
        func members(_ l: JS) -> [PeaceWar.Participant] { l.asArray.map { PeaceWar.Participant(stateId: $0.stateId.asInt, side: $0.side.asInt) } }
        let goals = c.goals.asArray.map { g in
            let gid = g.id.optionalNumber.flatMap { $0.isFinite ? Int($0) : nil } ?? 0
            let req = g.scope.isNull ? 0 : (g.scope.requiredCount.optionalNumber.flatMap { $0.isFinite ? Int($0) : nil } ?? 0)
            return PeaceWar.Goal(id: gid, type: g.type.asInt, addedBy: g.addedBy.asInt, target: g.target.asInt, beneficiary: g.beneficiary.asInt,
                          provinceIds: g.scope.isNull || g.scope.provinceIds.isNull ? nil : g.scope.provinceIds.asArray.map(\.asInt), requiredCount: req, hasScope: !g.scope.isNull)
        }
        return PeaceWar(id: c.id.asInt, internal: !c.internal.isNull, legacyWarType: c.internal.isNull ? 0 : c.internal.legacyType.asInt, primaryAttackerId: primary(0), primaryDefenderId: primary(1),
                        startTime: c.startTime.asNumber, participants: members(c.participants), destroyedParticipants: members(c.destroyedParticipants), goals: goals,
                        initialOwners: pairs(c.initialOwners), initialProvinceCounts: pairs(c.initialProvinceCounts), initialCapitals: pairs(c.initialCapitals),
                        kills: c.kills.asArray.map { [$0[0].asNumber, $0[1].asNumber] }, deaths: c.deaths.asArray.map { [$0[0].asNumber, $0[1].asNumber] })
    }
    /// The world as the peace queries read it.
    static func world(_ r: JS) -> PeaceWorld {
        let provinces = r.world.provinces.asArray
        var index = [String: Int]()
        var ownedByNation = [String: [String: JS]]()
        var ownedKeysByNation = [String: [String]]()
        for (i, p) in provinces.enumerated() {
            let pid = p.id.asString, ctrl = p.controller.asString
            index[pid] = i + 1
            ownedByNation[ctrl, default: [:]][pid] = p
            ownedKeysByNation[ctrl, default: []].append(pid)
        }
        // 大图性能优化：单次扫描预聚合各国陆海实力（保持与 strength() 完全一致的 float32 累加顺序，逐字节一致）。
        var armyByNation = [String: Double]()
        let cargo = r.transports.cargo.isNull ? [] : r.transports.cargo.asArray.map(\.army)
        for a in r.world.armies.asArray where a.status.asString != "destroyed" {
            let nid = a.nationId.asString
            armyByNation[nid] = f((armyByNation[nid] ?? 0) + f(f(max(0, a.troops.asNumber)) / f(2000)))
        }
        for a in cargo where a.status.asString != "destroyed" {
            let nid = a.nationId.asString
            armyByNation[nid] = f((armyByNation[nid] ?? 0) + f(f(max(0, a.troops.asNumber)) / f(2000)))
        }
        var navyByNation = [String: Double]()
        if !r.navy.fleets.isNull {
            for fl in r.navy.fleets.asArray where fl.status.asString != "lost" {
                let nid = fl.nationId.asString
                navyByNation[nid] = f((navyByNation[nid] ?? 0) + f(f(max(0, min(5, fl.ships.asNumber))) / f(5)))
            }
        }
        let start = r.life.startDate
        return PeaceWorld(gameTime: r.life.gameTime.asNumber, secondsPerDay: r.life.secondsPerDay.asNumber, start: DiplomacyWorld.Start(year: start.year.asInt, month: start.month.asInt, day: start.day.asInt),
                          provinceStates: provinces.map { Wars.stateNumber(r, $0.controller.asString) },
                          states: r.world.nations.asArray.map { n in
                              let id = n.id.asString, fin = r.finance.nations[id]
                              let owned = ownedByNation[id] ?? [:], keys = ownedKeysByNation[id] ?? []
                              var seen = Set<String>(), ordered = [String]()
                              let order = r.upperCombat.nations[id].provinceOrder
                              for pid in (order.isNull ? [] : order.asArray.map(\.asString)) where owned[pid] != nil && seen.insert(pid).inserted { ordered.append(pid) }
                              let orderedIndices = (ordered + keys.filter { !seen.contains($0) }).compactMap { index[$0] }
                              let army = armyByNation[id] ?? 0, navy = navyByNation[id] ?? 0, land = Double(keys.count)
                              let str = f(f(f(f(navy + navy) + f(army + army)) + f(f(land) * f(5))) + f(1))
                              return PeaceWorld.State(id: Wars.stateNumber(r, id), dead: keys.isEmpty,
                                                      provinces: orderedIndices, gold: fin.gold.asNumber, goldPerMonth: fin.goldPerMonth.asNumber,
                                                      armyCostGold: fin.armyCostGold.asNumber, strength: str, lossThreshold: f(lossThreshold[r.civilization.nations[id].polity.asString] ?? 0.5),
                                                      autonomous: r.diplomacy.nations[id].optionalBool == true,
                                                      fightToEnd: UnitKinds.enabled && Armies.stateTraits(r, id).contains("FightToTheEnd") ? true : nil)
                          })
    }
    static func nation(_ r: JS, _ stateId: Int) -> String { Wars.nationOf(r.nativeWars, stateId) }
    static func transferEconomy(_ r: JS, _ province: String, _ from: String, _ to: String) {
        let s = r.world.statecraft
        if s.isNull { return }
        guard let provRow = s.provinces.asArray.first(where: { $0.provinceId.asString == province }) else { return }
        let rawGrain = provRow.grain.asNumber
        let grain = rawGrain.isFinite ? rawGrain : 0
        for (id, sign) in [(from, -1.0), (to, 1.0)] {
            guard let natRow = s.nations.asArray.first(where: { $0.nationId.asString == id }) else { continue }
            let ledger = natRow.lastLedger
            if !ledger.isNull && ledger.day.optionalNumber == r.world.day.asNumber {
                ledger.territoryTransfer = JS(ledger.territoryTransfer.asNumber + sign * grain); ledger.closingGrain = JS(ledger.closingGrain.asNumber + sign * grain)
            }
        }
    }
    static func stripOffice(_ r: JS, _ provinceNumber: Int) {
        for n in r.people.nations.objectValues {
            let old = n.offices.assignments.isNull ? [] : n.offices.assignments.asArray
            let next = old.filter { $0.isNull || $0.officeId.optionalString != "Governor" || $0.scopeId.optionalNumber != Double(provinceNumber) }
            if next.count != old.count { n.offices.assignments = .array(next); n.offices.revision = JS(n.offices.revision.asNumber + 1); r.people.revision = JS(r.people.revision.asNumber + 1) }
        }
    }
    static func goalText(_ type: Int, _ count: Int) -> String {
        switch type {
        case 0, 1: return "索取\(count)省"
        case 2: return "占领\(count)省"
        case 3: return "吞并全境"
        case 4: return "附庸"
        case 6: return "索取赔款"
        case 7: return "独立"
        case 8: return "推翻统治"
        case 9: return "改革政体"
        case 10: return "夺取王位"
        case 11: return "迫使目标改信本国宗教"
        default: return "未知"
        }
    }
    static func duration(_ months: Int) -> String { months >= 12 ? (months % 12 != 0 ? "\(months / 12)年\(months % 12)个月" : "\(months / 12)年") : "\(months)个月" }
    static func settledText(aggressor: String, defender: String, winnerSide: Int?, annexed: Bool, reason: Int, goal: JS?, ceded: Int, months: Int) -> String {
        let why: String
        switch reason {
        case 0: why = goal.map { "达成目标：\(goalText($0.type.asInt, $0.scope.isNull || $0.scope.provinceIds.isNull ? 0 : $0.scope.provinceIds.length))" } ?? "达成目标"
        case 1: why = "战局已定"
        case 2, 3: why = "对方崩溃"
        case 4: why = "久战厌兵"
        case 9: why = "首都沦陷"
        default: why = ""
        }
        let tail = why.isEmpty ? "" : "，\(why)"
        let winner = winnerSide == 1 ? defender : aggressor, loser = winnerSide == 1 ? aggressor : defender
        let base = annexed ? "\(winner)击灭并吞并\(loser)\(tail)" : winnerSide == 0 ? "\(aggressor)战胜\(defender)\(tail)\(ceded > 0 ? "，割得\(ceded)省" : "")" : winnerSide == 1 ? "\(defender)击退\(aggressor)\(tail)" : "\(aggressor)与\(defender)停战\(tail)"
        return "\(base)，历时\(duration(months))"
    }
    static func historyDetails(_ r: JS, _ c: JS) -> String {
        let appMode = UnitKinds.enabled && r.regimes.enabled.isTruthy
        func name(_ id: Int) -> String { let key = r.nativeWars.nationIds.asArray.first { $0[0].asInt == id }?[1].asString; return r.world.nations.asArray.first { $0.id.optionalString == key }?.name.asString ?? "未记录国家" }
        let all = c.coalition.isNull ? c.participants.asArray + c.destroyedParticipants.asArray : c.coalition.members.asArray
        let sides = [0, 1].map { side -> [Int] in var ids = [Int](); for m in all where m.side.asInt == side && !ids.contains(m.stateId.asInt) { ids.append(m.stateId.asInt) }; return ids }
        let complete = c.history.asString == "complete"
        func sideName(_ i: Int) -> String { complete ? (i == 0 ? "进攻" : "防守") : (i == 0 ? "记录方一" : "记录方二") }
        let groups = sides.enumerated().map { i, ids in "\(sideName(i))阵营（\(ids.count)国）：\(ids.prefix(4).map(name).joined(separator: "、"))\(ids.count > 4 ? "等" : "")" }.joined(separator: "；")
        let targets = !complete ? "开战理由和原始目标未记录。" : c.goals.asArray.map { g -> String in
            let ids = g.scope.isNull || g.scope.provinceIds.isNull ? [] : g.scope.provinceIds.asArray.map(\.asInt)
            let places = ids.prefix(3).map { id -> String in
                guard id > 0 && id <= r.nativeWars.provinceIds.length else { return "未记录地区" }
                let pidStr = r.nativeWars.provinceIds[id - 1].asString
                return r.world.provinces.asArray.first { $0.id.asString == pidStr }?.name.asString ?? "未记录地区"
            }.joined(separator: "、")
            let scope = "\(places)\(ids.count > 3 ? "等" : "")\(ids.count)处地区"
            switch g.type.asInt {
            case 1: return "割让\(scope)"
            case 2: return "在\(scope)中控制\(g.scope.isNull ? 0 : (g.scope.requiredCount.optionalNumber.flatMap { $0.isFinite ? Int($0) : nil } ?? 0))处"
            case 3: return "吞并\(name(g.target.asInt))"
            case 6: return "由\(name(g.target.asInt))向\(name(g.beneficiary.asInt))支付战争赔款"
            default:
                if appMode { return goalText(g.type.asInt, ids.count) }
                return "目标\(g.id.optionalNumber.map { jsNumber($0) } ?? "undefined")（类型\(g.type.asInt)）"
            }
        }.joined(separator: "；")
        let ended = c.endedTick.optionalNumber ?? r.clock.tick.asNumber
        let elapsed = ((ended - c.openedTick.asNumber) / 120 * 10 + 0.5).rounded(.down) / 10
        let loss = sides.enumerated().map { i, ids in
            let sum = c.deaths.asArray.filter { ids.contains($0[0].asInt) }.reduce(0.0) { $0 + $1[1].asNumber }
            return "\(sideName(i)) \(jsNumber((sum * 100 + 0.5).rounded(.down) / 100))"
        }.joined(separator: "、")
        let s = c.settlement
        if appMode {
            return "\(complete ? "历时" : "自本局记录起经过")\(jsNumber(elapsed))日。\(groups)。开战目标：\(targets.isEmpty ? "未记录" : targets)。累计军力损失：\(loss.isEmpty ? "0" : loss)（非阵亡人数）。"
        }
        return "\(complete ? "历时" : "自本局记录起经过")\(jsNumber(elapsed))日。\(groups)。目标：\(targets)。累计军力损失：\(loss.isEmpty ? "0" : loss)（原作战分单位，非阵亡人数）。本次和约执行\(s.isNull ? 0 : s.transfers.length)项转地、确认\(s.isNull ? 0 : s.confirmedOwnership.length)处实控归属。"
    }

    /// 已经由条约受益方控制的目标地不会出现在 transfers 中，单独确认其法理归属。
    private static func confirmOccupiedCessions(_ r: JS, war: PeaceWar, result: Settlement.Result) -> [JS] {
        let s = r.nativeWars
        let goals = war.goals.filter { (0...3).contains($0.type) && result.enforcedGoals.contains($0.id ?? 0) }
        guard !goals.isEmpty || result.annexation else { return [] }
        let attackers = Settlement.sideIDs(war, 0), defenders = Settlement.sideIDs(war, 1)
        var confirmed = [JS]()
        for p in r.world.provinces.asArray {
            let controller = p.controller.asString
            guard let owner = p.legalOwner.optionalString, owner != controller,
                  let lawful = r.people.nations[owner].id.optionalNumber,
                  let occupier = r.people.nations[controller].id.optionalNumber else { continue }
            let from = Int(lawful), to = Int(occupier)
            guard (attackers.contains(to) && defenders.contains(from)) ||
                  (defenders.contains(to) && attackers.contains(from)) else { continue }
            let id = Wars.provinceNumber(s, p.id.asString)
            guard id > 0 else { continue }
            let annexed = result.annexation && from == war.primaryDefenderId && to == war.primaryAttackerId
            let granted = goals.contains { goal in
                goal.beneficiary == to && (goal.type == 3 ? goal.target == from : goal.provinceIds?.contains(id) == true)
            }
            guard annexed || granted else { continue }
            p.legalOwner = p.controller.clone()
            stripOffice(r, id)
            confirmed.append(.array([JS(id), JS(to)]))
        }
        return confirmed
    }

    /// 将非平凡 Optional<Settlement.Result> 装箱并拆分热路径，既减小真机栈帧又规避 Swift 6.1 Windows 发布态 OSSA borrow-scope 校验器缺陷。
    private final class SettlementBox {
        let value: Settlement.Result
        init(_ value: Settlement.Result) { self.value = value }
    }

    @inline(never)
    private static func executeCompleteSettlement(_ r: JS, _ c: JS, reason: Int, participants: [String], restoreOccupations: Bool) -> (box: SettlementBox?, confirmed: [JS], reparationsGold: Int) {
        let s = r.nativeWars
        var w = world(r)
        let terms = war(c)
        guard let res = Settlement.settle(war: terms, world: &w, reason: reason) else {
            return (nil, [], 0)
        }
        var confirmed = [JS]()
        var provById = [String: JS](minimumCapacity: r.world.provinces.length)
        for p in r.world.provinces.asArray { provById[p.id.asString] = p }
        for t in res.applied {
            guard t.provinceId > 0 && t.provinceId <= s.provinceIds.length,
                  let p = provById[s.provinceIds[t.provinceId - 1].asString] else { continue }
            let owner = nation(r, t.to)
            if p.controller.asString != owner { transferEconomy(r, p.id.asString, p.controller.asString, owner) }
            p.controller = JS(owner)
            if participants.contains(p.legalOwner.asString) { p.legalOwner = JS(owner) }
            stripOffice(r, t.provinceId); Wars.reconcileCore(r); Wars.reconcileParticipants(r)
        }
        // Reparations were paid on the typed world in effect order; its treasuries are written back.
        let recipients = Set(res.effects.filter { $0.type == 6 && $0.isEffective }.map(\.beneficiary))
        var reparationsGold = 0
        for st in w.states {
            let fin = r.finance.nations[nation(r, st.id)]
            let previous = fin.gold.asNumber
            if recipients.contains(st.id), st.gold > previous {
                reparationsGold += Int(exactly: (st.gold - previous).rounded()) ?? 0
            }
            if previous != st.gold { fin.gold = JS(st.gold) }
        }
        if restoreOccupations {
            confirmed = confirmOccupiedCessions(r, war: terms, result: res)
            // App 模式：任意战败或实控归零的参战方（含盟友与中等国家，≤14 州），若全境沦陷则由占领方正式兼并，
            // 彻底杜绝“全境占领 → 和谈归还占领地 → 第二/第三XX国无限循环复国”。
            if UnitKinds.enabled && reason != 11 && (res.winnerSide != nil || reason == 2) {
                var ctrlCount = [String: Int]()
                var legalByNation = [String: [JS]]()
                for p in r.world.provinces.asArray {
                    let cId = p.controller.asString
                    ctrlCount[cId, default: 0] += 1
                    if let lId = p.legalOwner.optionalString { legalByNation[lId, default: []].append(p) }
                }
                let side0 = Settlement.sideIDs(terms, 0)
                let side1 = Settlement.sideIDs(terms, 1)
                for part in terms.participants {
                    let lostOrCollapsed = (res.winnerSide.map { $0 != part.side } ?? false) || reason == 2
                    guard lostOrCollapsed else { continue }
                    let defNation = nation(r, part.stateId)
                    guard (ctrlCount[defNation] ?? 0) == 0,
                          let defLegal = legalByNation[defNation],
                          !defLegal.isEmpty, defLegal.count <= 14 else { continue }
                    let victors = part.side == 0 ? side1 : side0
                    for p in defLegal {
                        let ctrl = p.controller.asString
                        guard ctrl != defNation, let cid = r.people.nations[ctrl].id.optionalNumber, victors.contains(Int(cid)) else { continue }
                        let pid = Wars.provinceNumber(s, p.id.asString)
                        p.legalOwner = p.controller.clone()
                        if pid > 0 {
                            stripOffice(r, pid)
                            confirmed.append(.array([JS(pid), JS(Int(cid))]))
                        }
                    }
                }
            }
        } else {
            for pair in c.initialOwners.asArray {
                let pid = pair[0].asInt, original = pair[1].asInt
                guard pid > 0 && pid <= s.provinceIds.length,
                      let p = provById[s.provinceIds[pid - 1].asString] else { continue }
                let owner = Wars.stateNumber(r, p.controller.asString)
                if owner != original && participants.contains(p.controller.asString) && participants.contains(p.legalOwner.asString) {
                    if p.legalOwner.asString != p.controller.asString { p.legalOwner = p.controller.clone(); stripOffice(r, pid) }
                    confirmed.append(.array([JS(pid), JS(owner)]))
                }
            }
        }
        return (SettlementBox(res), confirmed, reparationsGold)
    }

    private static func peaceSummary(_ run: JS, _ campaign: JS, result: Settlement.Result?, confirmed: [JS], reparationsGold: Int, truceDays: Int) -> PeaceSummaryFormatter.FormattedSummary {
        let registry = run.world.nations.asArray
        func name(_ id: String) -> String? { registry.first { $0.id.asString == id }?.name.optionalString }
        func stateName(_ number: Int) -> String? { name(nation(run, number)) }
        let terms = war(campaign)
        let attacker = stateName(terms.primaryAttackerId) ?? name(campaign.attacker.asString) ?? "进攻方"
        let defender = stateName(terms.primaryDefenderId) ?? name(campaign.defender.asString) ?? "防守方"
        let winner = result?.winnerSide
        let provinceIDs = run.nativeWars.provinceIds
        var seen = Set<Int>(), places = [String]()
        for number in (result?.applied.map(\.provinceId) ?? []) + confirmed.map({ $0[0].asInt }) {
            guard number > 0, number <= provinceIDs.length, seen.insert(number).inserted else { continue }
            guard places.count < 2 else { continue }
            let id = provinceIDs[number - 1].asString
            if let place = run.world.provinces.asArray.first(where: { $0.id.asString == id })?.name.optionalString, !place.isEmpty { places.append(place) }
        }
        func targets(_ type: Int) -> [String] {
            (result?.effects ?? []).filter { $0.type == type && $0.isEffective }.compactMap { stateName($0.target) }
        }
        return PeaceSummaryFormatter.format(.init(
            victorName: winner.map { $0 == 0 ? attacker : defender }, loserName: winner.map { $0 == 0 ? defender : attacker },
            primaryAttackerName: attacker, primaryDefenderName: defender, annexation: result?.annexation ?? false,
            cededProvinceCount: seen.count, cededProvinceNames: places, reparationsGold: reparationsGold,
            vassalizedNames: targets(4), convertedNames: targets(11), truceDays: truceDays))
    }

    @inline(never)
    private static func recordCompleteSettlement(_ r: JS, _ c: JS, reason: Int, box: SettlementBox?, confirmed: [JS]) {
        let o = JS.object()
        o.reason = JS(reason); o.tick = r.clock.tick.clone()
        if let box {
            let res = box.value
            o.winnerSide = res.winnerSide.map { JS($0) } ?? .null
            o.outcomes = .array(res.outcomes.map { .array($0.map { JS($0) }) })
            o.enforcedGoals = .array(res.enforcedGoals.map { JS($0) })
            o.transfers = .array(res.applied.map { t in let x = JS.object(); x.sourceGoalId = JS(t.sourceGoalId); x.provinceId = JS(t.provinceId); x.from = JS(t.from); x.to = JS(t.to); x.type = JS(t.type); return x })
            o.effects = .array(res.effects.map { e in let x = JS.object(); x.sourceGoalId = JS(e.sourceGoalId); x.type = JS(e.type); x.beneficiary = JS(e.beneficiary); x.target = JS(e.target); x.status = JS(e.status); x.reason = .null; return x })
        } else {
            o.winnerSide = .null
            o.outcomes = .array([])
            o.enforcedGoals = .array([])
            o.transfers = .array([])
            o.effects = .array([])
        }
        o.confirmedOwnership = .array(confirmed)
        c.settlement = o
        // 战败国内冲击（App 规则）：割地与战败在和约后持续影响民心、内阁问责与政局稳定。
        if UnitKinds.enabled, !r.regimes.isNull, reason != 11, let box {
            let result = box.value
            let pw = war(c)
            var cededBy = [Int: Int]()
            for t in result.applied { cededBy[t.from, default: 0] += 1 }
            for p in pw.participants {
                let nid = nation(r, p.stateId)
                if let ws = result.winnerSide, ws == p.side {
                    if r.regimes.warsWon.isNull { r.regimes.warsWon = JS.object() }
                    r.regimes.warsWon[nid] = JS((r.regimes.warsWon[nid].safeOptionalInt ?? 0) + 1)
                }
                let lostWar = result.winnerSide.map { $0 != p.side } ?? false
                let ceded = cededBy[p.stateId] ?? 0
                guard lostWar || ceded > 0 else { continue }
                let shock = min(0.85, (lostWar ? 0.30 : 0.0) + Double(ceded) * 0.16)
                let b = Regimes.book(r, nid)
                let prev = Regimes.defeatPenalty(r, nid)
                b.defeatShock = JS(max(prev, shock))
                b.defeatTick = r.clock.tick.clone()
            }
        }
    }

    /// settleWar47 for wars the typed treaty ports cover (external wars and player-ordered ends).
    @discardableResult
    public static func settle(_ r: JS, _ c: JS, reason: Int) -> Bool {
        if !c.endedTick.isNull { return false }
        let s = r.nativeWars, participants = Wars.participantNations(s, c), complete = c.history.asString == "complete"
        let restoreOccupations = r.regimes.enabled.isTruthy && c.internal.isNull
        var resultBox: SettlementBox?
        var reparationsGold = 0
        var confirmed = [JS]()
        if complete {
            let done = executeCompleteSettlement(r, c, reason: reason, participants: participants, restoreOccupations: restoreOccupations)
            resultBox = done.box
            confirmed = done.confirmed
            reparationsGold = done.reparationsGold
        }
        var endedEnemies = [String: Set<String>]()
        let appMode = UnitKinds.enabled && r.regimes.enabled.isTruthy
        let truceDays: Double = appMode ? 180 : 10
        let formatted = appMode && (reason == 11 || resultBox != nil) ? peaceSummary(r, c,
            result: reason == 11 ? nil : resultBox?.value, confirmed: reason == 11 ? [] : confirmed,
            reparationsGold: reason == 11 ? 0 : reparationsGold, truceDays: Int(truceDays)) : nil
        for (a, b) in Wars.opposedPairs(s, c) {
            if s.campaigns.asArray.contains(where: { $0 !== c && $0.endedTick.isNull && Wars.coversPair($0, s, a, b) }) { continue }
            guard let rel = Wars.relation(r, a, b) else { continue }
            rel.status = JS("peace"); rel.sinceDay = r.world.day.clone(); rel.truceUntilDay = JS(r.world.day.asNumber + truceDays)
            if let formatted { rel.lastPeaceSummary = JS(formatted.compactTags) }
            else if appMode { rel.delete("lastPeaceSummary") }
            if restoreOccupations {
                endedEnemies[a, default: []].insert(b)
                endedEnemies[b, default: []].insert(a)
            }
        }
        var restored = 0
        var restoredNations = Set<String>()
        if !endedEnemies.isEmpty {
            let livingRegistry = Set(r.world.nations.asArray.map(\.id.asString))
            var ctrlCount = [String: Int]()
            var provById = [String: JS](minimumCapacity: r.world.provinces.length)
            var victorsSet = Set<String>()
            if UnitKinds.enabled {
                for p in r.world.provinces.asArray {
                    ctrlCount[p.controller.asString, default: 0] += 1
                    provById[p.id.asString] = p
                }
                if let winSide = resultBox?.value.winnerSide, complete {
                    let pw = war(c)
                    for sid in Settlement.sideIDs(pw, winSide) { victorsSet.insert(nation(r, sid)) }
                }
            }
            for p in r.world.provinces.asArray {
                let controller = p.controller.asString
                guard let owner = p.legalOwner.optionalString, livingRegistry.contains(owner),
                      endedEnemies[controller]?.contains(owner) == true else { continue }
                let id = p.id.asString
                // App 模式：若原主已实控归零（全境沦陷）或已记入亡国录（非玩家强制白和），不再凭空还地复活旧政权，直接完成法理归属变更。
                if UnitKinds.enabled && reason != 11 {
                    let alreadyEnded = !r.chronicle.ended.isNull && !r.chronicle.ended[owner].isNull
                    if alreadyEnded || (ctrlCount[owner] ?? 0) == 0 {
                        p.legalOwner = p.controller.clone()
                        stripOffice(r, Wars.provinceNumber(s, id))
                        continue
                    }
                    // v16.7.0 防飞地碎疆合并：胜战后若被占领的非首都单州已与原主完全断联（0 邻州属原主或归还原主）且 ≥2 邻州为胜方实控，则确认归属胜方，避免战后版图留窟窿！
                    if victorsSet.contains(controller), Rebellion.capitalProvince(r, owner) != id {
                        var ownerAdj = 0, victorAdj = 0
                        for nb in p.neighbors.asArray {
                            guard let np = provById[nb.asString] else { continue }
                            let nCtrl = np.controller.asString
                            let nLegal = np.legalOwner.optionalString ?? nCtrl
                            if nCtrl == owner || (nLegal == owner && endedEnemies[nCtrl]?.contains(owner) == true) { ownerAdj += 1 }
                            if nCtrl == controller { victorAdj += 1 }
                        }
                        if ownerAdj == 0 && victorAdj >= 2 {
                            p.legalOwner = p.controller.clone()
                            let pid = Wars.provinceNumber(s, id)
                            if pid > 0 { stripOffice(r, pid) }
                            continue
                        }
                    }
                }
                // 正式割让已改法理归属。停战双方其余仍属军事占领的州恢复原主。
                transferEconomy(r, id, controller, owner)
                p.controller = JS(owner)
                stripOffice(r, Wars.provinceNumber(s, id))
                restored += 1
                restoredNations.insert(owner)
            }
            if UnitKinds.enabled && r.regimes.enabled.isTruthy && reason != 11 {
                restored += healPostWarLandlockedEnclaves(r, endedEnemies: endedEnemies)
            }
            if UnitKinds.enabled && !restoredNations.isEmpty && !r.sovereignty.isNull {
                if r.sovereignty.peaceReturn.isNull { r.sovereignty.peaceReturn = JS.object() }
                for nid in restoredNations { r.sovereignty.peaceReturn[nid] = r.world.day.clone() }
            }
        }
        if complete {
            recordCompleteSettlement(r, c, reason: reason, box: resultBox, confirmed: confirmed)
        } else { c.settlement = .null }
        c.endedTick = r.clock.tick.clone(); Wars.revise(s)
        if restored > 0 { Wars.reconcileCore(r); Wars.reconcileParticipants(r) }
        let appliedCount: Int
        let winSide: Int?
        let annexed: Bool
        if let box = resultBox {
            appliedCount = box.value.applied.count
            winSide = box.value.winnerSide
            annexed = box.value.annexation
        } else {
            appliedCount = 0
            winSide = nil
            annexed = false
        }
        if restoreOccupations && (restored > 0 || appliedCount > 0) { Naval.reconcileLandOwners(r) }
        let names = c.nations.asArray.map { id in r.world.nations.asArray.first { $0.id.asString == id.asString }?.name.asString ?? "未知国家" }
        func nameOf(_ id: JS, _ fallback: String) -> String { r.world.nations.asArray.first { $0.id.optionalString == id.optionalString }?.name.asString ?? fallback }
        let declaration = r.nativeDiplomacy.declarations.asArray.first { $0.warId.asInt == c.id.asInt }
        let goal = declaration.flatMap { d in d.goals.asArray.first { $0.primary.isTruthy } ?? d.goals.asArray.first }
        let rawMonths = ((c.endedTick.asNumber - c.openedTick.asNumber) / 120 / 30).rounded(.down)
        let warMonths = rawMonths.isFinite ? max(0, Int(min(1e9, rawMonths))) : 0
        let rawText = settledText(aggressor: nameOf(c.attacker, names.first ?? "进攻方"), defender: nameOf(c.defender, names.count > 1 ? names[1] : "防守方"), winnerSide: winSide == 0 || winSide == 1 ? winSide : nil,
                               annexed: annexed, reason: reason, goal: goal, ceded: appliedCount, months: warMonths)
        let isModernPeace = UnitKinds.enabled && HistoricalEra.current(r).isModernEra
        let text = isModernPeace ? "【停战协定】\(rawText)" : rawText
        let prefix: String
        if let formatted {
            prefix = (reason == 11 ? "玩家干预停战，不执行割地和赔款。" : "") + formatted.chronicleLine
        } else {
            prefix = reason == 11 ? "玩家干预停战，不执行割地和赔款。" : resultBox != nil ? (isModernPeace ? "依战后条约划界：\(appliedCount)处领土移交。" : "按原作和约规则执行：\(appliedCount)项转地。") : "开局缺少宣战史，只结束已失去参战条件的战争，不编造条款。"
        }
        let returned = restored > 0 ? "归还\(restored)处军事占领地。" : ""
        People.announce(r, kind: "diplomacy", text: text, reason: prefix + returned + historyDetails(r, c) + "其他仍在进行的战争保留。", nations: participants, province: nil)
        reconcileForces?(r, Set(participants))
        return true
    }
    /// advancePeace47.
    public static func advance(_ r: JS, monthStart: Bool) {
        let s = r.nativeWars
        let openIds = s.campaigns.asArray.filter({ $0.endedTick.isNull }).map(\.id.asInt)
        if !openIds.isEmpty {
            var soa = WorldSoA.shared(for: r)
            for id in openIds {
                guard let c = s.campaigns.asArray.first(where: { $0.id.asInt == id }), c.endedTick.isNull else { continue }
                if c.nations.asArray.contains(where: { !soa.isNationAlive($0.asString) }) {
                    if settle(r, c, reason: 2) {
                        soa = WorldSoA.shared(for: r)
                    }
                }
            }
        }
        if !monthStart || !r.diplomacy.worldAuto.isTruthy || r.life.currentDate.day.asInt != 1 { return }
        func complete() -> [JS] { s.campaigns.asArray.filter { $0.endedTick.isNull && $0.history.asString == "complete" } }
        let w = world(r)
        let maximum = r.diplomacy.maximumMonths.asInt, start = People.start(r), spd = r.life.secondsPerDay.asNumber
        func monthsSince(_ t: Double) -> Int { DiplomacyCalendar.wholeMonths(DiplomacyCalendar.date(t, secondsPerDay: spd, start: start), DiplomacyCalendar.date(f(w.gameTime), secondsPerDay: spd, start: start)) }
        let isHistoricalRoute = !r.regimes.isNull && r.regimes.historicalRoute.optionalString == "historical" && !r.regimes.historicalScenarioId.isNull
        let effectiveMaximum = isHistoricalRoute ? max(maximum, 60) : maximum
        func campaignHasWarLock(_ c: JS) -> Bool {
            guard UnitKinds.enabled, !r.regimes.isNull else { return false }
            for (a, b) in Wars.opposedPairs(s, c) {
                if HistoricalEvents.isWarLocked(r, a: a, b: b) && Vassals.alive(r, a) && Vassals.alive(r, b) {
                    return true
                }
            }
            return false
        }
        for id in effectiveMaximum <= 0 ? [] : complete().filter({ $0.internal.isNull && monthsSince($0.startTime.asNumber) >= effectiveMaximum }).map({ $0.id.asInt }) {
            if let c = complete().first(where: { $0.id.asInt == id }), !campaignHasWarLock(c) { settle(r, c, reason: 4) }
        }
        // v21.0.0（M2-03）僵尸战/无接触僵局月度收敛：非历史锁定期的外部战争若持续零伤亡增量且零跨占领州，避免永久空挂卡死外交。
        if UnitKinds.enabled && r.regimes.enabled.isTruthy {
            var crossOccupiedByPair = [String: Int]()
            for p in r.world.provinces.asArray {
                let ctrl = p.controller.asString
                if let legal = p.legalOwner.optionalString, !legal.isEmpty, legal != ctrl {
                    crossOccupiedByPair["\(ctrl)|\(legal)", default: 0] += 1
                }
            }
            let minStaleMonths = isHistoricalRoute ? 36 : 18
            let requiredStaleStreak = isHistoricalRoute ? 8 : 6
            for id in complete().filter({ $0.internal.isNull }).map(\.id.asInt) {
                guard let c = s.campaigns.asArray.first(where: { $0.id.asInt == id }), c.endedTick.isNull else { continue }
                if campaignHasWarLock(c) {
                    c.staleMonths = JS(0)
                    continue
                }
                var totalDeaths = 0.0
                for pair in c.deaths.asArray {
                    if pair.length >= 2 { totalDeaths += max(0.0, pair[1].asNumber) }
                }
                var crossOccupied = 0
                for (a, b) in Wars.opposedPairs(s, c) {
                    crossOccupied += (crossOccupiedByPair["\(a)|\(b)"] ?? 0) + (crossOccupiedByPair["\(b)|\(a)"] ?? 0)
                }
                let prevDeaths = c.staleLastDeaths.optionalNumber ?? -1.0
                let prevStreak = c.staleMonths.optionalNumber.map { Int($0) } ?? 0
                let nextStreak: Int
                if prevDeaths >= 0.0 && (totalDeaths - prevDeaths) < 0.05 && crossOccupied == 0 {
                    nextStreak = prevStreak + 1
                } else {
                    nextStreak = 0
                }
                c.staleLastDeaths = JS(totalDeaths)
                c.staleMonths = JS(nextStreak)
                let warMonths = monthsSince(c.startTime.asNumber)
                if warMonths >= minStaleMonths && nextStreak >= requiredStaleStreak {
                    settle(r, c, reason: 4)
                    continue
                }
                // v38.5.9 动态战争分数与理性和谈（根治自由局百年僵尸死战）：
                // 当自由局国际战争持续 ≥28 月且压倒性占优（|score| ≥ 62）或持续 ≥48 月陷入消耗僵局时，促成理性有限和谈。
                if !isHistoricalRoute {
                    let dynScore = evaluateDynamicWarScore(r, campaign: c)
                    if (warMonths >= 28 && abs(dynScore) >= 62.0) || (warMonths >= 48 && nextStreak >= 3) {
                        settle(r, c, reason: abs(dynScore) >= 62.0 ? 1 : 4)
                    }
                }
            }
        }
        for id in complete().map(\.id.asInt) {
            guard let c = s.campaigns.asArray.first(where: { $0.id.asInt == id }), c.endedTick.isNull else { continue }
            let ai = PeaceAI(war: war(c), world: world(r))
            PeaceAI.odds = { a, b in Regimes.odds(r, nation(r, a), nation(r, b)) }
            if !ai.hasAutonomousParticipant() { continue }
            if let reason = ai.decide() {
                // v17.4.0 历史主战停战锁（#074）：九一八/抗战/二战/拿破仑等主战在锁定期内禁止 AI 中途停战（除非一方彻底亡国 reason == 2 或玩家手动停战）
                if c.internal.isNull && reason != 2 && campaignHasWarLock(c) {
                    continue
                }
                // v11.0.0 历史路线总体战防早停：史实剧本主战（如二战/一战）不因短期厌战(4)提前白和，须决出崩溃(2)/决胜(1)或满 24 月后方能停战议和
                if isHistoricalRoute && c.internal.isNull {
                    let warMonths = monthsSince(c.startTime.asNumber)
                    if reason == 4 && warMonths < 36 { continue }
                    if reason == 0 && warMonths < 18 { continue }
                }
                settle(r, c, reason: reason)
            }
        }
    }
    /// v21.0.0 / v39.0.9 零飞地和约后处理：停战划界后按连通分量扫描参战国疆域，
    /// 凡非首都、非港口的 1–2 州内陆孤立飞地（与本国首都/主体版图彻底断联，且周边邻州 100% 由停战对手合围），
    /// 自动顺势划归接壤边数最多的停战对手（确定性按编号消歧），根治单州与双州战后碎裂飞地！
    @discardableResult
    static func healPostWarLandlockedEnclaves(_ r: JS, endedEnemies: [String: Set<String>]) -> Int {
        let provinces = r.world.provinces.asArray
        guard !provinces.isEmpty, !endedEnemies.isEmpty else { return 0 }
        let s = r.nativeWars
        var ownerCounts = [String: Int]()
        var provById = [String: JS](minimumCapacity: provinces.count)
        for p in provinces {
            let pid = p.fieldString("id")
            provById[pid] = p
            ownerCounts[p.fieldString("controller"), default: 0] += 1
        }
        let portIds = Set((Naval.sea?.ports ?? []).map(\.provinceId))
        var capByNation = [String: String]()
        for owner in endedEnemies.keys {
            if let cp = Rebellion.capitalProvince(r, owner) { capByNation[owner] = cp }
        }
        var visited = Set<String>()
        var healed = 0
        for p in provinces {
            let startPid = p.fieldString("id")
            guard !visited.contains(startPid) else { continue }
            let owner = p.fieldString("controller")
            guard let opponents = endedEnemies[owner], !opponents.isEmpty else { continue }
            // BFS 提取该国在该处的连通分量
            var comp = [JS]()
            var queue = [p]
            visited.insert(startPid)
            var head = 0
            while head < queue.count {
                let cur = queue[head]; head += 1
                comp.append(cur)
                for nb in cur.neighbors.asArray {
                    let nbid = nb.asString
                    if !visited.contains(nbid), let np = provById[nbid], np.fieldString("controller") == owner {
                        visited.insert(nbid)
                        queue.append(np)
                    }
                }
            }
            // 仅处理 1–2 州的内陆孤立飞地，且原主尚保留其他主体疆土
            guard comp.count >= 1 && comp.count <= 2 else { continue }
            guard (ownerCounts[owner] ?? 0) > comp.count else { continue }
            let capPid = capByNation[owner]
            var hasCapOrPort = false
            for cp in comp {
                let cpid = cp.fieldString("id")
                if cpid == capPid || portIds.contains(cpid) { hasCapOrPort = true; break }
            }
            if hasCapOrPort { continue }
            var enemyEdgeCount = [String: Int]()
            var totalForeignEdges = 0
            var allForeignAreOpponents = true
            for cp in comp {
                for nb in cp.neighbors.asArray {
                    guard let np = provById[nb.asString] else { continue }
                    let nCtrl = np.fieldString("controller")
                    if nCtrl == owner { continue }
                    totalForeignEdges += 1
                    if !opponents.contains(nCtrl) {
                        allForeignAreOpponents = false
                        break
                    }
                    enemyEdgeCount[nCtrl, default: 0] += 1
                }
                if !allForeignAreOpponents { break }
            }
            guard allForeignAreOpponents, totalForeignEdges >= 2, !enemyEdgeCount.isEmpty else { continue }
            let sortedTargets = enemyEdgeCount.sorted { a, b in
                a.value != b.value ? a.value > b.value : a.key < b.key
            }
            guard let target = sortedTargets.first?.key else { continue }
            for cp in comp {
                let cpid = cp.fieldString("id")
                transferEconomy(r, cpid, owner, target)
                cp.controller = JS(target)
                cp.legalOwner = JS(target)
                let num = Wars.provinceNumber(s, cpid)
                if num > 0 { stripOffice(r, num) }
                ownerCounts[owner, default: 1] -= 1
                ownerCounts[target, default: 0] += 1
                healed += 1
            }
        }
        return healed
    }

    /// v38.5.9 动态战争分数计算器（范围 `[-100, +100]`，正值代表进攻方占优，负值代表防守方占优）：
    /// 综合考量：占领敌方原始领土比例、首都陷落（±35）、双方军力战损比与持续厌战压迫。
    public static func evaluateDynamicWarScore(_ r: JS, campaign c: JS) -> Double {
        let all = c.coalition.isNull ? (c.participants.asArray + c.destroyedParticipants.asArray) : c.coalition.members.asArray
        var side0 = Set<String>(), side1 = Set<String>()
        for m in all {
            let sid = m.stateId.asInt
            let nid = nation(r, sid)
            guard !nid.isEmpty else { continue }
            if m.side.asInt == 0 { side0.insert(nid) } else { side1.insert(nid) }
        }
        guard !side0.isEmpty && !side1.isEmpty else { return 0.0 }

        var occBy0 = 0, occBy1 = 0
        var total0 = 0, total1 = 0
        var capBonus = 0.0
        var capitals0 = Set<String>(), capitals1 = Set<String>()
        for n0 in side0 { if let cp = Rebellion.capitalProvince(r, n0) { capitals0.insert(cp) } }
        for n1 in side1 { if let cp = Rebellion.capitalProvince(r, n1) { capitals1.insert(cp) } }

        for p in r.world.provinces.asArray {
            let pid = p.fieldString("id")
            let ctrl = p.fieldString("controller")
            let legal = p.legalOwner.optionalString ?? ctrl
            if side0.contains(legal) {
                total0 += 1
                if side1.contains(ctrl) {
                    occBy1 += 1
                    if capitals0.contains(pid) { capBonus -= 35.0 }
                }
            } else if side1.contains(legal) {
                total1 += 1
                if side0.contains(ctrl) {
                    occBy0 += 1
                    if capitals1.contains(pid) { capBonus += 35.0 }
                }
            }
        }
        let occScore = (Double(occBy0) / Double(max(1, total1)) - Double(occBy1) / Double(max(1, total0))) * 65.0

        var death0 = 0.0, death1 = 0.0
        for pair in c.deaths.asArray where pair.length >= 2 {
            let nid = nation(r, pair[0].asInt)
            let d = max(0.0, pair[1].asNumber)
            if side0.contains(nid) { death0 += d }
            else if side1.contains(nid) { death1 += d }
        }
        let lossScore = (death0 + death1 > 0.1) ? ((death1 - death0) / (death0 + death1)) * 22.0 : 0.0
        return max(-100.0, min(100.0, occScore + capBonus + lossScore))
    }
}

extension JS {
    var optionalBool: Bool? { if case .bool(let b) = storage { return b }; return nil }
}
