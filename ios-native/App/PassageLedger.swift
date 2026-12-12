import SwiftUI
import LieguojiCore

/// Read-only links between existing details. Never use a province as a proxy
/// for a berth, a roster index as identity, or today's crew as past passengers.
@MainActor struct PassageLedger: View {
    enum Scope: Equatable {
        case army(String), fleet(String), port(String)

        func includes(_ trip: GameState.Passage) -> Bool {
            switch self {
            case .army(let id): return !id.isEmpty && trip.armyId == id
            case .fleet(let id): return !id.isEmpty && trip.fleetId == id && trip.stage != "closed"
            case .port(let id): return !id.isEmpty && (trip.originPortId == id || trip.destinationPortId == id)
            }
        }
    }

    @ObservedObject var model: GameModel
    let scope: Scope
    var openArmy: ((Int) -> Void)? = nil
    var openFleet: ((String) -> Void)? = nil

    var body: some View {
        if let state = model.state, let trips = state.passages, let map = model.map {
            let rows = trips.filter { scope.includes($0) }
            if !rows.isEmpty {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(rows, id: \.armyId) { trip in
                        PassageDocket(model: model, world: model.worldID, epoch: model.worldEpoch,
                                      state: state, map: map, scope: scope, trip: trip,
                                      openArmy: openArmy, openFleet: openFleet)
                            .id("\(model.worldID)/\(model.worldEpoch)/\(trip.armyId)/\(trip.id ?? "")")
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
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
    let openArmy: ((Int) -> Void)?
    let openFleet: ((String) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var changed = false

    private func phase(_ key: String) -> String {
        switch key {
        case "requested": return "申请接驳"
        case "gather": return "陆路集结"
        case "waiting": return "岸上待运"
        case "meeting": return "泊位会合"
        case "boarding": return "正在登船"
        case "aboard": return "已登舰"
        case "sailing": return "航行中"
        case "returning": return "转往友港"
        case "offshore": return "海上等待"
        case "landing": return "正在离舰"
        case "paused": return "手令接管"
        case "missing": return "记录待核"
        case "closed": return "已结束"
        default: return "接驳记录"
        }
    }

    private var title: String {
        let label = trip.stage == "closed" ? "上次接驳" : "海运接驳"
        guard let key = trip.id, key.hasPrefix("passage-"),
              let serial = Int(key.dropFirst(8)), serial > 0 else { return label }
        return "\(label) · 第 \(serial) 航次"
    }

    private func province(_ index: Int?) -> String? {
        guard let index, map.meta.provinces.indices.contains(index) else { return nil }
        return map.meta.provinces[index].name
    }

    private func port(_ id: String?) -> String? {
        guard let id, let row = state.ports?.first(where: { $0.id == id }),
              let name = province(row.province) else { return nil }
        return name + "港"
    }

    private var route: String {
        var components = [String]()
        if let from = port(trip.originPortId) ?? province(trip.originProvince) {
            components.append("出发地 \(from)")
        }
        if let to = port(trip.destinationPortId) {
            let label: String
            switch trip.stage {
            case "landing", "closed": label = "靠岸"
            case "paused", "offshore", "missing": label = "原定港"
            default: label = "目的港"
            }
            components.append("\(label) \(to)")
        } else if let plan = province(trip.plannedProvince), trip.destinationPortId == nil {
            components.append("原定 \(plan)")
        }
        return components.joined(separator: "　")
    }

    private func load(_ army: GameState.Army) -> String {
        let label: String
        if trip.stage == "missing" { label = "军团" }
        else if trip.loaded == true { label = "在船" }
        else { label = trip.stage == "landing" ? "离舰" : "拟运" }
        let sent = "\(label) \(army.troops) 人"
        guard let capacity = trip.capacity else { return sent }
        return sent + "　舰队运力 \(capacity) 人"
    }

    var body: some View {
        let army = state.armies.first { $0.id == trip.armyId && $0.troops > 0 && $0.status != "destroyed" }
        let fleet = trip.fleetId.flatMap { id in
            state.fleets?.first(where: { $0.id == id && $0.status != "lost" })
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
                        Text(title).font(Theme.section).foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                        Text(phase(trip.stage)).font(Theme.body).foregroundStyle(Theme.tealInk)
                        PhosphorIcon(glyph: .chevronDown, size: 15, weight: .light)
                            .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(Theme.ink2)
                    }
                    if let army, scope != .army(army.id) {
                        Text(army.name).font(Theme.body).foregroundStyle(Theme.ink)
                    }
                    if let army, trip.stage != "closed" {
                        Text(load(army)).font(Theme.body).foregroundStyle(Theme.ink2)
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
                if let army, let openArmy {
                    link("军团", name: army.name) {
                        guard current, let live = model.resolveArmy(id: trip.armyId, fallback: nil),
                              live.army.troops > 0, live.army.status != "destroyed" else { changed = true; return }
                        openArmy(live.index)
                    }
                }
                if let fleet, let openFleet {
                    link("承运舰队", name: fleet.name) {
                        guard current, let live = model.resolveFleet(id: fleet.id, fallback: nil),
                              live.fleet.status != "lost" else { changed = true; return }
                        openFleet(fleet.id)
                    }
                }
                if changed { note("航次已变更，请核对最新记录。") }
                timeline
            }
        }
        .monospacedDigit()
    }

    /// Recheck the world, voyage, port and both sides of the live assignment
    /// at tap time. Stale links may never dispatch commands or select a new ID.
    private var current: Bool {
        guard model.worldID == world, model.worldEpoch == epoch,
              let state = model.state, let id = trip.id, !id.isEmpty,
              let live = state.passages?.first(where: { $0.id == id && $0.armyId == trip.armyId }),
              live.fleetId == trip.fleetId, scope.includes(live) else { return false }
        if case .port(let port) = scope {
            return state.ports?.first(where: { $0.id == port })?.traffic?.day == state.day
        }
        return true
    }

    @ViewBuilder private func link(_ kind: String, name: String, action: @escaping () -> Void) -> some View {
        Divider2()
        Button(action: action) {
            HStack(spacing: 10) {
                Text(kind).font(Theme.body).foregroundStyle(Theme.ink2)
                Text(name).font(Theme.section).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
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

    @ViewBuilder private var timeline: some View {
        // The live reason is already above. Exclude it only if the recorded
        // event is the same; repeated waits with a different cause are useful.
        let last = trip.history.last
        let skip = last?.stage == trip.stage && last?.reason == trip.reason ? 1 : 0
        let earlier = trip.history.dropLast(skip)
        if !earlier.isEmpty {
            Divider2()
            Text("此前经过").font(Theme.section).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
            ForEach(earlier.indices, id: \.self) { index in
                let item = earlier[index]
                note(phase(item.stage) + (item.reason.map { " · " + $0 } ?? ""))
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
