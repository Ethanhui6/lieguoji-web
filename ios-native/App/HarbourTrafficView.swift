import SwiftUI
import LieguojiCore

/// One port ledger and the fleet list from the same world frame. A delta frame may omit ports.
struct HarbourTrafficView: View {
    let port: GameState.Port
    let traffic: GameState.PortTraffic
    let state: GameState
    let map: WorldMap
    let openFleet: (String) -> Void

    private func nation(_ index: Int) -> String {
        map.meta.nations.indices.contains(index) ? map.meta.nations[index].name : "未明"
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
                line("陆属 \(nation(port.owner)) · 港控 \(nation(port.occupier))")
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

    @ViewBuilder private var roster: some View {
        let incoming = Self.inbound(state, port: port)
        if !traffic.berthed.isEmpty || !traffic.queue.isEmpty || !incoming.isEmpty {
            let ids = Set(traffic.berthed + traffic.queue + incoming)
            let fleets = (state.fleets ?? []).reduce(into: [String: GameState.Fleet]()) { known, fleet in
                if ids.contains(fleet.id), !fleet.id.isEmpty, fleet.status != "lost" { known[fleet.id] = fleet }
            }
            ForEach(traffic.berthed.indices, id: \.self) { index in
                entry("占泊", fleet: fleets[traffic.berthed[index]])
            }
            ForEach(incoming, id: \.self) { id in
                entry("在途", fleet: fleets[id])
            }
            ForEach(traffic.queue.indices, id: \.self) { index in
                entry("候泊 \(index + 1)", fleet: fleets[traffic.queue[index]])
            }
        }
    }

    @ViewBuilder private func entry(_ label: String, fleet: GameState.Fleet?) -> some View {
        Divider2()
        if let fleet {
            Button { openFleet(fleet.id) } label: {
                HStack(spacing: 10) {
                    Text(label).font(Theme.body).foregroundStyle(Theme.ink2).monospacedDigit()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(fleet.name).font(Theme.section).foregroundStyle(Theme.ink)
                        Text("\(nation(fleet.nation)) · \(FleetText.status(fleet.status)) · \(FleetText.decision(fleet.decision))")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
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
