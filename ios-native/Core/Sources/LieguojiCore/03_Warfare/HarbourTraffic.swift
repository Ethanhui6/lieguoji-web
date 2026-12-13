import Foundation

extension Naval {
    /// A reservation or a recent observation alone is not a berth.
    /// Verify the current cell against the named port's physical slots.
    static func exactBerth(_ row: JS, cell: Int, bridge: ForceBridge, sea: Sea) -> String? {
        func occupies(_ id: String) -> Bool {
            !id.isEmpty && PortSlotSystem.slots(for: id, bridge: bridge, sea: sea).contains { $0.cell == cell }
        }
        if row.assignedCell.safeOptionalInt == cell, let id = row.assignedPortId.optionalString, occupies(id) {
            return id
        }
        if let id = row.observedBerth.optionalString, occupies(id) { return id }
        return nil
    }

    /// Arrival/departure history is bounded by the number of ports. A newly loaded
    /// game with no observations starts with a baseline, never an invented arrival.
    static func observeBerths(_ r: JS, view: Presence, bridge: ForceBridge, sea: Sea) {
        let s = r.navalAutonomy
        guard !s.isNull else { return }
        var moorings = [Int: String]()
        for port in sea.ports {
            for slot in PortSlotSystem.slots(for: port.id, bridge: bridge, sea: sea)
                where moorings[slot.cell] == nil { moorings[slot.cell] = port.id }
        }
        if s.harbourLog.isNull { s.harbourLog = .object() }
        let day = r.world.day.asInt
        func record(_ pid: String, _ key: String) {
            if s.harbourLog[pid].isNull { s.harbourLog[pid] = .object() }
            s.harbourLog[pid][key] = JS(day)
        }
        for actual in view.fleets {
            let id = actual.fleet.id.asString
            let row = s.fleets[id]
            guard !row.isNull else { continue }
            var current = ""
            let travel = r.fleetPositions.records[id]
            if travel.fieldString("status") == "arrived" || travel.fieldString("status") == "halted" {
                if let assigned = row.assignedPortId.optionalString,
                   PortSlotSystem.slots(for: assigned, bridge: bridge, sea: sea).contains(where: { $0.cell == actual.cell }) {
                    current = assigned
                } else {
                    current = moorings[actual.cell] ?? ""
                }
            }
            let previous = row.observedBerth.optionalString
            guard previous != current else { continue }
            if let previous {
                if !previous.isEmpty { record(previous, "departure") }
                if !current.isEmpty { record(current, "arrival") }
            }
            row.observedBerth = JS(current)
        }
    }

    static func clearQueue(_ row: JS) {
        guard !row.queuePortId.isNull else { return }
        row.delete("queuePortId")
        row.delete("queueSinceTick")
        row.delete("queueKind")
    }

    /// The planner and the view use the same FIFO tie break. Do not reorder other
    /// fleets: the deterministic mission and escort policy relies on their order.
    static func orderedForBerths(_ fleets: [JS], rows: JS) -> [JS] {
        var waiting = [(tick: Int, id: String, fleet: JS)]()
        for fl in fleets {
            let id = fl.fieldString("id")
            let row = rows[id]
            if let tick = row.queueSinceTick.safeOptionalInt, !row.queuePortId.isNull {
                waiting.append((tick, id, fl))
            }
        }
        guard !waiting.isEmpty else { return fleets }
        waiting.sort { $0.tick != $1.tick ? $0.tick < $1.tick : $0.id < $1.id }
        let ids = Set(waiting.map(\.id))
        return waiting.map(\.fleet) + fleets.filter { !ids.contains($0.fieldString("id")) }
    }

    /// Read positions once per full frame. Avoid resolving contacts or running
    /// AI from NativeView, including when rendering a paused or restored game.
    struct BerthIndex {
        var cells = Set<Int>()
        var waiting = [String: [String]]()
        var berthed = [String: [String]]()
        init(_ r: JS, bridge: ForceBridge, sea: Sea) {
            let rows = r.navalAutonomy.fleets
            let manual = Set(r.voyages.manualFleets.asArray.map(\.asString))
            for fl in orderedForBerths(fleets(r), rows: rows) where fl.fieldString("status") != "lost" {
                let id = fl.fieldString("id"), row = rows[id]
                let travel = bridge.travel(r.fleetPositions.records[id])
                guard !travel.nodes.isEmpty else { continue }
                let current = bridge.graph.location(travel).cell
                cells.insert(current)
                if let pid = row.observedBerth.optionalString, !pid.isEmpty,
                   travel.status == .arrived || travel.status == .halted,
                   PortSlotSystem.slots(for: pid, bridge: bridge, sea: sea).contains(where: { $0.cell == current }) {
                    berthed[pid, default: []].append(id)
                }
                guard !manual.contains(id), fl.patrol.isTruthy else { continue }
                if let cell = row.assignedCell.safeOptionalInt, travel.status == .moving, travel.nodes.last == cell {
                    cells.insert(cell)
                } else if let pid = row.queuePortId.optionalString, row.assignedPortId.isNull {
                    waiting[pid, default: []].append(id)
                }
            }
        }
    }

    static func traffic(_ r: JS, for port: Port, bridge: ForceBridge, sea: Sea,
                        index: BerthIndex? = nil) -> GameState.PortTraffic {
        let data = index ?? BerthIndex(r, bridge: bridge, sea: sea)
        let slots = PortSlotSystem.slots(for: port.id, bridge: bridge, sea: sea)
        let used = slots.reduce(0) { $0 + (data.cells.contains($1.cell) ? 1 : 0) }
        let pc = r.portControl.ports[port.provinceId], history = r.navalAutonomy.harbourLog[port.id]
        let reason: String?
        if slots.isEmpty || sea.component(port.node) < 0 { reason = "无可用水域" }
        else if pc.occupierId.optionalString != pc.landOwnerId.optionalString {
            reason = pc.fieldNumber("value") < 15 ? "港口控制尚未稳定" : "港区易主，原属方暂停接驳"
        } else if r.regimes.blockadedPorts[port.provinceId].isTruthy { reason = "航道受封锁" }
        else if used == slots.count { reason = "泊位已满，按先后次序候泊" }
        else { reason = nil }
        return GameState.PortTraffic(day: r.world.day.asInt, used: used, capacity: slots.count,
                                     queue: data.waiting[port.id] ?? [], berthed: (data.berthed[port.id] ?? []).sorted(),
                                     lastArrivalDay: history.arrival.safeOptionalInt,
                                     lastDepartureDay: history.departure.safeOptionalInt, blockedReason: reason)
    }
}

extension Naval {
    /// A tagged water-cell order must satisfy the same treaty as sailing to
    /// the port directly. Untagged sea movement keeps its existing rules.
    static func maySail(_ r: JS, fleet: JS, portID: String?, cell: Int, bridge: ForceBridge,
                        landById: [String: JS]?) -> Bool {
        let graph = bridge.graph
        guard graph.faces.indices.contains(cell), graph.isSea(cell) else { return false }
        guard let portID else { return true }
        guard let sea, let p = sea.ports.first(where: { $0.id == portID }),
              sea.component(p.node) >= 0, sea.component(Int(graph.faces[cell])) == sea.component(p.node),
              PortSlotSystem.slots(for: portID, bridge: bridge, sea: sea).contains(where: { $0.cell == cell }),
              let land = landById?[p.provinceId] ?? r.world.provinces.asArray.first(where: { $0.id.asString == p.provinceId })
        else { return false }
        let nation = fleet.nationId.asString, owner = land.controller.asString
        return RunWindow.access(r, nation, owner) || atWar(r, nation, owner)
    }

    /// Process invalidated reservations before building the occupied set, even
    /// during a cooldown. Physical presence still counts after permission is lost.
    static func prepareBerths(_ r: JS, view: Presence, bridge: ForceBridge, sea: Sea,
                              byID: [String: Port], manual: Set<String>, soa: WorldSoA,
                              now: Double) -> (cells: Set<Int>, invalid: Set<String>) {
        let rows = r.navalAutonomy.fleets
        var cells = Set(view.fleets.map(\.cell))
        var invalid = Set<String>()
        for v in view.fleets {
            let id = v.fleet.id.asString, row = rows[id]
            guard !row.isNull else { continue }
            let nation = v.fleet.nationId.asString
            let placed = row.assignedPortId.optionalString
            let waiting = row.queuePortId.optionalString
            let slot = row.assignedCell.safeOptionalInt
            guard placed != nil || waiting != nil || slot != nil else { continue }
            let busy = view.held.contains(fleetKey(id)) || (r.maritime.retreating[id].optionalNumber ?? -.infinity) > now
            let controlled = manual.contains(id) || !v.fleet.patrol.isTruthy
            func eligible(_ pid: String, kind: String) -> Bool {
                guard let p = byID[pid], sea.component(p.node) >= 0, sea.component(p.node) == sea.component(v.face),
                      let pi = soa.provIndex[p.provinceId] else { return false }
                let ci = Int(soa.provController[pi])
                guard soa.nationIds.indices.contains(ci) else { return false }
                let land = soa.nationIds[ci], pc = r.portControl.ports[p.provinceId]
                let occupier = pc.occupierId.optionalString ?? land
                let friendly = soa.hasAccess(nation, land) && soa.hasAccess(nation, occupier)
                switch kind {
                case "resupply", "patrol_ring":
                    return friendly && !MaritimeWarfare.isPortBlockaded(r, provinceId: p.provinceId, landOwner: land)
                case "port_attack", "blockade":
                    return portTarget(pc, nation) { soa.isAtWar(nation, $0) }
                case "rescue": return land == nation && soa.isNationAtWar(nation)
                default: return friendly || soa.isAtWar(nation, land) || (land == nation && soa.isAtWar(nation, occupier))
                }
            }
            if let waiting {
                if controlled || busy || placed != nil || !eligible(waiting, kind: row.fieldString("queueKind")) {
                    clearQueue(row)
                }
                // Recheck the head at the first opportunity, without issuing a command
                // while its slot remains occupied. Re-evaluate if the wait was cancelled.
                row.nextTick = JS(now)
            }
            guard placed != nil || slot != nil else { continue }
            let kind = row.fieldString("activeGoalKind")
            let travel = bridge.travel(r.fleetPositions.records[id])
            var valid = !controlled && (placed.map { eligible($0, kind: kind) } ?? true)
            if let cell = slot, valid {
                valid = bridge.graph.faces.indices.contains(cell) && bridge.graph.isSea(cell)
                if let placed {
                    valid = valid && PortSlotSystem.slots(for: placed, bridge: bridge, sea: sea).contains(where: { $0.cell == cell })
                }
                if v.cell != cell {
                    valid = valid && travel.status == .moving && travel.nodes.last == cell
                    // A coastal waypoint has no port reservation. Passing ships do not evict its owner.
                    if valid, placed != nil { valid = cells.insert(cell).inserted }
                }
            }
            guard !valid else { continue }
            row.assignedPortId = .null
            row.assignedCell = .null
            row.activeGoalKind = .null
            row.activeScore = JS(0)
            row.nextTick = JS(now)
            row.stateLockUntilTick = JS(now)
            if !controlled && !busy { invalid.insert(id) }
        }
        return (cells, invalid)
    }
}
