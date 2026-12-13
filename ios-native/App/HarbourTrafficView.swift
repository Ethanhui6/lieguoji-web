import SwiftUI
import LieguojiCore

/// One port ledger and the fleet list from the same world frame. A delta frame may omit ports.
struct HarbourTrafficView: View {
    let port: GameState.Port
    let traffic: GameState.PortTraffic
    let state: GameState
    let map: WorldMap
    let openFleet: (String) -> Void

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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("港务簿", inset: false)
            Group2 {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(current ? "占用泊位" : "上次占泊").font(Theme.body).foregroundStyle(Theme.ink2)
                    Text("\(traffic.used) / \(traffic.capacity)")
                        .font(Theme.serif(21)).monospacedDigit().foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    Text(current ? status : "待同步").font(Theme.body).foregroundStyle(port.blockaded == true ? Theme.seal : Theme.ink)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .accessibilityElement(children: .combine)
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
                    roster
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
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
            guard fleet.port == port.province, fleet.travel == "moving", fleet.status != "lost",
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
            let ids = Set(rows.map(\.id))
            let fleets = (state.fleets ?? []).reduce(into: [String: GameState.Fleet]()) { known, fleet in
                if ids.contains(fleet.id), fleet.status != "lost" { known[fleet.id] = fleet }
            }
            ForEach(rows) { row in
                entry(row.label, fleet: fleets[row.id])
            }
        }
    }

    @ViewBuilder private func entry(_ label: String, fleet: GameState.Fleet?) -> some View {
        Divider2()
        if let fleet {
            let country = nation(fleet.nation)
            Button { openFleet(fleet.id) } label: {
                HStack(spacing: 10) {
                    Text(label).font(Theme.body).foregroundStyle(Theme.ink2).monospacedDigit()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(fleet.name).font(Theme.section).foregroundStyle(Theme.ink)
                        HStack(spacing: 5) {
                            badge(country.color)
                            Text("\(country.name) · \(FleetText.status(fleet.status)) · \(FleetText.decision(fleet.decision))")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    InkIcon(glyph: .locate, size: 17, weight: 1.7).foregroundStyle(Theme.tealInk)
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 8).padding(.horizontal, 14)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityHint("查看舰队并定位到地图")
        } else {
            line("\(label) · 暂无该舰队的现役记录").padding(.top, 10)
        }
    }
}
