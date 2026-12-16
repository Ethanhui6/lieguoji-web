import SwiftUI
import LieguojiCore

/// 只保留点击当帧看到的身份与顺序。不要把整条路线或可变化的数组下标带进抽屉。
struct NearbyUnits: Identifiable {
    struct Member: Identifiable, NearbyUnitIdentity {
        let key: String
        let fleet: Bool
        var id: String { (fleet ? "sea/" : "land/") + key }
    }
    let id = UUID()
    let world: UUID
    let members: [Member]

    let harbour: HarbourAnchor?

    init(world: UUID, sprites: [MapRenderer.ArmySprite], harbour: HarbourAnchor? = nil) {
        self.harbour = harbour
        self.world = world
        var seen = Set<Member>()
        members = sprites.compactMap {
            let member = Member(key: $0.key, fleet: $0.army < 0)
            return seen.insert(member).inserted ? member : nil
        }
    }
}

struct MapUnitPicker: View {
    @ObservedObject var model: GameModel
    let controller: MapController
    let group: NearbyUnits
    let chooseHarbour: (HarbourAnchor) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var unavailable = false
    private struct ReadingKey: Equatable {
        let group: UUID
        let world: UUID
        let epoch: Int
        let mapRevision: Int
        let stateRevision: UInt64
    }
    private struct Country {
        let name: String
        let color: Color
    }
    private struct Reading {
        let key: ReadingKey
        let summary: NearbyUnitSummary<NearbyUnits.Member>
        let countries: [Int: Country]
    }
    @State private var cache = PanelReading<ReadingKey, Reading?>()

    private var readingKey: ReadingKey {
        ReadingKey(group: group.id, world: model.worldID, epoch: model.worldEpoch,
                   mapRevision: controller.worldRevision, stateRevision: model.stateRevision)
    }

    private var currentReading: Reading? {
        guard group.world == model.worldID else { return nil }
        let key = readingKey
        return cache.read(key) {
            guard let state = model.state, let map = model.map else { return nil }
            let summary = NearbyUnitSummary(
                members: group.members, armies: state.armies, fleets: state.fleets ?? [],
                army: { ($0.nation, $0.troops, $0.status) },
                fleet: { ($0.nation, $0.ships, $0.status) }
            )
            var countries = [Int: Country]()
            for total in summary.nations {
                countries[total.id] = Country(
                    name: MilitaryOverview.resolvedNationName(total.id, state: state, map: map) ?? "归属未明",
                    color: MilitaryOverview.resolvedNationColor(total.id, state: state, map: map)
                )
            }
            return Reading(key: key, summary: summary, countries: countries)
        }
    }

    var body: some View {
        let reading = currentReading
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(group.harbour == nil ? "此处军旅" : "港口与军旅").font(Theme.serif(22)).foregroundStyle(Theme.ink)
                Text("\(reading?.summary.indices.count ?? 0) 支").font(Theme.body).foregroundStyle(Theme.ink2)
                Spacer()
                Button("收起") { dismiss() }.font(Theme.body).foregroundStyle(Theme.tealInk)
                    .frame(minWidth: 44, minHeight: 44).buttonStyle(.giltSubtle)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            Text(unavailable ? "该部队已离开，请另选一支。" : "按与落指处的距离排列，点选仅查看，不发军令。")
                .font(Theme.caption).foregroundStyle(Theme.ink2)
                .padding(.horizontal, 18).padding(.bottom, 12)
            Divider2()
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let harbour = group.harbour, group.world == model.worldID, let map = model.map,
                       map.meta.provinces.indices.contains(harbour.province) {
                        Button {
                            chooseHarbour(harbour)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                InkIcon(glyph: .anchor, size: 20, weight: 1.8)
                                    .foregroundStyle(Theme.tealInk).frame(width: 38)
                                Text(map.meta.provinces[harbour.province].name + "港")
                                    .font(Theme.section).foregroundStyle(Theme.ink)
                                Spacer(minLength: 0)
                                Text("查看港务").font(Theme.body).foregroundStyle(Theme.tealInk)
                            }
                            .frame(minHeight: 52).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        Divider2()
                    }
                    if let reading, reading.summary.showsTotals {
                        totals(reading)
                        Divider2()
                    }
                    ForEach(group.members) { member in
                        row(member, reading: reading)
                        Divider2()
                    }
                }
                .padding(.horizontal, 18)
            }
        }
        .background(Theme.paper)
    }

    /// 国别摘要和原列表一起纵向滚动，国家多时横向查看，港口入口始终排在最前。
    private func totals(_ reading: Reading) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 20) {
                ForEach(reading.summary.nations) { nation in
                    if let country = reading.countries[nation.id] {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Circle().fill(country.color).frame(width: 8, height: 8).accessibilityHidden(true)
                                Text(country.name).font(Theme.section).foregroundStyle(Theme.ink)
                            }
                            Text(nation.detail).font(Theme.caption).monospacedDigit().foregroundStyle(Theme.ink2)
                        }
                        .fixedSize()
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.vertical, 10)
        }
    }

    /// 懒加载行可能晚于父页面求值。只接受当前快照中的索引，点按时仍按身份重查。
    @ViewBuilder private func row(_ member: NearbyUnits.Member, reading: Reading?) -> some View {
        if model.worldID == group.world, let map = model.map {
            let live = reading?.key == readingKey ? reading : currentReading
            let index = live?.summary.indices[member]
            if member.fleet, let f = model.fleet(index), f.id == member.key, f.ships > 0, f.status != "lost" {
                let location = f.status == "docked" && map.meta.provinces.indices.contains(f.port)
                    ? map.meta.provinces[f.port].name + "港" : FleetText.status(f.status)
                choice(member, country: live?.countries[f.nation], unit: "Fleet", name: f.name,
                       info: "\(f.ships) 艘 · \(location) · \(FleetText.decision(f.decision))")
            } else if !member.fleet, let a = model.army(index), a.id == member.key,
                      a.troops > 0, a.status != "destroyed" {
                let location = a.embarked == true ? "随船" :
                    (map.meta.provinces.indices.contains(a.province) ? map.meta.provinces[a.province].name : "途中")
                choice(member, country: live?.countries[a.nation], unit: a.embarked == true ? "Transport" : a.unit,
                       name: a.name, info: "\(a.troops) 人 · \(location) · \(Names.status(a.status))\(ArmyRow.dest(map, a)) · \(ArmyRow.command(a))")
            } else {
                Text("已离开编制").font(Theme.body).foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
        }
    }

    private func choice(_ member: NearbyUnits.Member, country: Country?, unit: String,
                        name: String, info: String) -> some View {
        let label = country?.name ?? "归属未明"
        let tint = country?.color ?? Theme.ink2
        return Button {
            select(member)
        } label: {
            HStack(spacing: 12) {
                UnitMark(unit: unit, color: tint).frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(label) · \(name)").font(Theme.serif(17)).foregroundStyle(Theme.ink)
                    Text(info).font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }

    private func select(_ member: NearbyUnits.Member) {
        guard group.world == model.worldID, !model.replayActive else { dismiss(); return }
        if member.fleet {
            guard let live = model.resolveFleet(id: member.key, fallback: nil),
                  live.fleet.status != "lost" else { unavailable = true; return }
            controller.selectedFleetId = member.key
            controller.selectedFleet = live.index
        } else {
            guard let live = model.resolveArmy(id: member.key, fallback: nil),
                  live.army.troops > 0, live.army.status != "destroyed" else { unavailable = true; return }
            controller.selectedArmyId = member.key
            controller.selectedArmy = live.index
        }
        model.refreshArmies()
        dismiss()
    }
}
