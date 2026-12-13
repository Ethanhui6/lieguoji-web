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

/// A province book records the first fighting day for each army. It does not
/// record daily strengths, side changes or a date for the simultaneous peak.
struct CampaignTimeline {
    typealias Participant = ProvinceInfo.CampaignRecord.Participant
    struct Point {
        let day: Int
        let rows: [Participant]
        let joined: Int
        let counted: Int
        let strength: Int?
    }
    let days: [Int]
    let entries: [Participant]
    let undated: [Participant]

    init(_ record: ProvinceInfo.CampaignRecord) {
        var seen = Set<String>(), days: Set<Int> = [record.start, record.end]
        var dated = [Participant](), unknown = [Participant]()
        for item in record.participants ?? [] where !item.id.isEmpty && seen.insert(item.id).inserted {
            if let d = item.day, d >= record.start, d <= record.end {
                days.insert(d)
                dated.append(item)
            } else {
                unknown.append(item)
            }
        }
        self.days = days.sorted()
        entries = dated.sorted { ($0.day ?? 0) > ($1.day ?? 0) }
        undated = unknown
    }

    func point(on day: Int) -> Point {
        let rows = entries.filter { ($0.day ?? Int.max) <= day }
        let joined = rows.prefix { $0.day == day }
        var sum = 0, counted = 0, overflow = false
        for item in joined {
            guard let n = item.strength, n >= 0 else { continue }
            let add = sum.addingReportingOverflow(n)
            overflow = overflow || add.overflow
            sum = add.partialValue
            counted += 1
        }
        return Point(day: day, rows: rows, joined: joined.count, counted: counted,
                     strength: counted > 0 && !overflow ? sum : nil)
    }
}

/// A local cursor over stored observations. Scrubbing must never step the engine,
/// reposition a living unit or draw a route between disconnected observations.
private struct CampaignJourneyView: View {
    typealias Observation = ProvinceInfo.CampaignRecord.Observation
    let points: [Observation]
    let trimmed: Bool
    let map: WorldMap?
    @State private var cursor = 0.0

    private func place(_ point: Observation) -> String {
        if point.province < 0 { return "水域" }
        if let map, map.meta.provinces.indices.contains(point.province) {
            return map.meta.provinces[point.province].name
        }
        return "州郡名未记载"
    }

    private func action(_ state: String) -> String {
        switch state {
        case "fighting": return "接战"
        case "retreating": return "撤退"
        case "moving": return "行军"
        case "stopped": return "停留"
        case "blocked": return "受阻"
        case "aboard": return "已登船"
        default: return "状态未记载"
        }
    }

    static func dateLine(day: Int, index: Int, total: Int) -> String {
        if total > 1 {
            return "第 \(day) 日 · 第 \(index + 1) / \(total) 处记录"
        }
        return "第 \(day) 日"
    }

    private func stepButton(to target: Int, enabled: Bool, previous: Bool) -> some View {
        Button {
            if enabled { cursor = Double(target) }
        } label: {
            PhosphorIcon(glyph: previous ? .chevronLeft : .chevronRight, size: 15, weight: .light)
                .foregroundStyle(enabled ? Theme.tealInk : Theme.ink2)
                .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltSubtle)
        .disabled(!enabled)
        .accessibilityLabel(previous ? "上一处行迹" : "下一处行迹")
    }

    var body: some View {
        if !points.isEmpty {
            let i = min(points.count - 1, max(0, Int(cursor.rounded())))
            let point = points[i]
            VStack(alignment: .leading, spacing: 4) {
                if points.count > 1 {
                    PaperSlider(title: "军团行迹", value: $cursor, range: 0...Double(points.count - 1), step: 1) {
                        "\(Int($0.rounded()) + 1) / \(points.count)"
                    }
                    .accessibilityIdentifier("campaign.journey")
                }
                HStack(spacing: 4) {
                    if points.count > 1 {
                        stepButton(to: i - 1, enabled: i > 0, previous: true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place(point) + " · " + action(point.activity))
                            .font(Theme.body).foregroundStyle(Theme.ink)
                        Text(Self.dateLine(day: point.day, index: i, total: points.count))
                            .font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if points.count > 1 {
                        stepButton(to: i + 1, enabled: i + 1 < points.count, previous: false)
                    }
                }
                if points.count == 2 {
                    Text("仅有两次记录，中间行迹缺失。")
                } else if trimmed {
                    Text("行迹已节录，部分时段缺失。")
                } else if points.count == 1 {
                    Text("截至所选日期仅有这一处记录。")
                } else {
                    Text("只列实录地点，沿途未记的路段留空。")
                }
            }
            .font(Theme.label).foregroundStyle(Theme.ink2)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("截至所选日期未留有行迹。").font(Theme.label).foregroundStyle(Theme.ink2)
        }
    }
}

/// Resolve only the one expanded combatant, even in a report with many participants.
struct CampaignTransferRoster: View {
    typealias Participant = ProvinceInfo.CampaignRecord.Participant

    struct DuelEntry: Identifiable, Equatable {
        let id: String
        let nation: String?
        let name: String?
        let title: String
        let losses: Int
        let inflicted: Int
    }

    struct DuelDigest: Equatable {
        let entries: [DuelEntry]
        let totalLosses: Int?
        let totalInflicted: Int?
        let trimmed: Bool

        var opponentCount: Int { entries.count }

        var compactLine: String {
            var parts = [trimmed ? "已录交手 \(opponentCount) 军（节录）" : "交手 \(opponentCount) 军"]
            if let totalLosses {
                parts.append((trimmed ? "已录损 " : "本军损 ") + "\(totalLosses.formatted()) 人")
            }
            if let totalInflicted {
                parts.append((trimmed ? "已录歼 " : "歼敌 ") + "\(totalInflicted.formatted()) 人")
            }
            return parts.joined(separator: " · ")
        }
    }

    static func cleaned(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    static func opponentTitle(nation: String?, name: String?) -> String {
        let parts = [cleaned(nation), cleaned(name)].compactMap { $0 }
        return parts.isEmpty ? "未记名对手" : parts.joined(separator: " · ")
    }

    static func duelLossLine(_ entry: DuelEntry) -> String {
        let lossPart = entry.losses >= 0 ? "本军损 \(entry.losses.formatted()) 人" : "本军损失未核"
        let inflictPart = entry.inflicted >= 0 ? "歼敌 \(entry.inflicted.formatted()) 人" : "歼敌未核"
        return "\(lossPart) · \(inflictPart)"
    }

    static func duelDigest(for item: Participant) -> DuelDigest? {
        guard let raw = item.duels, !raw.isEmpty else { return nil }
        var entries = [DuelEntry]()
        entries.reserveCapacity(raw.count)
        var seen = Set<String>()
        var losses = 0, inflicted = 0
        var lossValid = true, inflictValid = true
        for (offset, duel) in raw.enumerated() {
            let key = cleaned(duel.id)
            if let key, !seen.insert(key).inserted { continue }
            let nation = cleaned(duel.nation)
            let name = cleaned(duel.name)
            let title = opponentTitle(nation: nation, name: name)
            entries.append(DuelEntry(
                id: key ?? "anon-\(offset)",
                nation: nation,
                name: name,
                title: title,
                losses: duel.losses,
                inflicted: duel.inflicted
            ))
            if duel.losses >= 0 {
                let sum = losses.addingReportingOverflow(duel.losses)
                if sum.overflow { lossValid = false } else { losses = sum.partialValue }
            } else {
                lossValid = false
            }
            if duel.inflicted >= 0 {
                let sum = inflicted.addingReportingOverflow(duel.inflicted)
                if sum.overflow { inflictValid = false } else { inflicted = sum.partialValue }
            } else {
                inflictValid = false
            }
        }
        guard !entries.isEmpty else { return nil }
        return DuelDigest(
            entries: entries,
            totalLosses: lossValid ? losses : nil,
            totalInflicted: inflictValid ? inflicted : nil,
            trimmed: item.duelsTrimmed == true
        )
    }

    @ObservedObject var model: GameModel
    let world: UUID
    let epoch: Int
    let record: ProvinceInfo.CampaignRecord
    let openArmy: (Int) -> Void
    @State private var expanded = false
    @State private var shown = 6
    @State private var selected: String?
    @State private var chosenDay: Int?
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

    @ViewBuilder private func duelDetails(_ item: Participant, digest: DuelDigest) -> some View {
        let ownNation = Self.cleaned(item.nationAtEntry)
        let scope = digest.trimmed ? "已录 \(digest.opponentCount) 军，节录" : "共 \(digest.opponentCount) 军"
        let heading = (ownNation.map { "交手损歼 · 本军属\($0)" } ?? "交手损歼") + "（\(scope)）"
        VStack(alignment: .leading, spacing: 6) {
            Text(heading)
                .font(Theme.label)
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
            ForEach(digest.entries) { duel in
                VStack(alignment: .leading, spacing: 2) {
                    Text(duel.title)
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                    Text(Self.duelLossLine(duel))
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            if digest.trimmed {
                Text("本军交手对手超出保存上限，以上仅计已录 \(digest.opponentCount) 军，其余对手损歼未计入合计。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func path(_ item: Participant, digest: DuelDigest?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let digest {
                duelDetails(item, digest: digest)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            if let trip = resolve(item) {
                let cutoff = chosenDay ?? record.end
                let startFloor = item.day.flatMap { (record.start...record.end).contains($0) ? $0 : nil } ?? record.start
                let points = (item.journey ?? []).filter { $0.day >= startFloor && $0.day <= cutoff }
                CampaignJourneyView(points: points, trimmed: item.journeyTrimmed == true, map: model.map)
                    .id("\(item.id)/\(cutoff)")
                Text("军团去向 · 查至当前日期").font(Theme.label).foregroundStyle(Theme.ink2)
                ForEach(trip.steps, id: \.id) { step in
                    Text(UnitTransferPath.caption(step)).font(Theme.caption).foregroundStyle(Theme.ink2)
                    if step.reason == "merged" {
                        let target = Self.cleaned(step.targetName) ?? "未记名部队"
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
        .padding(.leading, 10)
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.hairline).frame(width: 2)
        }
    }

    private func firstContact(_ item: Participant) -> String? {
        var details = [String]()
        if let nation = Self.cleaned(item.nationAtEntry) { details.append("初战所属 " + nation) }
        if let opponents = item.contactsAtEntry {
            let names = opponents.compactMap(Self.cleaned)
            if !names.isEmpty {
                let qualifier = item.contactIncomplete == true ? "（节录）" : ""
                details.append("直接交手" + qualifier + " " + names.joined(separator: "、"))
                if item.initialWarId != nil, let role = item.initialWarRole {
                    if role == "declaring" { details.append("属宣战方") }
                    if role == "responding" { details.append("属应战方") }
                }
            }
        }
        return details.isEmpty ? nil : details.joined(separator: " · ")
    }

    private func row(_ item: Participant, index: Int, dated: Bool, isEnd: Bool) -> some View {
        let name = Self.cleaned(item.name) ?? "原名未记载"
        let date = dated ? item.day.map { "第 \($0) 日初战" } ?? "日期未记载" : "日期未记载"
        let count = item.strength.flatMap { $0 >= 0 ? "\($0.formatted()) 人" : nil } ?? "人数未记载"
        let digest = isEnd ? Self.duelDigest(for: item) : nil
        let isOpen = selected == item.id
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                changed = false
                withAnimation(reduceMotion ? nil : Motion.fade) { selected = isOpen ? nil : item.id }
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(index + 1) · " + name).font(Theme.body).foregroundStyle(Theme.ink)
                        Text(date + " · " + count).font(Theme.caption).foregroundStyle(Theme.ink2)
                        if let contact = firstContact(item) {
                            Text(contact).font(Theme.label).foregroundStyle(Theme.ink2)
                        }
                        if let digest {
                            Text(digest.compactLine)
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                                .monospacedDigit()
                        }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(isOpen ? "收起" : (digest != nil ? "明细" : "去向"))
                        .font(Theme.label).foregroundStyle(Theme.tealInk)
                        .fixedSize()
                }
                .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityValue(isOpen ? "已展开" : "已收起")
            if isOpen { path(item, digest: digest) }
        }
    }

    private func choose(_ day: Int) {
        withAnimation(reduceMotion ? nil : Motion.fade) {
            chosenDay = day
            selected = nil
            changed = false
            shown = 6
        }
    }

    private func milestone(_ day: Int) -> String {
        if day == record.start && day == record.end { return "开战与结案" }
        if day == record.start { return "开战" }
        return day == record.end ? "结案" : "新军参战"
    }

    private func step(_ days: [Int], to index: Int, previous: Bool) -> some View {
        Button {
            if days.indices.contains(index) { choose(days[index]) }
        } label: {
            PhosphorIcon(glyph: previous ? .chevronLeft : .chevronRight, size: 17, weight: .light)
                .foregroundStyle(days.indices.contains(index) ? Theme.tealInk : Theme.ink2)
                .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltSubtle)
        .disabled(!days.indices.contains(index))
        .accessibilityLabel(previous ? "上一条战况" : "下一条战况")
        .accessibilityIdentifier(previous ? "campaign.earlier" : "campaign.later")
    }

    private func dayPicker(_ days: [Int], at index: Int) -> some View {
        let day = days[index]
        return HStack(spacing: 4) {
            step(days, to: index - 1, previous: true)
            Menu {
                ForEach(days, id: \.self) { d in
                    Button { choose(d) } label: {
                        Text((d == day ? "已选 · " : "") + "第 \(d) 日 · " + milestone(d))
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text("第 \(day) 日 · " + milestone(day)).font(Theme.body).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    PhosphorIcon(glyph: .chevronDown, size: 14, weight: .light)
                }
                .foregroundStyle(Theme.tealInk)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            }
            .buttonStyle(.giltRow)
            .accessibilityLabel("切换战况日期")
            .accessibilityValue("第 \(day) 日，\(milestone(day))，第 \(index + 1) 条，共 \(days.count) 条")
            .accessibilityIdentifier("campaign.day")
            step(days, to: index + 1, previous: false)
        }
    }

    private func strengthText(_ point: CampaignTimeline.Point) -> String {
        guard point.joined > 0 else {
            return point.day == record.end ? "本战结案，以下为历次参战记录。" : "这一天未留有首次参战的军团明细。"
        }
        let prefix = "当日首次参战 \(point.joined) 支"
        guard let number = point.strength else { return prefix + " · 人数未能核实" }
        let qualifier = point.counted == point.joined ? "" : "其中 \(point.counted) 支记有兵力，"
        return prefix + " · " + qualifier + "共 \(number.formatted()) 人"
    }

    @ViewBuilder private func timeline(_ book: CampaignTimeline) -> some View {
        let index = book.days.firstIndex(of: chosenDay ?? record.end) ?? (book.days.count - 1)
        let point = book.point(on: book.days[index])
        let isEnd = point.day == record.end
        let unknown = isEnd ? book.undated : []
        let allShown = point.rows + unknown
        let count = allShown.count
        dayPicker(book.days, at: index)
        Text(strengthText(point)).font(Theme.body).foregroundStyle(Theme.ink)
            .monospacedDigit().fixedSize(horizontal: false, vertical: true)
        Text(unknown.isEmpty
             ? "截至此日已记 \(point.rows.count) 支。人数取各军初战时，不能相加作当日在场兵力。"
             : "截至此日已记 \(point.rows.count) 支，另有 \(unknown.count) 支未记初战日期。人数取各军初战时，不能相加作当日在场兵力。")
            .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        if allShown.contains(where: { $0.contactsAtEntry?.contains(where: { Self.cleaned($0) != nil }) == true }) {
            Text("初战记录列出当时交手的国家。宣战、应战指战争归属。")
                .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
        if isEnd, allShown.contains(where: { $0.duels?.isEmpty == false }) {
            Text("结案按交手双方列出整场损歼；多军合击按伤害分摊，同一人只记一次。轻点军团可展看各对手明细。")
                .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(0..<min(shown, point.rows.count), id: \.self) { i in
            row(point.rows[i], index: i, dated: true, isEnd: isEnd)
        }
        if !unknown.isEmpty && shown > point.rows.count {
            Text("日期未记 · 仅列入结案名册").font(Theme.label).foregroundStyle(Theme.ink2)
            ForEach(0..<min(shown - point.rows.count, unknown.count), id: \.self) { i in
                row(unknown[i], index: i + point.rows.count, dated: false, isEnd: isEnd)
            }
        }
        if shown < count {
            Button { shown += 6 } label: {
                Text("查看更多 · 已显示 \(shown) / \(count) 支").font(Theme.body).foregroundStyle(Theme.tealInk)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
        }
        let missing = record.armies - book.entries.count - book.undated.count
        if missing > 0 {
            Text("整场另有 \(missing) 支军团未附名册。").font(Theme.label).foregroundStyle(Theme.ink2)
        }
    }

    var body: some View {
        if record.start < 0 || record.end < record.start || world != model.worldID ||
            epoch != model.worldEpoch || record.end > (model.state?.day ?? -1) {
            Text("当前日期或世界与战报不符，请重新打开。").font(Theme.label).foregroundStyle(Theme.ink2)
        } else if let rows = record.participants, !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? nil : Motion.fade) { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text("战况时间轴与参战名册").font(Theme.body).foregroundStyle(Theme.tealInk)
                            .fixedSize(horizontal: false, vertical: true)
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
                    timeline(CampaignTimeline(record))
                }
            }
        } else {
            Text("本战未附军团明细，仅保留起止日期和全场统计。").font(Theme.label).foregroundStyle(Theme.ink2)
        }
    }
}
