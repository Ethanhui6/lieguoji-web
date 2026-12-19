import SwiftUI
import LieguojiCore

/// 军团信息 (engine armyRecord): where an army was raised, its service, battles and the enemies it struck down.
struct ArmyService: Decodable {
    let home: Int; let days: Double; let full: Double; let levy: Bool
    let kills: Double; let losses: Double; let battles: Double; let reason: String
    /// 军功等级 0…3.
    var rank: Int? = nil
    var campaigns: Double? = nil; var campaign: String? = nil
    var orders: [ArmyOrderReceipt]? = nil
    var lastRejection: ArmyOrderReceipt? = nil
}

/// The original's army status line (休整待命 / 前往进攻 / 前往防守 / 在海洋中航行) and the army's record.
struct ArmyServiceView: View {
    @ObservedObject var model: GameModel
    let army: GameState.Army
    @State private var record: ArmyService?
    static func status(_ a: GameState.Army, _ state: GameState?, _ map: WorldMap) -> String {
        if a.status == "fighting" { return "交战中" }
        if a.status == "retreating" {
            if a.travel == "blocked" || UnitOrderReading.withdrawalIssue(a) != nil { return "撤退受阻" }
            return a.travel == "moving" ? "撤退中" : "回撤停驻"
        }
        if a.travel == "blocked" { return "行程受阻" }
        if a.manual { return a.travel == "moving" ? "奉令行军" : "玩家指挥中" }
        if a.duty == "converging" { return a.travel == "moving" ? "向友军靠拢" : "等待与友军汇合" }
        if a.province < 0 && a.travel == "moving" { return "在海洋中航行" }
        if let d = a.destination, d >= 0, d < map.meta.provinces.count, a.travel == "moving" {
            let owner = state.flatMap { $0.owners.indices.contains(d) ? $0.owners[d] : nil } ?? -1
            let enemies = state.flatMap { $0.nations.indices.contains(a.nation) ? $0.nations[a.nation].enemies : nil } ?? []
            return (enemies.contains(owner) ? "前往进攻" : "前往防守") + map.meta.provinces[d].name
        }
        return a.travel == "moving" ? "行军中" : "休整待命"
    }
    static func served(_ days: Double) -> String {
        let d = Int(days), y = d / 360, m = d % 360 / 30
        return y > 0 ? "\(y)年\(m > 0 ? "\(m)个月" : "")" : m > 0 ? "\(m)个月" : "\(d)天"
    }
    var body: some View {
        if let map = model.map {
            let scope = ArmyRecordScope(model, army.id)
            Group2 {
                Row(label: "当前状态", value: Self.status(army, model.state, map)); Divider2()
                if let r = record {
                    let safeDays = r.days.isFinite ? max(0, r.days) : 0
                    let safeFull = max(army.troops, r.full.isFinite ? Int(r.full.rounded()) : army.troops)
                    let fillPct = safeFull > 0 ? min(100, max(0, Int((Double(army.troops) / Double(safeFull) * 100).rounded()))) : 100
                    let safeKills = r.kills.isFinite ? max(0, Int(r.kills.rounded())) : 0
                    let safeLosses = r.losses.isFinite ? max(0, Int(r.losses.rounded())) : 0
                    Row(label: "征召于", value: map.meta.provinces.indices.contains(r.home) ? map.meta.provinces[r.home].name + (r.levy ? "（动员）" : "") : "—"); Divider2()
                    Row(label: "服役", value: Self.served(safeDays)); Divider2()
                    Row(label: "满编", value: "\(Names.wan(army.troops)) / \(Names.wan(safeFull))（\(fillPct)%）"); Divider2()
                    if let c = r.campaign, !c.isEmpty { Row(label: "当前战役", value: c); Divider2() }
                    Row(label: "军功", value: ["新军", "劲旅 · 攻+6% 受伤−4%", "精锐 · 攻+12% 受伤−8%", "百战之师 · 攻+18% 受伤−12%"][min(3, max(0, r.rank ?? 0))]); Divider2()
                    Row(label: "参战", value: "\(max(0, Int(r.battles))) 次 · 战役 \(max(0, Int(r.campaigns ?? 0))) 场"); Divider2()
                    Row(label: "战史共歼灭敌军", value: "\(Names.wan(safeKills)) 人"); Divider2()
                    Row(label: "折损", value: "\(Names.wan(safeLosses)) 人")
                }
            }
            .padding(.horizontal, 16)
            .task(id: (model.state?.day ?? 0) / 15) {
                await scope.load(model) { record = $0 }
            }
        }
    }
}

/// A route from the military list names an actual pair, never "the first
/// war in the province". The board remains live while the game advances.
enum ProvinceBattleFocus: Equatable {
    case siege(holder: Int)
    case contact(String, String)

    func border(in snapshot: ProvinceBattleSnapshot) -> ProvinceBattleSnapshot.BorderContact? {
        guard case .contact(let a, let b) = self else { return nil }
        return snapshot.borderContacts.first { $0.involves(a, b) }
    }

    func preferred(in snapshot: ProvinceBattleSnapshot, state: GameState) -> ProvinceBattleSnapshot.Front? {
        switch self {
        case .siege(let holder):
            guard snapshot.siege != nil, state.owners.indices.contains(snapshot.province),
                  state.owners[snapshot.province] == holder else { return nil }
            return snapshot.fronts.first(where: { $0.isSiege })
        case .contact(let a, let b):
            guard let contacts = state.contacts, contacts.contains(where: { pair in
                guard pair.count == 2, state.armies.indices.contains(pair[0]),
                      state.armies.indices.contains(pair[1]) else { return false }
                let x = state.armies[pair[0]], y = state.armies[pair[1]]
                return x.province == snapshot.province && y.province == snapshot.province
                    && ((x.id == a && y.id == b) || (x.id == b && y.id == a))
            }) else { return nil }
            return snapshot.fronts.first { f in
                f.opponents[a]?.contains(where: { $0.id == b }) == true
            }
        }
    }
}

/// The province page supplies its existing reading. Army details can also open
/// the board without holding a second mutable source of military data.
struct BattleBoard: View {
    let province: Int
    let state: GameState
    let map: WorldMap
    var openArmy: ((GameState.Army) -> Void)? = nil
    var focusNation: Int = -1
    var reading: ProvinceBattleSnapshot? = nil
    var locate: (() -> Void)? = nil
    var showEmpty = false
    var battleFocus: ProvinceBattleFocus? = nil
    var report: ProvinceExchangeReport? = nil
    var refreshReport: (() -> Void)? = nil
    @State private var selectedID: String?

    private func name(_ nation: Int) -> String {
        MilitaryOverview.resolvedNationName(nation, state: state, map: map) ?? "归属未明"
    }

    private func tint(_ nation: Int) -> Color {
        MilitaryOverview.resolvedNationColor(nation, state: state, map: map)
    }

    private func heading(_ front: ProvinceBattleSnapshot.Front) -> String {
        let left = front.left.nations.first ?? -1, right = front.right.nations.first ?? -1
        return "\(name(left)) 与 \(name(right))"
    }

    private var place: String {
        map.meta.provinces.indices.contains(province) ? map.meta.provinces[province].name : "本地"
    }

    var body: some View {
        let snapshot = reading ?? ProvinceBattleSnapshot(state: state, province: province, focusNation: focusNation)
        let fronts = snapshot.fronts
        let preferred = battleFocus?.preferred(in: snapshot, state: state)
        let border = battleFocus?.border(in: snapshot)
        Group {
            if !snapshot.borderContacts.isEmpty, border != nil || fronts.isEmpty {
                ProvinceBorderDetail(snapshot: snapshot, preferred: border, map: map, place: place,
                                     name: name, tint: tint, openArmy: openArmy, locate: locate,
                                     showChange: battleFocus != nil && border == nil)
                    .id(province)
            }
            if let front = fronts.first(where: { $0.id == selectedID }) ?? preferred ?? fronts.first {
                GiltOutlinedCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        if battleFocus != nil, selectedID == nil, preferred == nil, border == nil {
                            Text("原先的战况已有变化，以下为本州当前对阵。")
                                .font(Theme.label).foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: 8) {
                            InkIcon(glyph: .war, size: 18, weight: 1.75).foregroundStyle(Theme.goldDeep)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(place)
                                    .font(Theme.kai(18)).foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                let date = snapshot.day == state.day ? state.pureDateText : "第 \(snapshot.day) 日"
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 8) {
                                        Text(phase(front)).foregroundStyle(Theme.ink)
                                        Text(date).foregroundStyle(Theme.ink2)
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(phase(front)).foregroundStyle(Theme.ink)
                                        Text(date).foregroundStyle(Theme.ink2)
                                    }
                                }
                                .font(Theme.label)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if let locate {
                                Button(action: locate) {
                                    HStack(spacing: 5) {
                                        InkIcon(glyph: .locate, size: 16, weight: 1.75)
                                        Text("定位").font(Theme.body)
                                    }
                                    .foregroundStyle(Theme.tealInk).frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltSubtle)
                                .accessibilityLabel("在地图查看\(place)")
                            }
                        }
                        if fronts.count > 1 {
                            conflictPicker(fronts, current: front)
                        }
                        ProvinceFrontDetail(front: front, day: snapshot.day,
                                            siege: front.isSiege ? snapshot.siege : nil,
                                            losses: report?.losses(for: front, in: state),
                                            refreshReport: refreshReport,
                                            name: name, tint: tint, openArmy: openArmy)
                            .id("\(snapshot.province)/\(front.id)")
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            } else if showEmpty && snapshot.borderContacts.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(place) · 暂无野战军对阵").font(Theme.section).foregroundStyle(Theme.ink)
                    if let siege = snapshot.siege {
                        Text("尚有围城记录，城防余 \(Int((siege.progress * 100).rounded()))%。")
                            .font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            if !fronts.isEmpty, !snapshot.borderContacts.isEmpty, border == nil {
                ProvinceBorderDetail(snapshot: snapshot, preferred: nil, map: map, place: place,
                                     name: name, tint: tint, openArmy: openArmy, locate: nil,
                                     showChange: false)
                    .id(province)
            }
        }
        .onChange(of: province) { _, _ in selectedID = nil }
        .onChange(of: battleFocus) { _, _ in selectedID = nil }
        .onChange(of: snapshot.day) { before, now in
            if now < before { selectedID = nil }
        }
        .onChange(of: fronts.map(\.id)) { _, ids in
            if let chosen = selectedID, !ids.contains(chosen) { selectedID = nil }
        }
    }

    private func phase(_ front: ProvinceBattleSnapshot.Front) -> String {
        switch front.phase {
        case .engaged: return front.isSiege ? "围城交战中" : "交战中"
        case .besieged: return "城防受压"
        case .standoff:
            let engaged: (GameState.Army) -> Bool = { $0.status == "fighting" }
            return front.left.present.contains(where: engaged) || front.right.present.contains(where: engaged)
                ? "有部队交战" : "对峙中"
        case .withdrawal: return "撤离中"
        case .incursion: return "敌军在境"
        }
    }

    private func conflictPicker(_ fronts: [ProvinceBattleSnapshot.Front], current: ProvinceBattleSnapshot.Front) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GameMenuButton(
                title: "切换本地对阵",
                seal: "战",
                rowStyle: true,
                actions: {
                    fronts.enumerated().map { index, f in
                        .normal("\(index + 1) · \(heading(f)) · \(phase(f))", selected: current.id == f.id) {
                            selectedID = f.id
                        }
                    }
                }
            ) {
                HStack(spacing: 8) {
                    Text("本地 \(fronts.count) 组对阵 · \(heading(current))").font(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    InkIcon(glyph: .chevronDown, size: 14, weight: 1.8)
                }
                .foregroundStyle(Theme.tealInk).frame(minHeight: 44).contentShape(Rectangle())
            }
            Text("按战争分列，跨场部队可能重复，人数不可相加。")
                .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ProvinceBorderDetail: View {
    let snapshot: ProvinceBattleSnapshot
    let preferred: ProvinceBattleSnapshot.BorderContact?
    let map: WorldMap
    let place: String
    let name: (Int) -> String
    let tint: (Int) -> Color
    let openArmy: ((GameState.Army) -> Void)?
    let locate: (() -> Void)?
    let showChange: Bool
    @State private var expanded = false

    var body: some View {
        let pairs = snapshot.borderContacts
        if let first = preferred ?? pairs.first {
            GiltOutlinedCard(padding: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    header(count: pairs.count)
                    if showChange {
                        Text("原先的交锋已有变化，以下是当前战况。")
                            .font(Theme.label).foregroundStyle(Theme.ink2)
                    }
                    Text("邻州军团单独列出，不计入本州兵力。")
                        .font(Theme.label).foregroundStyle(Theme.ink2)
                    row(first)
                    if pairs.count > 1 {
                        if expanded {
                            ForEach(pairs) { pair in
                                if pair.id != first.id {
                                    Divider2()
                                    row(pair)
                                }
                            }
                        }
                        Button {
                            GameFeel.shared.tap()
                            expanded.toggle()
                        } label: {
                            Text(expanded ? "收起其余交锋" : "查看其余 \(pairs.count - 1) 组交锋")
                                .font(Theme.body).foregroundStyle(Theme.tealInk)
                                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .onChange(of: snapshot.province) { _, _ in expanded = false }
                .onChange(of: snapshot.day) { before, now in
                    if now < before { expanded = false }
                }
                .onChange(of: preferred?.id) { _, _ in expanded = false }
                .onChange(of: pairs.count) { _, count in if count <= 1 { expanded = false } }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    @ViewBuilder
    private func header(count: Int) -> some View {
        let title = Text("州界交锋 · \(count) 组")
            .font(Theme.kai(18)).foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        if let locate {
            let locateButton = Button(action: locate) {
                HStack(spacing: 5) {
                    InkIcon(glyph: .locate, size: 16, weight: 1.75)
                    Text("定位").font(Theme.body)
                }
                .foregroundStyle(Theme.tealInk)
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltSubtle)
            .accessibilityLabel("在地图查看\(place)")

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    title.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    locateButton.fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    title
                    locateButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            title
        }
    }

    private func row(_ pair: ProvinceBattleSnapshot.BorderContact) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            participant(pair.here, side: "本州")
            participant(pair.there, side: "邻州")
        }
    }

    @ViewBuilder
    private func participant(_ army: GameState.Army, side: String) -> some View {
        let place = map.meta.provinces.indices.contains(army.province) ? map.meta.provinces[army.province].name : ""
        let unit = army.name.isEmpty ? "军团" : army.name
        let label = HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(tint(army.nation)).frame(width: 5, height: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(side) · \(place) · \(army.troops.formatted()) 人")
                    .font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                Text("\(name(army.nation)) · \(unit)")
                    .font(Theme.body).foregroundStyle(Theme.ink)
                if let command = ProvinceExchangeReport.command(of: army) {
                    Text(command).font(Theme.label).foregroundStyle(Theme.ink2)
                }
            }
            Spacer(minLength: 0)
            if openArmy != nil {
                InkIcon(glyph: .chevronRight, size: 13, weight: 1.7).foregroundStyle(Theme.tealInk)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
        .contentShape(Rectangle())
        if let openArmy {
            Button { openArmy(army) } label: { label }
                .buttonStyle(.giltRow)
                .accessibilityHint("查看军团详情")
        } else {
            label
        }
    }
}

private struct ProvinceFrontDetail: View {
    typealias Side = ProvinceBattleSnapshot.Side
    private static let collapsedOpponentLimit = 2

    private struct OpponentKey: Hashable {
        let frontID: String
        let armyID: String
    }

    let front: ProvinceBattleSnapshot.Front
    let day: Int
    let siege: GameState.Siege?
    let losses: ProvinceExchangeReport.Losses?
    let refreshReport: (() -> Void)?
    let name: (Int) -> String
    let tint: (Int) -> Color
    let openArmy: ((GameState.Army) -> Void)?
    @State private var expanded = false
    @State private var filter = 0
    @State private var engagedOnly = false
    @State private var expandedOpponents: Set<OpponentKey> = []
    private var filteringContact: Bool { engagedOnly && front.contactCount > 0 }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var leftTitle: String { front.defendsProvince ? "守方" : "甲方" }
    private var rightTitle: String { front.defendsProvince ? "攻方" : "乙方" }
    private var count: Int { front.left.present.count + front.right.present.count }
    private var collapsibleOpponentKeys: Set<OpponentKey> {
        Set(front.opponents.compactMap { armyID, foes in
            foes.count > Self.collapsedOpponentLimit ? OpponentKey(frontID: front.id, armyID: armyID) : nil
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            strength
            comparison
            exchange
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Button {
                withAnimation(reduced ? nil : GiltMotion.segmentSlide) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(expanded ? "收起参战详情" : "参战部队与将领").font(Theme.body)
                    Spacer(minLength: 0)
                    Text("在场 \(count) 支").font(Theme.label).monospacedDigit()
                    InkIcon(glyph: .chevronDown, size: 14, weight: 1.8)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .foregroundStyle(Theme.tealInk).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityValue(expanded ? "已展开" : "已收起")
            .accessibilityIdentifier("battle.roster.toggle")
            if expanded {
                ChipPicker(items: [(0, "全部"), (1, leftTitle), (2, rightTitle)], selection: $filter, style: .pill)
                    .id("province-roster")
                if front.contactCount > 0 {
                    Button {
                        withAnimation(reduced ? nil : Motion.fade) { engagedOnly.toggle() }
                    } label: {
                        HStack(spacing: 8) {
                            InkIcon(glyph: .war, size: 16)
                            Text(filteringContact ? "显示全部部队" : "只看已接战部队").font(Theme.body)
                            Spacer(minLength: 0)
                            Text("\(front.contactCount) 组交锋").font(Theme.label).monospacedDigit()
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Theme.tealInk).frame(minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .accessibilityValue(filteringContact ? "只看接战" : "全部部队")
                }
                if filter != 0 || filteringContact {
                    let leftCount = filter == 2 ? 0 : (filteringContact ? front.left.engagedIDs.count : front.left.present.count)
                    let rightCount = filter == 1 ? 0 : (filteringContact ? front.right.engagedIDs.count : front.right.present.count)
                    Text("在场军团 · 显示 \(leftCount + rightCount) / \(count) 军").font(Theme.label).foregroundStyle(Theme.ink2)
                }
                if filter != 2 { roster(front.left, title: leftTitle) }
                if filter != 1 { roster(front.right, title: rightTitle) }
                engagementNotes
                BattleFactorNotes(items: factorNotes).id(front.id)
            }
        }
        .onAppear {
            if ShotTour.on, let initial = ProvinceSheet.tourBattle { expanded = initial }
        }
        .onChange(of: front.contactCount) { _, current in
            if current == 0 { engagedOnly = false }
        }
        .onChange(of: front.id) { _, _ in
            resetRosterState()
        }
        .onChange(of: day) { old, now in
            if now < old { resetRosterState() }
        }
        .onChange(of: expanded) { _, open in
            if !open { expandedOpponents.removeAll() }
        }
        .onChange(of: collapsibleOpponentKeys) { _, valid in
            expandedOpponents.formIntersection(valid)
        }
    }

    private var factorNotes: [BattleFactorNotes.Item] {
        guard !front.combatFactors.isEmpty else { return [] }
        var names = [String: String]()
        for side in [front.left, front.right] {
            for army in side.present where !army.id.isEmpty {
                names[army.id] = army.name.isEmpty ? name(army.nation) : army.name
            }
        }
        var seen = Set<BattleFactors.ID>()
        return front.combatFactors.compactMap { factor -> BattleFactorNotes.Item? in
            guard seen.insert(factor.id).inserted, let source = names[factor.attackerID],
                  let target = names[factor.opponentID] else { return nil }
            let notes = factor.notes
            guard !notes.isEmpty else { return nil }
            let id = "\(factor.attackerID.utf8.count)/\(factor.attackerID)\(factor.opponentID)"
            return BattleFactorNotes.Item(id: id, source: source, target: target, notes: notes)
        }
    }

    private func resetRosterState() {
        expanded = ShotTour.on ? (ProvinceSheet.tourBattle ?? false) : false
        filter = 0
        engagedOnly = false
        expandedOpponents.removeAll()
    }

    /// Both headings, counts and losses share a baseline whenever the names
    /// fit. Fall back to a full-width entry per side for accessibility sizes.
    @ViewBuilder private var strength: some View {
        if typeSize.isAccessibilitySize {
            stackedStrength
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    summary(front.left, title: leftTitle, loss: losses?.left)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    summary(front.right, title: rightTitle, loss: losses?.right, trailing: true)
                        .fixedSize(horizontal: true, vertical: false)
                }
                stackedStrength
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var stackedStrength: some View {
        VStack(alignment: .leading, spacing: 10) {
            summary(front.left, title: leftTitle, loss: losses?.left)
            Rectangle().fill(Theme.hairline).frame(height: 1).accessibilityHidden(true)
            summary(front.right, title: rightTitle, loss: losses?.right)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func troopLine(_ label: String, _ count: Int) -> some View {
        let value = count.formatted() + " 人"
        return ViewThatFits(in: .horizontal) {
            Text("\(label) \(value)").fixedSize()
            Text("\(label)\n\(value)").fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.label).monospacedDigit().lineLimit(nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label)，\(value)")
    }

    private func summary(_ side: Side, title: String, loss: Int?, trailing: Bool = false) -> some View {
        let lead = side.nations.first ?? -1
        let more = max(0, side.nations.count - 1)
        let mark = Circle().fill(tint(lead)).frame(width: 8, height: 8).accessibilityHidden(true)
        return VStack(alignment: trailing ? .trailing : .leading, spacing: 4) {
            HStack(spacing: 5) {
                if !trailing { mark }
                Text(title + (more > 0 ? " · 另 \(more) 国" : ""))
                    .font(Theme.label).foregroundStyle(Theme.ink2)
                if trailing { mark }
            }
            Text(name(lead)).font(Theme.body).foregroundStyle(Theme.ink)
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            Text("\(side.troops.formatted()) 人")
                .font(Theme.numeral(22)).foregroundStyle(Theme.ink).monospacedDigit()
            if let loss {
                troopLine(title + "已损", loss)
                    .foregroundStyle(loss > 0 ? Theme.danger : Theme.ink2)
            }
            if front.contactCount > 0 {
                troopLine("接战", side.engagedTroops).foregroundStyle(Theme.ink2)
            }
        }
        .multilineTextAlignment(trailing ? .trailing : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var exchange: some View {
        if let siege {
            Text("城防余 \(Int((siege.progress * 100).rounded()))%")
                .font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
        }
        if let losses {
            Text("在场各军交手损失 · 第 \(losses.start) 至 \(losses.day) 日已录 \(losses.contacts) 组")
                .font(Theme.label).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        } else if front.contactCount > 0 {
            Text("双方交手损失待报").font(Theme.label).foregroundStyle(Theme.ink2)
        }
        if let refreshReport, front.contactCount > 0 || losses != nil {
            Button(action: refreshReport) {
                Text("更新战报").font(Theme.body).foregroundStyle(Theme.tealInk)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
        }
    }

    private var engagementNotes: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            if let war = front.war {
                let since = front.elapsedWarDays.map { $0 == 0 ? "今日开战" : "开战已过 \($0) 日" } ?? "开战日期待核"
                Text("\(since) · 战争攻方 \(name(war.attacker)) · 战争守方 \(name(war.defender))")
            }
            if let share = front.engagedShare {
                let percent = Int((share * 100).rounded())
                Text("接战兵力比 · \(leftTitle) \(percent)% / \(rightTitle) \(100 - percent)%")
            }
            Text("兵力仅计在场野战军，城防守军、在途和撤离部队不计入。")
            if losses != nil {
                Text("只统计双方都留有记录的交锋。已离场军团、其他战线和城防损失不在其中。")
            }
        }
        .font(Theme.label).foregroundStyle(Theme.ink2)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func movements(_ side: Side) -> String {
        var parts = ["\(side.present.count) 军在场"]
        if !side.incoming.isEmpty { parts.append("\(side.incoming.count) 军在途") }
        if !side.withdrawing.isEmpty { parts.append("\(side.withdrawing.count) 军撤离") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var comparison: some View {
        if let share = front.leftShare {
            let percent = Int((share * 100).rounded())
            VStack(alignment: .leading, spacing: 6) {
                Text("在场野战军 · \(leftTitle) \(percent)% / \(rightTitle) \(100 - percent)%")
                    .font(Theme.label).foregroundStyle(Theme.ink).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                GeometryReader { geo in
                    let width = geo.size.width * CGFloat(share)
                    HStack(spacing: 0) {
                        Rectangle().fill(tint(front.left.nations.first ?? -1)).frame(width: width)
                        Rectangle().fill(tint(front.right.nations.first ?? -1)).frame(width: max(0, geo.size.width - width))
                    }
                    .overlay(alignment: .leading) {
                        if share > 0, share < 1 {
                            Rectangle().fill(Theme.paper).frame(width: 1).offset(x: max(0, width - 0.5))
                        }
                    }
                    .clipShape(Capsule(style: .continuous))
                }
                .frame(height: 6).accessibilityHidden(true)
            }
        } else {
            Text("双方均无在场野战军。").font(Theme.label).foregroundStyle(Theme.ink2)
        }
    }

    private func coalition(_ side: Side) -> String? {
        guard let war = front.war, let lead = side.nations.first else { return nil }
        let attack = war.participants.first { $0.nation == war.attacker }?.side
        let defense = war.participants.first { $0.nation == war.defender }?.side
        guard let role = war.participants.first(where: { $0.nation == lead })?.side,
              attack != defense, role == attack || role == defense else { return nil }
        let disputed = Set(war.participants.filter { $0.side != role }.map(\.nation))
        let others = Set(war.participants.lazy.filter { $0.side == role && $0.nation >= 0 }.map(\.nation))
            .subtracting(disputed).subtracting(side.nations)
        guard !others.isEmpty else { return nil }
        return "同方其他参战国 · " + others.sorted().map(name).joined(separator: "、")
    }

    private func roster(_ side: Side, title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(title) · \(side.nations.map(name).joined(separator: "、"))")
                .font(Theme.section).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Text(movements(side)).font(Theme.label).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            if let pressure = ContactPressure.summary(encircled: side.encircledCount, cutSupply: side.cutSupplyCount) {
                Text(pressure).font(Theme.label).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let others = coalition(side) {
                Text(others).font(Theme.label).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if side.present.isEmpty {
                Text("无在场野战军").font(Theme.label).foregroundStyle(Theme.ink2)
            }
            ForEach(side.roster(engagedOnly: filteringContact)) { a in
                armyRow(a, action: side.engagedIDs.contains(a.id) ? "接战" : activity(a))
            }
            if !filteringContact {
                excluded(side.incoming, label: "在途", action: "尚未抵达")
                excluded(side.withdrawing, label: "撤离", action: "正在撤离")
            }
        }
    }

    @ViewBuilder private func excluded(_ rows: [GameState.Army], label: String, action: String) -> some View {
        if !rows.isEmpty {
            Text("\(label) \(rows.count) 支 · \(rows.reduce(0) { $0 + $1.troops }.formatted()) 人 · 未计入")
                .font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            ForEach(rows) { a in armyRow(a, action: action) }
        }
    }

    private func activity(_ a: GameState.Army) -> String {
        if a.status == "fighting" { return "未与本线对手接战" }
        if a.status == "sieging" { return "围城" }
        if a.reorganizing == true { return "整编" }
        if a.travel == "blocked" { return "受阻" }
        return a.travel == "moving" ? "行军" : "驻扎"
    }

    private func opponentTitle(_ foe: ProvinceBattleSnapshot.Opponent) -> String {
        let unit = foe.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(name(foe.nation))·\(unit.isEmpty ? "军团" : unit)"
    }

    private func resolvedOpponentArmy(_ foe: ProvinceBattleSnapshot.Opponent, opposing army: GameState.Army) -> GameState.Army? {
        guard !foe.id.isEmpty, foe.id != army.id, foe.nation != army.nation else { return nil }
        // Only scan the side this opponent belongs to. The snapshot already
        // removes duplicate IDs, withdrawn units and boarded armies.
        let side = front.left.engagedIDs.contains(foe.id) ? front.left : front.right
        guard side.engagedIDs.contains(foe.id) else { return nil }
        return side.present.first { $0.id == foe.id && $0.nation == foe.nation }
    }

    @ViewBuilder
    private func opponentRow(_ foe: ProvinceBattleSnapshot.Opponent, from army: GameState.Army) -> some View {
        let target = openArmy == nil ? nil : resolvedOpponentArmy(foe, opposing: army)
        let rowContent = HStack(alignment: .center, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(tint(foe.nation))
                .frame(width: 6, height: target != nil ? 16 : 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(opponentTitle(foe))
                    .font(Theme.label)
                    .foregroundStyle(Theme.ink)
                if let target {
                    Text("\(target.troops.formatted()) 人")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit()
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if openArmy != nil, target != nil {
                InkIcon(glyph: .chevronRight, size: 13, weight: 1.7)
                    .foregroundStyle(Theme.tealInk)
            }
        }
        if let openArmy, let target {
            Button { openArmy(target) } label: {
                rowContent
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityLabel(opponentTitle(foe))
            .accessibilityValue("\(target.troops.formatted()) 人")
            .accessibilityHint("查看交手军团详情")
            .accessibilityIdentifier("battle.opponent.\(army.id).\(foe.id)")
        } else {
            rowContent
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func armyRow(_ army: GameState.Army, action: String) -> some View {
        let foes = front.opponents[army.id] ?? []
        let opponentKey = OpponentKey(frontID: front.id, armyID: army.id)
        let canCollapseOpponents = foes.count > Self.collapsedOpponentLimit
        let foesExpanded = canCollapseOpponents && expandedOpponents.contains(opponentKey)
        Rectangle().fill(Theme.hairline).frame(height: 1)
        VStack(alignment: .leading, spacing: 0) {
            if let openArmy {
                Button { openArmy(army) } label: {
                    armyLabel(army, action: action, foes: foes, foesExpanded: foesExpanded)
                }
                .buttonStyle(.giltRow)
                .accessibilityHint("在地图定位并查看军团详情")
            } else {
                armyLabel(army, action: action, foes: foes, foesExpanded: foesExpanded)
            }
            if canCollapseOpponents {
                opponentsDisclosure(army: army, foes: foes, key: opponentKey, isExpanded: foesExpanded)
            }
        }
    }

    private func opponentsDisclosure(
        army: GameState.Army,
        foes: [ProvinceBattleSnapshot.Opponent],
        key: OpponentKey,
        isExpanded: Bool
    ) -> some View {
        let remaining = max(0, foes.count - Self.collapsedOpponentLimit)
        let leadInset: CGFloat = typeSize >= .xxLarge ? 0 : 42
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                GameFeel.shared.tap()
                withAnimation(reduced ? nil : Motion.fade) {
                    if isExpanded {
                        expandedOpponents.remove(key)
                    } else {
                        expandedOpponents.insert(key)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(isExpanded ? "收起完整对手（共 \(foes.count) 支）" : "展开其余 \(remaining) 支对手 · 共 \(foes.count) 支")
                        .font(Theme.label)
                        .monospacedDigit()
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    InkIcon(glyph: .chevronDown, size: 13, weight: 1.75)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .foregroundStyle(Theme.tealInk)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityLabel(isExpanded ? "收起\(army.name)的完整交手对手" : "展开\(army.name)的全部 \(foes.count) 支交手对手")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityIdentifier("battle.opponents.toggle.\(army.id)")

            if isExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(foes.enumerated()), id: \.element.id) { index, foe in
                        if index > 0 {
                            Rectangle().fill(Theme.hairline).frame(height: 1)
                                .padding(.horizontal, 10)
                        }
                        opponentRow(foe, from: army)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
                .background(
                    Theme.paper.opacity(0.68),
                    in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                )
                .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 0.75)
                )
                .padding(.bottom, 4)
                .transition(.opacity)
            }
        }
        .padding(.leading, leadInset)
    }

    private func armyLabel(
        _ a: GameState.Army,
        action: String,
        foes: [ProvinceBattleSnapshot.Opponent],
        foesExpanded: Bool
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            UnitMark(unit: a.unit, color: tint(a.nation)).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 4) {
                let people = Text("\(a.troops.formatted()) 人").font(Theme.body).monospacedDigit()
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(a.name).font(Theme.body).fixedSize()
                        Spacer(minLength: 0)
                        people.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.name).font(Theme.body)
                        people
                    }
                }
                .foregroundStyle(Theme.ink)
                Text("\(name(a.nation)) · \(Names.unit[a.unit] ?? a.unit) · \(action)")
                    .font(Theme.label).foregroundStyle(Theme.ink2)
                if let command = ProvinceExchangeReport.command(of: a) {
                    Text(command).font(Theme.label).foregroundStyle(Theme.ink)
                }
                if let recorded = losses?.byArmy[a.id] {
                    troopLine("本役已录损失", recorded).foregroundStyle(Theme.ink2)
                }
                if !foes.isEmpty {
                    let summary: String = {
                        if foesExpanded {
                            return "交手 · 共 \(foes.count) 支对手"
                        }
                        if foes.count > Self.collapsedOpponentLimit {
                            let preview = foes.prefix(Self.collapsedOpponentLimit).map(opponentTitle).joined(separator: "、")
                            return "交手 · \(preview) 等共 \(foes.count) 支"
                        }
                        return "交手 · " + foes.map(opponentTitle).joined(separator: "、")
                    }()
                    Text(summary)
                        .font(Theme.label).foregroundStyle(Theme.ink).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                let morale = Text("士气 \(a.morale)/100")
                let supply = Text("补给 \(a.supplies)/100")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        morale.fixedSize()
                        supply.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        morale
                        supply
                    }
                }
                .font(Theme.label).foregroundStyle(Theme.ink).monospacedDigit()
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if openArmy != nil {
                InkIcon(glyph: .chevronRight, size: 14, weight: 1.75).foregroundStyle(Theme.tealInk)
                    .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 4).frame(minHeight: 56).contentShape(Rectangle())
    }
}

/// 战报仅定位当下，不用最接近的历史帧冒充战报日。原面板、选择与推演状态始终保留。
@MainActor struct BattleMapVisit {
    let id = UUID()
    private let world: UUID
    private let epoch: Int
    private let province: Int
    private let camera: MapCamera
    private let original: PresentationDetent
    private let side: Bool
    private let touch: Double
    private let requests: [UUID?]
    private let selected: Int?
    private let army: String?
    private let fleet: String?
    private let group: [String]

    private static func navigation(_ c: MapController) -> [UUID?] {
        [c.spotlight?.id, c.focus?.id, c.focusNation?.id, c.focusPoint?.id, c.panAboveSheet?.id,
         c.orientationRequest?.id, c.zoomRequest?.id, c.resetRequest, c.unrollRequest]
    }

    private static func available(_ model: GameModel, _ world: UUID, _ epoch: Int) -> Bool {
        let c = model.controller
        return model.worldID == world && model.worldEpoch == epoch && model.phase == .playing
            && c.activeWorldID == world && c.sheetOpen && !c.modalOpen && !c.replayLocked
            && !model.replayActive && model.replayReturnPoint == nil && c.replayCameraReturn == nil
    }

    init?(model: GameModel, world: UUID, epoch: Int, province: Int,
          detent: (Int, PresentationDetent?) -> PresentationDetent?) {
        let c = model.controller
        guard Self.available(model, world, epoch), let map = model.map,
              map.meta.provinces.indices.contains(province), let before = detent(province, nil),
              let pose = c.renderer?()?.camera, pose.isValid else { return nil }
        let place = map.meta.provinces[province]
        guard place.x.isFinite, place.y.isFinite else { return nil }
        self.world = world
        self.epoch = epoch
        self.province = province
        original = before
        side = c.sheetTrailingFraction > 0.05
        camera = pose
        touch = c.lastUserTouchTime
        selected = c.selectedProvince
        army = c.selectedArmyId
        fleet = c.selectedFleetId
        group = c.groupArmyIds
        if !side {
            guard detent(province, GameView.lowDetent) == GameView.lowDetent else { return nil }
        }
        c.showPlace(x: Double(place.x), y: Double(place.y))
        requests = Self.navigation(c)
        c.flushSync()
    }

    func restore(_ model: GameModel, detent: (Int, PresentationDetent?) -> PresentationDetent?) -> Bool {
        let c = model.controller
        guard Self.available(model, world, epoch), !c.sheetCoversMap,
              detent(province, nil) == (side ? original : GameView.lowDetent),
              (c.sheetTrailingFraction > 0.05) == side, c.lastUserTouchTime == touch,
              Self.navigation(c) == requests, selected == c.selectedProvince,
              army == c.selectedArmyId, fleet == c.selectedFleetId, group == c.groupArmyIds,
              c.renderer?()?.camera.isValid == true else { return false }
        // Reuse the renderer's existing exact-pose return. Never leave a deferred
        // request that could overwrite a later gesture or another sheet's flight.
        c.replayCameraReturn = (world, camera)
        c.flushSync()
        guard c.replayCameraReturn == nil else {
            c.replayCameraReturn = nil
            return false
        }
        if !side { _ = detent(province, original) }
        return true
    }
}

/// Province events lack a war identifier. Keep them outside any particular
/// side's roster. Closed campaigns only use archived figures, never today's army.
struct ProvinceBattleRecords: View {
    private struct Scope: Equatable {
        let world: UUID
        let epoch: Int
        let province: Int
    }

    let reading: ProvinceBattleSnapshot
    let records: [ProvinceInfo.CampaignRecord]
    let model: GameModel
    let world: UUID
    let epoch: Int
    let openArmy: (Int) -> Void
    let locate: (UUID, Int) -> Void
    let visiting: Bool
    @State private var expanded = false
    @State private var showAllNews = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var recent: [(day: Int, text: String)] {
        let events = reading.events.map { (day: $0.day, text: $0.text) }
        let exits = reading.removals.map { (day: $0.day, text: "\($0.name)在交战中覆灭") }
        return (events + exits).sorted { $0.day > $1.day }
    }

    private func resetRecordsState() {
        expanded = ShotTour.on && ShotTour.inspectingRecord
        showAllNews = false
    }

    var body: some View {
        let news = recent
        let archive = records.filter { $0.start >= 0 && $0.start <= $0.end && $0.end <= reading.day }
            .sorted { $0.end > $1.end }
        let scope = Scope(world: world, epoch: epoch, province: reading.province)
        Group {
            if !news.isEmpty || !archive.isEmpty {
                Group2 {
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            withAnimation(reduced ? nil : Motion.fade) { expanded.toggle() }
                        } label: {
                            HStack(spacing: 8) {
                                InkIcon(glyph: .chronicle, size: 17).foregroundStyle(Theme.goldDeep)
                                Text("本州战事经过").font(Theme.section).foregroundStyle(Theme.ink)
                                Spacer(minLength: 0)
                                Text(expanded ? "收起" : "展开").font(Theme.label).foregroundStyle(Theme.tealInk)
                                InkIcon(glyph: .chevronDown, size: 14).foregroundStyle(Theme.tealInk)
                                    .rotationEffect(.degrees(expanded ? 180 : 0))
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        .accessibilityValue(expanded ? "已展开" : "已收起")
                        .accessibilityIdentifier("battle.chronicle.toggle")
                        if !expanded {
                            if let last = archive.first, last.end > (news.first?.day ?? -1) {
                                newsLine(last.end, "\(last.title)结案")
                            } else if let latest = news.first {
                                newsLine(latest.day, latest.text)
                            }
                        }
                        if expanded {
                            if !news.isEmpty {
                                Rectangle().fill(Theme.hairline).frame(height: 1)
                                Text("各路军情 · 由近及远").font(Theme.section).foregroundStyle(Theme.ink)
                                ForEach(0..<(showAllNews ? news.count : min(3, news.count)), id: \.self) { i in
                                    newsLine(news[i].day, news[i].text)
                                }
                                if news.count > 3 {
                                    Button {
                                        withAnimation(reduced ? nil : Motion.fade) { showAllNews.toggle() }
                                    } label: {
                                        Text(showAllNews ? "收起军情" : "查看全部 \(news.count) 条军情")
                                            .font(Theme.body).foregroundStyle(Theme.tealInk)
                                            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.giltRow)
                                }
                            }
                            ForEach(archive.indices, id: \.self) { i in
                                let r = archive[i]
                                Rectangle().fill(Theme.hairline).frame(height: 1)
                                Text(r.title).font(Theme.section).foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("第 \(r.start) 日开战 · 第 \(r.end) 日结案")
                                    .font(Theme.label).foregroundStyle(Theme.ink2)
                                Text("曾参战 \(r.armies) 支 · 同时交战峰值 \(r.peak.formatted()) 人")
                                    .font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
                                    .fixedSize(horizontal: false, vertical: true)
                                CampaignTransferRoster(model: model, world: world, epoch: epoch, record: r, openArmy: openArmy)
                                    .id("\(world)/\(epoch)/\(reading.province)/\(r.start)/\(r.end)/\(r.title)")
                            }
                            Button { locate(world, epoch) } label: {
                                HStack(spacing: 6) {
                                    InkIcon(glyph: .locate, size: 16)
                                    Text(visiting ? "已定位战场" : "在当前地图看战场").font(Theme.body)
                                }
                                .foregroundStyle(Theme.tealInk).frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            .disabled(visiting)
                            .accessibilityIdentifier("battle.locateCurrent")
                            Text("定位显示当下的地图。战报按本省交战记录归档，连续三日无交战后结案。")
                                .font(Theme.label).foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .onAppear { if ShotTour.on, ShotTour.inspectingRecord { expanded = true } }
            }
        }
        .onChange(of: scope) { _, _ in resetRecordsState() }
        .onChange(of: reading.day) { before, now in
            if now < before { resetRecordsState() }
        }
        .onChange(of: expanded) { _, open in
            if !open { showAllNews = false }
        }
        .onChange(of: news.count <= 3) { _, compact in
            if compact { showAllNews = false }
        }
    }

    private func newsLine(_ day: Int, _ text: String) -> some View {
        let date = Text("第 \(day) 日").font(Theme.label).monospacedDigit().foregroundStyle(Theme.ink2)
        let event = Text(text).font(Theme.body).foregroundStyle(Theme.ink)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                date.fixedSize()
                event.fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                date
                event
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// The current frame owns the siege and its remaining defence. Only matching
/// details from today may supply an attacker missing from a compact frame.
struct ProvinceSiegeReport {
    let siege: GameState.Siege
    let detail: ProvinceInfo.SiegeInfo?

    init?(state: GameState, province: Int, info: ProvinceInfo?) {
        guard var active = GameState.Siege.active(in: state, province: province) else { return nil }
        var confirmed: ProvinceInfo.SiegeInfo?
        if let info, info.controller == active.nation, info.reportDay == state.day {
            let matches = (info.sieges ?? []).filter { row in
                guard row.maximum.isFinite, row.maximum > 0, row.resistance.isFinite,
                      row.resistance >= 0, row.resistance <= row.maximum,
                      state.nations.indices.contains(row.nation), row.nation != active.nation,
                      active.attacker == nil || row.nation == active.attacker else { return false }
                // The compact frame rounds a fraction to ten-thousandths.
                return abs(row.resistance / row.maximum - active.progress) <= 0.00011
            }
            if matches.count == 1, let hit = matches.first {
                active.attacker = hit.nation
                confirmed = hit
            }
        }
        siege = active
        detail = confirmed
    }
}

/// 战争状态, 城市防御力 / 占领进度 and 生物群系分布 of a province.
struct ProvinceWarView: View {
    let info: ProvinceInfo
    let owner: Int
    let state: GameState?
    let map: WorldMap
    let province: Int
    static let biomeNames = ["海滨", "炎热荒漠", "寒冷荒漠", "稀树草原", "草原", "热带季雨林", "温带森林", "热带雨林", "温带雨林", "针叶林", "苔原", "冰川", "沼泽"]
    var body: some View {
        let enemies = state.flatMap { $0.nations.indices.contains(owner) ? $0.nations[owner].enemies : nil } ?? []
        Group2 {
            Row(label: "战争状态", value: enemies.isEmpty ? "和平中" : "与\(enemies.count)国交战"); Divider2()
            Row(label: "城市防御力", value: "\(Int(info.defense ?? 1)) 级")
            if info.controller == owner, let troops = info.garrison, let cap = info.garrisonMax, cap > 0 {
                Divider2()
                VStack(alignment: .leading, spacing: 5) {
                    Text("城防守军 \(troops.formatted()) / \(cap.formatted()) 人")
                        .font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
                    let when = info.reportDay.map { "第 \($0) 日 · " } ?? ""
                    Text(when + "常备守军独立驻城，不计入在场野战军。")
                        .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            if let state, let report = ProvinceSiegeReport(state: state, province: province, info: info),
               report.siege.nation == owner {
                Divider2()
                let who = report.siege.attacker.flatMap { MilitaryOverview.resolvedNationName($0, state: state, map: map) } ?? "敌军"
                let done = 1 - report.siege.progress
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(who)围城 · 占领进度").font(Theme.body).foregroundStyle(Theme.ink2)
                        Spacer()
                        Text("\(Int((done * 100).rounded()))%").font(Theme.body).foregroundStyle(Theme.seal).monospacedDigit()
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.ink.opacity(0.12))
                            Capsule().fill(Theme.seal).frame(width: g.size.width * CGFloat(done))
                        }
                    }
                    .frame(height: 5)
                    if let s = report.detail, let remaining = Int(exactly: s.resistance.rounded()),
                       let capacity = Int(exactly: s.maximum.rounded()) {
                        Text("城防余 \(remaining)／\(capacity)").font(Theme.caption).foregroundStyle(Theme.ink2)
                    } else {
                        Text("城防剩余 \(Int((report.siege.progress * 100).rounded()))%")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
            }
            let biomes = (info.biomes ?? []).enumerated().filter { $0.element > 0.01 }.sorted { $0.element > $1.element }
            if !biomes.isEmpty {
                Divider2()
                VStack(alignment: .leading, spacing: 6) {
                    Text("生物群系分布").font(Theme.body).foregroundStyle(Theme.ink2)
                    ForEach(biomes, id: \.offset) { b in
                        HStack(spacing: 8) {
                            Text(b.offset < Self.biomeNames.count ? Self.biomeNames[b.offset] : "其他").font(Theme.label).foregroundStyle(Theme.ink).frame(width: 78, alignment: .leading)
                            GeometryReader { g in Capsule().fill(Theme.ink.opacity(0.55)).frame(width: max(2, g.size.width * CGFloat(min(1, b.element)))) }.frame(height: 5)
                            Text("\(Int((b.element * 100).rounded()))%").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
            }
        }
        .padding(.horizontal, 16)
    }
}

/// A small icon for a row or tile by its label, so every page reads at a glance. The first keyword
/// found wins (the more specific ones come first).
enum Glyph {
    static let table: [(String, String)] = [
        // 分页与标签栏（所有 Tab 均完整配图，杜绝同排有图无图割裂）
        ("概览", "doc.text.magnifyingglass"), ("治理", "seal"), ("政令", "seal"), ("疆土", "square.grid.3x3"), ("朝政", "building.columns"), ("军事", "shield.lefthalf.filled"), ("定制", "slider.horizontal.3"), ("自定义", "slider.horizontal.3"),
        ("画面", "map"), ("推演", "speedometer"),
        ("地利", "mountain.2"), ("政区", "square.grid.3x3"), ("军令", "flag"), ("整编", "shield"), ("履历", "book.pages"), ("战绩", "trophy"),
        ("邦交总览", "person.2"), ("遣使", "scroll"), ("外交施令", "scroll"), ("当前战事", "flag.2.crossed"), ("列国战局", "flag.2.crossed"),
        ("全部时间", "clock.arrow.circlepath"), ("重大转折", "flame"), ("可续推", "bookmark"),
        ("通商", "shippingbox"), ("共防", "shield"), ("互不侵犯", "leaf"), ("联姻", "heart"), ("通行", "figure.walk"), ("赠金", "banknote"), ("通牒", "flame"), ("谍报", "eye"),
        ("按人口", "person.3"), ("按城防", "building.2"), ("按州名", "map"),
        ("游戏", "trophy"), ("地图显示", "map"), ("声音与其他", "speaker.wave.2"), ("全部", "square.grid.2x2"), ("交战围城", "flag.2.crossed"), ("战局", "flag.2.crossed"),
        ("亲自指挥", "flag"), ("舰队", "sailboat"), ("排行", "list.number"), ("统计", "chart.bar"), ("纪事", "book.pages"), ("史册", "book.pages"), ("国史", "book.pages"), ("回放", "clock.arrow.circlepath"),
        ("军情", "eye"),
        // 国势与州郡
        ("军略", "flag.2.crossed"), ("守御", "shield.lefthalf.filled"), ("财政", "banknote"), ("民生", "leaf"), ("安定", "house"),
        ("法理", "seal"), ("圣地", "sun.max"), ("海港", "anchor"), ("港口", "anchor"), ("控制度", "shield"), ("军功", "trophy"),
        // 设置、装裱与菜单（所有键均映射至统一手绘 InkGlyph）
        ("国界", "square.grid.3x3"), ("行省边界", "square.grid.2x2"), ("省界", "square.grid.2x2"), ("航线", "ferry"), ("经纬线", "map"),
        ("城市名称", "book.closed"), ("城市图标", "building.2"), ("国名", "book.closed"), ("全称", "book.closed"), ("大小", "eye"),
        ("羊皮纸", "photo.artframe"), ("卷轴", "scroll"), ("装裱", "photo.artframe"), ("光影", "sun.max"), ("舆图", "map"), ("晕染", "paintbrush"),
        ("浮印", "seal"), ("传报", "scroll"), ("飘字", "flame"), ("波浪", "water.waves"), ("海色", "water.waves"),
        ("地貌", "mountain.2"), ("植被", "leaf"), ("山脉", "mountain.2"), ("河流", "water.waves"), ("海洋", "water.waves"), ("海岸", "water.waves"), ("暗边", "eye"),
        ("颜色", "paintpalette"), ("国色", "paintpalette"), ("浓度", "drop"),
        ("音乐", "music.note"), ("音效", "speaker.wave.2"), ("音量", "speaker.wave.2"), ("声音", "speaker.wave.2"), ("震动", "speaker.wave.2"), ("触感", "speaker.wave.2"),
        ("粒子", "flame"), ("特效", "flame"), ("电脑", "arrow.left.arrow.right"), ("远程", "arrow.left.arrow.right"),
        ("帧率", "speedometer"), ("流畅", "speedometer"), ("画质", "photo"), ("分辨率", "photo"), ("降温", "speedometer"), ("发热", "speedometer"), ("耗时", "calendar"), ("调试", "gearshape"),
        ("自动存档", "clock.arrow.circlepath"), ("存档", "bookmark"), ("暂停", "pause"), ("开场", "photo.artframe"), ("镜头", "eye"), ("动画", "sparkles"),
        ("箭头", "arrow.up.right"), ("军旗", "flag"), ("军队图标", "shield"), ("显示军队", "eye"), ("兵力数字", "list.number"),
        ("战争期限", "calendar"), ("间隔", "calendar"), ("频率", "speedometer"), ("烈度", "flame"), ("速度", "speedometer"), ("规模", "shield"), ("造舰", "sailboat"), ("事件", "book.pages"),
        ("停止", "leaf"), ("解除", "person.2"), ("自主结盟", "person.2"), ("允许", "checkmark.seal"), ("附庸叛变", "crown"), ("自动", "gearshape.2"),
        ("外交", "scroll"), ("同盟", "person.2"), ("附庸", "crown"), ("停战", "hand.raised"), ("条约", "doc.text"), ("宣战", "flag.2.crossed"), ("战争", "flag.2.crossed"),
        ("叛乱", "flame"), ("内战", "flame"), ("天灾", "flame"), ("家族", "person.3"), ("世家", "person.3"), ("继承", "person"), ("君主", "crown"), ("年龄", "calendar"), ("纪年", "calendar"),
        ("都城", "star"), ("性格", "person"), ("好战", "bolt"), ("生计", "leaf"), ("国家", "flag"), ("州", "map"), ("省", "map"), ("种子", "dice"),
        ("疆域", "map"), ("现存", "flag"), ("人口上限", "person.3.sequence"), ("人口", "person.3"), ("信徒", "person.3"),
        ("战役", "flag.2.crossed"), ("参战", "flag.2.crossed"), ("歼灭", "scope"), ("折损", "shield"),
        ("战争状态", "exclamationmark.shield"), ("交战", "exclamationmark.shield"), ("城市防御", "building.2"), ("城防", "building.2"),
        ("兵力", "shield.lefthalf.filled"), ("满编", "shield.lefthalf.filled"), ("军队", "shield.lefthalf.filled"), ("编制", "flag"), ("驻军", "shield"),
        ("士气", "flame"), ("粮", "leaf"), ("补给", "leaf"),
        ("国库", "banknote"), ("月入", "banknote"), ("收入", "banknote"), ("金", "banknote"), ("财", "banknote"), ("增收", "banknote"),
        ("国运", "sparkles"), ("施政", "building.columns"), ("地方官", "person"), ("国策", "scroll"), ("党派", "building.columns"),
        ("政体", "building.columns"), ("文化", "book.closed"), ("宗教", "sun.max"), ("统帅", "person"), ("将领", "person"),
        ("州郡", "map"), ("行省", "map"), ("领土", "map"), ("区域", "square.grid.3x3"), ("特产", "shippingbox"),
        ("当前状态", "figure.walk"), ("征召", "house"), ("服役", "calendar"), ("首都", "star"), ("笔刷", "paintbrush"), ("强度", "speedometer"), ("柔和", "leaf"), ("目标高", "mountain.2"),
    ]
    static func of(_ label: String) -> String? { table.first { label.contains($0.0) }?.1 }
    /// 全作统一的手绘水墨行标图标：统一朱砂色阶，可选兜底图标保证同类列表中每行严格对齐、绝不出现无图标孤行。
    @ViewBuilder static func icon(_ label: String, size: CGFloat = 14, fallback: InkGlyph? = nil) -> some View {
        if let s = of(label), let g = GameActionLabel.glyph(for: s) {
            InkIcon(glyph: g, size: size + 2, weight: 1.65)
                .foregroundStyle(Theme.ink.opacity(0.78)).frame(width: size + 8)
        } else if let fallback {
            InkIcon(glyph: fallback, size: size + 2, weight: 1.65)
                .foregroundStyle(Theme.ink.opacity(0.78)).frame(width: size + 8)
        } else if of(label) != nil {
            InkIcon(glyph: .edict, size: size + 2, weight: 1.65)
                .foregroundStyle(Theme.ink.opacity(0.78)).frame(width: size + 8)
        }
    }
}

/// A label with its icon (if one fits), in the label's colour.
struct GlyphLabel: View {
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            if let s = Glyph.of(text) {
                InkIcon(glyph: GameActionLabel.glyph(for: s) ?? .edict, size: 14, weight: 1.6)
                    .foregroundStyle(Theme.ink.opacity(0.76)).frame(width: 16)
            }
            Text(text)
        }
    }
}

/// 宗教: holy book and practices (the original's for the faiths it has; the rest after the faith's own
/// tradition) and its followers across the world.
enum Faith {
    static let catalog: [String: (book: String, practices: [String])] = [
        "catholic": ("圣经", ["祈祷", "礼拜仪式", "圣礼（如洗礼、圣餐）"]),
        "orthodox": ("圣经", ["祈祷", "礼拜仪式", "圣礼（如洗礼、圣餐）"]),
        "protestant": ("圣经", ["祈祷", "礼拜仪式", "圣礼（如洗礼、圣餐）"]),
        "islam": ("古兰经", ["每日五次祈祷（礼拜）", "斋月期间斋戒（斋戒）", "朝觐麦加（朝觐）"]),
        "buddhism": ("三藏（巴利文经典）", ["冥想", "道德生活（五戒）", "学习佛教教义"]),
        "tengri": ("长生天之言", ["天神", "秘传", "与天共鸣"]),
        "norse": ("北地境巅", ["守护神", "不屈信仰", "追逐权力"]),
        "confucian": ("四书五经", ["祭孔释奠", "科举取士", "宗法礼制"]),
        "quanzhen": ("道藏", ["内丹清修", "三教合一", "丛林出家"]),
        "zhengyi": ("正一经", ["符箓斋醮", "天师传承", "驱邪祈福"]),
        "chan": ("六祖坛经", ["参禅打坐", "农禅并重", "顿悟见性"]),
        "pureLand": ("无量寿经", ["念佛往生", "结社修行", "放生积德"]),
        "tiantai": ("妙法莲华经", ["止观双修", "一念三千", "忏法"]),
        "tantric": ("甘珠尔", ["灌顶传法", "活佛转世", "转经朝圣"]),
        "whiteLotus": ("弥勒下生经", ["烧香结社", "弥勒下生", "白莲忏法"]),
        "manichean": ("二宗三际经", ["明暗二宗", "素食戒律", "崇拜光明"]),
        "nestorian": ("圣经（景教译本）", ["十字礼拜", "七日一荐", "医药济世"]),
        "chineseFolk": ("无定典（口传与方志）", ["祭祖", "社稷之祭", "岁时节令"]),
        "daoism": ("道德经", ["斋醮科仪", "内丹修炼", "清静无为"]),
        "shinto": ("古事记", ["参拜神社", "祓禊", "祭礼"]),
        "judaism": ("妥拉", ["守安息日", "饮食洁规", "逾越节"]),
        "hinduism": ("吠陀", ["祭祀", "达摩（法）", "朝圣恒河"]),
        "zoroastrian": ("阿维斯陀", ["圣火崇拜", "善思、善言、善行", "天葬"]),
        "grecoRoman": ("神谱", ["献祭", "神谕", "节庆竞技"]),
        "kemetic": ("亡灵书", ["神庙祭祀", "木乃伊葬仪", "尼罗节庆"]),
        "aztecFaith": ("神历手抄本", ["太阳献祭", "历法祭典", "羽蛇神崇拜"]),
        "incaFaith": ("口传圣歌", ["太阳祭", "祖灵崇拜", "山神供奉"]),
    ]
}

struct FaithCard: View {
    let religion: String
    let state: GameState?
    var map: WorldMap? = nil
    var effect: String? = nil
    var shares: [NationInfo.FaithShare]? = nil
    var body: some View {
        if let f = Faith.catalog[religion] {
            let followers = (state?.nations ?? []).filter { $0.alive && $0.religion == religion }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Names.religion[religion] ?? religion).font(Theme.section).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("圣书《\(f.book)》").font(Theme.label).foregroundStyle(Theme.ink2)
                }
                HStack(spacing: 6) {
                    Text("教规").font(Theme.label).foregroundStyle(Theme.ink2)
                    ForEach(f.practices, id: \.self) { p in
                        Text(p).font(Theme.label).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 9).padding(.vertical, 3.5).background(Theme.paper2, in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).stroke(Theme.line))
                    }
                }
                Text("信徒约 \(Names.wan(followers.reduce(0) { $0 + $1.population })) · 奉行国家 \(followers.count) 个").font(Theme.label).foregroundStyle(Theme.ink2)
                if let effect, !effect.isEmpty { Text("国教之效：" + effect).font(Theme.caption).foregroundStyle(Theme.seal.opacity(0.9)).fixedSize(horizontal: false, vertical: true) }
                // 信仰构成: the realm's provinces by faith, as one bar and its legend.
                if let shares, shares.count > 1 {
                    let total = max(1, shares.reduce(0) { $0 + $1.provinces })
                    GeometryReader { g in
                        HStack(spacing: 1.5) {
                            ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                                Rectangle().fill(s.heresy ? Theme.seal : Theme.goldDeep.opacity(max(0.28, 0.90 - Double(i) * 0.16))).frame(width: max(3, g.size.width * CGFloat(s.provinces) / CGFloat(total)))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    }
                    .frame(height: 6)
                    WrapLayout(spacing: 6) {
                        ForEach(Array(shares.enumerated()), id: \.offset) { _, s in
                            Text("\(s.name) \(s.provinces)州").font(Theme.caption).foregroundStyle(s.heresy ? Theme.seal : Theme.ink2)
                        }
                    }
                }
                // 圣地: the faith's holy province and who holds it now.
                if let map, let h = state?.holy?.first(where: { $0.religion == religion }), map.meta.provinces.indices.contains(h.province) {
                    let owner = state?.owners.indices.contains(h.province) == true ? state!.owners[h.province] : -1
                    HStack(spacing: 6) {
                        PhosphorIcon(glyph: .religion, size: 13, weight: .fill).foregroundStyle(Theme.seal)
                        Text("圣地 \(map.meta.provinces[h.province].name)").font(Theme.label).foregroundStyle(Theme.ink)
                        if owner >= 0, owner < map.meta.nations.count { Text("今属\(map.meta.nations[owner].name)").font(Theme.label).foregroundStyle(Theme.ink2) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
        }
    }
}
