import Foundation

/// The original's world-editor orders 停止所有战争 and 解除所有同盟, and an army's service record
/// (军团信息: where it was raised, how long it has served, its battles and the enemies it struck down).
extension NativeEngine {
    /// 停止所有战争: every war between states ends in a white peace (civil wars and rebellions go on).
    func stopAllWars() -> (ok: Bool, reason: String) {
        let r = run
        let open = r.nativeWars.campaigns.asArray.filter { $0.endedTick.isNull && $0.internal.isNull }
        guard !open.isEmpty else { return (false, "天下没有进行中的国与国战争。") }
        for c in open where c.endedTick.isNull { _ = PeaceBridge.settle(r, c, reason: 11) }
        War26.reconcileForces(r, []); Government.reconcileContinuity(r); DiplomacyBridge.reconcile(r)
        let text = "诏令天下罢兵"
        People.announce(r, kind: "diplomacy", text: text, reason: "全局指令：\(open.count)场国与国的战争就地停战，各国已占之地按停战处理；内战与叛乱不受影响。", nations: [], province: nil)
        afterGlobalOrder()
        return (true, "\(text)：\(open.count)场战争停战。")
    }

    /// 煽动叛乱 (the original's InciteRebellion: 「随机省份煽动叛乱，成立新的国家」): a random province of
    /// the state, not its capital and not a battlefield, rises and founds a new state.
    func inciteRebellion(_ index: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), !r.foundings.isNull else { return (false, "这个世界没有启用叛乱规则。") }
        let id = nations[index].id.asString, capital = Rebellion.capitalProvince(r, id)
        let list = r.world.provinces.asArray.filter { $0.controller.asString == id && $0.id.asString != capital && !Rebellion.provinceAtWar(r, $0.id.asString) }
        guard list.count >= 2 else { return (false, "该国州郡太少，煽动不起叛乱。") }
        for p in list.shuffled() where Rebellion.tryRebel(r, p.id.asString, force: true) {
            afterGlobalOrder()
            return (true, "\(p.name.asString)揭竿而起，自立为国。")
        }
        return (false, "煽动未成：各州郡都无人响应。")
    }
    /// 解除所有同盟: every alliance is dissolved (the states may ally again later if 自主结盟 is on).
    func dissolveAllAlliances() -> (ok: Bool, reason: String) {
        let r = run
        guard !r.alliances.isNull else { return (false, "这个世界没有联盟。") }
        let live = r.alliances.records.asArray.filter { $0.endedTick.isNull && $0.members.length > 0 }
        guard !live.isEmpty else { return (false, "天下没有现存的联盟。") }
        var done = 0
        for v in live where Vassals.dissolve(r, v, actor: v.members[0].asString, force: true) { done += 1 }
        People.announce(r, kind: "diplomacy", text: "诏令解散天下诸盟", reason: "全局指令：\(done)个联盟解散，盟约不再约束参战。", nations: [], province: nil)
        afterGlobalOrder()
        return (true, "\(done)个联盟已解散。")
    }

    /// 军团信息: the army's home province, days in service, battles, troops it struck down and lost, and
    /// what its commanders are about (the AI's own reason).
    public func armyRecord(_ id: String) -> Data? {
        let r = run
        guard let a = r.world.armies.asArray.first(where: { $0.id.asString == id }) else { return nil }
        let o = JS.object(), provinces = r.world.provinces.asArray
        let home = r.tactics.forces[id].homeId.optionalString ?? a.originId.optionalString ?? ""
        o.home = JS(provinces.firstIndex { $0.id.asString == home } ?? -1)
        let since = r.forceSpeed.armies[id].initializedTick.optionalNumber
        let rawDays = since.map { max(0, ((r.clock.tick.asNumber - $0) / 120).rounded(.down)) } ?? 0
        o.days = JS(rawDays.isFinite ? max(0, rawDays) : 0)
        let curTroops = a.troops.asNumber.isFinite ? max(0, a.troops.asNumber) : 0
        let rawFull = r.tactics.forces[id].fullStrength.optionalNumber ?? curTroops
        o.full = JS(max(curTroops, rawFull.isFinite ? rawFull : curTroops).rounded())
        o.levy = JS(r.tactics.forces[id].kind.optionalString == "emergency")
        let rec = r.regimes.isNull || r.regimes.record.isNull ? JS.null : r.regimes.record[id]
        let kills = rec.isNull ? 0 : (rec.kills.optionalNumber ?? 0)
        let losses = rec.isNull ? 0 : (rec.losses.optionalNumber ?? 0)
        let battles = rec.isNull ? 0 : (rec.battles.optionalNumber ?? 0)
        o.kills = JS(kills.isFinite ? max(0, kills).rounded() : 0)
        o.losses = JS(losses.isFinite ? max(0, losses).rounded() : 0)
        o.battles = JS(battles.isFinite ? max(0, battles).rounded() : 0)
        o.rank = JS(ArmyLedger.rank(r, id))
        o.reason = JS(r.armyAutonomy.armies[id].reason.optionalString ?? "")
        let orders = r.armyAutonomy.armies[id]
        if !orders.orderReceipts.isNull {
            o.orders = .array(Array(orders.orderReceipts.asArray.suffix(6)))
        }
        if !orders.lastRejection.isNull { o.lastRejection = orders.lastRejection }
        // 当前战役 and the campaigns it has fought in.
        let all = r.regimes.isNull || r.regimes.campaigns.isNull ? [] : r.regimes.campaigns.list.asArray.filter { c in c.armies.asArray.contains { $0.asString == id } }
        o.campaigns = JS(all.count)
        o.campaign = JS(all.last { $0.end.isNull }?.name.optionalString ?? "")
        // v4.2.2 陆军深度战术状态、兵种相克表与全数值透明修正拆解
        let unitKey = r.units[id].optionalString ?? "Infantry"
        let nid = a.nationId.asString
        let form = ArmyTactics.formation(r, armyId: id)
        let fldOrder = ArmyTactics.fieldOrder(r, armyId: id)
        let vet = ArmyTactics.veterancyInfo(r, armyId: id, nationId: nid)
        let positions = Armies.space(r)
        let useRelays = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        var supply = ArmyTactics.SupplyContext(r, space: useRelays ? positions : nil)
        let locProv = positions.first(where: { $0.army.id.asString == id })?.province.flatMap { supply.soa.provIndex[$0.fieldString("id")] }
        let sup = ArmyTactics.supplyStatus(r, army: a, provinceIndex: locProv, ctx: &supply)
        let counters = ArmyTactics.counterReport(for: unitKey)
        o.formation = JS(form.rawValue); o.formationLabel = JS(form.label); o.formationNote = JS(form.note)
        o.fieldOrder = JS(fldOrder.rawValue); o.fieldOrderLabel = JS(fldOrder.label); o.fieldOrderNote = JS(fldOrder.note)
        o.veterancyLabel = JS(vet.label); o.veterancyBonus = JS(vet.combatPct)
        o.supplyState = JS(sup.state.rawValue); o.supplyLabel = JS(sup.state.label); o.supplyReason = JS(sup.reason)
        o.countersStrong = .array(counters.strong.map { JS($0) })
        o.countersWeak = .array(counters.weak.map { JS($0) })
        var bRows = [JS]()
        func addB(_ label: String, _ val: String, _ tone: String = "neutral") {
            let row = JS.object(); row.label = JS(label); row.value = JS(val); row.tone = JS(tone); bRows.append(row)
        }
        let uKind = UnitKinds.byKey[unitKey]
        addB("兵种基础（\(uKind?.name ?? unitKey)）", "战力 ×\(String(format: "%.2f", uKind?.power ?? 1)) · 移速 ×\(String(format: "%.2f", uKind?.speed ?? 1))")
        addB("当前战阵：\(form.label)", form.note, form == .standard ? "neutral" : "good")
        addB("战场军令：\(fldOrder.label)", fldOrder.note, fldOrder == .normal ? "neutral" : "good")
        if vet.combatPct > 0 { addB("老兵勋阶：\(vet.label)（\(vet.battles)战）", "攻防 +\(vet.combatPct)%", "good") }
        addB("后勤补给：\(sup.state.label)", sup.reason, sup.state == .full ? "good" : "bad")
        let milTech = WorldDepth.techLevel(r, nation: nid, branch: .military)
        if milTech > 1 { addB("军备科技（\(milTech)阶）", "攻防 +\((milTech - 1) * 5)% · 破城 +\((milTech - 1) * 6)%", "good") }
        let br = Regimes.armyBranch(r, armyId: id, unitKey: unitKey)
        addB("军制职能", br.roleNote)
        if let wg = Regimes.warGodAura(r, nationId: nid) { addB("战神谱光环（\(wg.name)）", wg.buffSummary, "good") }
        o.breakdown = .array(bRows)
        return Data(o.json.utf8)
    }
}

/// 军团战史 (app rules): kept on the run so it is saved with the world.
enum ArmyLedger {
    static func entry(_ r: JS, _ id: String) -> JS {
        if r.regimes.record.isNull { r.regimes.record = JS.object() }
        if r.regimes.record[id].isNull { r.regimes.record[id] = JS.object() }
        return r.regimes.record[id]
    }
    static var on: Bool { UnitKinds.enabled }
    /// Troops struck down by `attacker` and lost by `victim` in one volley.
    static func hit(_ r: JS, attacker: String, victim: String, troops: Double) {
        guard on, !r.regimes.isNull, troops > 0 else { return }
        let a = entry(r, attacker); a.kills = JS((a.kills.optionalNumber ?? 0) + troops)
        let v = entry(r, victim); v.losses = JS((v.losses.optionalNumber ?? 0) + troops)
    }
    /// Allocate whole casualties once, after overkill, fractional carry and pursuit.
    /// Stable keys break equal remainders independently of dictionary order.
    static func shares(_ casualties: Int, by weights: [String: Double]) -> [(key: String, count: Int)] {
        guard casualties > 0 else { return [] }
        let keys = weights.keys.sorted().filter { weights[$0]!.isFinite && weights[$0]! > 0 }
        guard let first = keys.first else { return [] }
        if keys.count == 1 { return [(first, casualties)] }
        let total = keys.reduce(0.0) { $0 + weights[$1]! }
        guard total.isFinite else { return [] }
        var left = casualties
        var rows = [(key: String, count: Int, fraction: Double)]()
        for key in keys {
            let exact = Double(casualties) * (weights[key]! / total)
            let whole = min(left, Int(exact.rounded(.down)))
            rows.append((key, whole, exact - Double(whole)))
            left -= whole
        }
        rows.sort { $0.fraction == $1.fraction ? $0.key < $1.key : $0.fraction > $1.fraction }
        for i in 0..<min(left, rows.count) { rows[i].count += 1 }
        return rows.compactMap { $0.count > 0 ? ($0.key, $0.count) : nil }
    }

    static let duelLimit = 12

    /// A shared province is not a contact. Keep both directions so an army
    /// joining later can also appear in the first participant's final report.
    private struct GateFront {
        let first, second: JS
        var armies = [String: JS]()
        var links = [String: Set<String>]()

        mutating func add(_ a: JS, _ b: JS) {
            let lhs = a.fieldString("id"), rhs = b.fieldString("id")
            armies[lhs] = a
            armies[rhs] = b
            links[lhs, default: []].insert(rhs)
            links[rhs, default: []].insert(lhs)
        }
    }

    private static func directOpponents(_ r: JS, _ space: [Armies.Located], contacts: [ForceContact],
                                        gates: inout [String: GateFront]) -> [String: Set<String>] {
        guard !contacts.isEmpty, let bridge = Armies.bridge else { return [:] }
        let graph = bridge.graph
        // A reciprocal crossing stops on the shared gate before either
        // column changes province. Verify the two actual legs, never infer
        // participants from adjacency, a nearby province or a screen badge.
        func atGate(_ side: Armies.Located, towards other: Int, point: TravelPoint) -> Bool {
            let travel = bridge.travel(side.travel)
            guard !travel.crossed, travel.status == .moving, let leg = graph.segment(travel),
                  !leg.local, leg.a == side.cell, leg.b == other else { return false }
            return Float(travel.offset) == Float(leg.toGate) &&
                Float(point.x) == Float(leg.gate.x) && Float(point.y) == Float(leg.gate.y)
        }
        var live = [String: Int]()
        for (i, v) in space.enumerated() where v.army.fieldString("status") == "fighting" && v.army.fieldNumber("troops") > 0 {
            let id = v.army.fieldString("id")
            guard !id.isEmpty else { continue }
            let key = Daily.key("army", id)
            if live.updateValue(i, forKey: key) != nil { live[key] = -1 }
        }
        var links = [String: Set<String>]()
        for pair in contacts {
            guard let i = live[pair.a], let j = live[pair.b], i >= 0, j >= 0, i != j else { continue }
            let a = space[i], b = space[j]
            guard let pa = a.province, let pb = b.province,
                  let pid = pa.id.optionalString, let other = pb.id.optionalString, !pid.isEmpty, !other.isEmpty,
                  graph.ids.indices.contains(a.cell), graph.ids.indices.contains(b.cell),
                  pair.cellA == Int(graph.ids[a.cell]), pair.cellB == Int(graph.ids[b.cell]),
                  let n = a.army.nationId.optionalString, let m = b.army.nationId.optionalString,
                  !n.isEmpty, !m.isEmpty, n != m else { continue }
            if pair.area.hasPrefix("gate/") {
                let first = pair.cellA < pair.cellB
                guard UnitKinds.enabled, r.regimes.enabled.isTruthy, pid != other,
                      !graph.isSea(a.cell), !graph.isSea(b.cell),
                      pair.area == "gate/\(min(pair.cellA, pair.cellB))/\(max(pair.cellA, pair.cellB))",
                      atGate(a, towards: b.cell, point: pair.pointA),
                      atGate(b, towards: a.cell, point: pair.pointB),
                      RunWindow.atWar(r, n, m) else { continue }
                gates[pair.area, default: GateFront(first: first ? pa : pb, second: first ? pb : pa)].add(a.army, b.army)
                continue
            }
            guard pid == other, pair.area == "land/" + pid else { continue }
            let lhs = a.army.fieldString("id"), rhs = b.army.fieldString("id")
            links[lhs, default: []].insert(rhs)
            links[rhs, default: []].insert(lhs)
        }
        return links
    }

    private static func recordOpponents(_ campaign: JS, armies: [JS], links: [String: Set<String>]) {
        guard campaign.pairedReports.isTruthy else { return }
        for army in armies {
            let id = army.fieldString("id"), member = campaign.participants[id]
            guard !member.isNull, let rivals = links[id] else { continue }
            if member.duels.isNull { member.duels = .object() }
            for foe in rivals.sorted() where member.duels[foe].isNull {
                guard member.duels.objectCount < duelLimit, !campaign.participants[foe].isNull else {
                    member.duelsTrimmed = JS(true)
                    continue
                }
                let row = JS.object()
                row.losses = JS(0); row.inflicted = JS(0)
                member.duels[foe] = row
            }
        }
    }

    static func recordDuelLoss(_ r: JS, province: String, attacker: String, victim: String, count: Int) {
        let book = r.regimes.campaigns
        guard count > 0, let i = book.active[province].safeOptionalInt, i >= 0, i < book.list.length else { return }
        let campaign = book.list[i]
        guard campaign.pairedReports.isTruthy, campaign.end.isNull,
              (campaign.gateArea.optionalString ?? campaign.province.optionalString) == province else { return }
        let struck = campaign.participants[attacker].duels[victim]
        let lost = campaign.participants[victim].duels[attacker]
        if !struck.isNull { struck.inflicted = JS(struck.inflicted.asNumber + Double(count)) }
        if !lost.isNull { lost.losses = JS(lost.losses.asNumber + Double(count)) }
    }

    /// 战役 (the original's CampaignManager): the first battle in a province opens a campaign named after
    /// it, 第N次某地战役 (N counts that province's campaigns); every army that fights there joins it, and
    /// it ends after three days without fighting. Kept in regimes.campaigns (list, per-province count,
    /// the active one by province).
    static func campaigns(_ r: JS, _ space: [Armies.Located]) {
        let contacts = r.forceContacts.pairs.length > 0 ? Armies.bridge?.contacts(r) : nil
        campaigns(r, space, contacts: contacts)
    }

    static func campaigns(_ r: JS, _ space: [Armies.Located], contacts: [ForceContact]?) {
        guard on, !r.regimes.isNull else { return }
        if r.regimes.campaigns.isNull {
            let b = JS.object(); b.list = .array(); b.count = JS.object(); b.active = JS.object(); r.regimes.campaigns = b
        }
        let book = r.regimes.campaigns, day = r.world.day.asNumber
        // The live motion phase always supplies a frame, including an empty
        // frame at disengagement. Legacy callers can supply a roster alone.
        var gates = [String: GateFront]()
        let links = contacts.map { directOpponents(r, space, contacts: $0, gates: &gates) }
        var fighting = [String: (province: JS, armies: [JS])]()
        for v in space where v.army.fieldString("status") == "fighting" {
            guard let p = v.province, v.army.fieldNumber("troops") > 0 else { continue }
            if let links, links[v.army.fieldString("id")] == nil { continue }
            fighting[p.fieldString("id"), default: (p, [])].armies.append(v.army)
        }
        for (area, gate) in gates {
            fighting[area] = (gate.first, gate.armies.keys.sorted().compactMap { gate.armies[$0] })
        }
        if fighting.isEmpty && book.active.objectCount == 0 { return }
        // v30.0.0：彻底消除每步 O(N×C) 全城扫描（27国×528城=14,256次查表/步！），仅在确需判定都城保卫战播报时 O(C+N) 惰性构建。
        var lazyCapitals: Set<String>? = nil
        func isCapitalProv(_ pid: String) -> Bool {
            if let caps = lazyCapitals { return caps.contains(pid) }
            let citiesArr = r.world.cities.asArray
            var cityProv = [String: String](minimumCapacity: citiesArr.count)
            for c in citiesArr {
                let cid = c.fieldString("id")
                if !cid.isEmpty { cityProv[cid] = c.fieldString("provinceId") }
            }
            var caps = Set<String>()
            for n in r.world.nations.asArray {
                if let cid = n.capitalId.optionalString, let cpid = cityProv[cid], !cpid.isEmpty {
                    caps.insert(cpid)
                }
            }
            lazyCapitals = caps
            return caps.contains(pid)
        }
        var admitted = [String: JS]()
        var gateAdmitted = [String: JS](), gateOpponents = [String: Set<String>]()
        for pid in fighting.keys.sorted() {
            let (p, armies) = fighting[pid]!
            let gate = gates[pid]
            let c: JS
            if let i = book.active[pid].optionalNumber { c = book.list[Int(i)] } else {
                let n = (book.count[pid].optionalNumber ?? 0) + 1
                book.count[pid] = JS(n)
                let x = JS.object()
                let place = gate.map { "\(p.name.asString)与\($0.second.name.asString)交界" } ?? p.name.asString
                let title = Int(n) <= 1 ? "\(place)之战" : "第\(Int(n))次\(place)之战"
                x.name = JS(title); x.province = p.id.clone(); x.start = JS(day); x.end = .null
                if let gate {
                    x.gateArea = JS(pid)
                    x.otherProvince = gate.second.id.clone()
                }
                x.armies = .array(); x.states = .array(); x.peak = JS(0); x.announced = JS(false)
                if links != nil { x.pairedReports = JS(true) }
                // Match the province report window. Older campaigns retain their
                // original IDs and statistics without accumulating names forever.
                if book.list.length >= 128 {
                    let old = book.list[book.list.length - 128]
                    old.delete("participants")
                    old.delete("journeyChanges")
                }
                book.active[pid] = JS(book.list.length); book.list.push(x)
                c = x
            }
            c.last = JS(day)
            var ids = Set(c.armies.asArray.map(\.asString)), states = Set(c.states.asArray.map(\.asString))
            for a in armies {
                if ids.insert(a.fieldString("id")).inserted {
                    c.armies.push(a.id.clone())
                    if c.armies.length <= 128 && book.active[pid].asInt >= book.list.length - 128 {
                        if c.participants.isNull { c.participants = .object() }
                        let atEntry = JS.object()
                        atEntry.name = a.name.clone()
                        atEntry.day = JS(day)
                        atEntry.strength = JS(max(0, a.troops.asInt))
                        atEntry.nationId = a.nationId.clone()
                        if r.regimes.enabled.isTruthy { atEntry.journey = .array() }
                        c.participants[a.fieldString("id")] = atEntry
                        if r.regimes.enabled.isTruthy {
                            let aid = a.fieldString("id"), key = Daily.key("army", aid)
                            if let gate {
                                gateAdmitted[key] = atEntry
                                gateOpponents[key] = Set((gate.links[aid] ?? []).compactMap { gate.armies[$0]?.nationId.optionalString })
                            } else {
                                admitted[key] = atEntry
                            }
                        }
                    }
                }
                if states.insert(a.fieldString("nationId")).inserted { c.states.push(a.nationId.clone()) }
            }
            if let links { recordOpponents(c, armies: armies, links: gate?.links ?? links) }
            let troops = armies.reduce(0.0) { $0 + $1.fieldNumber("troops") }
            if troops > c.peak.asNumber { c.peak = JS(troops) }
            // A border engagement must not announce a battle inside either city.
            if gate != nil { continue }
            // 仅真正的大规模会战或都城保卫战记入史册播报，且全局冷却 ≥ 120 日，彻底消除「第1次某某战役」低质刷屏。
            let lastDay = book.lastAnnouncedDay.optionalNumber ?? -999
            if !c.announced.isTruthy && (day - lastDay) >= 120 && (c.peak.asNumber >= 24_000 || c.armies.length >= 4 || (c.peak.asNumber >= 12_000 && isCapitalProv(pid))) {
                c.announced = JS(true)
                book.lastAnnouncedDay = JS(day)
                let stList = c.states.asArray.map(\.asString).sorted()
                let peakWan = String(format: "%.1f万", c.peak.asNumber / 10000.0)
                var gapNote = ""
                if stList.count >= 2, UnitKinds.enabled {
                    let eraNow = HistoricalEra.current(r)
                    let ranked = stList.map { ($0, WorldDepth.techLevel(r, nation: $0, branch: .military), Int(NuclearWarfare.airPower(r, nationId: $0).rounded())) }
                        .sorted { ($0.1 * 100 + $0.2) > ($1.1 * 100 + $1.2) }
                    let top = ranked[0], bot = ranked[ranked.count - 1]
                    let tDiff = top.1 - bot.1
                    let aDiff = top.2 - bot.2
                    if tDiff >= 2 && eraNow.isModernAirEra && aDiff >= 25 {
                        gapNote = " \(Vassals.name(r, top.0))凭借\(tDiff)阶装备代差与绝对制空优势实施火力碾压。"
                    } else if tDiff >= 2 {
                        gapNote = " \(Vassals.name(r, top.0))依托\(tDiff)阶军备科技代差（\(WorldDepth.TechBranch.military.tierName(top.1, era: eraNow))）占据压倒性火力优势。"
                    } else if eraNow.isModernAirEra && aDiff >= 30 {
                        gapNote = " \(Vassals.name(r, top.0))掌握战区制空权（制空差 +\(aDiff)），对地面目标展开空地协同突击。"
                    }
                }
                People.announce(r, kind: "battle", text: "\(c.name.asString)爆发", reason: "\(stList.map { Vassals.name(r, $0) }.joined(separator: "、"))投入兵力逾\(peakWan)在\(p.name.asString)展开主力会战。\(gapNote)", nations: stList, province: pid)
            }
        }
        if !admitted.isEmpty { recordFirstContacts(r, space, members: admitted) }
        if !gateAdmitted.isEmpty { recordFirstContacts(r, space, members: gateAdmitted, verified: gateOpponents) }
        if r.regimes.enabled.isTruthy { observeJourneys(r, book: book, space: space) }
        for pid in book.active.objectKeys where fighting[pid] == nil {
            let c = book.list[book.active[pid].asInt]
            if day - (c.last.optionalNumber ?? day) >= 3 { c.end = JS(day); book.active.delete(pid) }
        }
    }

    // The campaign is a province/time bucket. Only direct, same-frame
    // contacts establish opponents. A shared enemy does not establish allies.
    static let opponentLimit = 3
    static func reportNationName(_ raw: JS) -> String? {
        guard let value = raw.optionalString, !value.isEmpty, value.utf8.count <= 72,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    private static func firstLandOpponents(_ r: JS, _ space: [Armies.Located], members: [String: JS]) -> [String: Set<String>] {
        guard let graph = Armies.bridge?.graph, let contacts = r.forceContacts.pairs.optionalArray,
              !contacts.isEmpty else { return [:] }
        var positions = [String: Int](), uncertain = Set<String>()
        for i in space.indices {
            let id = space[i].army.fieldString("id")
            if !id.isEmpty, positions.updateValue(i, forKey: Daily.key("army", id)) != nil {
                uncertain.insert(Daily.key("army", id))
            }
        }
        var opponents = [String: Set<String>]()
        for pair in contacts where !pair.fieldString("area").hasPrefix("gate/") {
            let a = pair.fieldString("a"), b = pair.fieldString("b")
            guard members[a] != nil || members[b] != nil else { continue }
            guard a != b, let i = positions[a], let j = positions[b],
                  !uncertain.contains(a), !uncertain.contains(b),
                  space[i].army.fieldString("status") == "fighting", space[j].army.fieldString("status") == "fighting",
                  let pid = space[i].province?.id.optionalString, !pid.isEmpty, pid == space[j].province?.id.optionalString,
                  pair.area.optionalString == "land/" + pid,
                  graph.ids.indices.contains(space[i].cell), graph.ids.indices.contains(space[j].cell),
                  pair.cellA.safeOptionalInt == Int(graph.ids[space[i].cell]),
                  pair.cellB.safeOptionalInt == Int(graph.ids[space[j].cell]),
                  let n = space[i].army.nationId.optionalString, let m = space[j].army.nationId.optionalString,
                  n != m, !n.isEmpty, !m.isEmpty else {
                // Do not attach a stale cell or fleet to a land front.
                if members[a] != nil { members[a]?.contactIncomplete = JS(true) }
                if members[b] != nil { members[b]?.contactIncomplete = JS(true) }
                continue
            }
            if members[a] != nil { opponents[a, default: []].insert(m) }
            if members[b] != nil { opponents[b, default: []].insert(n) }
        }
        return opponents
    }

    private static func recordFirstContacts(_ r: JS, _ space: [Armies.Located], members: [String: JS],
                                            verified: [String: Set<String>]? = nil) {
        var names = [String: JS](), duplicate = Set<String>()
        for n in r.world.nations.asArray {
            guard let id = n.id.optionalString, !id.isEmpty else { continue }
            if names.updateValue(n.name, forKey: id) != nil { duplicate.insert(id) }
        }
        func title(_ id: String) -> String? {
            guard !duplicate.contains(id), let name = names[id] else { return nil }
            return reportNationName(name)
        }
        for item in members.values {
            if let name = title(item.fieldString("nationId")) { item.nationAtEntry = JS(name) }
        }
        let opponents = verified ?? firstLandOpponents(r, space, members: members)
        guard !opponents.isEmpty else { return }
        // Resolve only at first admission, never from live diplomacy on report open.
        let registry = r.nativeWars
        var byState = [Int: String](), seen = Set<String>()
        var validMap = true
        for entry in registry.nationIds.optionalArray ?? [] {
            guard let state = entry[0].safeOptionalInt, let nation = entry[1].optionalString,
                  !nation.isEmpty, seen.insert(nation).inserted, byState[state] == nil else { validMap = false; break }
            byState[state] = nation
        }
        var wars = [(id: Int, sides: [String: Int], declaring: Int?)]()
        var warIDs = Set<Int>()
        if validMap {
            for war in registry.campaigns.optionalArray ?? [] where war.endedTick.isNull {
                guard let id = war.id.safeOptionalInt, id >= 0, warIDs.insert(id).inserted,
                      let roster = war.participants.optionalArray else { validMap = false; break }
                var sides = [String: Int]()
                for part in roster {
                    guard let state = part.stateId.safeOptionalInt, let nation = byState[state],
                          let side = part.side.safeOptionalInt, (0...1).contains(side),
                          sides.updateValue(side, forKey: nation) == nil else { validMap = false; break }
                }
                let a = sides[war.fieldString("attacker")], b = sides[war.fieldString("defender")]
                let current = war.openedTick.safeOptionalInt.map { $0 >= 0 && $0 <= r.clock.tick.asInt } == true
                let known = current && war.history.optionalString == "complete" && a != nil && b != nil && a != b
                wars.append((id, sides, known ? a : nil))
            }
        }
        for (key, nations) in opponents {
            guard let item = members[key], let nation = item.nationId.optionalString else { continue }
            let labels = nations.sorted().compactMap(title).prefix(opponentLimit)
            if !labels.isEmpty { item.contactsAtEntry = .array(labels.map { JS($0) }) }
            if labels.count < nations.count { item.contactIncomplete = JS(true) }
            guard validMap, !item.contactIncomplete.isTruthy, !item.nationAtEntry.isNull else { continue }
            // One unique active war must explain every observed pair. Do not
            // choose the first war in a multi-front engagement.
            let candidates = wars.filter { war in
                guard let mine = war.sides[nation] else { return false }
                return nations.contains { war.sides[$0] == 1 - mine }
            }
            guard candidates.count == 1, let war = candidates.first, let declaring = war.declaring,
                  let mine = war.sides[nation], nations.allSatisfy({ war.sides[$0] == 1 - mine }) else { continue }
            item.initialWarId = JS(war.id)
            item.initialWarRole = JS(mine == declaring ? "declaring" : "responding")
        }
    }


    // A campaign keeps at most one initial point per recorded participant and
    // 24 further observations across the whole roster. 128 * (128 + 24) = 19,456.
    static let journeyLimit = 6
    static let campaignChangeLimit = 24
    enum JourneyState: Int {
        case fighting, retreating, moving, stopped, blocked, aboard
    }

    /// Snapshot the current contact frame only. Never use a route's future nodes,
    /// a province target, a planned voyage, or an army's mutable name as evidence.
    private static func observeJourneys(_ r: JS, book: JS, space: [Armies.Located]) {
        guard !space.isEmpty, let bridge = Armies.bridge,
              let day = r.world.day.safeOptionalInt, day >= 0,
              let tick = r.clock.tick.safeOptionalInt, tick >= 0 else { return }
        let graph = bridge.graph
        var live = [String: Int](minimumCapacity: space.count)
        for i in space.indices {
            let id = space[i].army.fieldString("id")
            if live.updateValue(i, forKey: id) != nil { live[id] = -1 }
        }
        func action(_ v: Armies.Located, id: String) -> JourneyState? {
            let passage = r.regimes.passages[id]
            if passage.loaded.isTruthy {
                guard passage.stage.optionalString != "missing", graph.isSea(v.cell),
                      passage.armyId.optionalString == id, passage.nation.optionalString == v.army.nationId.optionalString,
                      let fid = passage.carrierFleetId.optionalString, !fid.isEmpty,
                      let ship = Naval.fleets(r).first(where: { $0.id.optionalString == fid }),
                      ship.status.optionalString != "lost", ship.nationId.optionalString == passage.nation.optionalString,
                      ship.passageArmyId.optionalString == id, CarrierTransit.owns(r, ship),
                      let serial = passage.id.optionalString, !serial.isEmpty else { return nil }
                let vessel = bridge.travel(r.fleetPositions.records[fid])
                guard !vessel.nodes.isEmpty else { return nil }
                let loc = graph.location(vessel)
                guard loc.cell == v.cell, loc.point == graph.location(bridge.travel(v.travel)).point else { return nil }
                return .aboard
            }
            switch v.army.fieldString("status") {
            case "fighting": return .fighting
            case "retreating": return .retreating
            case "destroyed", "embarked": return nil
            default: break
            }
            switch v.travel.fieldString("status") {
            case "moving": return .moving
            case "arrived", "halted": return .stopped
            case "blocked": return .blocked
            default: return nil
            }
        }
        let list = book.list
        book.active.forEachValue { ref in
            guard let index = ref.safeOptionalInt, index >= max(0, list.length - 128), index < list.length else { return }
            let campaign = list[index]
            guard campaign.end.isNull, campaign.participants.objectCount > 0 else { return }
            var used = campaign.journeyChanges.safeOptionalInt ?? 0
            guard (0...campaignChangeLimit).contains(used) else { return }
            let before = used
            // Use the stored order so scarce slots are assigned identically after a save.
            for source in campaign.armies.asArray.prefix(128) {
                guard let id = source.optionalString, !id.isEmpty,
                      let i = live[id], i >= 0 else { continue }
                let v = space[i], member = campaign.participants[id]
                guard let first = member.day.safeOptionalInt, first <= day,
                      let nation = member.nationId.optionalString, !nation.isEmpty, nation == v.army.nationId.optionalString,
                      member.journey.isArray, v.travel === r.armyPositions.records[id],
                      graph.ids.indices.contains(v.cell), graph.provinces.indices.contains(v.cell),
                      let leg = v.travel.leg.safeOptionalInt, leg >= 0, leg < v.travel.nodes.length else { continue }
                let current = leg + (v.travel.crossed.isTruthy ? 1 : 0)
                let cell = Int(graph.ids[v.cell]), province = Int(graph.provinces[v.cell])
                guard current < v.travel.nodes.length, v.travel.nodes[current].safeOptionalInt == cell,
                      let state = action(v, id: id) else { continue }
                let points = member.journey
                if points.length == 0 {
                    guard first == day, state == .fighting, let province = v.province?.id.optionalString,
                          province == campaign.province.optionalString || province == campaign.otherProvince.optionalString else { continue }
                } else {
                    let last = points[points.length - 1]
                    guard last.length == 5, last[0].asInt <= day, last[1].asInt <= tick,
                          last[2].asInt != cell || last[4].asInt != state.rawValue else { continue }
                }
                let full = points.length >= journeyLimit || (points.length > 0 && used >= campaignChangeLimit)
                if full {
                    if !member.journeyTrimmed.isTruthy { member.journeyTrimmed = JS(true) }
                    if points.length < 2 { continue }
                }
                let sample = JS.array([JS(day), JS(tick), JS(cell), JS(province), JS(state.rawValue)])
                if full {
                    // Preserve the first sighting and the most recent observations.
                    member.journey = .array([points[0]] + Array(points.asArray.dropFirst(2)) + [sample])
                } else {
                    if points.length > 0 { used += 1 }
                    points.push(sample)
                }
            }
            if used != before { campaign.journeyChanges = JS(used) }
        }
    }

    /// 军功等级 (app rules): an army hardens with the battles it has fought — 新军, 劲旅 (2+), 精锐 (6+),
    /// 百战之师 (12+). Each rank strikes 6% harder and takes 4% less.
    static let ranks = ["新军", "劲旅", "精锐", "百战之师"]
    static func rank(_ r: JS, _ id: String) -> Int {
        guard on, !r.regimes.isNull, !r.regimes.record.isNull else { return 0 }
        let b = r.regimes.record[id].battles.optionalNumber ?? 0
        return b >= 12 ? 3 : b >= 6 ? 2 : b >= 2 ? 1 : 0
    }
    /// Damage multiplier for `attacker` striking `victim` by their ranks.
    static func veterancy(_ r: JS, attacker: String, victim: String) -> Double {
        (1 + 0.06 * Double(rank(r, attacker))) * (1 - 0.04 * Double(rank(r, victim)))
    }
    /// An army entering a battle.
    static func battle(_ r: JS, _ id: String) {
        guard on, !r.regimes.isNull else { return }
        let e = entry(r, id); e.battles = JS((e.battles.optionalNumber ?? 0) + 1)
    }
}

/// 族谱操作 (the original's FamilyTreeUI actions: 添加配偶、添加子女、处死): edits to one house's members.
extension NativeEngine {
    func familyAction(_ personId: Int, action: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let p = People.person(r, personId) else { return (false, "人物不存在。") }
        guard p.isAlive.asBool else { return (false, "此人已故。") }
        let name = p.identity.name.optionalString ?? p.firstName.optionalString ?? "此人"
        switch action {
        case "kill":
            People.die(r, p, cause: "executed")
            People.recordHistory(r, kind: "family", text: "\(name)被处死", reason: "族谱中下令处死；其官职、家主与王位按原作规则由他人继承。", nations: [], province: nil)
            afterGlobalOrder()
            return (true, "\(name)已被处死。")
        case "spouse":
            guard p.age.asInt >= 16 else { return (false, "未满十六岁，不能婚配。") }
            if p.spouseId.asInt != 0, People.person(r, p.spouseId.asInt)?.isAlive.asBool == true { return (false, "此人已有配偶。") }
            guard !r.nobility.isNull, p.familyId.asInt > 0 else { return (false, "此人不属任何家族。") }
            let family = r.kin.families[p.familyId.asInt.description]
            guard !family.isNull else { return (false, "此人不属任何家族。") }
            let random = Nobility.Random(n: r.nobility), gender = p.gender.asInt == 0 ? 1 : 0
            let culture = p.cultureName.optionalString ?? family.cultureName.asString, profile = Nobility.cultures[culture]
            let isJPImperial = UnitKinds.enabled && NamingCatalog.isJapaneseImperialFamily(r, family: family)
            let givenPool = UnitKinds.enabled ? NamingCatalog.givenNames(r, culture: culture, gender: gender) : (gender == 0 ? profile.givenMale : profile.givenFemale).asArray.map(\.asString)
            let rawHouses: [String] = {
                if !UnitKinds.enabled { return profile.houses.asArray.map(\.asString) }
                if isJPImperial && culture == "japanese" { return NamingCatalog.japaneseImperialConsortHouses }
                return NamingCatalog.houseNames(r, culture: culture)
            }()
            guard !givenPool.isEmpty, !rawHouses.isEmpty else { return (false, "此人的文化没有人名表。") }
            let famHouse = NamingCatalog.cleanSurname(family.surname.optionalString ?? p.lastName.optionalString ?? "")
            let otherHouses = rawHouses.filter { $0 != famHouse }
            let housePool = otherHouses.isEmpty ? rawHouses : otherHouses
            let first = givenPool[random.intRange(0, givenPool.count)], last = housePool[random.intRange(0, housePool.count)]
            let s = Nobility.createNamed(r, first: first, last: last, gender: gender, culture: culture, source: "spouse", religionId: p.religionId, identity: Nobility.personName(culture, given: first, house: last, gender: gender), random: random)
            s.natalSurname = JS(last)
            var age = Native.fr(p.age.asNumber + random.floatRange(-6, 6)); if age < 16 { age = random.floatRange(16, 20) }
            let life = r.life
            s.birthTime = JS(Native.fr(life.gameTime.asNumber - age * 365.25 * life.secondsPerDay.asNumber))
            s.age = JS(People.yearSince(r, s.birthTime.asNumber, now: r.kin.ageTime.asNumber))
            s.familyId = family.id.clone(); s.stateId = p.stateId.clone()
            p.spouseId = s.id.clone(); s.spouseId = p.id.clone(); p.marriageType = JS(0); s.marriageType = JS(0)
            family.memberIds.push(s.id.clone()); r.kin.persons[s.id.asInt.description] = s
            let lp = JS.object(); lp.source = JS("native-family"); lp.birthTime = s.birthTime.clone(); lp.age = s.age.clone(); lp.initialAge = .null; lp.updatedMonth = r.kin.lastAgeMonth.clone()
            life.persons[s.id.asInt.description] = lp
            Nobility.bump(r.people); Nobility.bump(r.kin); Nobility.bump(life)
            let spouseName = s.identity.name.optionalString ?? first
            People.recordHistory(r, kind: "family", text: "\(name)与\(spouseName)成婚", reason: "族谱中为其婚配。", nations: [family.nationId.asString], province: nil)
            return (true, "\(name)与\(spouseName)成婚。")
        case "child":
            guard !r.nobility.isNull, let spouse = People.person(r, p.spouseId.asInt), spouse.isAlive.asBool else { return (false, "此人尚无在世配偶，先为其婚配。") }
            let mother = p.gender.asInt == 1 ? p : spouse, father = mother === p ? spouse : p
            guard mother.gender.asInt == 1, father.gender.asInt == 0 else { return (false, "夫妇无法生育。") }
            guard mother.age.asInt <= 50 else { return (false, "母亲年事已高，不能生育。") }
            guard mother.childrenIds.length < 10 else { return (false, "子女已经太多。") }
            let familyId = father.familyId.asInt > 0 ? father.familyId.asInt : mother.familyId.asInt
            guard familyId > 0, !r.kin.families[familyId.description].isNull else { return (false, "此人不属任何家族。") }
            let before = mother.childrenIds.length
            Nobility.createChild(r, r.nobility, familyId.description, mother, Nobility.Random(n: r.nobility))
            guard mother.childrenIds.length > before, let child = People.person(r, mother.childrenIds.asArray.last!.asInt) else { return (false, "未能添子。") }
            let childName = child.identity.name.optionalString ?? child.firstName.optionalString ?? ""
            return (true, "\(name)家添\(child.gender.asInt == 1 ? "女" : "子")\(childName)。")
        case "promoteHead":
            guard p.familyId.asInt > 0 else { return (false, "此人不属任何家族。") }
            let family = r.kin.families[p.familyId.asInt.description]
            guard !family.isNull else { return (false, "家族不存在。") }
            guard family.headId.asInt != p.id.asInt else { return (false, "\(name)已是家主。") }
            family.headId = p.id.clone()
            p.isHistoricallyImportant = JS(true)
            let nextHeir = People.findSuccessor(r, family, p)
            family.heirId = JS(nextHeir != nil && nextHeir!.id.asInt != p.id.asInt ? nextHeir!.id.asNumber : 0)
            Nobility.bump(r.kin)
            let famName = NamingCatalog.familyDisplayName(r, familyId: family.id.asInt.description, long: true)
            People.recordHistory(r, kind: "family", text: "\(name)出任\(famName)家主", reason: "族谱中立为新任家主。", nations: [family.nationId.asString], province: nil)
            return (true, "\(name)已立为家主。")
        case "setHeir":
            guard p.familyId.asInt > 0 else { return (false, "此人不属任何家族。") }
            let famKey = p.familyId.asInt.description
            let family = r.kin.families[famKey]
            guard !family.isNull else { return (false, "家族不存在。") }
            guard family.headId.asInt != p.id.asInt else { return (false, "家主本人不能兼作继承人。") }
            let prevHeirId = family.heirId.asInt
            let bypassed = prevHeirId > 0 && prevHeirId != p.id.asInt
            family.heirId = p.id.clone()
            p.isHistoricallyImportant = JS(true)
            Nobility.bump(r.kin)
            var extraNote = ""
            // 废长立幼／易储代价：若绕过原定继承人，原储君母族外戚与同国大族关系受挫。
            if bypassed, !r.nobility.isNull, let prevHeir = People.person(r, prevHeirId), prevHeir.isAlive.asBool {
                let nid = family.nationId.optionalString ?? ""
                let motherNatal = People.person(r, prevHeir.motherId.asInt).flatMap { NamingCatalog.cleanSurname($0.natalSurname.optionalString ?? $0.lastName.optionalString ?? "") }
                if let natal = motherNatal, !natal.isEmpty {
                    for (otherId, otherFam) in r.nobility.families.objectEntries where otherFam.nationId.optionalString == nid && otherId != famKey {
                        let s = NamingCatalog.cleanSurname(r.kin.families[otherId].surname.optionalString ?? "")
                        if s == natal {
                            FamilyPolitics.adjustRelation(r, otherId, famKey, delta: -20)
                            extraNote = "；易储引发外戚\(NamingCatalog.houseLabel(s))强烈不满（关系 −20）"
                            break
                        }
                    }
                }
                if extraNote.isEmpty {
                    for (otherId, otherFam) in r.nobility.families.objectEntries where otherFam.nationId.optionalString == nid && otherId != famKey {
                        FamilyPolitics.adjustRelation(r, otherId, famKey, delta: -6)
                    }
                    extraNote = "；易储之举引得朝中诸族议论（他族关系 −6）"
                }
            }
            let famName = NamingCatalog.familyDisplayName(r, familyId: family.id.asInt.description, long: true)
            People.recordHistory(r, kind: "family", text: "\(famName)立\(name)为继承人", reason: "族谱中指定家族继承人\(extraNote)。", nations: [family.nationId.asString], province: nil)
            return (true, "已指定\(name)为继承人\(extraNote)。")
        default:
            return (false, "无此操作。")
        }
    }
}

/// 在此立国 (the original's world editor: a new state in a chosen province): peacefully, or by rising
/// against its owner (a rebellion in that province).
extension NativeEngine {
    func foundNation(_ province: Int, war: Bool) -> (ok: Bool, reason: String) {
        let r = run, provinces = r.world.provinces.asArray
        guard provinces.indices.contains(province) else { return (false, "州郡不存在。") }
        let p = provinces[province], pid = p.id.asString, owner = p.controller.asString
        guard !r.foundings.isNull, Vassals.alive(r, owner) else { return (false, "此地无主，或这个世界没有建国规则。") }
        guard r.world.cities.asArray.contains(where: { $0.provinceId.asString == pid }) else { return (false, "此州没有城池，无法立国。") }
        guard provinces.filter({ $0.controller.asString == owner }).count >= 2 else { return (false, "这是该国最后一州，无法再分出新国。") }
        if war {
            guard Rebellion.tryRebel(r, pid, force: true) else { return (false, "此州无人响应起事。") }
            afterGlobalOrder()
            return (true, "\(p.name.asString)举兵反抗，自立为国。")
        }
        let record = Founding.foundState(r, parent: owner, provinces: [pid], reason: "世界编辑：\(p.name.asString)和平独立，按原作新国家初始化领袖与家族。")
        Wars.reconcileLosses(r); Vassals.reconcileAlliances(r); DiplomacyBridge.reconcile(r); Wars.reconcileIdentities(r)
        afterGlobalOrder()
        let name = r.world.nations.asArray.first { $0.id.asString == record.nationId.asString }?.name.asString ?? "新国"
        return (true, "\(name)于\(p.name.asString)和平立国。")
    }
}

/// 圣地 (the original's MapReligionManager holy provinces and the HolyCity city type): each religion
/// followed by a living state has one holy province. It is chosen once (the most populous province
/// held by a state of that faith) and kept, wherever the border moves; the player may set it.
extension Regimes {
    static func holyProvinces(_ r: JS, soa existingSoA: WorldSoA? = nil) -> [(religion: String, province: Int)] {
        guard !r.regimes.isNull, r.regimes.enabled.isTruthy else { return [] }
        if r.regimes.holy.isNull { r.regimes.holy = .object() }
        let provinces = r.world.provinces.asArray, holy = r.regimes.holy
        let pCount = provinces.count
        var faithOf = [String: String]()
        let civNations = r.civilization.nations
        for n in r.world.nations.asArray {
            let nid = n.fieldString("id")
            if let f = civNations[nid].religionId.optionalString, !f.isEmpty { faithOf[nid] = f }
        }
        var faiths = Set<String>()
        if let soa = existingSoA, soa.provinceCount == pCount {
            var seenNation = [Bool](repeating: false, count: soa.nationCount)
            for i in 0..<pCount {
                let ci = Int(soa.provController[i])
                if ci >= 0 && ci < soa.nationCount && !seenNation[ci] {
                    seenNation[ci] = true
                    if let f = faithOf[soa.nationIds[ci]] { faiths.insert(f) }
                }
            }
        } else {
            for p in provinces {
                if let f = faithOf[p.fieldString("controller")] { faiths.insert(f) }
            }
        }
        let missing = faiths.sorted().filter { !(holy[$0].optionalNumber.map { provinces.indices.contains(Int($0)) } ?? false) }
        if !missing.isEmpty {
            var people = [String: Double](minimumCapacity: pCount)
            for s in r.world.statecraft.provinces.asArray { people[s.fieldString("provinceId")] = s.population.optionalNumber ?? 0 }
            for f in missing {
                var best: (Int, Double)?
                for (i, p) in provinces.enumerated() where faithOf[p.fieldString("controller")] == f {
                    let v = people[p.fieldString("id")] ?? 0
                    if best == nil || v > best!.1 { best = (i, v) }
                }
                if let best { holy[f] = JS(best.0) }
            }
        }
        return holy.objectEntries.compactMap { f, v in v.optionalNumber.map { (f, Int($0)) } }.sorted { $0.religion < $1.religion }
    }
}

extension NativeEngine {
    /// 设为圣地: this province becomes the holy province of its owner's faith (or of `religion`).
    func setHolyProvince(_ province: Int, religion: String?) -> (ok: Bool, reason: String) {
        let r = run, provinces = r.world.provinces.asArray
        guard provinces.indices.contains(province), !r.regimes.isNull, r.regimes.enabled.isTruthy else { return (false, "这个世界没有圣地规则。") }
        let faith = religion ?? r.civilization.nations[provinces[province].controller.asString].religionId.optionalString ?? ""
        guard !faith.isEmpty else { return (false, "此地的主人没有宗教。") }
        if r.regimes.holy.isNull { r.regimes.holy = .object() }
        r.regimes.holy[faith] = JS(province)
        return (true, "\(provinces[province].name.asString)已定为圣地。")
    }
}
