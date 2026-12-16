import Foundation

/// A single direction of a land contact. The unit striking this time can be
/// the defender of the province. The displayed factors enter different parts
/// of the formula, so they must not be added up or presented as casualties.
public struct BattleFactors: Codable, Equatable, Sendable, Identifiable {
    public struct ID: Hashable, Sendable {
        let attacker: String
        let opponent: String
    }

    public let attackerID: String
    public let opponentID: String
    public var id: ID { ID(attacker: attackerID, opponent: opponentID) }
    let attackerNation: Int
    let opponentNation: Int
    let province: Int
    let holder: Int
    let tick: Double
    let terrain: String
    let terrainFit: Double
    let frontage: Double
    let local: Local

    /// Filled while reading the actual combat inputs, never by re-running
    /// tactics, supply pathfinding or a counterfactual damage calculation.
    struct Local: Codable, Equatable, Sendable {
        var river = 1.0
        var isolation = 1.0
        var seaSupply = 1.0
        var supply = 1.0
        var supplyCut = false
    }

    /// Format only when displaying the card. River mitigation can have a
    /// half-percentage-point component from the actual engineering level.
    public var notes: [String] {
        var lines = [String]()
        func append(_ name: String, _ factor: Double) {
            guard factor.isFinite, factor > 0, factor <= 10 else { return }
            let tenths = Int((abs(factor - 1) * 1000).rounded())
            guard tenths > 0 else { return }
            let fraction = tenths % 10 == 0 ? "" : ".\(tenths % 10)"
            let sign = factor < 1 ? "−" : "+"
            lines.append("\(name) \(sign)\(tenths / 10)\(fraction)%")
        }
        switch terrain {
        case "mountain": append("山地适应", terrainFit)
        case "forest": append("林地适应", terrainFit)
        case "desert": append("沙漠适应", terrainFit)
        case "plain": append("平原适应", terrainFit)
        default: break
        }
        append("渡河进攻", local.river)
        append(local.supplyCut ? "补给中断" : "补给吃紧", local.supply)
        append("海运受阻", local.seaSupply)
        append("合围受困", local.isolation)
        append("正面拥挤", frontage)
        return lines
    }

    var hasEffect: Bool {
        terrainFit != 1 || frontage != 1 || local.river != 1 || local.isolation != 1 ||
        local.seaSupply != 1 || local.supply != 1
    }

    func matches(_ a: GameState.Army, _ b: GameState.Army, owner: Int, day: Int) -> Bool {
        guard day >= 0, tick.isFinite, tick >= 0, tick >= Double(day) * 120 - 120,
              tick < (Double(day) + 1) * 120, province >= 0, owner == holder,
              a.province == province, b.province == province, a.nation != b.nation,
              a.id == attackerID, b.id == opponentID, a.id != b.id,
              a.nation == attackerNation, b.nation == opponentNation else { return false }
        return true
    }
}

/// Presentation-only information. Owned by the world's ForceBridge, outside
/// the simulation and save JSON. Loading an old save starts with no readings.
final class BattleFactorLedger {
    private weak var owner: JS?
    private var lastTick = -1.0
    private var lastPrune = -1.0
    private var latest = [BattleFactors.ID: BattleFactors]()

    func accept(_ run: JS, at tick: Double, hits: [Volley.Hit], armyIDs: [String: String],
                observed: [BattleFactors.ID: BattleFactors]) {
        guard tick.isFinite, tick >= 0 else { return }
        if owner !== run || tick < lastTick {
            owner = run
            latest.removeAll(keepingCapacity: true)
            lastPrune = tick
        } else if tick - lastPrune >= 120 {
            latest = latest.filter { tick - $0.value.tick <= 120 }
            lastPrune = tick
        }
        lastTick = tick
        for hit in hits {
            guard let a = armyIDs[hit.attacker], let b = armyIDs[hit.victim] else { continue }
            let key = BattleFactors.ID(attacker: a, opponent: b)
            // A neutral or invalid new result supersedes an earlier modifier.
            latest[key] = hit.damage.isFinite && hit.damage > 0 ? observed[key] : nil
        }
    }

    /// Project after the static army-row cache. Never write combat evidence
    /// back into that cache or use a roster index as a persistent identity.
    func attach(_ run: JS, to rows: inout [GameState.Army], contacts: [[Int]], owners: [Int]) {
        guard owner === run, !latest.isEmpty, !contacts.isEmpty else { return }
        let now = run.clock.tick.asNumber, day = run.world.day.asInt
        guard now.isFinite, now >= lastTick else { return }
        func project(_ i: Int, _ j: Int) {
            let key = BattleFactors.ID(attacker: rows[i].id, opponent: rows[j].id)
            guard let item = latest[key], now - item.tick <= 120,
                  owners.indices.contains(item.province),
                  item.matches(rows[i], rows[j], owner: owners[item.province], day: day),
                  rows[i].battleFactors?.contains(where: { $0.id == key }) != true else { return }
            if rows[i].battleFactors == nil { rows[i].battleFactors = [item] }
            else { rows[i].battleFactors?.append(item) }
        }
        for pair in contacts where pair.count == 2 {
            let i = pair[0], j = pair[1]
            guard i != j, rows.indices.contains(i), rows.indices.contains(j) else { continue }
            project(i, j)
            project(j, i)
        }
    }
}
