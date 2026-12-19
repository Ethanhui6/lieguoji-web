import SwiftUI
import LieguojiCore

/// A captured map press is immutable. Selector sheets, rotations and moving
/// pointers must not replace it with the province capital or the release point.
struct QuickTarget: Hashable {
    let worldID: UUID
    let epoch: Int
    let province: Int
    let owner: Int
    let world: SIMD2<Double>

    func matches(session: UUID, generation: Int, owners: [Int]) -> Bool {
        worldID == session && epoch == generation && owners.indices.contains(province)
            && owners[province] == owner && world.x.isFinite && world.y.isFinite
    }
}

@MainActor extension QuickTarget {
    init(model: GameModel, province: Int, owner: Int, world: SIMD2<Double>) {
        self.init(worldID: model.worldID, epoch: model.worldEpoch, province: province, owner: owner, world: world)
    }
    func sameWorld(_ model: GameModel) -> Bool { model.worldID == worldID && model.worldEpoch == epoch }
    func matches(_ model: GameModel) -> Bool {
        guard let state = model.state, !model.controller.replayLocked else { return false }
        return matches(session: model.worldID, generation: model.worldEpoch, owners: state.owners)
    }
}

/// Capture identities, never array offsets. Check the entire eligible set
/// again at dispatch, including newly arrived, lost and duplicate identities.
struct QuickRoster {
    let owner: Int
    let ids: Set<String>

    private static func eligible(_ a: GameState.Army, _ owner: Int) -> Bool {
        a.nation == owner && a.troops > 0 && a.status != "destroyed" && !a.id.isEmpty
    }
    // clearArmies acts on the whole province, including foreign troops. A
    // confirmation must not accidentally include a newly arrived contingent.
    static func localForces(_ state: GameState, in province: Int) -> [String: Int]? {
        var forces: [String: Int] = [:]
        for a in state.armies where a.province == province && a.troops > 0 && a.status != "destroyed" {
            guard !a.id.isEmpty, forces.updateValue(a.nation, forKey: a.id) == nil else { return nil }
        }
        return forces.isEmpty ? nil : forces
    }
    init?(_ state: GameState, owner: Int) {
        guard state.nations.indices.contains(owner), state.nations[owner].alive else { return nil }
        var roster = Set<String>()
        for a in state.armies where Self.eligible(a, owner) {
            guard roster.insert(a.id).inserted else { return nil }
        }
        // The engine receives IDs. A conflicting row (even a dead or enemy
        // record) makes the recipient ambiguous, regardless of array order.
        guard !roster.isEmpty, !state.armies.contains(where: {
            roster.contains($0.id) && !Self.eligible($0, owner)
        }) else { return nil }
        self.owner = owner
        ids = roster
    }
    func resolve(_ live: GameState) -> [Int]? {
        guard live.nations.indices.contains(owner), live.nations[owner].alive else { return nil }
        var missing = ids, result: [Int] = []
        for (i, a) in live.armies.enumerated() {
            guard Self.eligible(a, owner) else {
                if ids.contains(a.id) { return nil }
                continue
            }
            guard missing.remove(a.id) != nil else { return nil }
            result.append(i)
        }
        return missing.isEmpty ? result : nil
    }
}

/// 水面、无主地和州郡共用一份标注表单，始终写入手指按下处。
struct QuickMapLabelEditor: View {
    let model: GameModel
    let worldID: UUID
    let epoch: Int
    let point: SIMD2<Double>
    let name: String
    let saved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool
    @State private var text = ""
    @State private var saving = false
    @State private var failure: String?

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var current: Bool {
        model.worldID == worldID && model.worldEpoch == epoch && !model.controller.replayLocked && !model.replayActive
    }

    private func save() {
        let value = trimmed
        guard !saving, !value.isEmpty else { return }
        guard current, point.x.isFinite, point.y.isFinite else { dismiss(); return }
        saving = true
        failure = nil
        Task { @MainActor in
            defer { saving = false }
            guard current else { dismiss(); return }
            let error = await model.setMapLabel(id: -1, text: value, x: point.x, y: point.y,
                                                size: 28, color: NationSheet.hex(Theme.ink), angle: 0)
            guard current else { dismiss(); return }
            GameFeel.shared.notify(error == nil ? .success : .error)
            if let error {
                failure = error.isEmpty ? "标注未保存，请稍后重试。" : error
            } else {
                saved(value)
                dismiss()
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "添加地图标注", subtitle: name + " · 原长按位置", seal: "记")
                SectionLabel("标注文字")
                Group2 {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("写在地图上的文字", text: $text)
                            .paperField().focused($typing).submitLabel(.done).onSubmit(save)
                            .accessibilityIdentifier("quick.label.text")
                        if let failure {
                            Text(failure).font(Theme.body).foregroundStyle(Theme.seal)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: 12) {
                            Button { dismiss() } label: { SecondaryLabel(title: "取消", symbol: "xmark") }
                            Button(action: save) {
                                PrimaryLabel(title: saving ? "保存中" : "保存标注", symbol: "checkmark")
                            }
                            .disabled(trimmed.isEmpty)
                            .accessibilityIdentifier("quick.label.save")
                        }
                        .buttonStyle(.giltStandard)
                    }
                    .padding(14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .onAppear { typing = true }
    }
}

struct ProvinceQuickSheet: View {
    @ObservedObject var model: GameModel
    let province: Int
    let world: SIMD2<Double>
    let canDeploy: Bool
    var openProvince: () -> Void = {}
    let openNearbySeat: (Int) -> Void
    var openNation: (Int) -> Void = { _ in }
    var openArmy: (Int) -> Void = { _ in }
    var close: () -> Void = {}

    private struct Choice: Identifiable { let id = UUID(); let title: String; let items: [(String, () -> Void)] }
    private enum NationAction: String, Identifiable {
        case army, grant, region, war, restore, annex, vassal, ally, gift
        var id: String { rawValue }
        func allows(_ n: Int, alive: Bool, owner: Int) -> Bool {
            switch self {
            case .restore: return !alive
            case .army: return alive
            default: return alive && n != owner
            }
        }
    }
    @Environment(\.dynamicTypeSize) private var textSize
    private struct Selection {
        let source: QuickTarget
        let run: () -> Void
    }
    @State private var afterPicker: Selection?
    @State private var pressed: QuickTarget?
    @State private var marking = false
    @State private var busy = false
    @State private var loading = true
    @State private var loadID = UUID()
    @State private var regionSize = 6

    @State private var info: ProvinceInfo?
    @State private var flash: String?
    @State private var count = 3
    @State private var size = 6
    @State private var population = 10_000.0
    @State private var grain = 0.0
    @State private var armyNation = -1
    @State private var choice: Choice?
    @State private var picking: NationAction?
    @State private var target = -1
    @State private var defense = 1
    /// 6 大高频专业分组（记住上次停的那一类）。
    enum QuickTab: String, CaseIterable {
        case army = "三军"
        case land = "疆域"
        case diplomacy = "外交"
        case revolt = "叛乱"
        case people = "民生"
        case destiny = "天命"

        var glyph: PhosphorGlyph {
            switch self {
            case .army: return .military
            case .land: return .region
            case .diplomacy: return .diplomacy
            case .revolt: return .fire
            case .people: return .economy
            case .destiny: return .magicWand
            }
        }
    }
    @AppStorage("quick.tab.v2") private var tabRaw = QuickTab.army.rawValue
    private var tab: QuickTab { QuickTab(rawValue: tabRaw) ?? .army }
    /// 不可撤回的一键操作先问一次。
    private struct Confirm {
        let title: String
        let verb: String
        let selection: Selection
    }
    @State private var confirm: Confirm?

    private func report(_ error: String?, _ success: String) {
        if let error { flash = error.isEmpty ? "指令未执行，请稍后重试。" : error }
        else { flash = success }
        GameFeel.shared.notify(error == nil ? .success : .error)
    }

    private func ask(_ title: String, verb: String, _ run: @escaping () -> Void) {
        guard !busy, confirm == nil, let source = pressed, source.matches(model) else { return }
        confirm = Confirm(title: title, verb: verb, selection: Selection(source: source, run: run))
    }

    // Dismissal and confirmation can arrive after another world or county
    // became active. Never rebind an older choice to the current touch.
    private func dispatch(_ selection: Selection) {
        guard !busy, selection.source == pressed, selection.source.matches(model) else {
            report("世界、落点或州郡归属已变化，请重新长按。", "")
            return
        }
        selection.run()
    }

    private func reload() async {
        guard let source = pressed, source.matches(model) else { return }
        let request = UUID()
        loadID = request
        loading = true
        let next = await model.provinceInfo(province)
        guard request == loadID else { return }
        loading = false
        guard !Task.isCancelled, source == pressed, source.matches(model) else { return }
        info = next
        if let next {
            population = max(10_000, min(20_000_000, Double(next.population)))
            grain = max(0, min(20_000_000, next.grain))
            if let level = next.defense, level.isFinite {
                defense = Int(min(10, max(1, level.rounded())))
            } else { defense = 1 }
        }
    }

    private func act(_ ok: String, _ body: @escaping @MainActor () async -> String?) {
        perform { (await body(), ok) }
    }

    private func perform(_ body: @escaping @MainActor () async -> (String?, String)) {
        guard !busy else { return }
        guard let source = pressed, source.matches(model) else {
            report("世界或州郡归属已变化，请重新长按。", "")
            return
        }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            guard source == pressed, source.matches(model) else {
                report("州郡归属已变化，指令已取消。", "")
                return
            }
            let (error, ok) = await body()
            guard source.sameWorld(model) else { return }
            report(error, ok)
            await reload()
        }
    }

    private func option(_ title: String, _ ok: String, _ body: @escaping @MainActor () async -> String?) -> (String, () -> Void) {
        (title, { act(ok, body) })
    }

    private func rise(_ kind: String?, label: String) {
        let n = size
        ask("发动\(label)？预计波及至多 \(n) 州。", verb: "起事") {
            act("已发起\(label)") { await model.greatRebellion(province, size: n, kind: kind) }
        }
    }

    private func finishPicker() {
        guard let selection = afterPicker else { return }
        afterPicker = nil
        dispatch(selection)
    }

    private func actionGrid<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let width: CGFloat = textSize.isAccessibilitySize ? 230 : (textSize >= .xxLarge ? 130 : 102)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 8)], spacing: 8) { content() }
    }

    private func field(_ title: String, value: Binding<Double>, _ range: ClosedRange<Double>,
                       step: Double = 1, text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(title).font(Theme.body).foregroundStyle(Theme.ink2)
                Spacer(minLength: 0)
                Text(text).font(Theme.numeral(16)).foregroundStyle(Theme.ink)
            }
            PaperTrack(value: value, range: range, step: step, onEditingChanged: nil)
                .frame(minHeight: GiltTokens.Space.minTouch)
                .accessibilityLabel(title).accessibilityValue(text)
                .accessibilityAdjustableAction { direction in
                    let delta = direction == .increment ? step : -step
                    value.wrappedValue = min(range.upperBound, max(range.lowerBound, value.wrappedValue + delta))
                }
        }
    }

    private var tabs: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: textSize.isAccessibilitySize ? 2 : 3)
        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(QuickTab.allCases, id: \.rawValue) { section in
                let active = tab == section
                Button { tabRaw = section.rawValue } label: {
                    HStack(spacing: 6) {
                        PhosphorIcon(glyph: section.glyph, size: 16, weight: active ? .fill : .light)
                        Text(section.rawValue).font(Theme.kai(15))
                    }
                    .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                    .background(active ? Theme.mark : Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    var body: some View {
        if let map = model.map, let state = model.state, map.meta.provinces.indices.contains(province) {
            let p = map.meta.provinces[province]
            let owner = state.owners.indices.contains(province) ? state.owners[province] : -1
            let nation = map.meta.nations.indices.contains(owner) ? map.meta.nations[owner] : nil
            let source = QuickTarget(model: model, province: province, owner: owner, world: world)
            let here = state.armies.filter { $0.province == province && $0.troops > 0 && $0.status != "destroyed" }
            let totalTroops = here.reduce(0) { $0 + $1.troops }
            let isCapital = nation.map { map.meta.cities.indices.contains($0.capital) && map.meta.cities[$0.capital].province == province } ?? false
            let isModernEra = ["ww1", "ww2", "modern"].contains(state.historicalEra ?? "")

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(
                        title: p.name,
                        subtitle: [nation?.name ?? "无主之地", isCapital ? "都城" : nil, Names.terrain[p.terrain] ?? p.terrain].compactMap { $0 }.joined(separator: " · "),
                        color: nation.map { Names.color($0.color) } ?? Theme.tealInk,
                        seal: "令"
                    )

                    if pressed?.sameWorld(model) != false {
                        SeatLocatorRow(model: model, province: province, open: openNearbySeat)
                    }

                    FolioCard(accent: nation.map { Names.color($0.color) } ?? Theme.gold, padding: 12) {
                        VStack(spacing: 10) {
                            let minimum: CGFloat = textSize >= .xxLarge ? 172 : 116
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 8)], spacing: 8) {
                                FolioMetricPill(label: "本州军团", value: here.isEmpty ? "暂无" : "\(here.count)军·\(Names.wan(totalTroops))", glyph: .military, tint: Theme.tealInk)
                                FolioMetricPill(label: "城防等级", value: info?.defense == nil ? "—" : "\(defense) 级", glyph: .fortress, tint: Theme.ink)
                                FolioMetricPill(label: "户籍人口", value: info.map { Names.wan($0.population) } ?? "—", glyph: .users, tint: Theme.ink)
                                FolioMetricPill(label: "地方存粮", value: info.flatMap { Int(exactly: $0.grain.rounded(.towardZero)) }.map { Names.wan($0) } ?? "—", glyph: .goods, tint: Theme.jade)
                            }
                            if info == nil {
                                if loading {
                                    Text("正在读取州郡…").font(Theme.body).foregroundStyle(Theme.ink2)
                                } else {
                                    Button("读取失败，轻点重试") { Task { await reload() } }
                                        .buttonStyle(.giltStandard)
                                }
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 8)], spacing: 8) {
                                EditorialTactileButton(title: "州郡详览", icon: .region, compact: true, fullWidth: true) { openProvince() }
                                if owner >= 0 {
                                    EditorialTactileButton(title: "国政朝堂", icon: .nation, accent: true, compact: true, fullWidth: true) { openNation(owner) }
                                }
                                EditorialTactileButton(title: "在此标注", icon: .flag, compact: true, fullWidth: true) { marking = true }
                                ProvincePlaceButton(model: model, target: pressed ?? source, name: p.name, canDeploy: canDeploy)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)

                    tabs

                    Group {
                        switch tab {
                        case .army:
                            armySection(map: map, state: state, p: p, owner: owner, nation: nation)
                        case .land:
                            landSection(map: map, state: state, p: p, owner: owner)
                        case .diplomacy:
                            diplomacySection(state: state, owner: owner, nation: nation)
                        case .revolt:
                            revoltSection(nation: nation, owner: owner, isModernEra: isModernEra)
                        case .people:
                            peopleSection(state: state, owner: owner)
                        case .destiny:
                            destinySection(state: state, owner: owner, nation: nation, isModernEra: isModernEra)
                        }
                    }
                    .atlasTabTransition(id: tab)
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .disabled(busy)
            .paperToast($flash)
            .gameDialog(
                item: $confirm,
                title: { _ in "确认操作" },
                message: { $0.title },
                seal: "令",
                actions: { request in
                    [.destructive(request.verb) { dispatch(request.selection) }]
                }
            )
            .task(id: source) {
                if let previous = pressed, previous != source {
                    marking = false
                    choice = nil
                    picking = nil
                    afterPicker = nil
                    confirm = nil
                    target = -1
                    armyNation = -1
                    info = nil
                    if !previous.sameWorld(model) { close(); return }
                    if !busy { report("州郡归属已变化，请重新核对。", "") }
                }
                pressed = source
                await reload()
            }
            .sheet(isPresented: $marking) {
                QuickMapLabelEditor(model: model, worldID: source.worldID, epoch: source.epoch,
                                    point: source.world, name: p.name) { label in
                    flash = "已在长按处标注“\(label)”"
                }
                .presentationDetents([.medium, .fraction(0.89)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
            }
            .sheet(item: $choice, onDismiss: finishPicker) { menu in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        SheetHeader(title: menu.title, subtitle: menu.items.isEmpty ? "当前没有可选项" : nil, seal: "择")
                        ForEach(Array(menu.items.enumerated()), id: \.offset) { i, item in
                            if i > 0 { Divider2() }
                            Button {
                                guard afterPicker == nil else { return }
                                afterPicker = Selection(source: source, run: item.1)
                                choice = nil
                            } label: {
                                HStack {
                                    Text(item.0).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, Theme.Layout.pageInset).padding(.vertical, 12)
                                .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .safeAreaInset(edge: .bottom) { cancelPicker { choice = nil } }
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
            }
            .sheet(item: $picking, onDismiss: finishPicker) { action in
                nationPicker(action, map: map, state: state, source: source)
                    .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
            }
        }
    }

    private func cancelPicker(_ cancel: @escaping () -> Void) -> some View {
        Button(action: cancel) {
            Text("取消").font(Theme.body).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
        }
        .buttonStyle(.giltRow).background(Theme.paper)
    }

    private func nationPicker(_ action: NationAction, map: WorldMap, state: GameState, source: QuickTarget) -> some View {
        let owner = source.owner
        let pool = state.nations.indices.filter { i in
            map.meta.nations.indices.contains(i) && action.allows(i, alive: state.nations[i].alive, owner: owner)
        }
        let selected = pool.contains(target) ? target : nil
        let selectedName = selected.map { map.meta.nations[$0].name }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: Self.pickTitle(action, action == .region ? regionSize : size),
                            subtitle: pool.isEmpty ? "没有可选的国家" : nil, seal: "择")
                let minimum: CGFloat = textSize >= .xxLarge ? 166 : 126
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 8)], spacing: 8) {
                    ForEach(pool, id: \.self) { n in
                        let nation = map.meta.nations[n]
                        Button { target = n } label: {
                            HStack(spacing: 8) {
                                Circle().fill(Names.color(nation.color)).frame(width: 9, height: 9)
                                Text(nation.name).font(Theme.body).foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                            .background(target == n ? Theme.mark : Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow).accessibilityAddTraits(n == target ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                cancelPicker { picking = nil }.frame(width: 84)
                Button {
                    guard let n = selected, target == n, let name = selectedName, afterPicker == nil else { return }
                    afterPicker = Selection(source: source) { choose(action, owner: owner, n: n, name: name) }
                    picking = nil
                } label: {
                    Text(selectedName.map { "选定\($0)" } ?? "请选择国家")
                        .font(Theme.body).foregroundStyle(selected == nil ? Theme.ink2 : Theme.tealInk)
                        .lineLimit(2).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard).disabled(selected == nil)
            }
            .padding(.horizontal, Theme.Layout.pageInset).padding(.vertical, 6).background(Theme.paper)
        }
    }

    private func choose(_ action: NationAction, owner: Int, n: Int, name: String) {
        let apply = {
            guard let live = model.state, live.nations.indices.contains(n),
                  action.allows(n, alive: live.nations[n].alive, owner: owner) else {
                report("该国状态已变化，请重新选择。", "")
                return
            }
            switch action {
            case .army: armyNation = n
            case .grant: act("已划入\(name)") { await model.grant(province: province, to: n) }
            case .region:
                let count = regionSize
                act("已向\(name)划拨相连州郡") { await model.grantRegion(province, size: count, to: n) }
            case .annex: act("已被\(name)吞并") { await model.annex(owner, by: n) }
            case .vassal: act("已归附\(name)") { await model.makeVassal(owner, of: n) }
            case .ally: act("已与\(name)结盟") { await model.alliance(owner, with: n) }
            case .war: act("已向\(name)宣战") { await model.declareWar(owner, on: n) }
            case .gift: act("已馈赠\(name) 3,000 金") { await model.gift(owner, to: n, gold: 3000) }
            case .restore:
                let count = size
                act("\(name)已复国") { await model.restoreNation(province, nation: n, size: count) }
            }
        }
        let label: String
        switch action {
        case .army: apply(); return
        case .grant: label = "将本州划给\(name)"
        case .region: label = "将至多 \(regionSize) 个相连州郡划给\(name)"
        case .annex: label = "让\(name)吞并本国"
        case .vassal: label = "归附\(name)"
        case .ally: label = "与\(name)结盟"
        case .war: label = "向\(name)宣战"
        case .gift: label = "向\(name)馈赠 3,000 金"
        case .restore: label = "让\(name)在本州复国"
        }
        ask(label + "？", verb: "确认", apply)
    }

    // MARK: - 6 大模块内容视图

    private func orderRoster(_ snapshot: GameState, owner: Int, name: String, defend: Bool) {
        guard let roster = QuickRoster(snapshot, owner: owner) else { report("该国没有可调遣的军团。", ""); return }
        let verb = defend ? "固守" : "来援"
        ask("改派 \(roster.ids.count) 支军队前往\(name)？这会覆盖原有军令。", verb: verb) {
            perform {
                guard let live = model.state, let current = roster.resolve(live) else { return ("军团名册已变化，请重新核对。", "") }
                let result = await model.rts(armies: current, to: province, defend: defend)
                return (result.ok ? nil : result.reason, result.reason)
            }
        }
    }

    @ViewBuilder
    private func armySection(map: WorldMap, state: GameState, p: WorldMeta.Province, owner: Int, nation: WorldMeta.Nation?) -> some View {
        quickSection("整军布防") {
            FolioCard(padding: 13) {
                VStack(spacing: 10) {
                    let selected = armyNation >= 0 ? armyNation : owner
                    HStack(spacing: 8) {
                        PhosphorIcon(glyph: .flag, size: 16, weight: .light).foregroundStyle(Theme.tealInk)
                        Text(map.meta.nations.indices.contains(selected) ? map.meta.nations[selected].name : "未选归属国")
                            .font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button { target = -1; picking = .army } label: {
                            Text("换归属国").font(Theme.body).foregroundStyle(Theme.tealInk)
                                .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow).layoutPriority(1)
                    }
                    if !canDeploy {
                        Text("这里是城港标记，定点放兵请长按本州陆地。也可选择连续布兵。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                    } else if selected != owner || owner < 0 {
                        Text("定点放兵需由本州实控国征募。连续布兵可在所选国家的领地内落子。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    field("集结规模", value: Binding(get: { Double(count) }, set: { count = Int($0) }), 1...30, text: "\(count) 支")
                }
            }
            actionGrid {
                if canDeploy, state.nations.indices.contains(owner), state.nations[owner].alive,
                   armyNation < 0 || armyNation == owner {
                    FolioActionTile(title: "放下军队", glyph: .military, tint: Theme.tealInk) {
                        let n = armyNation >= 0 ? armyNation : owner, c = count
                        guard n >= 0, n == owner, state.nations.indices.contains(n), state.nations[n].alive else {
                            report("请选本州实控国，或使用连续布兵前往所选国领地。", "")
                            return
                        }
                        ask("在\(p.name)最初按下的地点集结 \(c) 支军队？", verb: "集结") {
                            act("\(c) 支军队已集结") {
                                guard let at = pressed, at.matches(model), at.owner == n else { return "落点或实控国已变化，请重新长按。" }
                                let error = await model.addArmy(n, province: at.province, count: c, at: at.world)
                                if error == nil && at.matches(model) {
                                    model.playMuster(nation: n, province: at.province, count: c, at: at.world)
                                }
                                return error
                            }
                        }
                    }
                }
                FolioActionTile(title: "连续布兵", glyph: .brush, tint: Theme.jade) {
                    let n = armyNation >= 0 ? armyNation : owner
                    guard pressed?.matches(model) == true, state.nations.indices.contains(n), state.nations[n].alive else {
                        report("请先选择有效的归属国。", "")
                        return
                    }
                    model.controller.placeCount = count
                    model.controller.placingArmy = true
                    model.controller.paintNation = n
                    close()
                }
                FolioActionTile(title: "遣散本州", glyph: .trash, destructive: true) {
                    guard let roster = QuickRoster.localForces(state, in: province) else {
                        report("本州暂无军队或军团身份不明，请核对名册。", "")
                        return
                    }
                    ask("遣散\(p.name)境内各国全部 \(roster.count) 支军队？", verb: "遣散") {
                        act("本州军队已遣散") {
                            guard let live = model.state, QuickRoster.localForces(live, in: province) == roster else {
                                return "驻军已变化，请重新核对遣散名单。"
                            }
                            return await model.clearArmies(province)
                        }
                    }
                }
                if state.nations.indices.contains(owner), state.nations[owner].alive, state.nations[owner].troops > 0 {
                    FolioActionTile(title: "全军来援", glyph: .march, tint: Theme.tealInk) {
                        orderRoster(state, owner: owner, name: p.name, defend: false)
                    }
                    FolioActionTile(title: "全军固守", glyph: .fortress, tint: Theme.jade) {
                        orderRoster(state, owner: owner, name: p.name, defend: true)
                    }
                }
                FolioActionTile(title: "检阅本州", glyph: .shieldStar, tint: Theme.gold) {
                    let list = state.armies.filter { $0.province == province && $0.troops > 0 && $0.status != "destroyed" }
                    guard !list.isEmpty else { report("本州暂无可检阅的军团。", ""); return }
                    let session = model.worldID, epoch = model.worldEpoch
                    choice = Choice(title: "\(p.name)的驻军", items: list.map { a in
                        ("\(a.name) · \(Names.wan(a.troops))", {
                            guard session == model.worldID, epoch == model.worldEpoch, !a.id.isEmpty,
                                  let current = model.resolveArmy(id: a.id, fallback: nil),
                                  current.army.nation == a.nation, current.army.province == province,
                                  current.army.troops > 0, current.army.status != "destroyed" else {
                                report("本州驻军已变动，请核对最新名册。", "")
                                return
                            }
                            openArmy(current.index)
                        })
                    })
                }
            }
        }
        if owner >= 0 {
            quickSection("军制与强化") {
                actionGrid {
                    FolioActionTile(title: "军事学说", glyph: .compass, tint: Theme.gold) {
                        choice = Choice(title: "切换军事学说", items: MilitaryDoctrines.DoctrineId.allCases.map { doc in
                            let def = MilitaryDoctrines.spec(doc)
                            return option("\(def.name)（\(def.shortTag)）", "学说切换为\(def.name)") { await model.setMilitaryDoctrine(nation: owner, doctrineId: doc.rawValue) }
                        })
                    }
                    FolioActionTile(title: "强兵+150%", glyph: .lightning, tint: Theme.tealInk) {
                        act("该国攻守均 +150%") {
                            guard let at = pressed else { return "请重新长按。" }
                            if let e = await model.setBonus(owner, key: "attack", value: 150) { return e }
                            guard at.matches(model) else { return "归属已变化，未调整防守。" }
                            if let e = await model.setBonus(owner, key: "defense", value: 150) {
                                return "进攻已调整，防守未调整。" + e
                            }
                            return nil
                        }
                    }
                    FolioActionTile(title: "敕封名将", glyph: .crown, tint: Theme.gold) {
                        act("已敕封本国统帅") { await model.nationDecree(owner, kind: "promoteCommander") }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func landSection(map: WorldMap, state: GameState, p: WorldMeta.Province, owner: Int) -> some View {
        quickSection("疆域划界与城建") {
            field("连片划入上限", value: Binding(get: { Double(regionSize) }, set: { regionSize = Int($0) }),
                  1...80, text: "\(regionSize) 州")
            actionGrid {
                FolioActionTile(title: "划入他国", glyph: .brush, tint: Theme.ink) { target = -1; picking = .grant }
                FolioActionTile(title: "连片划入", glyph: .region, tint: Theme.ink) { target = -1; picking = .region }
                if owner >= 0 {
                    FolioActionTile(title: "定为都城", glyph: .star, tint: Theme.gold) {
                        ask("迁都至\(p.name)？", verb: "迁都") { act("已迁都\(p.name)") { await model.setCapital(owner, province: province) } }
                    }
                }
                if state.nations.indices.contains(owner), state.nations[owner].alive, state.nations[owner].provinces > 1,
                   map.meta.cities.contains(where: { $0.province == province }) {
                    FolioActionTile(title: "和平立国", glyph: .peace, tint: Theme.jade) {
                        ask("在\(p.name)和平立国？", verb: "立国") { act("新国已立") { await model.foundNation(province, war: false) } }
                    }
                    FolioActionTile(title: "举兵立国", glyph: .war, destructive: true) {
                        ask("在\(p.name)举兵立国？", verb: "举兵") { act("新国已立") { await model.foundNation(province, war: true) } }
                    }
                }
                FolioActionTile(title: info?.kinds.contains { $0.0 == "要塞" } == true ? "拆除要塞" : "筑修要塞", glyph: .fortress, tint: Theme.gold) {
                    guard let info else { report("请先读取州郡资料。", ""); return }
                    if info.kinds.contains(where: { $0.0 == "要塞" }) {
                        ask("拆除本州要塞？", verb: "拆除") {
                            act("要塞已拆") { await model.editProvince(province, population: nil, fortress: false) }
                        }
                    } else { act("要塞已筑") { await model.editProvince(province, population: nil, fortress: true) } }
                }
                FolioActionTile(title: "城防 +1", glyph: .shieldStar, tint: Theme.jade) {
                    guard info?.defense != nil, defense < 10 else {
                        report(defense >= 10 ? "城防已达上限。" : "本州城防数据暂不可用。", "")
                        return
                    }
                    let d = defense + 1
                    act("城防锁定为 Lv.\(d)") { await model.edit("setProvinceDefense", ["province": province, "level": d]) }
                }
                FolioActionTile(title: "城防自动", glyph: .refresh, tint: Theme.ink2) {
                    act("城防恢复自动") { await model.edit("setProvinceDefense", ["province": province, "level": NSNull()]) }
                }
                FolioActionTile(title: "定为圣地", glyph: .sparkle, tint: Theme.gold) {
                    act("已定为圣地") { await model.setHolyProvince(province) }
                }
                FolioActionTile(title: "人口锁定", glyph: .sealCheck, tint: Theme.ink) {
                    act("人口已锁定") { await model.edit("lockPopulation", ["province": province, "lock": 1]) }
                }
                FolioActionTile(title: "人口解锁", glyph: .sliders, tint: Theme.ink2) {
                    act("人口已解锁") { await model.edit("lockPopulation", ["province": province, "lock": 0]) }
                }
                FolioActionTile(title: "收为副本", glyph: .save, tint: Theme.jade) {
                    if let saved = model.saveCurrentWorldAsCustomScenario() {
                        report(nil, "已收录自建副本「\(saved.title)」")
                    } else {
                        report("未能保存当前世界副本", "")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func diplomacySection(state: GameState, owner: Int, nation: WorldMeta.Nation?) -> some View {
        if owner >= 0, let nation {
            quickSection("外交与战略 · \(nation.name)") {
                actionGrid {
                    FolioActionTile(title: "对外宣战", glyph: .war, destructive: true) { target = -1; picking = .war }
                    FolioActionTile(title: "全部停战", glyph: .peace, tint: Theme.jade) {
                        let wars = state.wars.filter { $0.attacker == owner || $0.defender == owner }
                        guard !wars.isEmpty else { report("该国没有战争。", ""); return }
                        ask("结束本国参与的 \(wars.count) 场战争？", verb: "全部停战") {
                            act("已停战 \(wars.count) 场") {
                                guard let at = pressed else { return "请重新长按。" }
                                var succeeded = 0
                                for w in wars {
                                    guard at.matches(model) else { return "归属已变化，已停止下达后续命令。" }
                                    guard model.state?.wars.contains(where: {
                                        $0.attacker == w.attacker && $0.defender == w.defender && $0.startDay == w.startDay
                                    }) == true else { return "战事已变化，已停战 \(succeeded) 场，请重新核对。" }
                                    if let error = await model.makePeace(w.attacker, w.defender) { return "已停战 \(succeeded) 场。\(error)" }
                                    succeeded += 1
                                }
                                return nil
                            }
                        }
                    }
                    FolioActionTile(title: "缔结同盟", glyph: .alliance, tint: Theme.jade) { target = -1; picking = .ally }
                    FolioActionTile(title: "退出同盟", glyph: .close, destructive: true) {
                        ask("\(nation.name)退出同盟？", verb: "退出") { act("已退出同盟") { await model.leaveAlliance(owner) } }
                    }
                    FolioActionTile(title: "归附附庸", glyph: .userCheck, tint: Theme.gold) { target = -1; picking = .vassal }
                    FolioActionTile(title: "被他国吞并", glyph: .swap, destructive: true) { target = -1; picking = .annex }
                    FolioActionTile(title: "慷慨赠金", glyph: .economy, tint: Theme.gold) { target = -1; picking = .gift }
                    FolioActionTile(title: "国家大略", glyph: .compass, tint: Theme.ink) {
                        let items: [(String, String)] = [
                            ("balanced", "均衡治国"),
                            ("prosperity", "休养生息"),
                            ("expansion", "锐意拓土"),
                            ("hegemony", "称霸天下"),
                        ]
                        choice = Choice(title: "设定大战略", items: items.map { id, label in
                            option(label, "大战略改为「\(label)」") {
                                let res = await model.setGrandStrategy(nation: owner, strategy: id)
                                return res.ok ? nil : res.reason
                            }
                        })
                    }
                    FolioActionTile(title: "引爆内战", glyph: .fire, destructive: true) {
                        ask("在\(nation.name)引爆全面内战？", verb: "引爆") { act("内战已爆发") { await model.triggerCivilWar(owner) } }
                    }
                    FolioActionTile(title: "转趋和平", glyph: .peace, tint: Theme.jade) { act("该国转趋和平") { await model.setTemper(owner, 0.6) } }
                    FolioActionTile(title: "穷兵黩武", glyph: .lightning, destructive: true) { act("该国转趋好战") { await model.setTemper(owner, 1.6) } }
                    FolioActionTile(title: "进入国政", glyph: .nation, tint: Theme.tealInk) { openNation(owner) }
                }
            }
        } else {
            FolioCard { Text("这里尚无所属国家。可前往「疆域」页将本州划归列国。").font(Theme.body).foregroundStyle(Theme.ink2) }
                .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    @ViewBuilder
    private func revoltSection(nation: WorldMeta.Nation?, owner: Int, isModernEra: Bool) -> some View {
        quickSection(isModernEra ? "起义与独立浪潮" : "叛乱与旧邦复国") {
            FolioCard(padding: 13) {
                field("波及州数", value: Binding(get: { Double(size) }, set: { size = Int($0) }), 1...40, text: "\(size) 州")
            }
            actionGrid {
                FolioActionTile(title: isModernEra ? "民众抗争" : "农民起义", glyph: .fire, destructive: true) { rise("peasant", label: isModernEra ? "民众抗争" : "农民起义") }
                FolioActionTile(title: isModernEra ? "军政兵变" : "军阀割据", glyph: .military, destructive: true) { rise("warlord", label: isModernEra ? "军政兵变" : "军阀割据") }
                if !isModernEra {
                    FolioActionTile(title: "宗教起义", glyph: .religion, destructive: true) { rise("holy", label: "宗教起义") }
                }
                FolioActionTile(title: isModernEra ? "独立运动" : "藩镇独立", glyph: .flag, destructive: true) { rise("secession", label: isModernEra ? "独立运动" : "藩镇独立") }
                FolioActionTile(title: "旧邦复国", glyph: .refresh, tint: Theme.gold) { target = -1; picking = .restore }
                FolioActionTile(title: "随机起事", glyph: .magicWand, tint: Theme.ink) { rise(nil, label: "随机起事") }
                FolioActionTile(title: "全国煽动", glyph: .warning, destructive: true) {
                    guard owner >= 0 else { report("无主之地没有可选国家。", ""); return }
                    ask("在\(nation?.name ?? "该国")全国煽动叛乱？", verb: "煽动") { act("叛乱已煽动") { await model.inciteRebellion(owner) } }
                }
            }
        }
    }

    @ViewBuilder
    private func peopleSection(state: GameState, owner: Int) -> some View {
        quickSection("民生、风物与文教") {
            FolioCard(padding: 13) {
                VStack(spacing: 10) {
                    field("人口", value: $population, 10_000...20_000_000, step: 10_000, text: Names.wan(Int(population)))
                    field("存粮", value: $grain, 0...20_000_000, step: 10_000, text: Names.wan(Int(grain)))
                }
            }
            .disabled(loading || info == nil)
            actionGrid {
                FolioActionTile(title: "应用民生", glyph: .sealCheck, tint: Theme.jade) {
                    guard let info, !loading else { report("尚未取得人口和存粮，请先读取州郡资料。", ""); return }
                    let a = population, b = grain
                    let setPopulation = a != max(10_000, min(20_000_000, Double(info.population)))
                    let setGrain = b != max(0, min(20_000_000, info.grain))
                    guard setPopulation || setGrain else { report("尚未调整民生数值。", ""); return }
                    act("民生已修改") {
                        guard let at = pressed else { return "请重新长按。" }
                        if setPopulation, let e = await model.editProvince(province, population: a, fortress: nil) { return e }
                        guard setGrain else { return nil }
                        guard at.matches(model) else { return "归属已变化，未修改存粮。" }
                        if let error = await model.setProvinceGrain(province, grain: b) {
                            return (setPopulation ? "人口已修改，存粮未修改。" : "") + error
                        }
                        return nil
                    }
                }
                FolioActionTile(title: "更换特产", glyph: .goods, tint: Theme.gold) {
                    var items = Array(Trade.goods.enumerated()).map { i, n in option(n, "特产改为\(n)") { await model.setSpecialty(province, i) } }
                    items.append(option("恢复本地特产", "已恢复本地特产") { await model.setSpecialty(province, nil) })
                    choice = Choice(title: "州郡特产", items: items)
                }
                FolioActionTile(title: "更改文化", glyph: .culture, tint: Theme.ink) {
                    choice = Choice(title: "本地文化", items: Names.culture.keys.sorted().map { k in option(Names.culture[k] ?? k, "本地文化已更改") { await model.setCityCulture(province, k) } })
                }
                FolioActionTile(title: "更改信仰", glyph: .religion, tint: Theme.gold) {
                    choice = Choice(title: "本地信仰", items: Names.religion.keys.filter { $0 != "none" }.sorted().map { k in option(Names.religion[k] ?? k, "本地信仰已更改") { await model.setProvinceFaith(province, religion: k) } })
                }
                FolioActionTile(title: "民族治理", glyph: .users, tint: Theme.jade) {
                    let policies: [(String, String)] = [
                        ("assimilate", "文化教化同化"),
                        ("autonomy", "因俗而治自治"),
                        ("strict", "严控征发"),
                    ]
                    choice = Choice(title: "本州民族治理政策", items: policies.map { id, label in
                        option(label, "民族政策改为\(label)") { await model.setEthnicPolicy(province: province, policy: id) }
                    })
                }
                if owner >= 0 {
                    FolioActionTile(title: "国库+5000", glyph: .economy, tint: Theme.gold) {
                        let gold = state.nations.indices.contains(owner) ? state.nations[owner].gold : 0
                        act("国库 +5000") { await model.editNation(owner, gold: gold + 5000, destiny: nil, polity: nil) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func destinySection(state: GameState, owner: Int, nation: WorldMeta.Nation?, isModernEra: Bool) -> some View {
        quickSection("天灾气象与政体天命") {
            actionGrid {
                FolioActionTile(title: "降下瘟疫", glyph: .warning, destructive: true) {
                    ask("在本州降下瘟疫？", verb: "确认") { act("瘟疫已降") { await model.provinceDisaster(province, kind: "plague") } }
                }
                FolioActionTile(title: "降下饥荒", glyph: .cloudRain, destructive: true) {
                    ask("在本州降下饥荒？", verb: "确认") { act("饥荒已降") { await model.provinceDisaster(province, kind: "famine") } }
                }
                FolioActionTile(title: "平息灾情", glyph: .sparkle, tint: Theme.jade) { act("灾情已平") { await model.provinceDisaster(province, kind: nil) } }
                if owner >= 0 {
                    FolioActionTile(title: "更改政体", glyph: .polity, tint: Theme.ink) {
                        let ancientOnly: Set<String> = ["feudal", "shogunate", "khanate", "chiefdom", "tribal", "order", "principality", "citystate", "caliphate", "papacy", "lamaism", "elective", "sultanate"]
                        let allowedStyles = isModernEra ? Regimes.styles.filter { !ancientOnly.contains($0.id) } : Regimes.styles
                        choice = Choice(title: "政体制度", items: allowedStyles.map { s in option(s.label, "政体改为\(s.label)") { await model.setStyle(owner, style: s.id) } })
                    }
                    FolioActionTile(title: "颁行制度", glyph: .edict, tint: Theme.gold) {
                        let ancientReforms: Set<String> = ["keju", "fubing", "juntian", "tuntian", "heqin", "fengjian"]
                        let allowedReforms = isModernEra ? Regimes.reforms.filter { !ancientReforms.contains($0.id) } : Regimes.reforms
                        choice = Choice(title: "颁行制度", items: allowedReforms.map { f in option("\(f.name)（\(f.text)）", "已颁行\(f.name)") { await model.setReform(owner, reform: f.id, on: true) } })
                    }
                    FolioActionTile(title: "广纳奇才", glyph: .person, tint: Theme.jade) { act("奇才入朝听用") { await model.nationDecree(owner, kind: "recruitTalent") } }
                    FolioActionTile(title: "国运 +20", glyph: .star, tint: Theme.gold) {
                        let d = state.nations.indices.contains(owner) ? state.nations[owner].destiny : 50
                        act("国运已提升") { await model.editNation(owner, gold: nil, destiny: min(100, d + 20), polity: nil) }
                    }
                    FolioActionTile(title: "国运 −20", glyph: .fire, destructive: true) {
                        let d = state.nations.indices.contains(owner) ? state.nations[owner].destiny : 50
                        act("国运已削减") { await model.editNation(owner, gold: nil, destiny: max(0, d - 20), polity: nil) }
                    }
                }
            }
        }
    }

    private static func pickTitle(_ action: NationAction, _ size: Int) -> String {
        switch action {
        case .restore: return "旧邦复国"
        case .war: return "向谁宣战"
        case .grant: return "划入哪国"
        case .region: return "至多 \(size) 州划入哪国"
        case .annex: return "被哪国吞并"
        case .vassal: return "归附哪国"
        case .ally: return "与哪国结盟"
        case .army: return "放置哪国军队"
        case .gift: return "向哪国馈赠军资"
        }
    }
}

/// 制度 and 属性: what the state's institutions and ruler are worth, with a tap to change the laws.
struct ReformCard: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let info: NationInfo
    let say: (String) -> Void
    let reload: () async -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            EditorialSectionHeader(title: "国势")
                .padding(.horizontal, Theme.Layout.pageInset)
            VStack(spacing: 8) {
                ForEach(Array((info.sway ?? []).enumerated()), id: \.offset) { idx, row in
                    if idx > 0 { EditorialDivider() }
                    HStack(spacing: 8) {
                        Glyph.icon(row.name, size: 14)
                        Text(row.name).font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 52, alignment: .leading)
                        Text(row.value).font(Theme.numeral(15)).foregroundStyle(Theme.ink)
                        Spacer(minLength: 4)
                        Text(row.text).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            EditorialSectionHeader(title: "制度")
                .padding(.horizontal, Theme.Layout.pageInset)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(info.reforms ?? [], id: \.id) { f in
                    Button {
                        GameFeel.shared.tap()
                        Task {
                            let e = await model.setReform(nation, reform: f.id, on: !f.on)
                            say(e ?? (f.on ? "已废止\(f.name)" : "已颁行\(f.name)"))
                            await reload()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 5) {
                                PhosphorIcon(glyph: .edict, size: 13, weight: f.on ? .fill : .light)
                                    .foregroundStyle(f.on ? Theme.tealInk : Theme.ink)
                                Text(f.name).font(Theme.serif(14.5)).foregroundStyle(f.on ? Theme.tealInk : Theme.ink).lineLimit(1)
                            }
                            Text(f.text).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(11).frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                        .background(f.on ? Theme.tealInk.opacity(0.06) : Theme.wash.opacity(0.48), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(f.on ? Theme.tealInk.opacity(0.32) : Theme.hairline, lineWidth: 0.65))
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }
}

/// 直接打开天命台时只标出触点，不卡住后续手势。
struct PressRipple: View {
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        Circle().strokeBorder(Theme.goldDeep, lineWidth: 1.2).frame(width: 32, height: 32)
            .scaleEffect(reduced || grown ? 1 : 0.72)
            .opacity(grown ? 0 : 0.86)
            .onAppear { withAnimation(.easeOut(duration: 0.16)) { grown = true } }
            .allowsHitTesting(false)
    }
}

func quickSection<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        EditorialSectionHeader(title: title)
        VStack(alignment: .leading, spacing: 12) { content() }
    }
    .padding(.horizontal, Theme.Layout.pageInset)
    .padding(.top, 4)
}
func quickSlider(_ title: String, value: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 1, text: String) -> some View {
    HStack(spacing: 10) {
        Text(title).font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 68, alignment: .leading)
        PaperTrack(value: value, range: range, step: step, onEditingChanged: nil)
        Text(text).font(Theme.numeral(15)).foregroundStyle(Theme.ink).frame(width: 72, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.75)
    }
}
func quickGrid<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 3), spacing: 9) { content() }
}
func quickTile(_ title: String, _ symbol: String, destructive: Bool = false, _ action: @escaping () -> Void) -> some View {
    Button {
        GameFeel.shared.tap()
        action()
    } label: {
        VStack(spacing: 6) {
            InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: 19, weight: 1.7)
                .frame(height: 22)
            Text(title).font(Theme.label).lineLimit(1).minimumScaleFactor(0.72)
        }
        .foregroundStyle(destructive ? Theme.seal : Theme.ink)
        .frame(maxWidth: .infinity).frame(height: 60)
        .background(destructive ? Theme.seal.opacity(0.055) : Theme.paperLight.opacity(0.88), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                .stroke(destructive ? Theme.seal.opacity(0.30) : Theme.hairline, lineWidth: 0.7)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
    }
    .buttonStyle(PressStyle())
}

/// An action that starts async work (a tuple of a title and a bare Task closure cannot be typed by the compiler).
@MainActor func later(_ body: @escaping @MainActor () async -> Void) -> () -> Void { { Task { @MainActor in await body() } } }
