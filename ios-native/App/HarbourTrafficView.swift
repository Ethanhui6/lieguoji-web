import SwiftUI
import LieguojiCore

/// Key the rows by port rather than a position in a changing province list.
/// Older snapshots lack a port ID. Their geographic anchor is stable.
struct ProvinceHarbours: View {
    let province: Int
    let state: GameState
    let map: WorldMap
    let openFleet: (String, GameState.Port) -> Void

    static func key(_ p: GameState.Port) -> String {
        if let id = p.id, !id.isEmpty { return "\(p.province)/port/\(id)" }
        return "\(p.province)/anchor/\(p.x.bitPattern)/\(p.y.bitPattern)"
    }

    private struct Ledger: Identifiable {
        let id: String
        let port: GameState.Port
        let traffic: GameState.PortTraffic
        let number: Int
    }

    private var ledgers: [Ledger] {
        var result = [Ledger](), seen = Set<String>()
        var ordinal = 0
        for port in state.ports ?? [] where port.province == province {
            ordinal += 1
            guard let traffic = port.traffic else { continue }
            let key = Self.key(port)
            if seen.insert(key).inserted {
                result.append(Ledger(id: key, port: port, traffic: traffic, number: ordinal))
            }
        }
        return result
    }

    var body: some View {
        ForEach(ledgers) { ledger in
            HarbourTrafficView(port: ledger.port, traffic: ledger.traffic, state: state, map: map,
                               portNumber: ledger.number) { id in
                openFleet(id, ledger.port)
            }
        }
    }
}

/// One port ledger and the fleet list from the same world frame. A delta frame may omit ports.
struct HarbourTrafficView: View {
    static let initialRosterLimit = 5

    let port: GameState.Port
    let traffic: GameState.PortTraffic
    let state: GameState
    let map: WorldMap
    let portNumber: Int
    let openFleet: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var visibleCount = HarbourTrafficView.initialRosterLimit

    private var sharedProvincePorts: Bool {
        (state.ports?.filter { $0.province == port.province }.count ?? 0) > 1
    }

    private func nation(_ index: Int) -> (name: String, color: Color?) {
        let live = state.nations.indices.contains(index) ? state.nations[index] : nil
        let opening = map.meta.nations.indices.contains(index) ? map.meta.nations[index] : nil
        func clean(_ raw: String?) -> String? {
            guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        let name = clean(live?.name) ?? clean(opening?.name) ?? "未明"
        let color = clean(live?.color) ?? clean(opening?.color)
        return (name, color.map { Names.color($0) })
    }

    @ViewBuilder private func badge(_ color: Color?) -> some View {
        if let color {
            Circle().fill(color).frame(width: 8, height: 8)
                .overlay(Circle().stroke(Theme.ink.opacity(0.2), lineWidth: 0.5))
                .accessibilityHidden(true)
        }
    }

    private func authority(_ label: String, _ index: Int) -> some View {
        let country = nation(index)
        return HStack(spacing: 5) {
            badge(country.color)
            Text("\(label) \(country.name)").font(Theme.body).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var authorities: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                authority("陆属", port.owner)
                authority("港控", port.occupier)
            }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 5) {
                authority("陆属", port.owner)
                authority("港控", port.occupier)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.bottom, 10)
    }

    private var current: Bool { traffic.day == state.day }
    private var status: String {
        if port.owner != port.occupier { return "港陆分治" }
        if port.blockaded == true { return "封锁中" }
        if traffic.capacity == 0 { return "无可用泊位" }
        if traffic.used >= traffic.capacity { return "满泊" }
        return "泊位有余"
    }

    private var headerSummary: some View {
        let heading = Text(current ? "占用泊位" : "上次占泊").font(Theme.body).foregroundStyle(Theme.ink2)
        let count = Text("\(traffic.used) / \(traffic.capacity)")
            .font(Theme.serif(21)).monospacedDigit().foregroundStyle(Theme.ink)
        let stateLabel = Text(current ? status : "待同步")
            .font(Theme.body).foregroundStyle(port.blockaded == true ? Theme.seal : Theme.ink)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                heading.fixedSize()
                count.fixedSize()
                Spacer(minLength: 0)
                stateLabel.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    heading
                    count
                }
                stateLabel
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(sharedProvincePorts ? "港务簿 · 本州第 \(portNumber) 港" : "港务簿", inset: false)
            Group2 {
                headerSummary
                if traffic.capacity > 0 {
                    GiltRuledProgress(progress: min(1, max(0, Double(traffic.used) / Double(traffic.capacity))), tint: Theme.tealInk)
                        .padding(.horizontal, 14).padding(.bottom, 8)
                }
                line("占用含在途预约与水格内的舰队，同一泊位只计一次。")
                authorities
                if !current {
                    line("港册尚未同步至今日，暂不显示舰队名册。")
                } else {
                    if let reason = traffic.blockedReason, !reason.isEmpty {
                        line(reason, tint: Theme.seal)
                    }
                    if let landing = port.landingStatus, !landing.isEmpty, landing != traffic.blockedReason {
                        line(landing)
                    }
                    line("最近到港 \(event(traffic.lastArrivalDay))　离港 \(event(traffic.lastDepartureDay))")
                    if traffic.queue.isEmpty { line("暂无候泊记录") }
                    if sharedProvincePorts {
                        line("本州有多个港口。在途舰队尚未列明具体港口，只显示本港占泊和候泊的舰队。")
                    }
                    roster
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
        .onChange(of: state.day) { old, now in
            if now < old { visibleCount = Self.initialRosterLimit }
        }
    }

    private func event(_ day: Int?) -> String {
        guard let day, day >= 0, day <= traffic.day else { return "暂无记录" }
        return day == traffic.day ? "今日" : "\(traffic.day - day) 日前"
    }

    private func line(_ text: String, tint: Color = Theme.ink2) -> some View {
        Text(text).font(Theme.body).foregroundStyle(tint).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.bottom, 10)
    }

    /// The fleet frame names the assigned province. Do not infer the exact
    /// destination when more than one port shares the same province.
    static func inbound(_ state: GameState, port: GameState.Port) -> [String] {
        guard let t = port.traffic, t.day == state.day,
              state.ports?.filter({ $0.province == port.province }).count == 1 else { return [] }
        let excluded = Set(t.berthed + t.queue)
        return (state.fleets ?? []).compactMap { fleet -> String? in
            guard fleet.port == port.province, fleet.travel == "moving", fleet.ships > 0, fleet.status != "lost",
                  !fleet.id.isEmpty, !excluded.contains(fleet.id) else { return nil }
            return fleet.id
        }.sorted()
    }

    private struct BerthRow: Identifiable {
        let id: String
        let label: String
    }

    // A fleet can go from waiting to berthed while this sheet is visible.
    // Keep the same identity and match the latest fleet by ID, never by row number.
    private static func rosterRows(berthed: [String], incoming: [String], queue: [String]) -> [BerthRow] {
        var seen = Set<String>()
        var rows = [BerthRow]()
        for id in berthed where !id.isEmpty && seen.insert(id).inserted {
            rows.append(BerthRow(id: id, label: "占泊"))
        }
        for id in incoming where !id.isEmpty && seen.insert(id).inserted {
            rows.append(BerthRow(id: id, label: "在途"))
        }
        var rank = 0
        for id in queue where !id.isEmpty && seen.insert(id).inserted {
            rank += 1
            rows.append(BerthRow(id: id, label: "候泊 \(rank)"))
        }
        return rows
    }

    @ViewBuilder private var roster: some View {
        let rows = Self.rosterRows(berthed: traffic.berthed, incoming: Self.inbound(state, port: port), queue: traffic.queue)
        if !rows.isEmpty {
            let shownCount = min(visibleCount, rows.count)
            let shown = Array(rows.prefix(shownCount))
            let ids = Set(shown.map(\.id))
            let fleets = (state.fleets ?? []).reduce(into: [String: GameState.Fleet]()) { known, fleet in
                if ids.contains(fleet.id), fleet.ships > 0, fleet.status != "lost" { known[fleet.id] = fleet }
            }
            ForEach(shown) { row in
                entry(row.label, fleet: fleets[row.id])
            }
            if rows.count > Self.initialRosterLimit {
                let more = shownCount < rows.count
                Divider2()
                Button {
                    GameFeel.shared.tap()
                    withAnimation(reduceMotion ? nil : GiltMotion.rowSpring) {
                        visibleCount = more ? shownCount + Self.initialRosterLimit : Self.initialRosterLimit
                    }
                } label: {
                    Text(more ? "再看舰队 · 已列 \(shownCount) / \(rows.count) 支" : "收起舰队名册")
                        .font(Theme.body).foregroundStyle(Theme.tealInk).monospacedDigit()
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .frame(minWidth: GiltTokens.Space.minTouch, maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .accessibilityIdentifier("harbour.roster.toggle")
            }
        }
    }

    @ViewBuilder private func entry(_ label: String, fleet: GameState.Fleet?) -> some View {
        Divider2()
        if let fleet {
            let country = nation(fleet.nation)
            let detail = VStack(alignment: .leading, spacing: 3) {
                Text(fleet.name).font(Theme.section).foregroundStyle(Theme.ink)
                HStack(spacing: 5) {
                    badge(country.color)
                    Text("\(country.name) · \(FleetText.status(fleet.status)) · \(FleetText.decision(fleet.decision))")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Button { openFleet(fleet.id) } label: {
                HStack(spacing: 10) {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label).font(Theme.body).foregroundStyle(Theme.ink2).monospacedDigit()
                            detail
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(label).font(Theme.body).foregroundStyle(Theme.ink2).monospacedDigit()
                        detail
                        Spacer(minLength: 0)
                    }
                    InkIcon(glyph: .locate, size: 17, weight: 1.7).foregroundStyle(Theme.tealInk)
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 8).padding(.horizontal, 14)
                .frame(minWidth: GiltTokens.Space.minTouch, maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityHint("查看舰队并定位到地图")
        } else {
            line("\(label) · 暂无该舰队的现役记录").padding(.top, 10)
        }
    }
}
