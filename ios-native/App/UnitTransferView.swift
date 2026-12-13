import SwiftUI
import LieguojiCore

/// Follow historical links without ever addressing a live unit by its old index or name.
/// A broken, conflicting, foreign or cyclic link remains readable but cannot navigate.
struct UnitTransferPath {
    typealias Entry = GameState.ArmyRemoval

    struct Destination: Equatable {
        let id: String
        let nation: Int
        let name: String
    }

    let steps: [Entry]
    let destination: Destination?
    let archiveDay: Int?
    let unavailable: String?

    static func trace(_ state: GameState, source: String, fleet: Bool) -> Self {
        var latest = [String: Entry]()
        var ambiguous = Set<String>()
        for entry in (state.removedArmies ?? []) + (state.mergeHistory ?? [])
            where (entry.unit == "Fleet") == fleet && !entry.id.isEmpty && entry.day <= state.day {
            if let other = latest[entry.id] {
                if other.day != entry.day || other.nation != entry.nation ||
                    other.reason != entry.reason || other.targetId != entry.targetId {
                    ambiguous.insert(entry.id)
                }
            }
            latest[entry.id] = entry
        }
        var steps = [Entry]()
        var visited = Set<String>()
        var id = source
        func stopped(_ text: String) -> Self {
            Self(steps: steps, destination: nil, archiveDay: state.mergeArchiveThroughDay, unavailable: text)
        }
        while let entry = latest[id] {
            guard visited.insert(id).inserted, !ambiguous.contains(id),
                  entry.nation >= 0, state.nations.indices.contains(entry.nation),
                  steps.last.map({ $0.nation == entry.nation && $0.day <= entry.day }) ?? true else {
                return stopped("去向记录无法相互核对，已保留原记录。")
            }
            steps.append(entry)
            guard entry.reason == "merged" else {
                return stopped(explanation(entry.reason))
            }
            guard let target = entry.targetId, !target.isEmpty else {
                return stopped("这次整编没有留下接收部队的编号。")
            }
            id = target
        }
        guard let last = steps.last else { return stopped("未找到这支部队的离场记录。") }
        let matches: [Destination]
        if fleet {
            matches = (state.fleets ?? []).compactMap {
                guard $0.id == id, $0.ships > 0, $0.status != "lost" else { return nil }
                return Destination(id: $0.id, nation: $0.nation, name: $0.name)
            }
        } else {
            matches = state.armies.compactMap {
                guard $0.id == id, $0.troops > 0, $0.status != "destroyed" else { return nil }
                return Destination(id: $0.id, nation: $0.nation, name: $0.name)
            }
        }
        guard matches.count == 1, let target = matches.first, target.nation == last.nation else {
            return stopped("接收部队已不在原属国名册，暂无可核实的位置。")
        }
        return Self(steps: steps, destination: target, archiveDay: state.mergeArchiveThroughDay, unavailable: nil)
    }


    /// A past roster is immutable. Only the link below it may consult today's roster.
    static func campaign(_ state: GameState, id: String, nationID: String?, firstDay: Int) -> Self {
        let invalid = Self(steps: [], destination: nil, archiveDay: state.mergeArchiveThroughDay,
                           unavailable: "原属国或参战日期无法核对，未关联现役军团。")
        guard !id.isEmpty, firstDay >= 0, firstDay <= state.day else { return invalid }
        let nation: Int?
        if let nationID, !nationID.isEmpty {
            let matches = state.nations.indices.filter { state.nations[$0].id == nationID }
            guard matches.count == 1 else { return invalid }
            nation = matches.first
        } else {
            nation = nil
        }
        let live = state.armies.filter { $0.id == id && $0.troops > 0 && $0.status != "destroyed" }
        let departure: (Entry) -> Bool = { $0.id == id && $0.unit != "Fleet" && $0.day <= state.day }
        if state.mergeHistory?.contains(where: departure) == true || state.removedArmies?.contains(where: departure) == true {
            let trip = trace(state, source: id, fleet: false)
            guard live.isEmpty, let first = trip.steps.first, first.day >= firstDay,
                  nation == nil || first.nation == nation else { return invalid }
            return trip
        }
        guard live.count == 1, let active = live.first else {
            return Self(steps: [], destination: nil, archiveDay: state.mergeArchiveThroughDay,
                        unavailable: "现役名册和保留的整编记录中都未查到去向。")
        }
        guard let nation, active.nation == nation else { return invalid }
        return Self(steps: [], destination: Destination(id: id, nation: nation, name: active.name),
                    archiveDay: nil, unavailable: nil)
    }

    static func explanation(_ reason: String) -> String {
        switch reason {
        case "combat": return "已在交战中覆灭"
        case "encircled": return "已在合围中覆灭"
        case "disbanded": return "已遣散"
        case "sunk": return "已在海上覆灭"
        case "starved": return "已因断粮离场"
        case "annexed": return "已因所属国家被兼并而离场"
        default: return "已离开现役名册"
        }
    }

    static func caption(_ row: Entry) -> String {
        let count = row.strength.map { " · \($0) " + (row.unit == "Fleet" ? "艘" : "人") } ?? ""
        return "第 \(row.day) 日" + count
    }
}

/// The same read-only receipt is used in the map dock and in an open detail sheet.
@MainActor struct UnitTransferNotice: View {
    @ObservedObject var model: GameModel
    let source: String
    let fleet: Bool
    let compact: Bool
    let close: () -> Void
    @State private var changed = false

    private func focus(_ target: UnitTransferPath.Destination, world: UUID, epoch: Int) {
        guard world == model.worldID, epoch == model.worldEpoch, !model.replayActive,
              let state = model.state,
              UnitTransferPath.trace(state, source: source, fleet: fleet).destination == target else {
            changed = true
            return
        }
        let controller = model.controller
        if fleet {
            guard controller.selectedFleetId == source,
                  let resolved = model.resolveFleet(id: target.id, fallback: nil),
                  resolved.fleet.x.isFinite, resolved.fleet.y.isFinite else { changed = true; return }
            controller.marchingFleet = nil
            controller.selectedFleetId = target.id
            controller.selectedFleet = resolved.index
            controller.fly(x: Double(resolved.fleet.x), y: Double(resolved.fleet.y))
        } else {
            guard controller.selectedArmyId == source,
                  let resolved = model.resolveArmy(id: target.id, fallback: nil),
                  resolved.army.x.isFinite, resolved.army.y.isFinite else { changed = true; return }
            controller.marchingArmy = nil
            controller.selectedArmyId = target.id
            controller.selectedArmy = resolved.index
            controller.fly(x: Double(resolved.army.x), y: Double(resolved.army.y))
        }
        model.refreshArmies()
    }

    private func label(_ trip: UnitTransferPath) -> String {
        let subject = trip.steps.first?.name ?? ""
        let name = subject.isEmpty ? (fleet ? "原舰队" : "原军团") : subject
        return name + (trip.steps.first?.reason == "merged" ? "已整编" : "已离场")
    }

    @ViewBuilder private func location(_ trip: UnitTransferPath) -> some View {
        if let target = trip.destination, !model.replayActive {
            Button { [world = model.worldID, epoch = model.worldEpoch] in
                focus(target, world: world, epoch: epoch)
            } label: {
                HStack(spacing: 8) {
                    InkIcon(glyph: .locate, size: 17, weight: 1.75, accent: Theme.teal.opacity(0.22))
                    Text("定位" + (target.name.isEmpty ? "接收部队" : target.name))
                }
                    .font(Theme.body).foregroundStyle(Theme.tealInk)
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: GiltTokens.Space.minTouch)
            }
            .buttonStyle(.giltRow)
            .accessibilityIdentifier("transfer.locate")
        }
        if changed {
            Text("部队位置或所属已变更，请核对最新记录。").font(Theme.caption).foregroundStyle(Theme.ink2)
        }
    }

    var body: some View {
        if let state = model.state {
            let trip = UnitTransferPath.trace(state, source: source, fleet: fleet)
            if compact {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(label(trip)).font(Theme.section).foregroundStyle(Theme.ink)
                        if let info = trip.unavailable { Text(info).font(Theme.caption).foregroundStyle(Theme.ink2) }
                        location(trip)
                    }
                    Spacer(minLength: 0)
                    Button(action: close) {
                        InkIcon(glyph: .close, size: 16, weight: 1.9)
                            .foregroundStyle(Theme.ink2)
                            .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                    }
                    .buttonStyle(.giltSubtle).accessibilityLabel("关闭部队记录")
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        SheetHeader(title: label(trip), subtitle: fleet ? "舰队去向" : "军团去向", seal: fleet ? "舟" : "军")
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(trip.steps, id: \.id) { item in
                                Text(UnitTransferPath.caption(item)).font(Theme.caption).foregroundStyle(Theme.ink2)
                                Text(item.name.isEmpty ? "原部队" : item.name).font(Theme.section).foregroundStyle(Theme.ink)
                                if item.reason == "merged" {
                                    Text("并入 " + (item.targetName?.isEmpty == false ? (item.targetName ?? "") : "未记录名称的部队"))
                                        .font(Theme.body).foregroundStyle(Theme.ink)
                                }
                                Divider2()
                            }
                            if let info = trip.unavailable { Text(info).font(Theme.body).foregroundStyle(Theme.ink2) }
                            if let day = trip.archiveDay {
                                Text("较早记录已归档，最晚至第 \(day) 日。").font(Theme.caption).foregroundStyle(Theme.ink2)
                            }
                            location(trip)
                            Button(action: close) { PrimaryLabel(title: "返回舆图", symbol: "map") }
                                .buttonStyle(.giltStandard)
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }
                    .padding(.bottom, 24)
                }
            }
        }
    }
}


/// Only direct receipts are counted. An intermediate recipient already includes
/// its own earlier transfers, so adding its predecessors again would inflate the total.
struct UnitTransferReceipts: View {
    let state: GameState
    let id: String
    let nation: Int
    let fleet: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    var body: some View {
        let records = (state.mergeHistory ?? []).reversed().filter {
            $0.reason == "merged" && $0.targetId == id && $0.nation == nation &&
            ($0.unit == "Fleet") == fleet && $0.day <= state.day
        }
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? nil : Motion.fade) { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        PhosphorIcon(glyph: .chronicle, size: 17, weight: .light).foregroundStyle(Theme.tealInk)
                        Text("并入记录 · \(records.count) 支").font(Theme.body).foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                        PhosphorIcon(glyph: .chevronDown, size: 15, weight: .light)
                            .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(Theme.ink2)
                    }
                    .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
                .accessibilityValue(Text(expanded ? "已展开" : "已收起"))
                .accessibilityIdentifier(fleet ? "fleet.receipts" : "army.receipts")
                if expanded {
                    ForEach(records.indices, id: \.self) { index in
                        let record = records[index]
                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.name.isEmpty ? "原部队" : record.name).font(Theme.body).foregroundStyle(Theme.ink)
                            Text(UnitTransferPath.caption(record)).font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if let day = state.mergeArchiveThroughDay {
                        Text("较早记录已归档，最晚至第 \(day) 日。").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }
}

/// Resolve only the one expanded combatant, even in a report with many participants.
struct CampaignTransferRoster: View {
    typealias Participant = ProvinceInfo.CampaignRecord.Participant
    @ObservedObject var model: GameModel
    let world: UUID
    let epoch: Int
    let record: ProvinceInfo.CampaignRecord
    let openArmy: (Int) -> Void
    @State private var expanded = false
    @State private var shown = 6
    @State private var selected: Int?
    @State private var changed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func resolve(_ item: Participant) -> UnitTransferPath? {
        guard world == model.worldID, epoch == model.worldEpoch, let state = model.state,
              record.start <= record.end, record.end <= state.day else { return nil }
        let day = item.day ?? record.start
        guard (record.start...record.end).contains(day) else { return nil }
        return UnitTransferPath.campaign(state, id: item.id, nationID: item.nationId, firstDay: day)
    }

    private func locate(_ target: UnitTransferPath.Destination, from item: Participant) {
        guard !model.replayActive, resolve(item)?.destination == target,
              let live = model.resolveArmy(id: target.id, fallback: nil),
              live.army.nation == target.nation, live.army.x.isFinite, live.army.y.isFinite else {
            changed = true
            return
        }
        openArmy(live.index)
    }

    @ViewBuilder private func path(_ item: Participant) -> some View {
        if let trip = resolve(item) {
            ForEach(trip.steps, id: \.id) { step in
                Text(UnitTransferPath.caption(step)).font(Theme.caption).foregroundStyle(Theme.ink2)
                if step.reason == "merged" {
                    let target = step.targetName.flatMap { $0.isEmpty ? nil : $0 } ?? "未记名部队"
                    Text(step.name + " 并入 " + target).font(Theme.body).foregroundStyle(Theme.ink)
                } else {
                    Text(step.name + UnitTransferPath.explanation(step.reason))
                        .font(Theme.body).foregroundStyle(Theme.ink)
                }
            }
            if let note = trip.unavailable {
                Text(note).font(Theme.label).foregroundStyle(Theme.ink2)
            }
            if let day = trip.archiveDay {
                Text("较早记录已归档，最晚至第 \(day) 日。").font(Theme.caption).foregroundStyle(Theme.ink2)
            }
            if let target = trip.destination, !model.replayActive {
                Button { locate(target, from: item) } label: {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .locate, size: 16)
                        Text("定位现役军团 · " + (target.name.isEmpty ? "未记名" : target.name))
                            .font(Theme.body).multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(Theme.tealInk)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .accessibilityIdentifier("campaign.locate")
            }
        } else {
            Text("战报与当前世界不符，请重新打开战报。").font(Theme.label).foregroundStyle(Theme.ink2)
        }
        if changed {
            Text("军团去向已变化，请核对最新记录。").font(Theme.label).foregroundStyle(Theme.ink2)
        }
    }

    private func row(_ item: Participant, index: Int) -> some View {
        let name = item.name.flatMap { $0.isEmpty ? nil : $0 } ?? "原名未记载"
        let date = item.day.map { "第 \($0) 日" } ?? "日期未记载"
        let count = item.strength.map { "\($0.formatted()) 人" } ?? "人数未记载"
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                changed = false
                withAnimation(reduceMotion ? nil : Motion.fade) { selected = selected == index ? nil : index }
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(index + 1) · " + name).font(Theme.body).foregroundStyle(Theme.ink)
                        Text(date + " · " + count).font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(selected == index ? "收起" : "去向").font(Theme.label).foregroundStyle(Theme.tealInk)
                }
                .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            if selected == index { path(item) }
        }
    }

    var body: some View {
        if let rows = record.participants, !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? nil : Motion.fade) { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text("参战名册与去向").font(Theme.body).foregroundStyle(Theme.tealInk)
                        Spacer(minLength: 0)
                        PhosphorIcon(glyph: .chevronDown, size: 15, weight: .light)
                            .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(Theme.ink2)
                    }
                    .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .accessibilityValue(Text(expanded ? "已展开" : "已收起"))
                .accessibilityIdentifier("campaign.roster")
                if expanded {
                    Text("按首次参战时记录 · 显示 \(min(shown, rows.count)) / \(record.armies) 支")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                    ForEach(0..<min(shown, rows.count), id: \.self) { index in
                        row(rows[index], index: index)
                    }
                    if shown < rows.count {
                        Button { shown += 6 } label: {
                            Text("查看更多").font(Theme.body).foregroundStyle(Theme.tealInk)
                                .frame(minHeight: GiltTokens.Space.minTouch)
                        }
                        .buttonStyle(.giltRow)
                    } else if rows.count < record.armies {
                        Text("其余参战军团未收录在本次节录中。").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
            }
        } else if record.armies > 0 {
            Text("这份战报未附参战名单。").font(Theme.caption).foregroundStyle(Theme.ink2)
        }
    }
}
