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

    private struct ReceiptRow: Identifiable {
        let id: String
        let record: GameState.ArmyRemoval
    }

    private static func receiptRows(from records: [GameState.ArmyRemoval]) -> [ReceiptRow] {
        var counts = [String: Int]()
        counts.reserveCapacity(records.count)
        return records.map { record in
            let base = "\(record.id)|\(record.day)|\(record.nation)|\(record.targetId ?? "")|\(record.reason)"
            let occurrence = counts[base, default: 0]
            counts[base] = occurrence + 1
            let key = occurrence == 0 ? base : "\(base)#\(occurrence)"
            return ReceiptRow(id: key, record: record)
        }
    }

    var body: some View {
        let records = (state.mergeHistory ?? []).reversed().filter {
            $0.reason == "merged" && $0.targetId == id && $0.nation == nation &&
            ($0.unit == "Fleet") == fleet && $0.day <= state.day
        }
        let rows = Self.receiptRows(from: records)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? nil : Motion.fade) { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        PhosphorIcon(glyph: .chronicle, size: 17, weight: .light).foregroundStyle(Theme.tealInk)
                        Text("并入记录 · \(rows.count) 支").font(Theme.body).foregroundStyle(Theme.ink)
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
                    ForEach(rows) { item in
                        let record = item.record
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
            return "第 \(day) 日 · 行迹 \(index + 1) / \(total)"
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
            var parts = [trimmed ? "交手节录 \(opponentCount) 军" : "交手 \(opponentCount) 军"]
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
            entries.append(DuelEntry(
                id: key.map { "army-\($0)" } ?? "anon-\(offset)",
                title: opponentTitle(nation: duel.nation, name: duel.name),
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

    private static let pageSize = 6

    enum NationKey: Hashable {
        case id(String)
        case name(String)
        case unknown

        fileprivate var sortKey: (Int, String) {
            switch self {
            case .id(let value): return (0, value)
            case .name(let value): return (1, value)
            case .unknown: return (2, "")
            }
        }
    }

    struct NationOption: Identifiable, Equatable {
        let id: NationKey
        let label: String
        let datedCount: Int
        let undatedCount: Int

        var totalCount: Int { datedCount + undatedCount }
    }

    struct NationCasualtySummary: Equatable {
        let totalArmies: Int
        let recordedArmies: Int
        let missingDuelArmies: Int
        let trimmedArmies: Int
        let unverifiedLossArmies: Int
        let unverifiedInflictArmies: Int
        let unrosteredCampaignArmies: Int
        let totalLosses: Int?
        let totalInflicted: Int?

        var isPartial: Bool {
            missingDuelArmies > 0
                || trimmedArmies > 0
                || unrosteredCampaignArmies > 0
        }

        var lossesPartial: Bool { isPartial || unverifiedLossArmies > 0 }
        var inflictedPartial: Bool { isPartial || unverifiedInflictArmies > 0 }

        var headline: String {
            guard recordedArmies > 0 else {
                return "未留该国各军交手伤亡明细，无法汇总本军伤亡与歼敌。"
            }
            let lossPart = totalLosses.map {
                (lossesPartial ? "已录本军损 " : "本军损 ") + "\($0.formatted()) 人"
            } ?? "本军伤亡未核"
            let inflictPart = totalInflicted.map {
                (inflictedPartial ? "已录歼敌 " : "歼敌 ") + "\($0.formatted()) 人"
            } ?? "歼敌未核"
            return "\(lossPart) · \(inflictPart)"
        }

        var detailNote: String? {
            if recordedArmies == 0 {
                return unrosteredCampaignArmies > 0
                    ? "整场另有 \(unrosteredCampaignArmies) 支军团未附名册。"
                    : nil
            }
            var reasons = [String]()
            if missingDuelArmies > 0 {
                reasons.append("该国名册共 \(totalArmies) 支，其中 \(missingDuelArmies) 支未附交手明细")
            }
            if trimmedArmies > 0 {
                reasons.append("\(trimmedArmies) 支交手对手已节录")
            }
            if unverifiedLossArmies > 0 || unverifiedInflictArmies > 0 {
                reasons.append("部分交手伤亡未核实")
            }
            if unrosteredCampaignArmies > 0 {
                reasons.append("整场另有 \(unrosteredCampaignArmies) 支军团未附名册")
            }
            if !reasons.isEmpty {
                return reasons.joined(separator: "。") + "。合计只含有记录的伤亡。"
            }
            return "按该国名册 \(totalArmies) 支军团汇总，多军合击分摊不重复计入。"
        }
    }

    private struct RosterRow: Identifiable {
        let id: String
        let order: Int
        let participant: Participant
    }

    static func nationKey(for item: Participant) -> NationKey {
        if let nid = cleaned(item.nationId) { return .id(nid) }
        if let entry = cleaned(item.nationAtEntry) { return .name(entry) }
        return .unknown
    }

    /// Derive filter options strictly from the participants visible on the chosen day,
    /// using only each army's recorded nation ID and entry-time nation name.
    static func nationOptions(dated: [Participant], undated: [Participant]) -> [NationOption] {
        struct Bucket {
            var datedCount = 0
            var undatedCount = 0
            var earliestDay: Int?
            var names: [(day: Int, name: String)] = []
        }
        var buckets = [NationKey: Bucket]()
        var seen = Set<String>()

        func ingest(_ item: Participant, isDated: Bool) {
            guard !item.id.isEmpty, seen.insert(item.id).inserted else { return }
            let key = nationKey(for: item)
            var bucket = buckets[key] ?? Bucket()
            if isDated {
                bucket.datedCount += 1
                if let d = item.day {
                    bucket.earliestDay = bucket.earliestDay.map { min($0, d) } ?? d
                }
            } else {
                bucket.undatedCount += 1
            }
            if let entryName = cleaned(item.nationAtEntry) {
                bucket.names.append((day: isDated ? (item.day ?? Int.max) : Int.max, name: entryName))
            }
            buckets[key] = bucket
        }

        for item in dated { ingest(item, isDated: true) }
        for item in undated { ingest(item, isDated: false) }

        struct RawOption {
            let key: NationKey
            let baseLabel: String
            let datedCount: Int
            let undatedCount: Int
            let earliestDay: Int
            var totalCount: Int { datedCount + undatedCount }
        }

        var raw = buckets.map { key, bucket -> RawOption in
            let label: String
            switch key {
            case .unknown:
                label = "所属未记"
            case .name(let entry):
                label = entry
            case .id:
                let orderedNames = bucket.names.sorted { $0.day < $1.day }
                var unique = [String]()
                for pair in orderedNames where !unique.contains(pair.name) {
                    unique.append(pair.name)
                }
                label = unique.isEmpty ? "未记国名" : unique.joined(separator: " / ")
            }
            return RawOption(
                key: key,
                baseLabel: label,
                datedCount: bucket.datedCount,
                undatedCount: bucket.undatedCount,
                earliestDay: bucket.earliestDay ?? Int.max
            )
        }

        raw.sort { a, b in
            let aUnknown = a.key == .unknown
            let bUnknown = b.key == .unknown
            if aUnknown != bUnknown { return !aUnknown }
            if a.totalCount != b.totalCount { return a.totalCount > b.totalCount }
            if a.earliestDay != b.earliestDay { return a.earliestDay < b.earliestDay }
            if a.baseLabel != b.baseLabel { return a.baseLabel < b.baseLabel }
            return a.key.sortKey < b.key.sortKey
        }

        var labelTotals = [String: Int]()
        for item in raw { labelTotals[item.baseLabel, default: 0] += 1 }
        var labelSeen = [String: Int]()

        return raw.map { item in
            let finalLabel: String
            if (labelTotals[item.baseLabel] ?? 0) > 1 {
                let ord = labelSeen[item.baseLabel, default: 0] + 1
                labelSeen[item.baseLabel] = ord
                finalLabel = "\(item.baseLabel)（\(ord)）"
            } else {
                finalLabel = item.baseLabel
            }
            return NationOption(
                id: item.key,
                label: finalLabel,
                datedCount: item.datedCount,
                undatedCount: item.undatedCount
            )
        }
    }

    /// Aggregate end-of-campaign losses and inflicted casualties for one filtered nation.
    /// Deduplicates by army ID and opponent ID, checks overflow, and flags any missing/trimmed data.
    static func nationCasualtySummary(
        for participants: [Participant],
        unrosteredCampaignArmies: Int
    ) -> NationCasualtySummary {
        var seen = Set<String>()
        var totalArmies = 0
        var recordedArmies = 0
        var missingDuelArmies = 0
        var trimmedArmies = 0
        var unverifiedLossArmies = 0
        var unverifiedInflictArmies = 0
        var lossCounted = 0
        var inflictCounted = 0
        var losses = 0
        var inflicted = 0
        var lossOverflow = false
        var inflictOverflow = false

        for item in participants where !item.id.isEmpty && seen.insert(item.id).inserted {
            totalArmies += 1
            guard let digest = duelDigest(for: item) else {
                missingDuelArmies += 1
                continue
            }
            recordedArmies += 1
            if digest.trimmed { trimmedArmies += 1 }

            if let armyLosses = digest.totalLosses {
                let add = losses.addingReportingOverflow(armyLosses)
                if add.overflow {
                    lossOverflow = true
                    unverifiedLossArmies += 1
                } else {
                    losses = add.partialValue
                    lossCounted += 1
                }
            } else {
                unverifiedLossArmies += 1
            }

            if let armyInflicted = digest.totalInflicted {
                let add = inflicted.addingReportingOverflow(armyInflicted)
                if add.overflow {
                    inflictOverflow = true
                    unverifiedInflictArmies += 1
                } else {
                    inflicted = add.partialValue
                    inflictCounted += 1
                }
            } else {
                unverifiedInflictArmies += 1
            }
        }

        return NationCasualtySummary(
            totalArmies: totalArmies,
            recordedArmies: recordedArmies,
            missingDuelArmies: missingDuelArmies,
            trimmedArmies: trimmedArmies,
            unverifiedLossArmies: unverifiedLossArmies,
            unverifiedInflictArmies: unverifiedInflictArmies,
            unrosteredCampaignArmies: max(0, unrosteredCampaignArmies),
            totalLosses: (lossCounted > 0 && !lossOverflow) ? losses : nil,
            totalInflicted: (inflictCounted > 0 && !inflictOverflow) ? inflicted : nil
        )
    }

    @ObservedObject var model: GameModel
    let world: UUID
    let epoch: Int
    let record: ProvinceInfo.CampaignRecord
    let openArmy: (Int) -> Void
    @State private var expanded = false
    @State private var shown = CampaignTransferRoster.pageSize
    @State private var selected: String?
    @State private var chosenDay: Int?
    @State private var selectedNation: NationKey?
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
                Text("名册只保留了 \(digest.opponentCount) 支对手的记录。上面的伤亡合计也只算这几支。")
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
            let names = opponents.compactMap { Self.cleaned($0) }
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

    private static func canFilterNations(_ options: [NationOption], isEnd: Bool) -> Bool {
        options.count > 1 || (isEnd && options.first.map { $0.id != .unknown } == true)
    }

    private func choose(_ day: Int, in book: CampaignTimeline) {
        let nextPoint = book.point(on: day)
        let nextUnknown = day == record.end ? book.undated : []
        let nextOptions = Self.nationOptions(dated: nextPoint.rows, undated: nextUnknown)
        let nextShowFilter = Self.canFilterNations(nextOptions, isEnd: day == record.end)
        let keepNation = nextShowFilter
            && (selectedNation.map { key in nextOptions.contains(where: { $0.id == key }) } ?? false)
        withAnimation(reduceMotion ? nil : Motion.fade) {
            chosenDay = day
            if !keepNation { selectedNation = nil }
            selected = nil
            changed = false
            shown = Self.pageSize
        }
    }

    private func chooseNation(_ key: NationKey?) {
        withAnimation(reduceMotion ? nil : Motion.fade) {
            selectedNation = key
            selected = nil
            changed = false
            shown = Self.pageSize
        }
    }

    private func collapseRoster(keeping firstPageIDs: Set<String>) {
        withAnimation(reduceMotion ? nil : Motion.fade) {
            shown = Self.pageSize
            if let selected, !firstPageIDs.contains(selected) {
                self.selected = nil
                changed = false
            }
        }
    }

    private func milestone(_ day: Int) -> String {
        if day == record.start && day == record.end { return "开战与结案" }
        if day == record.start { return "开战" }
        return day == record.end ? "结案" : "新军参战"
    }

    private func step(_ book: CampaignTimeline, to index: Int, previous: Bool) -> some View {
        let days = book.days
        return Button {
            if days.indices.contains(index) { choose(days[index], in: book) }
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

    private func dayPicker(_ book: CampaignTimeline, at index: Int) -> some View {
        let days = book.days
        let day = days[index]
        return HStack(spacing: 4) {
            step(book, to: index - 1, previous: true)
            GameMenuButton(
                title: "切换战况日期",
                seal: "纪",
                rowStyle: true,
                actions: {
                    days.map { d in
                        .normal("第 \(d) 日 · " + milestone(d), selected: d == day) {
                            choose(d, in: book)
                        }
                    }
                }
            ) {
                HStack(spacing: 6) {
                    Text("第 \(day) 日 · " + milestone(day)).font(Theme.body).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    PhosphorIcon(glyph: .chevronDown, size: 14, weight: .light)
                }
                .foregroundStyle(Theme.tealInk)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            }
            .accessibilityLabel("切换战况日期")
            .accessibilityValue("第 \(day) 日，\(milestone(day))，第 \(index + 1) 条，共 \(days.count) 条")
            .accessibilityIdentifier("campaign.day")
            step(book, to: index + 1, previous: false)
        }
    }

    private func nationFilterControls(
        options: [NationOption],
        active: NationOption?,
        totalVisible: Int,
        fixedAll: Bool
    ) -> some View {
        let allSelected = active == nil
        let namedCount = options.filter { $0.id != .unknown }.count
        let hasUnknown = options.contains { $0.id == .unknown }
        let menuPrompt: String = {
            if let active {
                return "\(active.label) · \(active.totalCount) 支"
            }
            if hasUnknown && namedCount > 0 {
                return "按初战国筛选 · \(namedCount) 国及未记"
            }
            return "按初战国筛选 · \(options.count) 国"
        }()

        return Group {
            Button {
                chooseNation(nil)
            } label: {
                Text("全部 · \(totalVisible)")
                    .font(Theme.label)
                    .foregroundStyle(allSelected ? Theme.tealInk : Theme.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: fixedAll, vertical: false)
                    .padding(.horizontal, 12)
                    .frame(
                        minWidth: GiltTokens.Space.minTouch,
                        maxWidth: fixedAll ? nil : .infinity,
                        minHeight: GiltTokens.Space.minTouch
                    )
                    .background(
                        allSelected ? Theme.mark : Theme.folioSurface,
                        in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                            .stroke(allSelected ? Theme.goldRim : Theme.hairline, lineWidth: allSelected ? 0.95 : 0.7)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityAddTraits(allSelected ? .isSelected : [])
            .accessibilityIdentifier("campaign.filter.all")

            GameMenuButton(
                title: "按参战国筛选名册",
                seal: "军",
                rowStyle: true,
                actions: {
                    var list: [GameDialogAction] = [
                        .normal("全部参战军团 · \(totalVisible) 支", selected: allSelected) {
                            chooseNation(nil)
                        }
                    ]
                    list.append(contentsOf: options.map { option in
                        .normal("\(option.label) · \(option.totalCount) 支", selected: active?.id == option.id) {
                            chooseNation(option.id)
                        }
                    })
                    return list
                }
            ) {
                HStack(spacing: 6) {
                    Text(menuPrompt)
                        .font(Theme.label)
                        .foregroundStyle(allSelected ? Theme.ink : Theme.tealInk)
                        .monospacedDigit()
                        .lineLimit(fixedAll ? 1 : 2)
                        .fixedSize(horizontal: fixedAll, vertical: !fixedAll)
                    Spacer(minLength: 4)
                    PhosphorIcon(glyph: .chevronDown, size: 13, weight: .light)
                        .foregroundStyle(allSelected ? Theme.ink2 : Theme.tealInk)
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                .background(
                    allSelected ? Theme.folioSurface : Theme.mark,
                    in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                        .stroke(allSelected ? Theme.hairline : Theme.goldRim, lineWidth: allSelected ? 0.7 : 0.95)
                )
                .contentShape(Rectangle())
            }
            .accessibilityLabel("按初战参战国筛选名册")
            .accessibilityValue(active.map { "\($0.label)，共 \($0.totalCount) 支" } ?? "全部，共 \(totalVisible) 支")
            .accessibilityIdentifier("campaign.filter.nation")
        }
    }

    private func nationFilterBar(options: [NationOption], active: NationOption?, totalVisible: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                nationFilterControls(options: options, active: active, totalVisible: totalVisible, fixedAll: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                nationFilterControls(options: options, active: active, totalVisible: totalVisible, fixedAll: false)
            }
        }
    }

    private func nationSummaryCard(
        option: NationOption,
        day: Int,
        isEnd: Bool,
        participants: [Participant],
        unrosteredCampaignArmies: Int
    ) -> some View {
        let countLine: String = {
            if option.datedCount > 0 && option.undatedCount > 0 {
                return "\(option.label) · 已记 \(option.datedCount) 支，另有 \(option.undatedCount) 支未记初战日期"
            }
            if option.datedCount == 0 && option.undatedCount > 0 {
                return "\(option.label) · 结案名册 \(option.undatedCount) 支（未记初战日期）"
            }
            return "\(option.label) · 截至第 \(day) 日已记 \(option.datedCount) 支"
        }()

        return VStack(alignment: .leading, spacing: 4) {
            Text(countLine)
                .font(Theme.body)
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
            if isEnd {
                if option.id == .unknown {
                    Text("所属未记军团无法确认是否同属一国，不作单国伤亡汇总。")
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink2)
                } else {
                    let summary = Self.nationCasualtySummary(
                        for: participants,
                        unrosteredCampaignArmies: unrosteredCampaignArmies
                    )
                    Text(summary.headline)
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                    if let note = summary.detailNote {
                        Text(note)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.7)
        )
    }

    @ViewBuilder private func paginationControls(
        shownCount: Int,
        totalCount: Int,
        firstPageIDs: Set<String>
    ) -> some View {
        let hasMore = shownCount < totalCount
        let canCollapse = shown > Self.pageSize
        if hasMore && canCollapse {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    expandButton(shownCount: shownCount, totalCount: totalCount, fixedText: true)
                    collapseButton(compact: true, firstPageIDs: firstPageIDs)
                }
                VStack(alignment: .leading, spacing: 4) {
                    expandButton(shownCount: shownCount, totalCount: totalCount, fixedText: false)
                    collapseButton(compact: false, firstPageIDs: firstPageIDs)
                }
            }
        } else if hasMore {
            expandButton(shownCount: shownCount, totalCount: totalCount, fixedText: false)
        } else if canCollapse {
            collapseButton(compact: false, firstPageIDs: firstPageIDs)
        }
    }

    private func expandButton(shownCount: Int, totalCount: Int, fixedText: Bool) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : Motion.fade) { shown += Self.pageSize }
        } label: {
            Text("查看更多 · 已显示 \(shownCount) / \(totalCount) 支")
                .font(Theme.body)
                .foregroundStyle(Theme.tealInk)
                .monospacedDigit()
                .lineLimit(fixedText ? 1 : 2)
                .fixedSize(horizontal: fixedText, vertical: !fixedText)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }

    private func collapseButton(compact: Bool, firstPageIDs: Set<String>) -> some View {
        Button {
            collapseRoster(keeping: firstPageIDs)
        } label: {
            Text(compact ? "收起" : "收起名册 · 仅看前 \(Self.pageSize) 支")
                .font(Theme.body)
                .foregroundStyle(Theme.ink2)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: compact, vertical: false)
                .padding(.horizontal, compact ? 10 : 0)
                .frame(
                    minWidth: GiltTokens.Space.minTouch,
                    maxWidth: compact ? nil : .infinity,
                    minHeight: GiltTokens.Space.minTouch,
                    alignment: compact ? .center : .leading
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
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
        let allVisible = point.rows + unknown
        let options = Self.nationOptions(dated: point.rows, undated: unknown)
        let showNationFilter = Self.canFilterNations(options, isEnd: isEnd)
        let activeOption = showNationFilter
            ? selectedNation.flatMap { key in options.first(where: { $0.id == key }) }
            : nil
        let filteredDated = activeOption.map { option in
            point.rows.filter { Self.nationKey(for: $0) == option.id }
        } ?? point.rows
        let filteredUnknown = activeOption.map { option in
            unknown.filter { Self.nationKey(for: $0) == option.id }
        } ?? unknown
        let filteredAll = filteredDated + filteredUnknown
        let filteredCount = filteredAll.count
        let visibleLimit = min(shown, filteredCount)
        let datedSlice = filteredDated.prefix(visibleLimit)
        let unknownLimit = max(0, visibleLimit - filteredDated.count)
        let unknownSlice = filteredUnknown.prefix(unknownLimit)
        let datedRows = datedSlice.enumerated().map { RosterRow(id: $0.element.id, order: $0.offset, participant: $0.element) }
        let unknownRows = unknownSlice.enumerated().map {
            RosterRow(id: $0.element.id, order: filteredDated.count + $0.offset, participant: $0.element)
        }
        let missing = max(0, record.armies - book.entries.count - book.undated.count)

        dayPicker(book, at: index)
        Text(strengthText(point)).font(Theme.body).foregroundStyle(Theme.ink)
            .monospacedDigit().fixedSize(horizontal: false, vertical: true)
        Text(unknown.isEmpty
             ? "截至此日已记 \(point.rows.count) 支。人数取各军初战时，不能相加作当日在场兵力。"
             : "截至此日已记 \(point.rows.count) 支，另有 \(unknown.count) 支未记初战日期。人数取各军初战时，不能相加作当日在场兵力。")
            .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        if showNationFilter {
            nationFilterBar(options: options, active: activeOption, totalVisible: allVisible.count)
        }
        if let activeOption {
            nationSummaryCard(
                option: activeOption,
                day: point.day,
                isEnd: isEnd,
                participants: filteredAll,
                unrosteredCampaignArmies: missing
            )
        }
        if filteredAll.contains(where: { $0.contactsAtEntry?.contains(where: { Self.cleaned($0) != nil }) == true }) {
            Text("初战记录列出当时交手的国家。宣战、应战指战争归属。")
                .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
        if isEnd, filteredAll.contains(where: { $0.duels?.isEmpty == false }) {
            Text("轻点军团可查看与各军交手的伤亡。多军合击时按伤害分摊，同一人只记一次。")
                .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(datedRows) { entry in
            row(entry.participant, index: entry.order, dated: true, isEnd: isEnd)
        }
        if !unknownRows.isEmpty {
            Text("日期未记 · 仅列入结案名册").font(Theme.label).foregroundStyle(Theme.ink2)
            ForEach(unknownRows) { entry in
                row(entry.participant, index: entry.order, dated: false, isEnd: isEnd)
            }
        }
        if filteredCount > Self.pageSize {
            paginationControls(
                shownCount: visibleLimit,
                totalCount: filteredCount,
                firstPageIDs: Set(filteredAll.prefix(Self.pageSize).map(\.id))
            )
        }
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
