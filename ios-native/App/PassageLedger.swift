import SwiftUI
import LieguojiCore

/// Read-only links between existing details. Never use a province as a proxy
/// for a berth, a roster index as identity, or today's crew as past passengers.
@MainActor struct PassageLedger: View {
    enum Scope: Hashable {
        case army(String), fleet(String), ports([String])

        func includes(_ trip: GameState.Passage) -> Bool {
            switch self {
            case .army(let id): return !id.isEmpty && trip.armyId == id
            case .fleet(let id): return trip.involves(fleet: id)
            case .ports(let ids): return ids.contains { trip.involves(port: $0) }
            }
        }
    }

    /// A history entry can still mention a ship that has already handed off
    /// the army. Only today's two-way assignment gets a shortcut.
    struct Assignment: Equatable {
        let trip: GameState.Passage
        let aboard: Bool

        init?(_ state: GameState, scope: Scope) {
            lazy var manifest = PassageManifest(state)
            let current: GameState.Passage?
            switch scope {
            case .army(let id): current = manifest.trip(for: id)
            case .fleet(let id): current = manifest.trip(on: id)
            case .ports: return nil
            }
            guard let current, let ship = current.fleetId,
                  manifest.trip(on: ship) == current, manifest.trip(for: current.armyId) == current else { return nil }
            trip = current
            aboard = manifest.carrier(for: current.armyId) == ship && manifest.passenger(on: ship) == current.armyId
            if current.loaded == true && !aboard { return nil }
        }
    }

    private func ordered(_ rows: [GameState.Passage], first: GameState.Passage?) -> [GameState.Passage] {
        guard let first, let i = rows.firstIndex(of: first), i > 0 else { return rows }
        var result = rows
        result.remove(at: i)
        result.insert(first, at: 0)
        return result
    }

    // B09.4 航次簿。只按实际记录的泊位关联。没有当日交通快照也可查阅旧航次。
    static func portIDs(_ state: GameState, province: Int) -> [String] {
        guard let trips = state.passages, !trips.isEmpty else { return [] }
        var ids = Set<String>()
        for port in state.ports ?? [] where port.province == province {
            if let id = port.id, !id.isEmpty { ids.insert(id) }
        }
        for trip in trips where trip.id != nil {
            for event in trip.history where event.portProvince == province {
                if let id = event.portId, !id.isEmpty { ids.insert(id) }
            }
        }
        return ids.sorted()
    }

    // A date rollover alone does not invalidate a link. A new assignment,
    // handoff, changed history or ambiguous ID does, even on the same day.
    static func matching(_ trip: GameState.Passage, in state: GameState, scope: Scope) -> GameState.Passage? {
        guard let id = trip.id, !id.isEmpty, !trip.armyId.isEmpty, let trips = state.passages else { return nil }
        var match: GameState.Passage?
        for live in trips where live.id == id {
            guard match == nil, live == trip, scope.includes(live) else { return nil }
            match = live
        }
        return match
    }

    /// A closed voyage is evidence of a trip, not of a shipwreck. Only an
    /// identified departure at or after this unit's last mention can explain it.
    static func departure(_ trip: GameState.Passage, in state: GameState, fleet: Bool) -> String? {
        guard trip.id?.isEmpty == false else { return nil }
        let kind = fleet ? "舰队" : "军团"
        let ship = trip.fleetId ?? trip.history.last(where: { $0.fleetId?.isEmpty == false })?.fleetId
        guard let id = fleet ? ship : trip.armyId, !id.isEmpty else { return nil }
        if fleet {
            guard let ships = state.fleets else { return nil }
            if ships.contains(where: { $0.id == id && $0.ships > 0 && $0.status != "lost" }) { return nil }
        } else if state.armies.contains(where: { $0.id == id && $0.troops > 0 && $0.status != "destroyed" }) {
            return nil
        }
        let path = UnitTransferPath.trace(state, source: id, fleet: fleet)
        let recorded = trip.history.last { $0.tick != nil && (!fleet || $0.fleetId == id) }
        guard let entry = path.steps.first, let tick = recorded?.tick, tick >= 0,
              entry.day >= tick / SimState.ticksPerDay else {
            return "现役名册中未查到这支\(kind)，去向待核。"
        }
        let prefix = "\(kind) · 第 \(entry.day) 日"
        if entry.reason == "merged" {
            let target = entry.targetName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let target, !target.isEmpty, target != entry.targetId { return prefix + "编入" + target }
            return prefix + "已整编"
        }
        return prefix + UnitTransferPath.explanation(entry.reason)
    }

    @ObservedObject var model: GameModel
    @State private var older = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let scope: Scope
    var openArmy: ((Int) -> Void)? = nil
    var openFleet: ((String) -> Void)? = nil

    private struct LedgerContext: Hashable {
        let world: UUID
        let epoch: Int
        let scope: Scope
    }

    var body: some View {
        let context = LedgerContext(world: model.worldID, epoch: model.worldEpoch, scope: scope)
        return contents
            .id(context)
            .onChange(of: context) { _, _ in older = false }
    }

    @ViewBuilder private var contents: some View {
        if let state = model.state, let trips = state.passages, let map = model.map {
            let matches = trips.filter { scope.includes($0) }
            if !matches.isEmpty {
                let assignment = Assignment(state, scope: scope)
                let rows = ordered(matches, first: assignment?.trip)
                LazyVStack(alignment: .leading, spacing: 8) {
                    let shown = older ? rows.count : min(3, rows.count)
                    ForEach(rows.prefix(shown), id: \.ledgerKey) { trip in
                        PassageDocket(model: model, world: model.worldID, epoch: model.worldEpoch,
                                      state: state, map: map, scope: scope, trip: trip,
                                      assignment: assignment?.trip == trip ? assignment : nil,
                                      openArmy: openArmy, openFleet: openFleet)
                            .id("\(model.worldID)/\(model.worldEpoch)/\(trip.armyId)/\(trip.id ?? "")")
                    }
                    if rows.count > 3 {
                        Button {
                            withAnimation(reduceMotion ? nil : GiltMotion.rowSpring) { older.toggle() }
                        } label: {
                            Text(older ? "收起早前航次" : "另有 \(rows.count - 3) 趟航次")
                                .font(Theme.body).foregroundStyle(Theme.tealInk)
                                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }
}

/// The ledger retains up to eight notes. An append may evict the first one,
/// so neither the array position nor the displayed daily order identifies a note.
private struct PassageStep: Identifiable {
    struct ID: Hashable {
        let event: GameState.Passage.Entry
        let occurrence: Int

        func hash(into hasher: inout Hasher) {
            hasher.combine(event.tick)
            hasher.combine(event.stage)
            hasher.combine(occurrence)
        }
    }

    let id: ID
    let date: String
    let repeatsSummary: Bool

    static func rows(_ trip: GameState.Passage) -> [Self] {
        // Keep the recorded order for simultaneous events and undated old saves.
        let history = trip.history
        let days = history.map { $0.tick.flatMap { $0 >= 0 ? $0 / SimState.ticksPerDay : nil } }
        return history.enumerated().map { index, event in
            let occurrence = history[..<index].filter { $0 == event }.count
            let date: String
            if let day = days[index] {
                let label = day == 0 ? "开局日" : "第 \(day) 日"
                let count = days.filter { $0 == day }.count
                let order = days[..<index].filter { $0 == day }.count + 1
                date = count > 1 ? "\(label) · 记录 \(order) / \(count)" : label
            } else {
                date = "日期未记载"
            }
            return Self(id: ID(event: event, occurrence: occurrence), date: date,
                        repeatsSummary: index == history.count - 1 && event.stage == trip.stage && event.reason == trip.reason)
        }
    }
}

@MainActor private struct PassageDocket: View {
    let model: GameModel
    let world: UUID
    let epoch: Int
    let state: GameState
    let map: WorldMap
    let scope: PassageLedger.Scope
    let trip: GameState.Passage
    let assignment: PassageLedger.Assignment?
    let openArmy: ((Int) -> Void)?
    let openFleet: ((String) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var changed = false

    private func phase(_ key: String) -> String {
        switch key {
        case "requested": return "申请接驳"
        case "gather": return "陆路集结"
        case "waiting": return "岸上候船"
        case "meeting": return "泊位会合"
        case "boarding": return "正在登船"
        case "aboard": return "已登舰"
        case "sailing": return "随船航行"
        case "returning": return "改泊友港"
        case "offshore": return "海上候泊"
        case "landing": return "靠港下船"
        case "paused": return "手令接管"
        case "missing": return "记录待核"
        case "closed": return "已结束"
        default: return "接驳记录"
        }
    }

    private var title: String {
        let label = trip.stage == "closed" ? "航次存档" : formerCarrier ? "曾参与接驳" : "海运接驳"
        guard let key = trip.id, key.hasPrefix("passage-"),
              let serial = Int(key.dropFirst(8)), serial > 0 else { return label }
        return "\(label) · 第 \(serial) 航次"
    }

    private func knownName(_ value: String?, id: String) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, text != id else { return nil }
        return text
    }

    private func province(_ index: Int?) -> String? {
        guard let index, map.meta.provinces.indices.contains(index) else { return nil }
        let place = map.meta.provinces[index]
        return knownName(place.name, id: place.id)
    }

    private func portName(_ index: Int?) -> String? {
        guard let place = province(index) else { return nil }
        return place.hasSuffix("港") ? place : place + "港"
    }

    private func port(_ id: String?) -> String? {
        guard let id, !id.isEmpty else { return nil }
        let recorded = trip.history.first(where: { $0.portId == id && $0.portProvince != nil })?.portProvince
        let current = trip.stage == "closed" ? nil : state.ports?.first(where: { $0.id == id })?.province
        return portName(recorded ?? current)
    }

    private var route: String {
        var components = [String]()
        if let from = port(trip.originPortId) ?? province(trip.originProvince) {
            components.append("出发地 \(from)")
        } else if trip.originPortId?.isEmpty == false {
            components.append("出发港名未记载")
        }
        if let to = port(trip.destinationPortId) {
            let label: String
            switch trip.stage {
            case "landing", "closed": label = "靠岸"
            case "paused", "offshore", "missing": label = "原定港"
            default: label = "目的港"
            }
            components.append("\(label) \(to)")
        } else if trip.destinationPortId?.isEmpty == false {
            components.append(trip.stage == "closed" || trip.stage == "landing" ? "靠岸港名未记载" : "目的港名未记载")
        } else if let plan = province(trip.plannedProvince) {
            components.append("原定 \(plan)")
        }
        return components.joined(separator: "　")
    }

    private var formerCarrier: Bool {
        if case .fleet(let id) = scope { return trip.stage != "closed" && trip.fleetId != id }
        return false
    }

    private var ledgerLinks: Bool {
        if case .ports = scope { return true }
        return trip.stage == "closed"
    }

    private var unconfirmed: Bool {
        trip.loaded == true && assignment == nil && !ledgerLinks && !formerCarrier
    }

    private func load(_ army: GameState.Army) -> String {
        let label: String
        if trip.stage == "missing" || unconfirmed { label = "军团" }
        else if trip.loaded == true { label = "随船" }
        else { label = trip.stage == "landing" ? "离舰" : "拟运" }
        let sent = "\(label) \(army.troops) 人"
        guard let capacity = trip.capacity else { return sent }
        return sent + "　舰队运力 \(capacity) 人"
    }

    var body: some View {
        let army = state.armies.first { $0.id == trip.armyId && $0.troops > 0 && $0.status != "destroyed" }
        let fleet = trip.fleetId.flatMap { id in
            state.fleets?.first(where: { $0.id == id && $0.ships > 0 && $0.status != "lost" })
        }
        Group2 {
            Button {
                withAnimation(reduceMotion ? nil : GiltMotion.rowSpring) {
                    changed = false
                    expanded.toggle()
                }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .anchor, size: 17, weight: 1.7).foregroundStyle(Theme.tealInk)
                        adaptivePair(Text(title).font(Theme.section).foregroundStyle(Theme.ink),
                                     Text(unconfirmed ? "船位待核" : phase(trip.stage)).font(Theme.body).foregroundStyle(Theme.tealInk),
                                     spread: true)
                        PhosphorIcon(glyph: .chevronDown, size: 15, weight: .light)
                            .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(Theme.ink2)
                    }
                    if scope != .army(trip.armyId) && (assignment == nil || openArmy == nil) {
                        let activeName = trip.stage == "closed" ? nil : knownName(army?.name, id: trip.armyId)
                        let recorded = knownName(trip.recordedArmyName, id: trip.armyId)
                        Text(activeName ?? recorded ?? "军团名称未记载").font(Theme.body).foregroundStyle(Theme.ink)
                    }
                    if let army, trip.stage != "closed", !formerCarrier {
                        Text(load(army)).font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                    if assignment != nil, let port = port(trip.destinationPortId),
                       ["returning", "landing", "sailing"].contains(trip.stage) {
                        Text(trip.stage == "landing" ? "靠泊 \(port)" : "驶往 \(port)")
                            .font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                    if let reason = trip.reason, !reason.isEmpty {
                        Text(reason).font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityValue(expanded ? "已展开" : "已收起")
            .accessibilityHint("查看航程、相关部队和接驳经过")
            .accessibilityIdentifier("passage.summary")

            if let assignment {
                let unloading = trip.stage == "landing"
                if let army, let openArmy {
                    armyLink(assignment.aboard ? "随船军团" : unloading ? "下船军团" : "待运军团", army, openArmy)
                }
                if let fleet, let openFleet {
                    fleetLink(assignment.aboard ? "承运舰队" : unloading ? "靠泊舰队" : "接应舰队", fleet, openFleet)
                }
            }

            if expanded {
                let itinerary = route
                if !itinerary.isEmpty { note(itinerary) }
                if let slip = fleet?.rations, slip.day == state.day, slip.passengerDue > 0,
                   let id = trip.id, id == slip.passageID {
                    note("本日乘员口粮　应领 \(slip.passengerDue) 份，实领 \(slip.passengerPaid) 份")
                    if slip.passengerPaid < slip.passengerDue {
                        note("舰粮不足一日，乘员改用随军存粮。")
                    }
                }
                if ledgerLinks {
                    if let army, let openArmy, trip.id != nil { armyLink("军团", army, openArmy) }
                    if let fleet, let openFleet { fleetLink("关联舰队", fleet, openFleet) }
                    if army == nil, let text = PassageLedger.departure(trip, in: state, fleet: false) {
                        note(text)
                    }
                    if fleet == nil, let text = PassageLedger.departure(trip, in: state, fleet: true) {
                        note(text)
                    }
                }
                timeline
            }
            if changed { note("航次已变更，请核对最新记录。") }
        }
        .monospacedDigit()
        .onChange(of: trip) { _, _ in changed = false }
    }

    private func armyLink(_ label: String, _ army: GameState.Army, _ open: @escaping (Int) -> Void) -> some View {
        link(label, name: knownName(army.name, id: army.id) ?? "军团名称未记载") {
            guard current, let live = model.resolveArmy(id: army.id, fallback: nil),
                  live.army.nation == army.nation else { changed = true; return }
            open(live.index)
        }
        .accessibilityIdentifier("passage.army")
    }

    private func fleetLink(_ label: String, _ fleet: GameState.Fleet, _ open: @escaping (String) -> Void) -> some View {
        link(label, name: knownName(fleet.name, id: fleet.id) ?? "舰队名称未记载") {
            guard current, let live = model.resolveFleet(id: fleet.id, fallback: nil),
                  live.fleet.nation == fleet.nation else { changed = true; return }
            open(live.fleet.id)
        }
        .accessibilityIdentifier("passage.fleet")
    }

    /// Recheck the world, voyage, port and both sides of the live assignment
    /// at tap time. Stale links may never dispatch commands or select a new ID.
    private var current: Bool {
        guard model.worldID == world, model.worldEpoch == epoch,
              let state = model.state, state.day >= self.state.day,
              let live = PassageLedger.matching(trip, in: state, scope: scope) else { return false }
        if let assignment, PassageLedger.Assignment(state, scope: scope) != assignment { return false }
        if case .ports(let ids) = scope, live.stage != "closed" {
            // B09.4 已核实的旧泊位。LGB3 静态港表没有标识，核对原事件与当前航次。
            // 有港口标识时仍须核实当前港口，不能仅按州名打开别的泊位。
            if let ports = state.ports, ports.contains(where: { $0.id?.isEmpty == false }) {
                return ports.contains { port in
                    guard let id = port.id else { return false }
                    return ids.contains(id) && live.involves(port: id)
                }
            }
            return live.history.contains { event in
                guard let id = event.portId, !id.isEmpty, ids.contains(id),
                      let index = event.portProvince, map.meta.provinces.indices.contains(index) else { return false }
                return trip.history.contains(event)
            }
        }
        return true
    }

    private func adaptivePair<A: View, B: View>(_ first: A, _ second: B, spread: Bool = false) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                first.fixedSize()
                if spread { Spacer(minLength: 0) }
                second.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                first
                second
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func link(_ kind: String, name: String, action: @escaping () -> Void) -> some View {
        Divider2()
        Button(action: action) {
            HStack(spacing: 10) {
                adaptivePair(Text(kind).font(Theme.body).foregroundStyle(Theme.ink2),
                             Text(name).font(Theme.section).foregroundStyle(Theme.ink))
                InkIcon(glyph: .locate, size: 17, weight: 1.7).foregroundStyle(Theme.tealInk)
            }
            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            .padding(.vertical, 8).padding(.horizontal, 14)
            .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityHint("查看详情并在舆图定位")
    }

    private func note(_ message: String) -> some View {
        Text(message).font(Theme.body).foregroundStyle(Theme.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.bottom, 10)
    }

    private func eventDetail(_ event: GameState.Passage.Entry, repeatsSummary: Bool) -> String {
        var parts = [String]()
        if let id = event.fleetId, !id.isEmpty {
            parts.append(knownName(event.fleetName, id: id) ?? "舰队名称未记载")
        }
        if let id = event.portId, !id.isEmpty {
            let planned = event.stage == "sailing" || event.stage == "returning"
            if let berth = portName(event.portProvince) {
                parts.append((planned ? "驶往 " : "关联港 ") + berth)
            } else {
                parts.append(planned ? "目的港名未记载" : "港名未记载")
            }
        }
        if !repeatsSummary, let reason = event.reason, !reason.isEmpty { parts.append(reason) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var timeline: some View {
        if !trip.history.isEmpty {
            Divider2()
            Text("航次经过").font(Theme.section).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
            ForEach(PassageStep.rows(trip)) { step in
                let item = step.id.event
                let details = eventDetail(item, repeatsSummary: step.repeatsSummary)
                VStack(alignment: .leading, spacing: 4) {
                    adaptivePair(Text(phase(item.stage)).font(Theme.body).foregroundStyle(Theme.ink),
                                 Text(step.date).font(Theme.caption).foregroundStyle(Theme.ink2))
                    if !details.isEmpty {
                        Text(details).font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.bottom, 12)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Only today's settlement is shown. The current inventory lives in the fleet header.
@MainActor struct FleetRationLine: View {
    let slip: GameState.RationSlip

    var body: some View {
        Group2 {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    InkIcon(glyph: .goods, size: 16, weight: 1.7).foregroundStyle(Theme.tealInk)
                    Text("本日粮账").font(Theme.section).foregroundStyle(Theme.ink)
                }
                if slip.portID != nil {
                    Text("港仓实领 \(slip.portGrain.formatted(.number.precision(.fractionLength(0...2)))) 份")
                }
                Text("舰员实领 \(slip.crewUsed.formatted(.number.precision(.fractionLength(0...2)))) 份，定额 \(slip.crewDue) 份")
                if slip.passengerDue > 0 {
                    Text("乘员实领 \(slip.passengerPaid) 份，定额 \(slip.passengerDue) 份")
                }
            }
            .font(Theme.body).foregroundStyle(Theme.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("fleet.rations")
    }
}
