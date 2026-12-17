import Foundation

/// 军令 (the army page): who commands it, holding, marching home, reinforcing from the treasury,
/// splitting, merging, disbanding and renaming. Each acts on the run's own army records, so the
/// simulation carries on from them.
extension NativeEngine {
    private func liveArmy(_ id: String) -> JS? {
        run.world.armies.asArray.first { $0.id.asString == id && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }
    }
    private func isManual(_ id: String) -> Bool { run.voyages.manualArmies.asArray.contains { $0.asString == id } }
    private func setManual(_ id: String, _ on: Bool) {
        ArmyOrders.cancelHomeWait(run, id)
        let r = run
        if on {
            MotionSmoothingV178.cancelConvergence(r, donorId: id)
            OperationalAI.releasePassageOnTakeover(r, armyID: id)
            if !isManual(id) { r.voyages.manualArmies.push(JS(id)) }
        }
        else {
            let handoff = UnitKinds.enabled && r.regimes.enabled.isTruthy && isManual(id)
            r.voyages.manualArmies = .array(r.voyages.manualArmies.asArray.filter { $0.asString != id })
            let row = r.armyAutonomy.armies[id]
            if !row.isNull {
                row.nextTick = JS(0)
                if handoff, let bridge = Armies.bridge, let army = liveArmy(id) {
                    let provinces = r.world.provinces.asArray, graph = bridge.graph
                    let travel = bridge.travel(r.armyPositions.records[id])
                    func provinceAtCell(_ cell: Int) -> Int? {
                        guard graph.provinces.indices.contains(cell) else { return nil }
                        let index = Int(graph.provinces[cell])
                        return provinces.indices.contains(index) ? index : nil
                    }
                    func provinceIndex(_ key: String) -> Int? { provinces.firstIndex { $0.id.optionalString == key } }
                    let current = travel.nodes.isEmpty ? nil : provinceAtCell(graph.location(travel).cell)
                    let carrier = CarrierTransit.inService(r, id)
                    let port = carrier ? r.regimes.passages[id].targetProvId.optionalString.flatMap(provinceIndex) : nil
                    let destination = WarCouncil.manualDestination(saved: row.targetId.optionalString.flatMap(provinceIndex),
                        travel: travel, inCarrierTransit: carrier, carrierTarget: port, provinceAtCell: provinceAtCell)
                    let intent = ManualHandoffPolicy.resolveReleaseIntent(currentProvince: current, activeDestination: destination,
                        isMoving: travel.status == .moving, inCarrierTransit: carrier,
                        isFriendlyCurrent: current.map { provinces[$0].controller.optionalString == army.nationId.optionalString } ?? false)
                    if let target = intent.retainedTarget { row.targetId = provinces[target].id.clone() }
                    else if !intent.preserveCarrier { row.targetId = .null }
                    row.decision = JS(intent.decisionTag)
                    row.reason = JS(intent.retainedTarget == nil ? "交还自主指挥，等待下一次军令评估。" : "交还自主指挥，暂沿用当前军令。")
                } else {
                    row.decision = JS("waiting"); row.targetId = .null
                    row.reason = JS("交还自主指挥，等待下一次军令评估。")
                }
            }
            Vassals.bump(r.armyAutonomy)
        }
        Vassals.bump(r.voyages)
    }

    /// 关注只保留这支部队的编制，不改变由谁指挥。标记随实体存档，退役不留孤立索引。
    public func watchUnit(_ id: String, fleet: Bool, enabled: Bool) -> (ok: Bool, reason: String) {
        let unit = fleet ? Naval.fleets(run).first {
            $0.id.asString == id && $0.status.asString != "lost" && $0.ships.asInt > 0
        } : liveArmy(id)
        guard let unit else { return (false, "这支部队已离开编制。") }
        if enabled { unit.watchedByPlayer = JS(true) }
        else { unit.delete("watchedByPlayer") }
        let name = unit.name.optionalString ?? id
        return (true, enabled ? "已关注\(name)，自动整编将保留本队。" : "已取消关注\(name)。")
    }

    /// 亲自指挥 / 交还 AI.
    public func setArmyManual(_ id: String, manual: Bool) -> (ok: Bool, reason: String) {
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        setManual(id, manual)
        return (true, manual ? "\(a.name.asString)由你亲自指挥，AI 不再调动。" : "\(a.name.asString)交还 AI 自主调度。")
    }

    /// 全军交 AI: the given armies (all armies the player commands when the list is empty) and, with
    /// an empty list, every fleet the player commands go back to the war council at its next pass.
    public func releaseToAI(armyIds: [String]) -> (ok: Bool, reason: String) {
        let r = run
        let ids = armyIds.isEmpty ? r.voyages.manualArmies.asArray.map(\.asString) : armyIds
        var armies = 0
        for id in ids where liveArmy(id) != nil {
            let wasManual = isManual(id)
            setManual(id, false)
            clearArmyWaypoints(id)
            // A box-selected army the AI already commands is sent for a fresh plan as well.
            if !wasManual { let row = r.armyAutonomy.armies[id]; if !row.isNull { row.nextTick = JS(0) } }
            armies += 1
        }
        var fleets = 0
        if armyIds.isEmpty {
            for id in r.voyages.manualFleets.asArray.map(\.asString) { if setFleetManual(id, manual: false).ok { fleets += 1 } }
        }
        if armies == 0 && fleets == 0 { return (false, "没有可交还 AI 的军队。") }
        Vassals.bump(r.armyAutonomy)
        return (true, "\(armies) 支军队" + (fleets > 0 ? "、\(fleets) 支舰队" : "") + "交还 AI，下一轮军机调度即重新部署。")
    }

    /// 驻守: stop where it stands and stay (the AI no longer moves it).
    public func holdArmy(_ id: String) -> (ok: Bool, reason: String) {
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        let travel = run.armyPositions.records[id].status.asString
        if !CarrierTransit.inService(run, id) && (travel == "moving" || travel == "blocked") {
            // Both entry points retire the active route at its current point.
            // A loaded passenger remains under the carrier's authority.
            let stop = order(armyId: id, provinceIndex: -1)
            guard stop.ok else { return stop }
        }
        clearArmyWaypoints(id)
        setManual(id, true)
        let row = run.armyAutonomy.armies[id]
        if UnitKinds.enabled && run.regimes.enabled.isTruthy && !row.isNull && !row.targetId.isNull {
            row.targetId = .null
            Vassals.bump(run.armyAutonomy)
        }
        return (true, "\(a.name.asString)就地驻守。")
    }

    /// 回师: march back to its home province.
    public func returnHome(_ id: String) -> (ok: Bool, reason: String) {
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        let home = run.tactics.forces[id].homeId.optionalString ?? a.originId.optionalString ?? ""
        guard let index = run.world.provinces.asArray.firstIndex(where: { $0.id.asString == home }) else { return (false, "找不到这支军队的驻地。") }
        let out = order(armyId: id, provinceIndex: index)
        return out.ok ? (true, "\(a.name.asString)回师\(run.world.provinces[index].name.asString)。") : out
    }

    /// 补充兵员: refill to full strength from the treasury (half a coin a soldier) and the home
    /// province's people.
    public func reinforceArmy(_ id: String) -> (ok: Bool, reason: String) {
        guard !CarrierTransit.inService(run,id) else { return (false, "接驳期间保留原编制，请先靠岸或取消候船。") }
        let r = run
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        guard a.status.asString != "fighting" else { return (false, "交战中无法补员。") }
        let force = r.tactics.forces[id], full = force.fullStrength.safeOptionalInt ?? a.troops.asInt
        let missing = full - a.troops.asInt
        guard missing > 0 else { return (false, "兵员已满。") }
        let fin = r.finance.nations[a.nationId.asString]
        let gold = fin.gold.optionalNumber ?? 0
        let home = force.homeId.optionalString ?? ""
        let stock = r.world.statecraft.provinces.asArray.first { $0.provinceId.asString == home }
        let people = Int(max(0, (stock?.population.optionalNumber ?? 0) - 100))
        // 战略特产「铁矿」(索引 4) 降低募兵补员军械费用 18%
        let unitCost = (UnitKinds.enabled && Trade.holdings(r, a.nationId.asString)[4, default: 0] > 0) ? 0.41 : 0.5
        let n = min(missing, Int(gold / unitCost), people)
        guard n > 0 else { return (false, gold < unitCost ? "国库不足，无法补员。" : "驻地人口不足，无法补员。") }
        a.troops = JS(a.troops.asInt + n)
        fin.gold = JS(gold - Double(n) * unitCost)
        if let stock { stock.population = JS((stock.population.optionalNumber ?? 0) - Double(n)) }
        let discountNote = unitCost < 0.5 ? "（铁矿特产 −18%）" : ""
        return (true, "\(a.name.asString)补充兵员 \(n) 人，耗金 \(Int((Double(n) * unitCost).rounded()))\(discountNote)。")
    }

    /// 分兵: half the troops form a new army at the same spot, with the same arm, orders and records.
    public func splitArmy(_ id: String) -> (ok: Bool, reason: String) {
        guard !CarrierTransit.inService(run,id) else { return (false, "接驳期间保留原编制，请先靠岸或取消候船。") }
        let r = run, t = r.tactics
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        guard a.status.asString != "fighting", r.reorganization.active[id].isNull else { return (false, "交战或整编中无法分兵。") }
        guard a.troops.asInt >= 400 else { return (false, "兵力不足四百，无法再分。") }
        var nid: String
        repeat { nid = "force-\(t.nextArmyId.asInt)"; t.nextArmyId = JS(t.nextArmyId.asNumber + 1) } while t.forces.has(nid)
        let half = a.troops.asInt / 2
        let b = a.clone()
        b.delete("watchedByPlayer")
        b.delete("namedFormation")
        b.id = JS(nid); b.name = JS(a.name.asString + "分部"); b.troops = JS(half)
        a.troops = JS(a.troops.asInt - half)
        r.world.armies.push(b)
        for table in [r.units, r.tactics.forces, r.armyPositions.records, r.forceSpeed.armies, r.combatPersonnel.armies, r.upperCombat.armies, r.armyAutonomy.armies] where !table[id].isNull {
            table[nid] = table[id].clone()
        }
        if !r.armyPositions.records[nid].isNull { r.armyPositions.records[nid].armyId = JS(nid) }
        let full = max(Double(half * 2), r.tactics.forces[id].fullStrength.optionalNumber ?? Double(half * 2))
        let halfFull = max(Double(half), (full / 2).rounded())
        let remFull = max(Double(a.troops.asInt), full - halfFull)
        if !r.tactics.forces[nid].isNull { r.tactics.forces[nid].fullStrength = JS(halfFull) }
        if !r.tactics.forces[id].isNull { r.tactics.forces[id].fullStrength = JS(remFull) }
        if !r.forceSpeed.armies[nid].isNull { r.forceSpeed.armies[nid].initializedTick = JS(r.clock.tick.asNumber) }
        if isManual(id) { r.voyages.manualArmies.push(JS(nid)) }
        Vassals.bump(r.armyPositions); Vassals.bump(r.armyAutonomy)
        Daily.reconcileMilitaryClock(r)
        return (true, "\(a.name.asString)分出 \(half) 人，另成一军。")
    }

    /// 合兵（v17.8.0 #210–#212）：若两支友军已物理接触则直接并编；若相隔较远则发起真实行军靠拢，接触瞬间平滑合编，彻底告别上帝视角瞬移吸合！
    public func mergeArmy(_ id: String, into target: String) -> (ok: Bool, reason: String) {
        guard !CarrierTransit.inService(run,id) && !CarrierTransit.inService(run,target) else { return (false, "接驳期间保留原编制，请先靠岸或取消候船。") }
        let r = run
        guard id != target, let a = liveArmy(id), let b = liveArmy(target), a.nationId.asString == b.nationId.asString else { return (false, "只能并入本国的另一支军队。") }
        guard a.status.asString != "fighting", b.status.asString != "fighting" else { return (false, "交战中无法合兵。") }
        let reserved = Armies.passengers(r), held = Armies.heldForMeeting(r)
        guard a.status.optionalString != "retreating", b.status.optionalString != "retreating",
              !held.contains(Daily.key("army", id)), !held.contains(Daily.key("army", target)),
              r.reorganization.active[id].isNull, r.reorganization.active[target].isNull,
              !reserved.contains(id), !reserved.contains(target) else {
            return (false, "接战、撤退、整编或载运中的部队须先完成现有任务。")
        }
        let ta = max(0, a.troops.asNumber), tb = max(0, b.troops.asNumber)
        if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy && Armies.bridge != nil {
            if !MotionSmoothingV178.canMergePhysically(r, donorId: id, anchorId: target) {
                if MotionSmoothingV178.startConvergenceMarch(r, donorId: id, anchorId: target, requested: true) {
                    return (true, "\(a.name.asString)正向\(b.name.asString)行军靠拢，物理接触后自动合编。")
                }
                return (false, "当前无法找到两军汇合的陆路。")
            }
            if MotionSmoothingV178.executePhysicalMerge(r, donor: a, anchor: b) {
                Daily.retire(r)
                return (true, "\(a.name.asString)并入\(b.name.asString)，合兵 \(Int((ta + tb).rounded())) 人。")
            }
            return (false, "当前编制、兵力或行军状态不允许合兵。")
        }
        guard let here = Armies.space(r).first(where: { $0.army.id.asString == id })?.province?.id.asString,
              Armies.space(r).first(where: { $0.army.id.asString == target })?.province?.id.asString == here else { return (false, "两军须在同一州郡。") }
        let mergedTroops = Int((ta + tb).rounded())
        let ma = min(100, max(0, a.morale.asNumber)), mb = min(100, max(0, b.morale.asNumber))
        let sa = min(100, max(0, a.supplies.asNumber)), sb = min(100, max(0, b.supplies.asNumber))
        b.morale = JS(min(100, max(0, ((ma * ta + mb * tb) / max(1, ta + tb)).rounded())))
        b.supplies = JS(min(100, max(0, ((sa * ta + sb * tb) / max(1, ta + tb)).rounded())))
        b.troops = JS(mergedTroops)
        let fb = r.tactics.forces[target], fa = r.tactics.forces[id]
        if !fb.isNull {
            let newFull = max(Double(mergedTroops), (fb.fullStrength.optionalNumber ?? tb) + (fa.fullStrength.optionalNumber ?? ta))
            fb.fullStrength = JS(newFull)
        }
        Daily.recordArmyRemoval(r, army: a, reason: "merged", targetName: b.name.optionalString ?? target, targetId: target)
        retire(a)
        return (true, "\(a.name.asString)并入\(b.name.asString)，合兵 \(Int(ta + tb)) 人。")
    }

    /// 解散: the soldiers go home (to the home province's people); the army is removed.
    public func disbandArmy(_ id: String) -> (ok: Bool, reason: String) {
        guard !CarrierTransit.inService(run,id) else { return (false, "接驳期间保留原编制，请先靠岸或取消候船。") }
        let r = run
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        guard a.status.asString != "fighting" else { return (false, "交战中无法解散。") }
        let home = r.tactics.forces[id].homeId.optionalString ?? ""
        if let stock = r.world.statecraft.provinces.asArray.first(where: { $0.provinceId.asString == home }) {
            stock.population = JS((stock.population.optionalNumber ?? 0) + a.troops.asNumber)
        }
        let name = a.name.asString, n = a.troops.asInt
        Daily.recordArmyRemoval(r, army: a, reason: "disbanded")
        retire(a)
        return (true, "\(name)解散，\(n) 人解甲归田。")
    }

    /// 舰队：亲自指挥 / 交还 AI 自主巡防.
    public func setFleetManual(_ id: String, manual: Bool) -> (ok: Bool, reason: String) {
        let r = run
        guard let fl = Naval.fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" }) else { return (false, "这支舰队不存在或已沉没。") }
        if manual {
            if !r.voyages.manualFleets.asArray.contains(where: { $0.asString == id }) { r.voyages.manualFleets.push(JS(id)) }
        } else {
            r.voyages.manualFleets = .array(r.voyages.manualFleets.asArray.filter { $0.asString != id })
            if CarrierTransit.owns(r,fl) { r.regimes.fleetMeta[id].delete("playerMission") }
            fl.patrol = JS(true)
            if !r.navalAutonomy.isNull { let row = r.navalAutonomy.fleets[id]; if !row.isNull { row.nextTick = JS(0) } }
        }
        Vassals.bump(r.voyages)
        return (true, manual ? "\(fl.name.asString)由你亲自指挥。" : "\(fl.name.asString)交还 AI 自主巡防。")
    }

    /// 水师战略任务指令（制海巡弋 / 护航掩护 / 封锁敌港 / 破交袭扰 / 归港修整）。
    public func setFleetMission(_ id: String, mission raw: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let fl = Naval.fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" }) else { return (false, "这支舰队不存在或已沉没。") }
        guard !CarrierTransit.owns(r,fl) else { return (false, "本队正在接驳军团，请先完成本次靠岸。可接管航向或在海上停航。") }
        guard let m = MaritimeWarfare.FleetMission(rawValue: raw) else { return (false, "未知的水师战略指令。") }
        _ = MaritimeWarfare.fleetMeta(r, fleet: fl)
        if !r.regimes.isNull {
            r.regimes.fleetMeta[id].mission = JS(m.rawValue)
            r.regimes.fleetMeta[id].playerMission = JS(true)
        }
        // 下达战略指令后交由舰队立刻按该指令自主执行（并重置下次评估时刻）
        r.voyages.manualFleets = .array(r.voyages.manualFleets.asArray.filter { $0.asString != id })
        fl.patrol = JS(true)
        if !r.navalAutonomy.isNull { let row = r.navalAutonomy.fleets[id]; if !row.isNull { row.nextTick = JS(0) } }
        Vassals.bump(r.voyages)
        return (true, "\(fl.name.asString)奉命执行「\(m.label)」：\(m.note)")
    }

    /// v24.0.0 一键破封锁出击：将指定舰队立即派往同海域正遭敌舰封锁的我方海港（优先解救孤岛受困大军）；若无封锁港则改追歼最近敌舰或敌港。
    public func fleetBreakBlockade(_ id: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let sea = Naval.sea else { return (false, "当前地图尚未形成海港水网。") }
        guard let fl = Naval.fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" }) else {
            return (false, "这支舰队不存在或已沉没。")
        }
        guard !CarrierTransit.owns(r,fl) else { return (false, "本队正在接驳军团，请先完成本次靠岸。可接管航向或在海上停航。") }
        let nation = fl.nationId.asString
        let view = Naval.presence(r)
        guard let actual = view.fleets.first(where: { $0.fleet.id.asString == id }) else {
            return (false, "这支舰队暂不在可航海域中。")
        }
        let comp = sea.component(actual.face)
        let provs = r.world.provinces.asArray
        let idxById = RunWindow.provinceIndexById(r)
        let soa = WorldSoA(r)
        let candidates = sea.ports.filter { sea.component($0.node) == comp }
        // 1) 优先寻访同海域遭封锁或敌占的己方/友邦海港（按距离与是否驻军排序）
        var blockedPorts = [(port: Naval.Port, dist: Double)]()
        for port in candidates {
            guard let pIdx = idxById[port.provinceId], provs.indices.contains(pIdx) else { continue }
            let landOwner = provs[pIdx].controller.asString
            guard landOwner == nation || soa.hasAccess(nation, landOwner) else { continue }
            if MaritimeWarfare.isPortBlockaded(r, provinceId: port.provinceId, landOwner: landOwner) {
                let d = jsHypot(port.center.x - actual.point.x, port.center.y - actual.point.y)
                blockedPorts.append((port, d))
            }
        }
        blockedPorts.sort { $0.dist < $1.dist }
        if let target = blockedPorts.first?.port, let pIdx = idxById[target.provinceId] {
            _ = setFleetManual(id, manual: true)
            let res = fleetOrder(fleetId: id, provinceIndex: pIdx)
            if res.ok {
                return (true, "\(fl.name.asString)全速驰援\(provs[pIdx].name.asString)港，强行破除敌舰封锁！")
            }
            return res
        }
        // 2) 若当前无遭封锁本国港，则直接寻歼同海域最近敌舰附近港口或敌国海港
        let enemyFleets = view.fleets.filter { sea.component($0.face) == comp && soa.isAtWar(nation, $0.fleet.nationId.asString) }
        if !enemyFleets.isEmpty {
            let bestPort = candidates.min { a, b in
                let da = enemyFleets.reduce(Double.infinity) { min($0, jsHypot(a.center.x - $1.point.x, a.center.y - $1.point.y)) }
                let db = enemyFleets.reduce(Double.infinity) { min($0, jsHypot(b.center.x - $1.point.x, b.center.y - $1.point.y)) }
                return da < db
            }
            if let bp = bestPort, let pIdx = idxById[bp.provinceId] {
                _ = setFleetManual(id, manual: true)
                let res = fleetOrder(fleetId: id, provinceIndex: pIdx)
                if res.ok {
                    return (true, "本国海港目前无封锁，\(fl.name.asString)已转赴\(provs[pIdx].name.asString)海域主动寻歼敌舰！")
                }
            }
        }
        return setFleetMission(id, mission: "patrol")
    }

    /// 全军水师战略统调：一键为该国全部现役舰队统一下达制海、护航、封锁、破交或归港修整指令。
    public func setNationNavalDoctrine(_ nationIndex: Int, mission raw: String) -> (ok: Bool, reason: String) {
        let r = run
        let nations = r.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        guard let m = MaritimeWarfare.FleetMission(rawValue: raw) else { return (false, "未知的水师战略指令。") }
        let nid = nations[nationIndex].id.asString
        let myFleets = Naval.fleets(r).filter { $0.nationId.asString == nid && $0.status.asString != "lost" && $0.ships.asInt > 0 }
        guard !myFleets.isEmpty else { return (false, "该国当前尚无现役水师舰队。") }
        let sent = myFleets.filter { setFleetMission($0.id.asString, mission: m.rawValue).ok }.count
        guard sent > 0 else { return (false, "现役舰队均在接驳，保留原航次。") }
        let kept = sent < myFleets.count ? "另有 \(myFleets.count - sent) 支继续接驳。" : ""
        return (true, "\(nations[nationIndex].name.asString)共 \(sent) 支舰队奉行「\(m.label)」。\(kept)")
    }

    /// 以实际航迹、规范泊位和港口归属为准。目标港或靠港途中不能当作已靠泊。
    private func refitHome(_ fl: JS) -> (port: Naval.Port, stock: JS)? {
        let r = run, id = fl.id.asString, nation = fl.nationId.asString
        let state = r.fleetPositions.records[id].status.optionalString
        guard state == "arrived" || state == "halted",
              (r.maritime.retreating[id].optionalNumber ?? -.infinity) <= r.clock.tick.asNumber,
              let bridge = Armies.bridge, let sea = Naval.sea else { return nil }
        let view = Naval.presence(r)
        guard !view.held.contains(Naval.fleetKey(id)),
              let at = view.fleets.first(where: { $0.fleet.id.optionalString == id }) else { return nil }
        let space = Armies.space(r)
        let berth = Naval.exactBerth(r.navalAutonomy.fleets[id], cell: at.cell, bridge: bridge, sea: sea)
        for p in sea.ports where berth == nil || berth == p.id {
            let pid = p.provinceId, pc = r.portControl.ports[pid]
            guard pc.landOwnerId.optionalString == nation, pc.occupierId.optionalString == nation,
                  !MaritimeWarfare.isPortBlockaded(r, provinceId: pid, landOwner: nation),
                  PortSlotSystem.isWithinBerthTolerance(point: at.point, cell: at.cell, port: p,
                      scale: r.scale.optionalNumber ?? 1, harborCells: view.cells[p.id], bridge: bridge, sea: sea),
                  let land = r.world.provinces.asArray.first(where: { $0.id.optionalString == pid }),
                  land.controller.optionalString == nation, land.legalOwner.optionalString == nation,
                  !Naval.landHolders(space, pid).contains(where: { Naval.atWar(r, nation, $0.nationId.asString) }),
                  let stock = r.world.statecraft.provinces.asArray.first(where: { $0.provinceId.optionalString == pid }),
                  let pop = stock.population.optionalNumber, pop.isFinite, pop >= 0,
                  let grain = stock.grain.optionalNumber, grain.isFinite, grain >= 0 else { continue }
            return (p, stock)
        }
        return nil
    }

    /// 调整舰种不影响原有船伤、人员或存粮。改变总数须在本国船坞结算。
    public func setFleetComposition(_ id: String, spec: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let fl = Naval.fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" && $0.ships.asInt > 0 }) else { return (false, "这支舰队不存在或已沉没。") }
        guard !CarrierTransit.owns(r,fl) else { return (false, "本队正在接驳军团，请先完成本次靠岸。可接管航向或在海上停航。") }
        let fields = spec.split(separator: ",", omittingEmptySubsequences: false)
        let parts = fields.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard fields.count == 3, parts.count == 3, parts.allSatisfy({ (0...12).contains($0) }) else { return (false, "舰种编制参数无效。") }
        let h = parts[0], l = parts[1], g = parts[2]
        let total = h + l + g
        guard (1...12).contains(total) else { return (false, "舰队总战船须为 1 至 12 艘。") }
        let oldShips = fl.ships.asInt
        var note = ""
        if total != oldShips {
            guard let dock = refitHome(fl) else { return (false, "增减战船须先停靠本国未受封锁的安全港。") }
            let oldHull = r.maritime.hulls[id].optionalNumber ?? Double(oldShips) * 100
            if total > oldShips {
                let nation = fl.nationId.asString
                let old = MaritimeWarfare.fleetMeta(r, fleet: fl)
                // 改编与增编同时发生时，按新增舰种中单价较高者优先计算。
                let extra = total - oldShips
                let heavy = min(extra, max(0, h - old.heavy))
                let guns = min(extra - heavy, max(0, g - old.gunboats))
                let light = extra - heavy - guns
                let discount = Trade.holdings(r, nation)[1, default: 0] > 0 ? 0.85 : 1.0
                let cost = (Double(heavy * 110 + light * 85 + guns * 100) * discount).rounded()
                let fin = r.finance.nations[nation]
                guard let gold = fin.gold.optionalNumber, gold.isFinite, gold >= cost else { return (false, "增编需 \(Int(cost)) 金，国库不足。") }
                fin.gold = JS(gold - cost)
                r.maritime.hulls[id] = JS(oldHull + Double(extra) * 100)
                note = "增编耗金 \(Int(cost))，船员与海粮按现有数量保留。"
            } else {
                let excess = max(0, fl.crew.asInt - total * SeaDominion.crewPerShip)
                let returned = max(0, fl.food.asNumber - Double(total * SeaDominion.foodPerShip))
                let stock = dock.stock
                let sailors = excess + MaritimeWarfare.spareCrew(stock)
                stock.population = JS(stock.population.asNumber + Double(sailors / 10))
                stock.spareSailors = JS(sailors % 10)
                stock.grain = JS(stock.grain.asNumber + returned)
                fl.crew = JS(fl.crew.asInt - excess)
                fl.food = JS(fl.food.asNumber - returned)
                r.maritime.hulls[id] = JS(oldHull * Double(total) / Double(oldShips))
                note = "余员 \(excess) 人、余粮 \(jsNumber(returned)) 已交回本港。"
            }
            fl.ships = JS(total)
        }
        _ = MaritimeWarfare.fleetMeta(r, fleet: fl)
        if !r.regimes.isNull {
            r.regimes.fleetMeta[id].heavy = JS(h)
            r.regimes.fleetMeta[id].light = JS(l)
            r.regimes.fleetMeta[id].gunboats = JS(g)
        }
        return (true, "\(fl.name.asString)已整编：主力 \(h) · 巡弋 \(l) · 炮舰 \(g)（共 \(total) 艘）。\(note)")
    }

    /// 紧急修缮按实际收支反馈。同一日只受理一次，不能靠存读重复抢修。
    public func refitFleetNow(_ id: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let fl = Naval.fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" && $0.ships.asInt > 0 }) else { return (false, "这支舰队不存在或已沉没。") }
        guard !CarrierTransit.owns(r,fl) else { return (false, "本队正在接驳军团，请先完成本次靠岸。可接管航向或在海上停航。") }
        guard fl.lastRefitDay.safeOptionalInt != r.world.day.asInt else { return (false, "今日已紧急抢修，明日可再下令。") }
        guard let dock = refitHome(fl) else { return setFleetMission(id, mission: "refit") }
        let fin = r.finance.nations[fl.nationId.asString]
        guard let gold = fin.gold.optionalNumber, gold.isFinite, gold >= 100 else { return (false, "船坞抢修需 100 金，国库不足。") }
        let maxHull = Double(fl.ships.asInt) * 100
        let curHull = r.maritime.hulls[id].optionalNumber ?? maxHull
        let nextHull = min(maxHull, curHull + maxHull * 0.45)
        let service = MaritimeWarfare.dockStores(fl, stock: dock.stock, crewLimit: fl.ships.asInt * SeaDominion.crewPerShip, load: true)
        guard nextHull > curHull || service.crew > 0 || service.food > 0 else { return (false, "舰体无需抢修，本港暂无可补人员或海粮。未扣金。") }
        r.maritime.hulls[id] = JS(nextHull)
        fin.gold = JS(gold - 100)
        fl.lastRefitDay = r.world.day.clone()
        fl.lastRefitPort = JS(dock.port.id)
        fl.lastRefitCrew = JS(service.crew)
        fl.lastRefitFood = JS(service.food)
        return (true, "\(fl.name.asString)修整耗金 100，实补船员 \(service.crew) 人、海粮 \(jsNumber(service.food))。")
    }

    /// 为舰队委任本国水师提督（择取本国在世武略最高将才，实装海战火力与指挥加成）。
    public func assignFleetAdmiral(_ id: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let fl = Naval.fleets(r).first(where: { $0.id.asString == id && $0.status.asString != "lost" }) else { return (false, "这支舰队不存在或已沉没。") }
        let nation = fl.nationId.asString
        _ = MaritimeWarfare.fleetMeta(r, fleet: fl)
        var bestName: String? = nil
        var bestScore = -1.0
        var bestBonus = 10
        var bestSkill = SeaDominion.AdmiralSkill.fireAttack
        // v14.0.0 修复：读取真实人物表 r.kin.persons（旧版误读空字段 r.people.people 导致永远回退「镇海都督」），并统一走 NativeEngine.displayPersonName！
        let sid = Offices.stateId(r, nation)
        if !r.kin.isNull, !r.kin.persons.isNull {
            for p in r.kin.persons.objectValues {
                guard case .object = p.storage, p.isAlive.optionalBool == true else { continue }
                guard p.stateId.asInt == sid, (p.age.optionalNumber ?? 0) >= 18 else { continue }
                let mil = People.skills(p).military
                let traits = p.traits.isNull ? [] : p.traits.asArray.compactMap(\.optionalString)
                let navalTrait = traits.contains("NavalMastery") ? 35.0 : (traits.contains("ShipMaster") ? 20.0 : 0.0)
                let score = mil + navalTrait
                if score > bestScore {
                    bestScore = score
                    bestName = NativeEngine.displayPersonName(p)
                    bestBonus = max(8, min(32, Int((mil / 4.2 + (navalTrait > 0 ? 10 : 0)).rounded())))
                    bestSkill = SeaDominion.AdmiralSkill.pick(traits: traits, military: mil, seed: p.id.asInt)
                }
            }
        }
        let chosen = bestName ?? "镇海都督"
        if !r.regimes.isNull {
            r.regimes.fleetMeta[id].admiralName = JS(chosen)
            r.regimes.fleetMeta[id].admiralBonus = JS(bestBonus)
            r.regimes.fleetMeta[id].admiralSkill = JS(bestSkill.rawValue)
        }
        Daily.event(r, "politics", "委任\(chosen)为\(fl.name.asString)水师提督〔\(bestSkill.label)〕", "提督统帅水师出征，舰队海战战力提升 +\(bestBonus)%，特技「\(bestSkill.label)」：\(bestSkill.note)")
        return (true, "已委任「\(chosen)」出任水师提督（火力 +\(bestBonus)% · 特技「\(bestSkill.label)」）。")
    }

    /// 改名.
    public func renameArmy(_ id: String, name: String) -> (ok: Bool, reason: String) {
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...12).contains(t.count) else { return (false, "军名须为 1 到 12 个字。") }
        a.name = JS(t)
        a.namedFormation = JS(true)
        return (true, "已更名为\(t)。")
    }

    /// 整编军部：更改军队职能分部（御林禁军/野战主力/边防镇戍/轻骑前锋/攻城炮旅），可选同步换授本文化对应编制番号。
    public func setArmyBranch(_ id: String, branch raw: String, rename: Bool = true) -> (ok: Bool, reason: String) {
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        guard let br = Regimes.ArmyBranch(rawValue: raw) else { return (false, "未知的军队职能分部。") }
        let newTitle = Regimes.reorganizeArmyBranch(run, army: a, branch: br, rename: rename)
        if rename { a.namedFormation = JS(true) }
        return (true, "已整编为\(br.label)「\(newTitle)」，\(br.roleNote)")
    }

    /// 换授名将：自动从本国在世成年人物中甄选武略最高之将才，授以常备军统帅（战时兼授征讨大将），立竿见影提升军团实战攻防。
    public func appointBestCommander(_ id: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        let nid = a.nationId.asString
        let sid = Offices.stateId(r, nid)
        let curMarshal = Offices.holder(r, nid, "Marshal", sid)?.id.asInt ?? -1
        var pool = [(p: JS, score: Double)]()
        for p in r.kin.persons.objectValues {
            guard case .object = p.storage, p.isAlive.optionalBool == true else { continue }
            guard p.stateId.asInt == sid, (p.age.optionalNumber ?? 0) >= 18 else { continue }
            let mil = People.skills(p).military
            let traits = Set(p.traits.isNull ? [] : p.traits.asArray.compactMap(\.optionalString))
            var sc = mil
            if traits.contains("Tactician") || traits.contains("Strategist") || traits.contains("BattleHardened") || traits.contains("Veteran") { sc += 12 }
            if traits.contains("Conqueror") || traits.contains("Brave") || traits.contains("Genius") { sc += 8 }
            if traits.contains("Incompetent") || traits.contains("Craven") { sc -= 18 }
            pool.append((p, sc))
        }
        pool.sort { $0.score > $1.score }
        guard let top = pool.first else { return (false, "本国暂无可授帅印的成年将才。") }
        let chosen = (top.p.id.asInt == curMarshal && pool.count > 1 && pool[1].score >= top.score - 5) ? pool[1].p : top.p
        let ctx = Offices.context(r, nid)
        Offices.appoint(ctx, "Marshal", 0, sid, chosen.id.asInt)
        for w in Offices.wars(r, nid) {
            Offices.appoint(ctx, "WarCommander", 2, w.scopeId, chosen.id.asInt)
        }
        Government.refreshLeaderCombat(r)
        let cmd = Regimes.activeCommander(r, nation: nid, enemy: Offices.wars(r, nid).first?.enemy)
        let fullName = NativeEngine.displayPersonName(chosen)
        let milVal = Int(People.skills(chosen).military.rounded())
        let pctStr = cmd.map { " · 实战攻防 \($0.combatBonusPct >= 0 ? "+" : "−")\(abs($0.combatBonusPct))%" } ?? ""
        People.recordHistory(r, kind: "politics", text: "拜\(fullName)为全军主帅",
                             reason: "于\(a.name.asString)临阵换将，授\(fullName)（武略 \(milVal)）节制三军\(pctStr)。",
                             nations: [nid], province: nil)
        return (true, "已拜「\(fullName)」为主帅（武略 \(milVal)\(pctStr)）！")
    }

    /// 急补粮饷：耗 90 金立刻将该军补给补满至 100 并提振士气 +22（危急前线一键续命）。
    public func fieldResupply(_ id: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        let nid = a.nationId.asString
        let fin = r.finance.nations[nid]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= 90 else { return (false, "国库不足 90 金，无法前线急补粮饷。") }
        if !fin.isNull { fin.gold = JS(max(0, gold - 90)) }
        a.supplies = JS(100)
        a.morale = JS(min(100, (a.morale.optionalNumber ?? 50) + 22))
        return (true, "\(a.name.asString)急补粮饷完成：粮草满额（100），士气 +22（耗 90 金）。")
    }

    /// 军中演武：非交战时耗 80 金强化单军历练 +15（进阶精锐/王牌/无双勋阶）、士气 +12。
    public func fieldDrill(_ id: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let a = liveArmy(id) else { return (false, "这支军队不存在或已覆灭。") }
        guard a.status.asString != "fighting" else { return (false, "交战中无法列阵演武。") }
        let nid = a.nationId.asString
        let fin = r.finance.nations[nid]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= 80 else { return (false, "国库不足 80 金，无法组织军中演武。") }
        if !fin.isNull { fin.gold = JS(max(0, gold - 80)) }
        Regimes.enable(r)
        if r.regimes.armyXP.isNull { r.regimes.armyXP = JS.object() }
        let before = r.regimes.armyXP[id].optionalNumber ?? 0
        let after = min(100, before + 15)
        r.regimes.armyXP[id] = JS(after)
        a.morale = JS(min(100, (a.morale.optionalNumber ?? 60) + 12))
        let rankLabel = after >= 80 ? "无双虎师" : after >= 55 ? "王牌精锐" : after >= 30 ? "百战精锐" : "常备正军"
        return (true, "\(a.name.asString)演武大成：历练升至 \(Int(after))（\(rankLabel)），士气 +12（耗 80 金）。")
    }

    /// Marks an army gone the way a destroyed one is (the daily retirement then archives it).
    private func retire(_ a: JS) {
        let r = run, id = a.id.asString
        a.troops = JS(0); a.status = JS("destroyed"); a.morale = JS(0); a.supplies = JS(0); a.route = .array(); a.progress = JS(0)
        let t = r.armyPositions.records[id]
        if !t.isNull { t.status = JS("halted") }
        if !r.battles.isNull { r.battles.plans.delete(id) }
        if !r.reorganization.isNull { r.reorganization.active.delete(id) }
        if !r.tactics.isNull { r.tactics.rounds.delete(id) }
        r.voyages.manualArmies = .array(r.voyages.manualArmies.asArray.filter { $0.asString != id })
        Vassals.bump(r.armyPositions)
        Daily.reconcileMilitaryClock(r)
    }
}
