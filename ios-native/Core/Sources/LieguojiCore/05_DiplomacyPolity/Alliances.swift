import Foundation

extension DeclarationEngine {
    public enum AllianceAction: Equatable { case join(alliance: Int), create(target: Int), destroy(alliance: Int) }
    /// native-war/alliance nativeUpdateAlliance on the typed diplomacy world: join an acceptable
    /// alliance, found one with a suitable neighbour, or (a superpower) dissolve its own. Spends 100
    /// power on success; random picks use the world's diplomacy stream.
    public func allianceDecision(_ w: inout DiplomacyWorld, nation: Int, enabled: Bool, sinceAction: Int, sinceJoin: Int?, age: Int?) -> AllianceAction? {
        let f = Native.fr
        guard w.nations[nation].pools.power > 100, sinceAction >= 3 else { return nil }
        var c = Context(engine: self, world: w)
        defer { w = c.w }
        let a = nation, current = c.states[a].alliance
        func finish(_ action: AllianceAction) -> AllianceAction { c.w.nations[nation].pools.power = f(c.w.nations[nation].pools.power - 100); return action }
        func isAtWar(_ s: Int) -> Bool { !c.enemies(s).isEmpty }
        func members(_ alliance: Int) -> [Int] { c.w.alliances[alliance].members }
        func randomIndex(_ count: Int) -> Int { Int((c.w.random() * Double(count)).rounded(.down)) }
        if enabled && current == nil && !c.superPower(a) {
            if !isAtWar(a) {
                var acceptable = [Int]()
                for (k, v) in c.w.alliances.enumerated() where !v.ended {
                    let m = v.members
                    guard m.count > 1, m.contains(where: { !c.states[$0].dead }) else { continue }
                    var ok = true
                    for n in m { if !(c.affinity(n, a) >= 0) || isAtWar(n) { ok = false; break } }
                    if ok && m.contains(where: { c.states[$0].neighbors.contains(c.states[a].id) }) { acceptable.append(k) }
                }
                if !acceptable.isEmpty { return finish(.join(alliance: acceptable[randomIndex(acceptable.count)])) }
            }
            var targets = [Int]()
            if !c.states[a].dead {
                for b in c.states.indices where b != a {
                    let s = c.states[b]
                    guard !s.dead, s.id != 0, !s.vassal, s.alliance == nil, !c.atWar(a, b), c.states[a].neighbors.contains(s.id) || c.states[a].seaNeighbors.contains(s.id), !c.superPower(b),
                          c.strength(a) <= f(c.strength(b) * 3), c.strength(b) <= f(c.strength(a) * 3) else { continue }
                    if c.affinity(a, b) > 5 { targets.append(b) }
                }
            }
            if !targets.isEmpty { return finish(.create(target: targets[randomIndex(targets.count)])) }
        }
        if let current, c.superPower(a), (sinceJoin ?? 0) >= 7, (age ?? 0) >= 10 {
            let m = members(current), outsiders = c.states.indices.filter { c.states[$0].id != 0 && !c.states[$0].dead && c.states[$0].alliance != current }
            func strength(_ list: [Int]) -> Double { f(list.reduce(0.0) { $0 + c.strength($1) }) }
            var affinity = 0.0
            for n in m where n != a { affinity = f(affinity + c.affinity(a, n)) }
            if f(strength(m) * 0.5) > strength(outsiders) || affinity < 0 { return finish(.destroy(alliance: current)) }
        }
        return nil
    }
}

extension DiplomacyBridge {
    /// evaluateAlliance47 on the run state.
    @discardableResult
    public static func evaluateAlliance(_ r: JS, _ nationId: String, engine: DeclarationEngine) -> String? {
        // v11.0.0 历史剧本「史实路线」先拦截再算外交力：全面禁止 AI 自主新建/乱拉/解散同盟（杜绝“德瑞联盟”且不白扣 100 外交力）
        if UnitKinds.enabled && HistoricalEvents.isHistoricalRoute(r) { return nil }
        guard r.diplomacy.worldAuto.isTruthy, r.diplomacy.nations[nationId].optionalBool == true, Vassals.overlord(r, nationId) == nil,
              let i = r.world.nations.asArray.firstIndex(where: { $0.id.asString == nationId }) else { return nil }
        if !Vassals.alive(r, nationId) { return nil }
        func years(_ t: JS) -> Int { People.yearSince(r, t.isNull ? r.alliances.originTime.asNumber : t.asNumber) }
        let current = Vassals.allianceOf(r, nationId)
        var w = cachedWorld(r)
        let known = w.relations.count
        let action = engine.allianceDecision(&w, nation: i, enabled: r.alliances.enabled.isTruthy, sinceAction: years(r.alliances.lastAction[nationId]),
                                             sinceJoin: current.map { years($0.joinedTime) }, age: current.map { years($0.startedTime) })
        mirrorRelations(r, w, from: known)
        let s = r.nativeDiplomacy
        s.rng = JS(Double(w.rng)); s.draws = JS(w.draws); s.nations[nationId].pools.power = JS(w.nations[i].pools.power)
        if action == nil {
            updateCachedWorld(r, w, mutated: false)
            return nil
        }
        updateCachedWorld(r, w, mutated: true)
        guard let action else { return nil }
        // v8.0.0 历史剧本「史实路线」严格锁盟保护：AI 不可随意解散、退出或跨阵营背刺历史同盟（轴心/同盟/抗日统一战线等）
        if UnitKinds.enabled && HistoricalEvents.isHistoricalRoute(r) {
            switch action {
            case .destroy(let k):
                let recs = r.alliances.records.asArray
                if recs.indices.contains(k), recs[k].unbreakable.isTruthy {
                    return nil
                }
            case .join, .create:
                // 史实路线下已属锁定历史阵营的国家不得随意改换门庭，新阵营加入交由历史事件链按史实触发
                if let cur = current, cur.unbreakable.isTruthy {
                    return nil
                }
            }
        }
        let records = r.alliances.records.asArray, now = JS(f(r.life.gameTime.asNumber))
        let result: String
        switch action {
        case .join(let k):
            let v = records[k]
            v.members.push(JS(nationId)); v.joinedTime = now.clone(); Vassals.bump(r.alliances)
            ArmyOrders.allianceChanged(r, members: Set(v.members.asArray.map(\.asString)))
            People.announce(r, kind: "diplomacy", text: "\(Vassals.name(r, nationId))加入\(v.name.asString)", reason: "今后的外部战争按当前盟约决定参战；不补入既有战争。", nations: v.members.asArray.map(\.asString), province: nil)
            r.alliances.lastAction[nationId] = now.clone(); result = "join"
        case .create(let b):
            let target = r.world.nations[b].id.asString, id = r.alliances.nextId.asNumber
            r.alliances.nextId = JS(id + 1)
            let v = JS.object()
            v.id = JS(id); v.name = JS("\(Vassals.name(r, nationId))-\(Vassals.name(r, target))联盟"); v.founders = .array([JS(nationId), JS(target)]); v.members = .array([JS(nationId), JS(target)])
            v.startedTime = now.clone(); v.joinedTime = JS(-100); v.startedTick = r.clock.tick.clone(); v.endedTick = .null; v.unbreakable = JS(false)
            r.alliances.records.push(v); Vassals.bump(r.alliances)
            ArmyOrders.allianceChanged(r, members: [nationId, target])
            People.announce(r, kind: "diplomacy", text: "\(Vassals.name(r, nationId))与\(Vassals.name(r, target))结成联盟", reason: "双方将在今后的宣战中共同参战；联盟不转移领土。", nations: [nationId, target], province: nil)
            r.alliances.lastAction[nationId] = now.clone(); result = "create"
        case .destroy(let k):
            _ = Vassals.dissolve(r, records[k], actor: nationId); result = "destroy"
        }
        Vassals.bump(r.alliances); Vassals.bump(s)
        return result
    }
}

/// v8.0.0 历史同盟快捷查询与锁盟保护入口（封装 Vassals 底层记录）。
public enum Alliances {
    public static func areAllies(_ r: JS, _ a: String, _ b: String) -> Bool {
        guard a != b, let al = Vassals.allianceOf(r, a) else { return false }
        return al.members.asArray.contains { $0.asString == b }
    }

    public static func isLockedHistorical(_ r: JS, _ nationId: String) -> Bool {
        guard HistoricalEvents.isHistoricalRoute(r), let al = Vassals.allianceOf(r, nationId) else { return false }
        return al.unbreakable.isTruthy
    }

    @discardableResult
    public static func leave(_ r: JS, _ nationId: String, force: Bool = false) -> (ok: Bool, reason: String) {
        guard let al = Vassals.allianceOf(r, nationId) else {
            return (false, "当前未加入任何同盟")
        }
        if !force && al.unbreakable.isTruthy && HistoricalEvents.isHistoricalRoute(r) {
            return (false, "史实路线下【\(al.name.asString)】为锁定历史阵营，不可随意退盟")
        }
        let ok = Vassals.leaveAlliance(r, nationId, force: force)
        return ok ? (true, "已退出【\(al.name.asString)】") : (false, "当前无法退出该同盟")
    }
}

/// v39.0.4 通用抗敌统一战线 / 反侵略联军引擎（仅 App 规则启用，零影响经典 Golden 测试）：
/// - 暂停成员国之间的内部内战与冲突（自动停火并设长停战期）；
/// - 成员国间自动共享军通、海港与补给线；
/// - 对共同外部侵略者及其在战附庸自动联合宣战；
/// - 定期调度地方盟友/军阀 35%–55% 的机动兵力作为远征援军驰援主战前线（配合 v39.0.2 零飞地归属解析，收复城池自动归还法理原主）；
/// - 侵略者战败或停战后自动和平解散，恢复常规外交。
public enum UnitedFront {
    public static func shareFront(_ r: JS, _ a: String, _ b: String) -> Bool {
        guard a != b, !r.regimes.isNull, !r.regimes.unitedFronts.isNull else { return false }
        for uf in r.regimes.unitedFronts.asArray where uf.active.isTruthy {
            var hasA = false, hasB = false
            for m in uf.members.asArray {
                let s = m.optionalString ?? ""
                if s == a { hasA = true }
                else if s == b { hasB = true }
                if hasA && hasB { return true }
            }
        }
        return false
    }

    public static func activeFronts(_ r: JS) -> [JS] {
        guard !r.regimes.isNull, !r.regimes.unitedFronts.isNull else { return [] }
        return r.regimes.unitedFronts.asArray.filter { $0.active.isTruthy }
    }

    @discardableResult
    public static func form(
        _ r: JS,
        id: String,
        name: String,
        leaderId: String,
        aggressorId: String,
        memberIds: [String],
        silent: Bool = false,
        coordinateOnly: Bool = false
    ) -> Bool {
        guard !r.regimes.isNull, !leaderId.isEmpty, !aggressorId.isEmpty, leaderId != aggressorId else { return false }
        var seen = Set<String>()
        var aliveMembers = [String]()
        for raw in ([leaderId] + memberIds) {
            guard !raw.isEmpty, raw != aggressorId, seen.insert(raw).inserted, Vassals.alive(r, raw) else { continue }
            aliveMembers.append(raw)
        }
        guard aliveMembers.count >= 2, Vassals.alive(r, aggressorId) else { return false }

        if r.regimes.unitedFronts.isNull { r.regimes.unitedFronts = .array([]) }
        let nowDay = r.world.day.asNumber

        // 1. 暂停所有成员国之间的内部内战与对立
        for i in 0..<aliveMembers.count {
            for j in (i + 1)..<aliveMembers.count {
                let ma = aliveMembers[i], mb = aliveMembers[j]
                if let rel = Wars.relation(r, ma, mb) {
                    if rel.status.asString == "war" {
                        rel.status = JS("peace")
                        rel.sinceDay = JS(nowDay)
                    }
                    rel.truceUntilDay = JS(max(rel.truceUntilDay.optionalNumber ?? 0, nowDay + 720))
                }
            }
        }
        if !r.nativeWars.isNull, !r.nativeWars.campaigns.isNull {
            let memberSet = Set(aliveMembers)
            let s = r.nativeWars
            for c in s.campaigns.asArray where c.endedTick.isNull {
                let parts = Wars.participantNations(s, c)
                if parts.count >= 2 && parts.allSatisfy({ memberSet.contains($0) }) {
                    _ = PeaceBridge.settle(r, c, reason: 11)
                }
            }
        }

        // 2. 收集外部侵略者及其全部现役附庸，全体成员联合宣战
        var hostileTargets: [String] = [aggressorId]
        if !r.vassals.isNull, !r.vassals.records.isNull {
            for rec in r.vassals.records.asArray where rec.endedTick.isNull && rec.overlordId.optionalString == aggressorId {
                if let vid = rec.vassalId.optionalString, !vid.isEmpty, Vassals.alive(r, vid), !hostileTargets.contains(vid) {
                    hostileTargets.append(vid)
                }
            }
        }
        // In the July 1937 opening, military access and supply coordination
        // precede the army reorganization. Each entry into combat is separate.
        for m in aliveMembers where !coordinateOnly {
            for h in hostileTargets where m != h {
                if let rel = Wars.relation(r, m, h), rel.status.asString != "war" {
                    rel.status = JS("war")
                    rel.sinceDay = JS(nowDay)
                    rel.truceUntilDay = JS(0)
                }
            }
        }

        // 3. 写入或更新统一战线记录
        var list = r.regimes.unitedFronts.asArray
        let rec: JS
        if let idx = list.firstIndex(where: { $0.id.optionalString == id }) {
            rec = list[idx]
        } else {
            rec = JS.object()
            rec.id = JS(id)
            rec.startedDay = JS(Int(nowDay))
            list.append(rec)
        }
        rec.name = JS(name)
        rec.leaderId = JS(leaderId)
        rec.aggressorId = JS(aggressorId)
        if coordinateOnly { rec["coordinateOnly"] = JS(true) }
        rec.members = .array(aliveMembers.map { JS($0) })
        rec.active = JS(true)
        r.regimes.unitedFronts = .array(list)

        if !silent {
            let aggName = r.world.nations.asArray.first { $0.id.asString == aggressorId }?.name.optionalString ?? aggressorId
            _ = People.announce(
                r,
                kind: "diplomacy",
                text: "【统一战线】\(name)正式结成，一致抵御\(aggName)！",
                reason: "共 \(aliveMembers.count) 方停止内争、共享军通与海港补给，协同出兵奔赴前线；收复故土将自动归还法理主权方。",
                nations: aliveMembers + [aggressorId],
                province: nil
            )
        }
        return true
    }

    /// 每 12 日（含第 3 日首轮响应）维护统一战线纪律并派遣各地方盟友 35%–55%（中值 45%）机动兵力作为远征军驰援主战前线。
    public static func dailyTick(_ r: JS, soa: WorldSoA, space: [Armies.Located]) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              !r.regimes.unitedFronts.isNull, r.regimes.unitedFronts.length > 0 else { return }
        let day = r.world.day.safeOptionalInt ?? 0
        guard day == 3 || day % 12 == 0 else { return }

        let provinces = r.world.provinces.asArray
        var aliveSet = Set<String>()
        for p in provinces {
            let c = p.fieldString("controller")
            if !c.isEmpty { aliveSet.insert(c) }
        }
        let playerNation = r.regimes.playerNation.optionalString
        var manualSet = Set(r.voyages.manualArmies.asArray.map(\.asString))
        if !r.armyOrders.isNull, !r.armyOrders.manual.isNull {
            for (k, v) in r.armyOrders.manual.objectEntries where v.isTruthy { manualSet.insert(k) }
        }

        var armiesByNation = [String: [Armies.Located]]()
        for loc in space where loc.army.fieldString("status") != "destroyed" && loc.army.troops.asNumber > 0 {
            armiesByNation[loc.army.fieldString("nationId"), default: []].append(loc)
        }

        for uf in r.regimes.unitedFronts.asArray where uf.active.isTruthy {
            let agg = uf.aggressorId.optionalString ?? ""
            let leader = uf.leaderId.optionalString ?? ""
            let started = uf.startedDay.safeOptionalInt ?? 0
            let aliveMembers = uf.members.asArray.compactMap(\.optionalString).filter { aliveSet.contains($0) }

            var hostileSet: Set<String> = aliveSet.contains(agg) ? [agg] : []
            if !r.vassals.isNull, !r.vassals.records.isNull {
                for rec in r.vassals.records.asArray where rec.endedTick.isNull && rec.overlordId.optionalString == agg {
                    if let vid = rec.vassalId.optionalString, aliveSet.contains(vid) { hostileSet.insert(vid) }
                }
            }

            let anyStillAtWar = aliveMembers.contains { m in hostileSet.contains { soa.isAtWar(m, $0) } }
            if hostileSet.isEmpty || aliveMembers.count < 2 || (!anyStillAtWar && day - started > 30) {
                uf.active = JS(false)
                let fname = uf.name.optionalString ?? "抗敌统一战线"
                _ = People.announce(r, kind: "diplomacy", text: "\(fname)功成解散",
                                    reason: "共同外患战事已歇，各成员国恢复常规外交自主。", nations: aliveMembers, province: nil)
                continue
            }

            let memberSet = Set(aliveMembers)
            for i in 0..<aliveMembers.count {
                let ma = aliveMembers[i]
                for j in (i + 1)..<aliveMembers.count {
                    let mb = aliveMembers[j]
                    if soa.isAtWar(ma, mb), let rel = Wars.relation(r, ma, mb) {
                        rel.status = JS("peace")
                        rel.truceUntilDay = JS(Double(day + 360))
                    }
                }
                if uf["coordinateOnly"].isTruthy { continue }
                for h in hostileSet where !soa.isAtWar(ma, h) {
                    if let rel = Wars.relation(r, ma, h) {
                        rel.status = JS("war")
                        rel.sinceDay = JS(Double(day))
                        rel.truceUntilDay = JS(0)
                    }
                }
            }

            var frontTargets = [(idx: Int, priority: Int)]()
            for (idx, p) in provinces.enumerated() {
                let ctrl = p.fieldString("controller")
                if hostileSet.contains(ctrl) {
                    let bordersAlliance = p.neighbors.asArray.contains { nb in
                        guard let ni = soa.provIndex[nb.asString], ni < provinces.count else { return false }
                        return memberSet.contains(provinces[ni].fieldString("controller"))
                    }
                    if bordersAlliance {
                        let legal = p.legalOwner.optionalString ?? ""
                        frontTargets.append((idx, memberSet.contains(legal) ? 3 : 2))
                    }
                } else if ctrl == leader {
                    let bordersHostile = p.neighbors.asArray.contains { nb in
                        guard let ni = soa.provIndex[nb.asString], ni < provinces.count else { return false }
                        return hostileSet.contains(provinces[ni].fieldString("controller"))
                    }
                    if bordersHostile { frontTargets.append((idx, 1)) }
                }
            }
            guard !frontTargets.isEmpty else { continue }
            frontTargets.sort { a, b in a.priority != b.priority ? a.priority > b.priority : a.idx < b.idx }

            var cursor = 0
            for m in aliveMembers where m != leader && m != playerNation {
                if uf["coordinateOnly"].isTruthy && !hostileSet.contains(where: { soa.isAtWar(m, $0) }) { continue }
                let myArmies = armiesByNation[m] ?? []
                guard myArmies.count >= 2 else { continue }
                let quota = max(1, min(myArmies.count - 1, Int((Double(myArmies.count) * 0.45).rounded())))
                var alreadyFront = 0
                var idleHome = [Armies.Located]()
                for loc in myArmies {
                    let aid = loc.army.fieldString("id")
                    let st = loc.army.fieldString("status")
                    if st == "fighting" || st == "retreating" || manualSet.contains(aid) {
                        alreadyFront += 1
                        continue
                    }
                    let pCtrl = loc.province?.fieldString("controller") ?? ""
                    let moving = loc.travel.fieldString("status") == "moving"
                    if hostileSet.contains(pCtrl) || (pCtrl == leader && moving) {
                        alreadyFront += 1
                    } else if !moving && loc.army.troops.asNumber >= 1500 &&
                                ArmyOrders.availableForOperation(r, id: aid, day: day, manual: manualSet) {
                        idleHome.append(loc)
                    }
                }
                let needSend = max(0, quota - alreadyFront)
                guard needSend > 0, !idleHome.isEmpty else { continue }
                idleHome.sort { $0.army.troops.asNumber > $1.army.troops.asNumber }
                for loc in idleHome.prefix(needSend) {
                    let tgt = frontTargets[cursor % frontTargets.count]
                    cursor += 1
                    _ = ArmyOrders.issue(r, loc.army.fieldString("id"), .move(province: tgt.idx, retreat: false),
                                         space: space, here: loc, soa: soa,
                                         coordinatedReason: "奉联合战线调令，前往前线支援盟军。", assignment: "supporting")
                }
            }
        }
    }
}
