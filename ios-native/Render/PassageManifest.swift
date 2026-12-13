import Foundation
import LieguojiCore

/// A candidate for a short gangway, subject to a second check against the
/// actual coastline. Coordinates are the vessel and a confirmed route point.
struct ShoreTransfer: Equatable {
    let ship: SIMD2<Float>
    let land: SIMD2<Float>
    let province: Int
    let landing: Bool

    /// Only separate overlapping icons. The real world position and route
    /// stay untouched; both picking and the strength label use this shift.
    func offset(at position: SIMD2<Float>, camera: MapCamera, size: Double) -> SIMD2<Float> {
        let axis = camera.screenDelta(Double(land.x - ship.x), Double(land.y - ship.y))
        let length = hypot(axis.x, axis.y)
        guard size > 0, length > 0.001 else { return .zero }
        let actual = camera.screenDelta(Double(position.x - ship.x), Double(position.y - ship.y))
        let gap = max(0, 0.94 - hypot(actual.x, actual.y) / size)
        return SIMD2(Float(axis.x / length * gap), Float(axis.y / length * gap))
    }
}

/// Per-frame joins only. The service resolves the order and both sides of the
/// assignment before publishing fleetId. A prior ledger entry, berth reservation
/// or nearby escort must never give a column a free ride.
struct PassageManifest {
    private var current: [String: GameState.Passage] = [:]
    private var assigned: [String: String] = [:]
    private var carriers: [String: String] = [:]
    private var passengers: [String: String] = [:]
    private var returningLandings: [String: Int] = [:]
    private var berths: [String: SIMD2<Float>] = [:]

    init(_ state: GameState) {
        guard let rows = state.passages, !rows.isEmpty else { return }
        var voyages = Set<String>(), conflicts = Set<String>()
        var invalidArmies = Set<String>(), duplicateShips = Set<String>()
        for row in rows where row.stage != "closed" && row.stage != "missing" && !row.stage.isEmpty {
            guard let id = row.id, !id.isEmpty, !row.armyId.isEmpty else { continue }
            if !voyages.insert(id).inserted { conflicts.insert(id) }
            if current.updateValue(row, forKey: row.armyId) != nil { invalidArmies.insert(row.armyId) }
            if let ship = row.fleetId, !ship.isEmpty,
               assigned.updateValue(row.armyId, forKey: ship) != nil { duplicateShips.insert(ship) }
        }
        guard !current.isEmpty else { return }
        var nations = [String: Int]()
        for a in state.armies where current[a.id] != nil {
            if a.troops <= 0 || a.status == "destroyed" || a.nation < 0 || !a.x.isFinite || !a.y.isFinite ||
                nations.updateValue(a.nation, forKey: a.id) != nil { invalidArmies.insert(a.id) }
        }
        current = current.filter { army, trip in
            nations[army] != nil && !invalidArmies.contains(army) && !conflicts.contains(trip.id ?? "")
        }
        guard !assigned.isEmpty else { return }
        var valid = [String: String]()
        for f in state.fleets ?? [] {
            guard let army = assigned[f.id], let row = current[army], row.fleetId == f.id else { continue }
            // Count every matching ID before filtering the roster. A stale
            // lost row next to a live row cannot establish a unique vessel.
            guard f.nation == nations[army], f.ships > 0, f.status != "lost", f.x.isFinite, f.y.isFinite,
                  valid.updateValue(army, forKey: f.id) == nil else {
                duplicateShips.insert(f.id)
                continue
            }
            if f.travel == "arrived" && row.loaded == false && (row.stage == "boarding" || row.stage == "landing") {
                berths[f.id] = SIMD2(f.x, f.y)
                // A return voyage has no plannedProvince: its original destination
                // is stale. Resolve the actual port by ID, never by nearest icon.
                if row.stage == "landing", row.plannedProvince == nil,
                   let id = row.destinationPortId, !id.isEmpty, let ports = state.ports {
                    let matches = ports.filter { $0.id == id }
                    if matches.count == 1, let port = matches.first, port.province >= 0 {
                        returningLandings[army] = port.province
                    }
                }
            }
        }
        for id in duplicateShips { valid.removeValue(forKey: id) }
        assigned = valid
        for (ship, army) in valid {
            guard let trip = current[army], trip.loaded == true else { continue }
            switch trip.stage {
            case "aboard", "sailing", "returning", "offshore", "paused":
                carriers[army] = ship
                passengers[ship] = army
            default: continue
            }
        }
    }

    func trip(for army: String) -> GameState.Passage? {
        guard var trip = current[army] else { return nil }
        if let ship = trip.fleetId, assigned[ship] != army {
            trip.fleetId = nil
            trip.capacity = nil
        }
        return trip
    }
    func trip(on fleet: String) -> GameState.Passage? { assigned[fleet].flatMap { current[$0] } }
    func carrier(for army: String) -> String? { carriers[army] }
    func passenger(on fleet: String) -> String? { passengers[fleet] }
    func atBerth(_ fleet: String) -> Bool { assigned[fleet] != nil && berths[fleet] != nil }

    func transfer(for army: GameState.Army) -> ShoreTransfer? {
        guard let trip = current[army.id], let id = trip.fleetId, assigned[id] == army.id,
              let ship = berths[id], army.travel == "moving", let path = army.pathPoints,
              path.count >= 2, path.count.isMultiple(of: 2), path[0].isFinite, path[1].isFinite else { return nil }
        let here = SIMD2(army.x, army.y), next = SIMD2(path[0], path[1])
        if trip.stage == "boarding", let province = trip.originProvince, province >= 0,
           hypot(next.x - ship.x, next.y - ship.y) < 0.05 {
            return ShoreTransfer(ship: ship, land: here, province: province, landing: false)
        }
        if trip.stage == "landing", let province = trip.plannedProvince ?? returningLandings[army.id],
           province >= 0, (trip.plannedProvince != nil || army.destination == province),
           hypot(here.x - ship.x, here.y - ship.y) < 0.05 {
            return ShoreTransfer(ship: ship, land: next, province: province, landing: true)
        }
        return nil
    }

    func crossing(_ army: String) -> Bool {
        guard let trip = current[army], let ship = trip.fleetId,
              assigned[ship] == army, berths[ship] != nil else { return false }
        return trip.stage == "boarding" || trip.stage == "landing"
    }

    /// In the two shore crossings the engine can still report a wet cell.
    /// Keep the foot column until loading, then restore it at the first
    /// unloaded point. Legacy independent crossings keep their transport icon.
    func transportIcon(for army: GameState.Army) -> Bool {
        guard army.embarked == true, carriers[army.id] == nil else { return false }
        switch current[army.id]?.stage {
        case "boarding", "landing", "waiting", "meeting", "gather", "requested": return false
        default: return true
        }
    }

    func mark(for army: String) -> String? {
        guard let trip = current[army] else { return nil }
        switch trip.stage {
        case "requested", "gather": return "赴港"
        case "waiting": return "候船"
        case "meeting": return "会合"
        case "boarding": return crossing(army) ? "登船" : nil
        case "landing": return crossing(army) ? "离舰" : nil
        default: return nil
        }
    }

    func mark(on fleet: String) -> String? {
        guard let trip = trip(on: fleet) else { return nil }
        switch trip.stage {
        case "meeting": return "接应"
        case "boarding": return atBerth(fleet) ? "接载" : nil
        case "landing": return atBerth(fleet) ? "靠泊" : nil
        case "offshore": return "候泊"
        case "returning": return "改港"
        case "paused": return "接管"
        default: return passengers[fleet] != nil ? "载军" : nil
        }
    }
}
