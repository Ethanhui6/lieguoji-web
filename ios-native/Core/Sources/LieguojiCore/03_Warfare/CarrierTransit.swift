import Foundation

/// A passage owns references only. The army remains the sole roster entry.
/// Orders are advisory once at sea: losing one must never delete its passengers.
enum CarrierTransit {
    struct Pier {
        let port: Naval.Port
        let wet: Int
        let dry: Int
        let point: TravelPoint
    }

    static func capacity(_ fleet: JS) -> Int {
        // Same contract as src/fms/play/transport.ts. No splitting or pooling.
        guard fleet.fieldString("status") != "lost", fleet.fieldNumber("crew") > 0 else { return 0 }
        return min(Int.max / 1000, max(0, fleet.ships.safeOptionalInt ?? 0)) * 1000
    }

    static func register(_ r: JS, _ claim: JS, nation: String) {
        let aid = claim.fieldString("armyId")
        if r.regimes.passages.isNull { r.regimes.passages = .object() }
        guard !aid.isEmpty, r.regimes.passages[aid].isNull else { return }
        let p = claim.clone()
        p.nation = JS(nation)
        p.stage = JS("requested")
        if UnitKinds.enabled && r.regimes.enabled.isTruthy {
            let first = JS.object()
            first.stage = JS("requested")
            first.tick = p.createdTick.clone()
            p.history = .array([first])
        }
        r.regimes.passages[aid] = p
    }

    static func inService(_ r: JS, _ aid: String) -> Bool {
        !r.regimes.passages.isNull && !r.regimes.passages[aid].isNull
    }

    static func owns(_ r: JS, _ fleet: JS) -> Bool {
        guard let aid = fleet.passageArmyId.optionalString, let key = fleet.passageId.optionalString else { return false }
        let p = r.regimes.passages[aid]
        return p.id.optionalString == key && p.carrierFleetId.optionalString == fleet.id.optionalString
    }

    static func piers(_ port: Naval.Port, _ b: ForceBridge, _ sea: Naval.Sea, _ soa: WorldSoA) -> [Pier] {
        piers(port, b, sea, soa, boardingAt: nil)
    }

    private static func piers(_ port: Naval.Port, _ b: ForceBridge, _ sea: Naval.Sea, _ soa: WorldSoA,
                              boardingAt pos: (point: TravelPoint, cell: Int)?) -> [Pier] {
        guard let i = soa.provIndex[port.provinceId] else { return [] }
        let g = b.graph
        var result = [Pier]()
        for slot in PortSlotSystem.slots(for: port.id, bridge: b, sea: sea) {
            let c = slot.cell
            guard g.faces.indices.contains(c), g.isSea(c),
                  sea.component(Int(g.faces[c])) == sea.component(port.node) else { continue }
            for edge in g.linkStart[c]..<g.linkStart[c+1] {
                let dry = g.linkTo[edge]
                guard Int(g.provinces[dry]) == i, let back = g.link(from: dry, to: c) else { continue }
                if let pos {
                    guard g.mayBoard(back) else { continue }
                    if pos.cell == dry {
                        guard g.landRouteIsDry([dry, c], origin: pos.point, destination: nil) else { continue }
                    } else if !g.landLinkIsDry(back) { continue }
                } else if !g.landLinkIsDry(edge) { continue }
                result.append(Pier(port: port, wet: c, dry: dry, point: slot.point))
                break
            }
        }
        return result
    }

    private static func write(_ r: JS, _ b: ForceBridge, _ aid: String, _ travel: ArmyTravel) {
        let record = JS.object()
        record.version = JS(travel.destination == nil ? 1 : 2)
        record.armyId = JS(aid)
        b.write(travel, to: record)
        r.armyPositions.records[aid] = record
        b.remember(record, travel)
        Armies.spaceCache.removeValue(forKey: aid)
        RunWindow.noteTravelRecordMutation()
        Vassals.bump(r.armyPositions)
    }

    /// A carrier may be bound to another valid passage. Its own ownership
    /// check alone must never authorize projection, dismissal or sinking here.
    private static func bound(_ p: JS, _ aid: String, _ f: JS) -> Bool {
        guard let serial = p.id.optionalString, !serial.isEmpty,
              let fid = p.carrierFleetId.optionalString, !fid.isEmpty else { return false }
        return p.armyId.optionalString == aid && f.id.optionalString == fid
            && f.passageId.optionalString == serial && f.passageArmyId.optionalString == aid
            && f.nationId.optionalString == p.nation.optionalString
    }

    /// Only reconcile a missing link, never override a different signed claim.
    /// Lost ships require the original complete binding for casualty settlement.
    private static func restoreCarrier(_ r: JS, _ b: ForceBridge, _ p: JS, _ aid: String, _ army: JS) -> JS? {
        guard let serial = p.id.optionalString, !serial.isEmpty, p.armyId.optionalString == aid else { return nil }
        let matches = Naval.fleets(r).filter { f in
            f.passageId.optionalString == serial || f.passageArmyId.optionalString == aid
                || (p.carrierFleetId.optionalString != nil && f.id.optionalString == p.carrierFleetId.optionalString)
        }
        guard matches.count == 1, let ship = matches.first, let fid = ship.id.optionalString, !fid.isEmpty,
              p.carrierFleetId.isNull || p.carrierFleetId.optionalString == fid,
              ship.passageArmyId.isNull || ship.passageArmyId.optionalString == aid,
              ship.passageId.isNull || ship.passageId.optionalString == serial,
              ship.passageId.optionalString == serial || (ship.passageArmyId.optionalString == aid && p.carrierFleetId.optionalString == fid),
              ship.nationId.optionalString == army.nationId.optionalString,
              ship.status.optionalString != "lost", capacity(ship) >= army.fieldInt("troops"),
              r.maritime.hulls.fieldNumber(fid) > 0,
              !r.regimes.passages.objectEntries.contains(where: {
                  $0.0 != aid && ($0.1.carrierFleetId.optionalString == fid || $0.1.id.optionalString == serial)
              }) else { return nil }
        let vessel = b.travel(r.fleetPositions.records[fid])
        let column = b.travel(r.armyPositions.records[aid])
        guard !vessel.nodes.isEmpty, !column.nodes.isEmpty else { return nil }
        let x = b.graph.location(vessel), y = b.graph.location(column)
        guard b.graph.provinces.indices.contains(x.cell), b.graph.isSea(x.cell),
              x.cell == y.cell, x.point == y.point else { return nil }
        p.carrierFleetId = JS(fid)
        ship.passageArmyId = JS(aid)
        ship.passageId = JS(serial)
        Daily.clearFrameCaches()
        return ship
    }


    static func project(_ r: JS, _ b: ForceBridge) {
        guard r.regimes.passages.objectCount > 0 else { return }
        for (id, p) in r.regimes.passages.objectEntries where p.loaded.isTruthy {
            guard p.stage.optionalString != "missing", let fid = p.carrierFleetId.optionalString,
                  let vessel = Naval.fleets(r).first(where: { $0.id.optionalString == fid }),
                  bound(p,id,vessel), vessel.status.optionalString != "lost" else { continue }
            let rec = r.fleetPositions.records[fid]
            guard !rec.isNull, !r.armyPositions.records[id].isNull else { continue }
            let ship = b.travel(rec)
            guard !ship.nodes.isEmpty else { continue }
            let loc = b.graph.location(ship)
            guard b.graph.provinces.indices.contains(loc.cell), b.graph.isSea(loc.cell) else { continue }
            let old = b.travel(r.armyPositions.records[id])
            if old.nodes.count == 1 && old.nodes.first == loc.cell && old.origin == loc.point { continue }
            write(r, b, id, .stationed(at: loc.point, cell: loc.cell))
        }
    }

    private static func note(_ r: JS, _ p: JS, _ phase: String, _ why: String) {
        // B09.4 航次簿。改港或换船也算一次变化，停留在同一状态不反复记账。
        let aid = p.fieldString("armyId")
        let departing = phase == "meeting" || phase == "boarding" || phase == "aboard"
        let berth = departing ? p.originPort.optionalString : p.destinationPort.optionalString
        let last = p.history.optionalArray?.last
        let same = p.stage.optionalString == phase && p.reason.optionalString == why
        if same && last?.fleetId.optionalString == p.carrierFleetId.optionalString
            && last?.portId.optionalString == berth { return }
        let signed = p.carrierFleetId.optionalString.flatMap { id in
            Naval.fleets(r).first { $0.id.optionalString == id && bound(p, aid, $0) }
        }
        if same && last?.fleetId.optionalString == signed?.id.optionalString
            && last?.portId.optionalString == berth { return }
        p.stage = JS(phase)
        p.reason = JS(why)
        let id = p.fieldString("armyId")
        let row = r.armyAutonomy.armies[id]
        if !same && !row.isNull {
            row.reason = JS(why)
            if phase != "closed" && phase != "paused" {
                row.decision = JS(p.loaded.isTruthy ? "transporting" : "waiting")
            } else if phase == "closed" && row.decision.optionalString == "transporting" {
                row.decision = JS("waiting")
            }
        }
        let item = JS.object()
        item.tick = r.clock.tick.clone()
        item.stage = JS(phase)
        item.reason = JS(why)
        if let signed {
            item.fleetId = signed.id.clone()
            if let name = signed.name.optionalString { item.fleetName = JS(String(name.prefix(64))) }
        }
        if let berth, !berth.isEmpty {
            item.portId = JS(berth)
            if let port = Naval.sea?.ports.first(where: { $0.id == berth }) {
                item.portProvinceId = JS(port.provinceId)
            }
        }
        var trail = p.history.optionalArray ?? []
        trail.append(item)
        p.history = .array(Array(trail.suffix(8)))
    }

    private static func releaseShip(_ r: JS, _ p: JS) {
        guard let fid = p.carrierFleetId.optionalString else { return }
        if let f = Naval.fleets(r).first(where: { $0.id.optionalString == fid }),
           f.passageId.optionalString == p.id.optionalString && f.passageArmyId.optionalString == p.armyId.optionalString {
            f.delete("passageId")
            f.delete("passageArmyId")
            let row = r.navalAutonomy.fleets[fid]
            if row.fieldString("activeGoalKind") == "passage" {
                if !isManualFleet(r,fid), let port = row.assignedPortId.optionalString, f.targetId.optionalString == port {
                    if r.fleetPositions.records[fid].status.optionalString == "moving" { Naval.issue(r,fid,.halt) }
                    f.targetId = .null
                }
                row.activeScore = JS(0)
                row.stateLockUntilTick = r.clock.tick.clone()
                row.assignedPortId = .null
                row.assignedCell = .null
                row.activeGoalKind = .null
                row.nextTick = r.clock.tick.clone()
            }
        }
        p.delete("carrierFleetId")
    }

    /// Fleet loss and army replenishment can occur after the last military review.
    /// Drop only an invalid unboarded pair. A crossing or a missing passenger still
    /// belongs to review(), including the one-time loss ledger for a sunken ship.
    static func releaseInvalidApproaches(_ r: JS) {
        guard r.regimes.passages.objectCount > 0, let b = Armies.bridge else { return }
        let ships = Naval.fleets(r)
        for (aid, p) in r.regimes.passages.objectEntries.sorted(by: { $0.0 < $1.0 }) {
            guard !p.loaded.isTruthy, p.boardedTick.isNull,
                  p.stage.optionalString == "meeting" || p.stage.optionalString == "waiting",
                  let fid = p.carrierFleetId.optionalString, !fid.isEmpty,
                  let f = ships.first(where: { $0.id.optionalString == fid }), bound(p, aid, f),
                  let army = r.world.armies.asArray.first(where: { $0.id.optionalString == aid }),
                  army.nationId.optionalString == p.nation.optionalString,
                  army.fieldString("status") != "destroyed", army.fieldInt("troops") > capacity(f)
            else { continue }
            let travel = b.travel(r.armyPositions.records[aid])
            guard !travel.nodes.isEmpty, !b.graph.isSea(b.graph.location(travel).cell) else { continue }
            let lost = f.fieldString("status") == "lost"
            releaseShip(r, p)
            let sign = r.regimes.campaignOrders[aid].passage
            if sign.id.optionalString == p.id.optionalString && sign.carrierFleetId.optionalString == fid {
                sign.delete("carrierFleetId")
            }
            note(r, p, "waiting", lost ? "接驳舰队已损失，军团仍在岸上，等待重新派船。" : "现有船位已不足，保留军团编制，等待重新派船。")
        }
    }

    static let archiveLimit = 32

    // Append by replacement. A closed voyage survives roster removal, but never holds a
    // live force, route, owner, passenger count or order. Existing saves may still have
    // one previous docket on the autonomy row. Leave that row readable until superseded.
    private static func archive(_ r: JS, _ p: JS, row: JS, army: String) {
        guard UnitKinds.enabled, r.regimes.enabled.isTruthy, !army.isEmpty,
              let key = p.id.optionalString, !key.isEmpty, p.stage.optionalString == "closed",
              p.history.optionalArray?.last?.stage.optionalString == "closed" else { return }
        var log = Array((r.regimes.closedPassages.optionalArray ?? []).suffix(archiveLimit))
        func append(_ id: String, _ events: JS, _ origin: JS, _ landed: JS, name: String? = nil) {
            guard let trail = events.optionalArray, trail.last?.stage.optionalString == "closed",
                  !log.contains(where: { $0.id.optionalString == id }) else { return }
            let entry = JS.object()
            entry.id = JS(id)
            entry.armyId = JS(army)
            if let name { entry.armyName = JS(String(name.prefix(64))) }
            entry.history = JS.array(Array(trail.suffix(8))).clone()
            if let from = origin.optionalString { entry.originPort = JS(from) }
            if let to = landed.optionalString { entry.landedPortId = JS(to) }
            log.append(entry)
        }
        if let old = row.lastPassageId.optionalString, !old.isEmpty,
           row.lastPassage.optionalArray?.last?.stage.optionalString == "closed" {
            append(old, row.lastPassage, row.lastPassageOrigin, row.lastPassageDestination)
            for field in ["lastPassage", "lastPassageId", "lastPassageOrigin", "lastPassageDestination"] {
                row.delete(field)
            }
        }
        let a = r.world.armies.asArray.first { $0.id.optionalString == army && $0.nationId.optionalString == p.nation.optionalString }
        append(key, p.history, p.originPort, p.landedPortId, name: a?.name.optionalString)
        r.regimes.closedPassages = .array(Array(log.suffix(archiveLimit)))
    }

    private static func finish(_ r: JS, _ p: JS, _ why: String) {
        let id = p.fieldString("armyId")
        let co = r.regimes.campaignOrders[id]
        note(r, p, "closed", why)
        if co.passage.id.optionalString == p.id.optionalString {
            r.regimes.campaignOrders.delete(id)
            if r.regimes.cmdLock[id].a.safeOptionalInt == UnifiedMilitaryDirector.OrderAuthority.operational.rawValue {
                UnifiedMilitaryDirector.clearCommitment(r, armyId: id)
            }
        }
        releaseShip(r,p)
        let row = r.armyAutonomy.armies[id]
        archive(r, p, row: row, army: id)
        if !row.isNull { row.nextTick = r.clock.tick.clone() }
        r.regimes.passages.delete(id)
        Vassals.bump(r.armyPositions)
        Daily.clearFrameCaches()
    }

    static func takeOver(_ r: JS, _ aid: String, replacedTravel: Bool = false) {
        guard inService(r, aid) else { return }
        let p = r.regimes.passages[aid]
        if p.stage.optionalString == "landing", let b = Armies.bridge,
           b.graph.isSea(b.graph.location(b.travel(r.armyPositions.records[aid])).cell) {
            // The shared berth remains occupied until the column actually crosses the gate.
            p.loaded = JS(true)
            project(r,b)
        }
        if !p.loaded.isTruthy {
            if let b = Armies.bridge {
                let tr = b.travel(r.armyPositions.records[aid])
                let loc = b.graph.location(tr)
                if p.stage.optionalString == "boarding" && b.graph.isSea(loc.cell) {
                    abandon(r,p,b,"中断登船，沿原接驳口返回岸边。")
                    return
                }
                if !replacedTravel && tr.status == .moving {
                    write(r,b,aid,.stationed(at:loc.point,cell:loc.cell))
                }
            }
            finish(r,p,"已接手行军，撤回本次接驳。")
            return
        }
        guard let fid = p.carrierFleetId.optionalString,
              let ship = Naval.fleets(r).first(where: { $0.id.optionalString == fid }),
              bound(p,aid,ship) else {
            note(r,p,"missing","承运记录不完整，保留原位，不改动其他舰队。")
            return
        }
        if !isManualFleet(r,fid) { Naval.issue(r,fid,.halt) }
        note(r,p,"paused","军团已由玩家接管，停航时仍保留船位。")
    }

    private static func isManualFleet(_ r: JS, _ fid: String) -> Bool {
        r.voyages.manualFleets.asArray.contains { $0.optionalString == fid }
            || r.regimes.fleetMeta[fid].playerMission.isTruthy
    }

    /// A reserved ship cannot simultaneously carry a legacy expedition.
    static func available(_ r: JS, _ f: JS, nation: String, troops: Int) -> Bool {
        let fid = f.fieldString("id")
        guard !fid.isEmpty, f.nationId.optionalString == nation, f.patrol.isTruthy,
              troops > 0, capacity(f) >= troops, !owns(r,f), !isManualFleet(r,fid),
              r.maritime.hulls.fieldNumber(fid) > 0,
              (r.maritime.retreating[fid].optionalNumber ?? -1) <= r.clock.tick.asNumber,
              !r.transports.cargo.asArray.contains(where: { $0.fleetId.optionalString == fid }),
              !r.voyages.missions.objectEntries.contains(where: { $0.1.fleetId.optionalString == fid })
        else { return false }
        let row = r.navalAutonomy.fleets[fid]
        return row.queuePortId.isNull && row.fieldString("activeGoalKind") != "resupply"
    }

    private static func blocked(_ r: JS, _ berth: Pier, _ fid: String, _ b: ForceBridge) -> Bool {
        for f in Naval.fleets(r) where f.fieldString("status") != "lost" && f.fieldString("id") != fid {
            let key = f.fieldString("id")
            let row = r.navalAutonomy.fleets[key]
            if row.assignedPortId.optionalString != nil && row.assignedCell.safeOptionalInt == berth.wet { return true }
            let travel = b.travel(r.fleetPositions.records[key])
            if !travel.nodes.isEmpty && b.graph.location(travel).cell == berth.wet { return true }
        }
        return false
    }

    private static func dispatch(_ r: JS, _ pier: Pier, _ fid: String, _ b: ForceBridge) -> Bool {
        let t = b.travel(r.fleetPositions.records[fid])
        guard !t.nodes.isEmpty, !blocked(r,pier,fid,b) else { return false }
        let at = b.graph.location(t)
        if at.cell != pier.wet || t.status == .moving {
            if !(t.nodes.last == pier.wet && t.status == .moving) {
                guard Naval.issue(r,fid,.sailCell(cell: pier.wet, point: pier.point,
                                                portId: pier.port.id, label: "接驳泊位")) else { return false }
            }
        }
        let row = r.navalAutonomy.fleets[fid]
        if !row.isNull {
            Naval.clearQueue(row)
            row.assignedCell = JS(pier.wet)
            row.assignedPortId = JS(pier.port.id)
            row.activeGoalKind = JS("passage")
            row.reason = JS("按军团接驳请求前往实际泊位。")
        }
        return true
    }


    /// Called only on military frame boundaries, never from rendering.
    static func review(_ r: JS) {
        guard r.regimes.passages.objectCount > 0, let b = Armies.bridge, let sea = Naval.sea else { return }
        let soa = WorldSoA.shared(for: r)
        let pending = r.regimes.passages.objectEntries.sorted {
            let x = $0.1.createdTick.safeOptionalInt ?? 0, y = $1.1.createdTick.safeOptionalInt ?? 0
            return x == y ? $0.0 < $1.0 : x < y
        }
        for (aid,p) in pending {
            // The key indexes this army. A mismatched embedded id must never
            // cause finish() to erase another army's active voyage.
            if p.armyId.isNull { p.armyId = JS(aid) }
            guard p.armyId.optionalString == aid, let serial = p.id.optionalString, !serial.isEmpty else {
                p.stage = JS("missing")
                p.reason = JS("航次标识不一致，保留原位等待核对。")
                continue
            }
            guard let army = r.world.armies.asArray.first(where: { $0.id.optionalString == aid }),
                  army.fieldNumber("troops") > 0, army.fieldString("status") != "destroyed",
                  army.nationId.optionalString == p.nation.optionalString else {
                if p.carrierFleetId.isNull {
                    let signed = Naval.fleets(r).filter {
                        $0.passageId.optionalString == serial && $0.passageArmyId.optionalString == aid
                    }
                    if signed.count == 1 { p.carrierFleetId = signed[0].id.clone() }
                }
                finish(r,p,"军团已不在原编制，释放船位。")
                continue
            }
            let isManual = r.voyages.manualArmies.asArray.contains { $0.optionalString == aid }
                || !r.regimes.manualArmies[aid].isNull || (!p.loaded.isTruthy && p.stage.optionalString != "landing"
                    && r.regimes.playerNationId.optionalString == p.nation.optionalString)
            var f = p.carrierFleetId.optionalString.flatMap { key in
                Naval.fleets(r).first { $0.id.optionalString == key && bound(p,aid,$0) }
            }
            if f == nil && (p.loaded.isTruthy || p.stage.optionalString == "landing") {
                f = restoreCarrier(r,b,p,aid,army)
            }
            let fid = p.carrierFleetId.optionalString
            if p.loaded.isTruthy && p.stage.optionalString == "closed" { p.returning = JS(true) }
            if !p.loaded.isTruthy && p.stage.optionalString == "closed" {
                abandon(r,p,b,"已取消接驳，释放原船位。")
                continue
            }
            if p.stage.optionalString == "landing" {
                let crossing = b.travel(r.armyPositions.records[aid])
                guard !crossing.nodes.isEmpty else {
                    p.loaded = JS(true)
                    note(r,p,"missing","缺少下船位置，等待核对承运舰队。")
                    continue
                }
                let loc = b.graph.location(crossing)
                if !b.graph.isSea(loc.cell) {
                    p.landedPortId = p.destinationPort.clone()
                    let released = f.flatMap { owns(r,$0) ? $0 : nil }
                    finish(r,p,"已由真实岸线登岸，交还陆军调度。")
                    if let released { recoverHome(r,released,b,sea,soa) }
                    continue
                }
                let valid = sea.ports.first { $0.id == p.destinationPort.optionalString }.map {
                    p.returning.isTruthy
                      ? OperationalAI.canEmbark(r,from:$0.provinceId,by:p.fieldString("nation"),component:p.fieldInt("seaComp"),soa:soa,sea:sea,bridge:b)
                      : $0.provinceId == p.targetProvId.optionalString
                        && !r.regimes.blockadedPorts[$0.provinceId].isTruthy
                        && OperationalAI.heldHarbour(r,$0.provinceId,by:p.fieldString("nation"),soa:soa)
                } ?? false
                if valid, crossing.status == .moving, !isManual, let f, owns(r,f),
                   f.fieldString("status") != "lost", let fid, !isManualFleet(r,fid),
                   b.graph.location(b.travel(r.fleetPositions.records[fid])).cell == loc.cell { continue }
                // Permission expired on the gangway. The ship has not been freed yet.
                p.loaded = JS(true)
                project(r,b)
                note(r,p,"aboard","岸线交接中断，保留乘员并复核港口。")
            }
            if p.loaded.isTruthy {
                guard let f, owns(r,f), f.fieldString("status") != "lost", f.fieldNumber("crew") > 0,
                      r.maritime.hulls.fieldNumber(f.fieldString("id")) > 0 else {
                    // Apply a confirmed sinking once. Missing/mismatched old references
                    // alone are not evidence of a casualty.
                    if let f, owns(r,f), f.fieldString("status") == "lost" {
                        let n = army.fieldInt("troops")
                        army.troops = JS(0)
                        army.morale = JS(0)
                        army.status = JS("destroyed")
                        Wars.recordLoss(r,p.fieldString("nation"),"combat",n)
                        finish(r,p,"承运舰队沉没，原军团已结算。")
                    } else {
                        note(r,p,"missing","承运记录不完整，保持海上末次坐标等待核对。")
                    }
                    continue
                }
                let shipTravel = b.travel(r.fleetPositions.records[f.fieldString("id")])
                let shipLoc = b.graph.location(shipTravel)
                guard !shipTravel.nodes.isEmpty, b.graph.provinces.indices.contains(shipLoc.cell),
                      b.graph.isSea(shipLoc.cell) else {
                    note(r,p,"missing","承运舰队缺少有效海上坐标，军团保持原位。")
                    continue
                }
                let carried = b.travel(r.armyPositions.records[aid])
                if carried.nodes.isEmpty {
                    // An intact manifest and a real ship are the only source
                    // permitted to reconstruct a missing passenger position.
                    write(r,b,aid,.stationed(at:shipLoc.point,cell:shipLoc.cell))
                } else if p.stage.optionalString == "missing" {
                    let prev = b.graph.location(carried)
                    guard prev.cell == shipLoc.cell && prev.point == shipLoc.point else {
                        note(r,p,"missing","军团与承运舰队位置不符，保留原位等待核对。")
                        continue
                    }
                }
                if isManual || isManualFleet(r,f.fieldString("id")) {
                    note(r,p,"paused","军团或舰队由玩家接管，暂停自动接驳。")
                    continue
                }
                sail(r,p,f,b,sea,soa)
                continue
            }
            let nation = p.fieldString("nation")
            if isManual { takeOver(r,aid); continue }
            if p.stage.optionalString == "requested" {
                // Preserve the already validated route as a plan, but never let a
                // move on that unescorted water leg advance while waiting ashore.
                let t = b.travel(r.armyPositions.records[aid])
                guard let k = t.nodes.firstIndex(where: b.graph.isSea), k > 0, t.leg == 0 else {
                    finish(r,p,"当前路径没有可用登船口。")
                    continue
                }
                let loc = b.graph.location(t)
                let prefix = Array(t.nodes.prefix(k))
                write(r,b,aid,ArmyTravel(origin: loc.point,nodes: prefix))
                note(r,p,"gather","先沿获准的陆路到岸，等待足额船位。")
            }
            let target = p.fieldString("targetProvId")
            let source = p.fieldString("embarkProvId")
            guard OperationalAI.heldHarbour(r,target,by:nation,soa:soa),
                  OperationalAI.canEmbark(r,from:source,by:nation,component:p.fieldInt("seaComp"),soa:soa,sea:sea,bridge:b),
                  Regimes.rule(r,"seaTransport") > 0 else {
                abandon(r,p,b,"出发地、目的港或海运条件变化，撤销接驳。")
                continue
            }
            guard let ticket = p.id.optionalString, !ticket.isEmpty,
                  r.regimes.campaignOrders[aid].passage.id.optionalString == ticket else {
                abandon(r,p,b,"原接驳军令已失效，撤销本次接驳。")
                continue
            }
            let clock = r.clock.tick.asInt
            if p.stage.optionalString == "waiting", (p.retryTick.safeOptionalInt ?? 0) > clock { continue }
            let tr = b.travel(r.armyPositions.records[aid])
            if tr.status == .moving { continue }
            let pos = b.graph.location(tr)
            if p.stage.optionalString == "boarding", let f, owns(r,f) {
                let ship = b.graph.location(b.travel(r.fleetPositions.records[f.fieldString("id")]))
                if ship.cell == pos.cell && ship.point == pos.point && b.graph.isSea(pos.cell),
                   capacity(f) >= army.fieldInt("troops"), !isManualFleet(r,f.fieldString("id")) {
                    // The gangway can span several days. Check actual stock again
                    // before sailing, without charging the daily ledger here.
                    guard let food = departureFood(r,p,f,ship,army.fieldInt("troops"),b,sea,soa),
                          f.fieldNumber("food") >= food else {
                        abandon(r,p,b,"离港前航路或返程余粮不足，沿接驳口退回岸边。")
                        continue
                    }
                    p.loaded = JS(true)
                    p.embarkPortId = p.originPort.clone()
                    p.boardedTick = r.clock.tick.clone()
                    note(r,p,"aboard","军团与舰队已在同一泊位，按船队位置航行。")
                    Daily.clearFrameCaches()
                    Vassals.bump(r.armyPositions)
                    sail(r,p,f,b,sea,soa)
                } else {
                    abandon(r,p,b,"接驳船位变化，终止装载。")
                }
                continue
            }
            guard let pi = soa.provIndex[source], Int(b.graph.provinces[pos.cell]) == pi else {
                abandon(r,p,b,"接驳前陆路中断。")
                continue
            }
            if let fid, f == nil || !owns(r, f ?? .null) || isManualFleet(r,fid)
                || capacity(f ?? .null) < army.fieldInt("troops")
                || (r.maritime.retreating[fid].optionalNumber ?? -1) > r.clock.tick.asNumber {
                releaseShip(r,p)
                r.regimes.campaignOrders[aid].passage.delete("carrierFleetId")
            }
            let seaUse = MaritimeWarfare.activeSeaTransports(r,nation:nation,excludingArmyId:aid)
            guard seaUse < MaritimeWarfare.seaTransportCapacity(r,nation:nation) else {
                note(r,p,"waiting","全国运力已满，保留原编制待运。")
                p.retryTick = JS(clock+120)
                continue
            }
            if army.fieldString("status") == "fighting" { continue }
            stage(r,p,army,b,sea,soa,pi,pos)
        }
    }

    private static func abandon(_ r: JS, _ p: JS, _ b: ForceBridge, _ why: String) {
        let aid = p.fieldString("armyId")
        let tr = b.travel(r.armyPositions.records[aid])
        let loc = b.graph.location(tr)
        // If the gangway has already crossed the water edge, walk it back.
        if b.graph.isSea(loc.cell), let dry = p.originDry.safeOptionalInt,
           b.graph.link(from:loc.cell,to:dry) != nil,
           b.graph.landRouteIsDry([loc.cell,dry], origin: loc.point, destination: nil) {
            write(r,b,aid,ArmyTravel(origin: loc.point,nodes: [loc.cell,dry]))
        } else if tr.status == .moving {
            write(r,b,aid,.stationed(at:loc.point,cell:loc.cell))
        }
        finish(r,p,why)
    }

    /// Budget for an unsuccessful landing as well: the column may still be
    /// aboard on the way back. Include the existing three-day full-berth wait.
    /// Credit neither an expected delivery nor stock in the destination city.
    static func departureFood(_ r: JS, _ p: JS, _ f: JS, _ ship: (point: TravelPoint,cell: Int),
                              _ troops: Int, _ b: ForceBridge, _ sea: Naval.Sea, _ soa: WorldSoA) -> Double? {
        let comp = p.fieldInt("seaComp"), target = p.fieldString("targetProvId")
        guard troops > 0, f.fieldInt("crew") > 0, !r.regimes.blockadedPorts[target].isTruthy,
              OperationalAI.heldHarbour(r,target,by:p.fieldString("nation"),soa:soa),
              OperationalAI.canEmbark(r,from:p.fieldString("embarkProvId"),by:p.fieldString("nation"),
                                       component:comp,soa:soa,sea:sea,bridge:b) else { return nil }
        let ports = sea.ports.filter { $0.provinceId == target && sea.component($0.node) == comp }.sorted {
            let x = jsHypot($0.center.x-ship.point.x,$0.center.y-ship.point.y)
            let y = jsHypot($1.center.x-ship.point.x,$1.center.y-ship.point.y)
            return x == y ? $0.id < $1.id : x < y
        }
        for port in ports {
            for pier in piers(port,b,sea,soa) where !blocked(r,pier,f.fieldString("id"),b) {
                let there = (point:pier.point,cell:pier.wet)
                guard Naval.maySail(r,fleet:f,portID:port.id,cell:pier.wet,bridge:b,landById:nil),
                      let outward = Naval.passageDays(r,b,from:ship,to:there),
                      let back = Naval.passageDays(r,b,from:there,to:ship) else { continue }
                return (outward + back + 3) * Double(Naval.ration(f.fieldInt("crew")) + Naval.ration(troops))
            }
        }
        return nil
    }

    /// A foreign transit permit does not make an allied dock a home port.
    /// Do not overwrite an intact base, a manual command or a newer assignment.
    private static func recoverHome(_ r: JS, _ f: JS, _ b: ForceBridge, _ sea: Naval.Sea, _ soa: WorldSoA) {
        let fid = f.fieldString("id"), nation = f.fieldString("nationId")
        let row = r.navalAutonomy.fleets[fid]
        let tr = b.travel(r.fleetPositions.records[fid])
        guard !row.isNull, !isManualFleet(r,fid), f.patrol.isTruthy, !tr.nodes.isEmpty,
              tr.status != .moving, row.assignedPortId.isNull, row.activeGoalKind.isNull else { return }
        let at = b.graph.location(tr)
        guard b.graph.faces.indices.contains(at.cell), b.graph.isSea(at.cell) else { return }
        let comp = sea.component(Int(b.graph.faces[at.cell]))
        func usable(_ port: Naval.Port) -> Bool {
            guard sea.component(port.node) == comp, let pi = soa.provIndex[port.provinceId],
                  r.world.provinces[pi].legalOwner.optionalString == nation,
                  r.world.provinces[pi].controller.optionalString == nation,
                  r.portControl.ports[port.provinceId].occupierId.optionalString == nation else { return false }
            return OperationalAI.canEmbark(r,from:port.provinceId,by:nation,component:comp,soa:soa,sea:sea,bridge:b)
        }
        if let old = row.homePortId.optionalString, let port = sea.ports.first(where:{ $0.id == old }), usable(port) { return }
        row.homePortId = .null
        let nearest = sea.ports.filter(usable).sorted {
            let x = jsHypot($0.center.x-at.point.x,$0.center.y-at.point.y)
            let y = jsHypot($1.center.x-at.point.x,$1.center.y-at.point.y)
            return x == y ? $0.id < $1.id : x < y
        }
        for port in nearest {
            for pier in piers(port,b,sea,soa) where !blocked(r,pier,fid,b) {
                guard let days = Naval.passageDays(r,b,from:at,to:(pier.point,pier.wet)),
                      f.fieldNumber("food") >= days * Double(Naval.ration(f.fieldInt("crew"))) else { continue }
                if at.cell != pier.wet {
                    guard Naval.issue(r,fid,.sailCell(cell:pier.wet,point:pier.point,portId:port.id,label:"替代母港")) else { continue }
                    row.assignedPortId = JS(port.id)
                    row.assignedCell = JS(pier.wet)
                    row.activeGoalKind = JS("patrol_ring")
                }
                row.homePortId = JS(port.id)
                row.reason = JS("原母港不可用，改以同一海域可达的本国港口为基地。")
                return
            }
        }
        row.reason = JS("原母港不可用，等待重新评估可达港口。")
    }

    private static func stage(_ r: JS, _ p: JS, _ army: JS, _ b: ForceBridge, _ sea: Naval.Sea,
                              _ soa: WorldSoA, _ pi: Int, _ pos: (point: TravelPoint,cell: Int)) {
        let nation = p.fieldString("nation"), aid = p.fieldString("armyId")
        let component = p.fieldInt("seaComp")
        let view = Naval.presence(r)
        if let fid = p.carrierFleetId.optionalString, view.held.contains(Naval.fleetKey(fid)) {
            note(r,p,"waiting","承运舰队正在交锋，稍后复核。")
            p.retryTick = JS(r.clock.tick.asInt + 120)
            return
        }
        let candidates = view.fleets.filter { v in
            let f = v.fleet
            guard sea.component(v.face) == component, !view.held.contains(Naval.fleetKey(f.fieldString("id"))) else { return false }
            if let fid = p.carrierFleetId.optionalString { return f.id.optionalString == fid && owns(r,f) }
            return available(r,f,nation:nation,troops:army.fieldInt("troops"))
        }.sorted {
            let a = jsHypot($0.point.x-pos.point.x,$0.point.y-pos.point.y)
            let b = jsHypot($1.point.x-pos.point.x,$1.point.y-pos.point.y)
            return a == b ? $0.fleet.fieldString("id") < $1.fleet.fieldString("id") : a < b
        }
        let origins = sea.ports.filter { $0.provinceId == p.embarkProvId.optionalString && sea.component($0.node) == component }
        let berths = origins.flatMap { piers($0,b,sea,soa,boardingAt:pos) }
        var waitReason = "港内无可用接驳位，等候复查。"
        for v in candidates {
            let fid = v.fleet.fieldString("id")
            let ranked = berths.sorted { x,y in
                let a = x.wet == v.cell ? 0 : 1, b = y.wet == v.cell ? 0 : 1
                return a == b ? x.wet < y.wet : a < b
            }
            for pier in ranked {
                if let wet = p.originWet.safeOptionalInt, p.carrierFleetId.optionalString != nil, wet != pier.wet { continue }
                guard !blocked(r,pier,fid,b),
                      let path = b.graph.exactPath(from:pos.cell, to:pier.dry, origin:pos.point,
                          destination:pos.cell == pier.dry ? pos.point : b.graph.centers[pier.dry],
                          allowSea:false, canEnterProvince:{ $0 == pi }) else { continue }
                let ship = (point:v.point,cell:v.cell)
                let atPier = v.cell == pier.wet && b.travel(r.fleetPositions.records[fid]).status != .moving
                // 候选泊位确定后先核算空驶与载军往返。只试算现粮，不提前支取港仓。
                // 途中已有船位不重复全程寻路，实靠及登船时仍用实余粮复核。
                if atPier || p.carrierFleetId.isNull {
                    let crew = Double(Naval.ration(v.fleet.fieldInt("crew")))
                    var remaining = v.fleet.fieldNumber("food")
                    let dock = atPier ? ship : (point: pier.point, cell: pier.wet)
                    if !atPier {
                        guard let days = Naval.passageDays(r,b,from:ship,to:dock),
                              remaining >= (days + 3) * crew else {
                            waitReason = "接驳舰队余粮不足以抵达，留岸等候。"
                            continue
                        }
                        remaining -= days * crew
                    }
                    guard let required = departureFood(r,p,v.fleet,dock,army.fieldInt("troops"),b,sea,soa) else {
                        waitReason = "目标港或返程航路暂不可用，留岸复查。"
                        break
                    }
                    guard remaining >= required else {
                        waitReason = "舰粮不足以载军往返及候泊，留岸等候补粮。"
                        break
                    }
                }
                guard dispatch(r,pier,fid,b) else { continue }
                // The return to collect the next column may itself exceed the
                // campaign timeout. Renew only a matching, progressing approach.
                let trip = r.fleetPositions.records[fid]
                if !atPier, p.carrierFleetId.optionalString == fid, trip.status.optionalString == "moving" {
                    let leg = trip.fieldInt("leg"), offset = trip.fieldNumber("offset")
                    let last = p.fieldInt("approachLeg")
                    if leg > last || (leg == last && offset > p.fieldNumber("approachOffset")) {
                        let order = r.regimes.campaignOrders[aid]
                        order.untilDay = JS(max(order.fieldInt("untilDay"),r.world.day.asInt+24))
                    }
                    p.approachLeg = JS(leg)
                    p.approachOffset = JS(offset)
                }
                p.carrierFleetId = JS(fid)
                p.originWet = JS(pier.wet)
                p.originDry = JS(pier.dry)
                p.originPort = JS(pier.port.id)
                v.fleet.passageArmyId = JS(aid)
                v.fleet.passageId = p.id.clone()
                r.regimes.campaignOrders[aid].passage.carrierFleetId = JS(fid)
                if pos.cell != pier.dry {
                    write(r,b,aid,ArmyTravel(origin:pos.point,nodes:path.nodes))
                } else if atPier {
                    var crossing = ArmyTravel(origin:pos.point,nodes:[pos.cell,pier.wet])
                    crossing.destination = v.point
                    write(r,b,aid,crossing)
                    note(r,p,"boarding","舰队已抵岸，军团正在登船。")
                    return
                }
                note(r,p,"meeting","接驳船位已预留，等候军团和舰队到齐。")
                return
            }
        }
        if p.carrierFleetId.optionalString != nil {
            releaseShip(r,p)
            r.regimes.campaignOrders[aid].passage.delete("carrierFleetId")
        }
        note(r,p,"waiting",candidates.isEmpty ? "暂无足额可调船位，原军团留岸等候。" : waitReason)
        p.retryTick = JS(r.clock.tick.asInt+120)
    }


    /// Revalidate before release and on each frame. A lost destination never
    /// grants permission to unload at the old inland goal.
    private static func sail(_ r: JS, _ p: JS, _ f: JS, _ b: ForceBridge, _ sea: Naval.Sea, _ soa: WorldSoA) {
        let nation = p.fieldString("nation"), fid = f.fieldString("id"), aid = p.fieldString("armyId")
        let tr = b.travel(r.fleetPositions.records[fid])
        guard !tr.nodes.isEmpty else { return }
        let pos = b.graph.location(tr)
        guard (r.maritime.retreating[fid].optionalNumber ?? -1) <= r.clock.tick.asNumber else {
            note(r,p,"offshore","舰队正在撤离，保留乘员等待复核。")
            return
        }
        let comp = p.fieldInt("seaComp")
        let target = p.fieldString("targetProvId")
        let controlled = OperationalAI.heldHarbour(r,target,by:nation,soa:soa)
        let amount = r.world.armies.asArray.first { $0.id.optionalString == aid }?.fieldInt("troops") ?? 0
        let tick = r.clock.tick.asInt, returning = p.returning.isTruthy
        let assigned = p.destinationPort.optionalString.flatMap { id in sea.ports.first { $0.id == id } }
        let wet = p.destinationWet.safeOptionalInt
        let atDestination = pos.cell == wet
        let berthFree = assigned.flatMap { port in
            wet.map { !blocked(r,Pier(port:port,wet:$0,dry:-1,point:port.center),fid,b) }
        } ?? false
        func friendly(_ port: Naval.Port) -> Bool {
            OperationalAI.canEmbark(r,from:port.provinceId,by:nation,component:comp,soa:soa,sea:sea,bridge:b)
        }
        let blockaded = returning
            ? assigned.map { r.regimes.blockadedPorts[$0.provinceId].isTruthy } ?? false
            : r.regimes.blockadedPorts[target].isTruthy
        if !returning && blockaded && p.berthBlockedSince.isNull {
            p.berthBlockedSince = r.clock.tick.clone()
        } else if !blockaded && berthFree {
            p.delete("berthBlockedSince")
        }
        let decision = AmphibiousHandoffPolicy.evaluate(.init(
            tick: tick, stage: p.fieldString("stage"), returning: returning,
            targetControlled: returning ? assigned.map(friendly) ?? true : controlled,
            targetBlockaded: blockaded, troops: amount, carrierCapacity: capacity(f),
            seaTransportEnabled: Regimes.rule(r,"seaTransport") > 0,
            movingToAssignedDest: tr.status == .moving && tr.nodes.last == wet,
            atAssignedDest: atDestination, destBerthFree: berthFree,
            fleetHeldInCombat: atDestination && Naval.presence(r).held.contains(Naval.fleetKey(fid)),
            berthBlockedSince: p.berthBlockedSince.safeOptionalInt, retryTick: p.retryTick.safeOptionalInt ?? -1,
            reviewRevision: p.reviewRevision.safeOptionalInt, portControlRevision: r.portControl.revision.safeOptionalInt))
        if decision.mustReturn { p.returning = JS(true) }
        let home = p.returning.isTruthy
        func eligible(_ port: Naval.Port) -> Bool {
            if sea.component(port.node) != comp { return false }
            if !home {
                guard port.provinceId == target && controlled else { return false }
                if !r.regimes.blockadedPorts[target].isTruthy { return true }
                // A temporary blockade at the distant port is not a full berth
                // here. Keep an existing sea leg, but never enter or unload
                // at a blockaded berth. A lost port still diverts immediately.
                return tr.status == .moving && p.destinationPort.optionalString == port.id
                    && p.destinationWet.safeOptionalInt == tr.nodes.last && pos.cell != tr.nodes.last
            }
            return friendly(port)
        }
        if let port = assigned, eligible(port), let cell = wet, returning == home {
            if decision.canContinueAssignedLeg {
                if p.stage.optionalString == "paused" || p.stage.optionalString == "missing" {
                    let why = p.stage.optionalString == "missing" ? "已核对乘员与舰队，沿原航线继续接驳。" : "已交还调度，沿现有航线继续接驳。"
                    note(r,p,home ? "returning" : "sailing",why)
                }
                return
            }
            if decision.canUnloadNow, tr.status != .moving,
               let pier = piers(port,b,sea,soa).first(where: { $0.wet == cell }) {
                var nodes = [pier.wet,pier.dry]
                if let pi = soa.provIndex[port.provinceId], let end = b.graph.targetCell(province:pi),
                   let path = b.graph.exactPath(from:pier.dry, to:end, origin:b.graph.centers[pier.dry],
                       destination:b.graph.centers[end], allowSea:false, canEnterProvince:{ $0 == pi }) {
                    nodes += path.nodes.dropFirst()
                }
                p.loaded = JS(false)
                p.landingTick = r.clock.tick.clone()
                if r.regimes.wasAtSea.isNull { r.regimes.wasAtSea = .object() }
                r.regimes.wasAtSea[aid] = JS(true)
                write(r,b,aid,ArmyTravel(origin:pos.point,nodes:nodes))
                note(r,p,"landing",home ? "已在替代港靠泊，沿岸线下船。" : "已在目标港靠泊，沿岸线下船。")
                Daily.clearFrameCaches()
                return
            }
        }
        if p.stage.optionalString == "offshore", !decision.bypassOffshoreCooldown { return }
        var ports = [String: Naval.Port]()
        let candidates = sea.ports.filter(eligible).map { port in
            ports[port.id] = port
            return AmphibiousHandoffPolicy.PortCandidate(portId: port.id, provinceId: port.provinceId,
                distance: jsHypot(port.center.x-pos.point.x,port.center.y-pos.point.y),
                blockaded: r.regimes.blockadedPorts[port.provinceId].isTruthy,
                isOriginalEmbark: port.provinceId == p.embarkProvId.optionalString)
        }
        for candidate in AmphibiousHandoffPolicy.rankPorts(candidates) where !candidate.blockaded {
            guard let port = ports[candidate.portId] else { continue }
            for pier in piers(port,b,sea,soa) where dispatch(r,pier,fid,b) {
                p.delete("berthBlockedSince")
                p.destinationPort = JS(port.id)
                p.destinationWet = JS(pier.wet)
                note(r,p,home ? "returning" : "sailing", home ? "原接驳条件失效，转往可通行的友港。" : "乘员已登舰，驶向目标港。")
                return
            }
        }
        if tr.status == .moving { Naval.issue(r,fid,.halt) }
        if !home && p.berthBlockedSince.isNull { p.berthBlockedSince = r.clock.tick.clone() }
        let row = r.navalAutonomy.fleets[fid]
        if row.fieldString("activeGoalKind") == "passage" {
            row.assignedPortId = .null
            row.assignedCell = .null
        }
        p.delete("destinationPort")
        p.delete("destinationWet")
        p.retryTick = JS(tick + AmphibiousHandoffPolicy.berthRetryTicks)
        p.reviewRevision = r.portControl.revision.clone()
        note(r,p,"offshore","没有可通行的空泊位，保持乘员并在海上等待。")
    }
}
