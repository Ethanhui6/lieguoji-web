import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

struct MilitarySheet: View {
    /// The screenshot tour opens this page on one tab.
    static var tourFilter: String?
    /// 联动: another page asks for this tab once (外交 › 战).
    static var openOn: String?
    struct ManualCounts: Equatable {
        let armies: Int
        let fleets: Int
        var total: Int { armies + fleets }
    }

    private struct Forces: Equatable {
        let armies: [GameState.Army]
        let fleets: [GameState.Fleet]
    }
    private struct Totals {
        let land: Int
        let activeFleets: [GameState.Fleet]
        let manual: ManualCounts

        /// 在役与亲控同时清点，范围始终与全军交还一致，不随页签与搜索缩小。
        init(_ forces: Forces) {
            var count = 0, controlled = 0
            for army in forces.armies where army.troops > 0 && army.status != "destroyed" {
                count += 1
                if army.manual { controlled += 1 }
            }
            land = count
            var fleetCount = 0
            activeFleets = forces.fleets.filter { fleet in
                guard fleet.status != "lost", fleet.ships > 0 else { return false }
                if fleet.manual { fleetCount += 1 }
                return true
            }
            manual = ManualCounts(armies: controlled, fleets: fleetCount)
        }
    }
    private struct GeneralsRead: Equatable {
        let world: UUID
        let epoch: Int
        let month: Int
        let edit: UInt64
    }

    private static var entry: (tab: String, scope: String) {
        let target = tourFilter ?? openOn ?? "overview"
        switch target {
        case "all", "battle", "manual": return ("land", target)
        default: return (target, "all")
        }
    }

    static func manualCounts(in state: GameState) -> ManualCounts {
        Totals(Forces(armies: state.armies, fleets: state.fleets ?? [])).manual
    }

    static func manualSummary(_ counts: ManualCounts) -> String {
        switch (counts.armies > 0, counts.fleets > 0) {
        case (true, true):
            return "亲自指挥 \(counts.armies) 支陆军、\(counts.fleets) 支舰队"
        case (true, false):
            return "亲自指挥 \(counts.armies) 支陆军"
        case (false, true):
            return "亲自指挥 \(counts.fleets) 支舰队"
        case (false, false):
            return ""
        }
    }

    private struct NavalDoctrineNotice: Equatable {
        let world: UUID
        let epoch: Int
        let nation: Int
        let text: String
        let isError: Bool
    }

    /// The page opens on 军情, the war room at a glance (MilitaryOverview).
    @State private var filter = MilitarySheet.entry.tab
    @State private var landScope = MilitarySheet.entry.scope
    @State private var forceTotals = PanelReading<Forces, Totals>()
    @Environment(\.drawerSettled) private var drawerSettled
    @Environment(\.dynamicTypeSize) private var rosterTypeSize
    @State private var landSearch = ""
    /// 名将谱, reread each month of the game.
    @State private var generals: [GeneralEntry] = []
    @State private var generalsSource: GeneralsRead?
    @State private var released: String?
    @State private var navyDoctrineNotice: NavalDoctrineNotice?
    @State private var navyDoctrineNation: Int = -1
    @State private var navySearch = ""
    @State private var handBackToken: UUID?
    @ObservedObject var model: GameModel
    let select: (Int) -> Void
    var selectFleet: (Int) -> Void = { _ in }
    var flyTo: (Double, Double) -> Void = { _, _ in }
    var openNation: (Int) -> Void = { _ in }

    var openBattle: ((Int, ProvinceBattleFocus) -> Void)? = nil
    var lowerForNavalWatch: () -> Void = {}

    private var handingBack: Bool { handBackToken != nil }

    private func resetForWorldChange() {
        generals = []
        generalsSource = nil
        released = nil
        navyDoctrineNotice = nil
        handBackToken = nil
        landScope = "all"
        landSearch = ""
        navyDoctrineNation = -1
        navySearch = ""
    }

    private func handBack() {
        guard !handingBack else { return }
        let world = model.worldID
        let epoch = model.worldEpoch
        let token = UUID()
        handBackToken = token
        GameFeel.shared.tap()
        Task { @MainActor in
            defer {
                if handBackToken == token { handBackToken = nil }
            }
            guard world == model.worldID, epoch == model.worldEpoch, handBackToken == token else { return }
            let out = await model.releaseToAI(armies: [])
            guard world == model.worldID, epoch == model.worldEpoch, handBackToken == token else { return }
            released = out.reason
            GameFeel.shared.notify(out.ok ? .success : .error)
        }
    }

    private func manualControlBar(_ counts: ManualCounts) -> some View {
        let label = Text(Self.manualSummary(counts))
            .font(Theme.label)
            .foregroundStyle(Theme.ink2)
            .monospacedDigit()
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        let actionButton = Button(action: handBack) {
            SecondaryLabel(title: handingBack ? "正在交还" : "全部交还 AI", symbol: "cpu")
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .disabled(handingBack)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                label.fixedSize()
                Spacer(minLength: 8)
                actionButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                label
                actionButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.Layout.sectionInset)
    }

    private func navalBattle(_ front: GameState.NavalFront, state: GameState, map: WorldMap) -> some View {
        let world = model.worldID, epoch = model.worldEpoch
        let tally = front.strength
        return Button {
            guard world == model.worldID, epoch == model.worldEpoch, filter == "navy" else { return }
            guard let latest = model.state, let live = front.live(in: latest) else {
                released = "海上交锋已结束或双方有变，请查看最新战况"
                return
            }
            GameFeel.shared.tap()
            released = nil
            lowerForNavalWatch()
            flyTo(live.x, live.y)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if front.first >= 0 {
                    let a = NationChip(map: map, nation: front.first, state: state)
                    let b = NationChip(map: map, nation: front.second, state: state)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            a
                            InkIcon(glyph: .war, size: 15, weight: 1.75).foregroundStyle(Theme.seal)
                            b
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 4) { a; b }
                    }
                } else {
                    Text("交锋双方待确认").font(Theme.body).foregroundStyle(Theme.ink)
                }
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(front.count) 组交锋")
                        if tally.left > 0 && tally.right > 0 {
                            Text("战力 \(Names.wan(tally.left)) 对 \(Names.wan(tally.right))")
                        }
                    }
                    .monospacedDigit().font(Theme.label).foregroundStyle(Theme.ink2)
                    Spacer(minLength: 0)
                    if front.canWatch {
                        PaperTag(text: "观战", color: Theme.seal, size: 10.5)
                    } else {
                        Text("位置待核对").font(Theme.label).foregroundStyle(Theme.ink2)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .disabled(!front.canWatch)
        .buttonStyle(.giltRow)
        .accessibilityHint(front.canWatch ? "在地图查看这场海战的最新位置" : "暂时无法确认位置")
    }

    @ViewBuilder private func fleetRoster(_ map: WorldMap, _ state: GameState, active: [GameState.Fleet]) -> some View {
        if active.isEmpty {
            Text("天下尚无现役水师舰队").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset)
        } else {
            let query = navySearch.trimmingCharacters(in: .whitespacesAndNewlines)
            let found = active.filter { fleet in
                if query.isEmpty || fleet.name.localizedCaseInsensitiveContains(query)
                    || fleet.admiral?.localizedCaseInsensitiveContains(query) == true { return true }
                let port = map.meta.provinces.indices.contains(fleet.port) ? map.meta.provinces[fleet.port].name : ""
                let nation = MilitaryOverview.resolvedNationName(fleet.nation, state: state, map: map) ?? ""
                return port.localizedCaseInsensitiveContains(query) || nation.localizedCaseInsensitiveContains(query)
            }
            SectionLabel("水师舰队（轻点可检视舰种编制与下令起航）")
            LedgerSearch(prompt: "搜舰队、提督、国家或港口", query: $navySearch, count: found.count)
            if found.isEmpty {
                Text("没有符合条件的舰队").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset)
            } else {
                Group2 {
                    ForEach(found) { fleet in
                        Button { [world = model.worldID, epoch = model.worldEpoch] in
                            guard model.worldID == world, model.worldEpoch == epoch, filter == "navy" else { return }
                            guard !fleet.id.isEmpty,
                                  let live = model.resolveFleet(id: fleet.id, fallback: nil),
                                  live.fleet.nation == fleet.nation, live.fleet.ships > 0, live.fleet.status != "lost" else {
                                released = "这支舰队已变动，请查看最新名册"
                                return
                            }
                            selectFleet(live.index)
                        } label: {
                            FleetRow(map: map, fleet: fleet, liveTint: MilitaryOverview.resolvedNationColor(fleet.nation, state: state, map: map))
                        }
                        .buttonStyle(.giltRow)
                        if fleet.id != found.last?.id { Divider2() }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private static func matchesScope(_ army: GameState.Army, _ scope: String) -> Bool {
        switch scope {
        case "manual": return army.manual
        case "battle": return army.status == "fighting" || army.status == "sieging"
        default: return true
        }
    }

    private var landControls: some View {
        let layout = rosterTypeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach([("all", "全部陆军"), ("battle", "交战围城"), ("manual", "亲自指挥")], id: \.0) { item in
                let on = landScope == item.0
                EditorialTactileButton(title: item.1, solid: on, compact: true, fullWidth: true) {
                    withAnimation(Motion.tap) { landScope = item.0 }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// 只在陆军页建立分组，其他三页不再创建空分组或复制手动军团。
    private static func roster(_ map: WorldMap, _ state: GameState, includeLand: Bool, scope: String,
                               search: String) -> (hits: Int, nations: [Int: [Int]]) {
        guard includeLand else { return (0, [:]) }
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var hits = 0
        var nations = [Int: [Int]]()
        for (i, army) in state.armies.enumerated() {
            guard state.nations.indices.contains(army.nation) else { continue }
            guard army.troops > 0, army.status != "destroyed" else { continue }
            guard matchesScope(army, scope) else { continue }
            if !needle.isEmpty {
                let nation = MilitaryOverview.resolvedNationName(army.nation, state: state, map: map) ?? ""
                let province = map.meta.provinces.indices.contains(army.province) ? map.meta.provinces[army.province].name : ""
                guard army.name.localizedCaseInsensitiveContains(needle) || nation.localizedCaseInsensitiveContains(needle)
                        || province.localizedCaseInsensitiveContains(needle) || (army.commander ?? "").localizedCaseInsensitiveContains(needle)
                else { continue }
            }
            nations[army.nation, default: []].append(i)
            hits += 1
        }
        return (hits, nations)
    }

    /// 一国的军机: how many of its armies attack, relieve and guard.
    private func dutySummary(_ state: GameState, _ rows: [Int]) -> String {
        var counts = [String: Int]()
        for i in rows { if let d = state.armies[i].duty { counts[d, default: 0] += 1 } }
        return ["attacking", "staging", "supporting", "guarding"].compactMap { key -> String? in
            guard let n = counts[key], let name = ArmyRow.duties[key] else { return nil }
            return "\(name) \(n)"
        }.joined(separator: " · ")
    }
    enum FrontTarget: Equatable {
        case siege(Int)
        case clash(Double, Double)
    }

    static func frontTarget(_ tapped: GameState.War, in state: GameState, provinceCount: Int) -> FrontTarget? {
        guard let war = state.wars.first(where: {
            $0.id == tapped.id && $0.startDay == tapped.startDay &&
                $0.attacker == tapped.attacker && $0.defender == tapped.defender
        }) else { return nil }
        let sides = WarParticipants(war, nationCount: state.nations.count)
        let sieges = sides.sieges(in: state).filter { $0.province < provinceCount }
        if let city = sieges.min(by: { a, b in
            a.progress != b.progress ? a.progress < b.progress : a.province < b.province
        }) { return .siege(city.province) }
        for pair in MilitaryOverview.resolveClashes(in: state) {
            let left = state.armies[pair.first], right = state.armies[pair.second]
            guard left.status != "embarked", right.status != "embarked",
                  sides.opposed(left.nation, right.nation) else { continue }
            return .clash(pair.x, pair.y)
        }
        return nil
    }

    private func showFront(_ war: GameState.War, world: UUID, epoch: Int) {
        guard model.worldID == world, model.worldEpoch == epoch,
              let frame = model.state, let currentMap = model.map else { return }
        let provinces = currentMap.meta.provinces
        switch Self.frontTarget(war, in: frame, provinceCount: provinces.count) {
        case .siege(let p):
            released = nil
            flyTo(Double(provinces[p].x), Double(provinces[p].y))
        case .clash(let x, let y):
            released = nil
            flyTo(x, y)
        case nil:
            released = "这场战争暂时没有可定位的围城或交锋。"
        }
    }

    private func warCard(_ map: WorldMap, _ state: GameState, _ war: GameState.War) -> some View {
        let world = model.worldID, epoch = model.worldEpoch
        let alliesCount = max(0, war.participants.count - 2)
        return Group2 {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    let atkCulture = map.meta.nations.indices.contains(war.attacker) ? map.meta.nations[war.attacker].culture : nil
                    Button { GameFeel.shared.tap(); openNation(war.attacker) } label: { NationChip(map: map, nation: war.attacker, state: state) }.buttonStyle(.giltRow)
                    ArtEmblem(image: BundleArt.warCrest(for: atkCulture), size: 22, fallback: .war)
                    Button { GameFeel.shared.tap(); openNation(war.defender) } label: { NationChip(map: map, nation: war.defender, state: state) }.buttonStyle(.giltRow)
                    Spacer(minLength: 4)
                    EditorialTactileButton(title: "前线", icon: .locate, accent: true, compact: true) {
                        showFront(war, world: world, epoch: epoch)
                    }
                }
                HStack(spacing: 6) {
                    Text([war.casusBelli, war.goal].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    if alliesCount > 0 {
                        PaperTag(text: "另 \(alliesCount) 国参战", color: Theme.ink2)
                    }
                }
                WarBalance(map: map, state: state, war: war)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .padding(.horizontal, 16)
    }
    var body: some View {
        if let map = model.map, let state = model.state {
            let forces = Forces(armies: state.armies, fleets: state.fleets ?? [])
            let totals = forceTotals.read(forces) { Totals(forces) }
            let generalsRead = drawerSettled && filter == "overview"
                ? GeneralsRead(world: model.worldID, epoch: model.worldEpoch, month: model.panelReadDay / 30,
                               edit: model.panelEditRevision) : nil
            let roster = Self.roster(map, state, includeLand: filter == "land", scope: landScope, search: landSearch)
            let byNation = roster.nations
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    let landCount = totals.land
                    let seaCount = totals.activeFleets.count
                    SheetHeader(title: "军事", subtitle: "\(landCount) 支陆军" + (seaCount == 0 ? "" : " · \(seaCount) 支水师舰队"), seal: "军")
                    ChipPicker(items: [("overview", "军情"), ("wars", "战局"), ("land", "陆军"), ("navy", "水师")], selection: $filter)
                        .padding(.horizontal, Theme.Layout.pageInset)
                    if filter == "land" {
                        landControls
                            .padding(.horizontal, Theme.Layout.pageInset)
                        LedgerSearch(prompt: "搜军名、将领、国家或驻地", query: $landSearch, count: roster.hits)
                    }
                    // 全军交 AI: every army and fleet the player commands goes back to the war council.
                    let manual = totals.manual
                    if manual.total > 0 {
                        manualControlBar(manual)
                    }
                    if let released {
                        Text(released)
                            .font(Theme.label)
                            .foregroundStyle(Theme.jade)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, Theme.Layout.sectionInset)
                            .transition(.opacity)
                    } else if let notice = navyDoctrineNotice,
                              filter == "navy",
                              notice.world == model.worldID,
                              notice.epoch == model.worldEpoch,
                              notice.nation == NavalDoctrineCard.effectiveNation(in: state, selected: navyDoctrineNation) {
                        Text(notice.text)
                            .font(Theme.label)
                            .foregroundStyle(notice.isError ? Theme.seal : Theme.jade)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, Theme.Layout.sectionInset)
                            .transition(.opacity)
                    }
                    if filter == "overview" {
                        MilitaryOverview(
                            map: map,
                            state: state,
                            select: select,
                            flyTo: flyTo,
                            generals: generalsSource?.world == model.worldID && generalsSource?.epoch == model.worldEpoch ? generals : [],
                            model: model,
                            onToast: { released = $0 },
                            onFocusProvince: { pIdx in
                                if map.meta.provinces.indices.contains(pIdx) {
                                    flyTo(Double(map.meta.provinces[pIdx].x), Double(map.meta.provinces[pIdx].y))
                                }
                            },
                            onBattle: openBattle
                        )
                    }
                    if filter == "wars" {
                        if !state.wars.isEmpty {
                            let involved = Set(state.wars.flatMap { [$0.attacker, $0.defender] + $0.participants.map(\.nation) })
                            let frontTroops = state.armies.reduce(0) { involved.contains($1.nation) && $1.status != "destroyed" ? $0 + max(0, $1.troops) : $0 }
                            let fightingNow = MilitaryOverview.resolveClashes(in: state).count
                            let besieged = MilitaryOverview.sieges(in: state, provinceCount: map.meta.provinces.count, nation: nil).allCount
                            StatStrip(tiles: [
                                StatTile(label: "战事", value: "\(state.wars.count)场", warn: true),
                                StatTile(label: "参战国", value: "\(involved.count)国"),
                                StatTile(label: "参战国兵力", value: Names.wan(frontTroops)),
                                StatTile(label: "交锋/围城", value: "\(fightingNow)/\(besieged)"),
                            ])
                        }
                        if state.wars.isEmpty { Text("天下暂无战事").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset) }
                        ForEach(state.wars) { war in warCard(map, state, war) }
                    }
                    if byNation.isEmpty && filter == "land" { Text("暂无符合条件的陆军").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset) }
                    ForEach(byNation.keys.sorted(), id: \.self) { n in
                        let rows = (byNation[n] ?? []).sorted { state.armies[$0].troops > state.armies[$1].troops }
                        if !rows.isEmpty {
                            HStack {
                                NationChip(map: map, nation: n, state: state)
                                Spacer()
                                Text("\(rows.count) 支 · \(Names.wan(rows.reduce(0) { $0 + state.armies[$1].troops })) 兵")
                                    .font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .padding(.horizontal, Theme.Layout.sectionInset)
                            let summary = dutySummary(state, rows)
                            if !summary.isEmpty { Text(summary).font(Theme.caption).foregroundStyle(Theme.seal).padding(.horizontal, Theme.Layout.sectionInset).padding(.top, -8) }
                            Group2 {
                                LazyVStack(spacing: 0) {
                                    let items = MilitaryOverview.resolveArmyItems(indices: rows, in: state.armies)
                                    let tint = MilitaryOverview.resolvedNationColor(n, state: state, map: map)
                                    ForEach(items) { item in
                                        Button { [world = model.worldID, epoch = model.worldEpoch, scope = landScope] in
                                            guard model.worldID == world, model.worldEpoch == epoch,
                                                  filter == "land", scope == landScope else { return }
                                            guard let live = model.resolveArmy(id: item.armyID, fallback: item.index),
                                                  live.army.nation == n, Self.matchesScope(live.army, scope),
                                                  !item.armyID.isEmpty || (live.army.id.isEmpty && live.army.name == state.armies[item.index].name) else {
                                                released = "这支军团已变动，请查看最新名册"
                                                return
                                            }
                                            select(live.index)
                                        } label: {
                                            ArmyRow(map: map, army: state.armies[item.index], liveTint: tint)
                                        }
                                        .buttonStyle(.giltRow)
                                        if item.id != items.last?.id { Divider2() }
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    if filter == "navy" {
                        let activeFleets = totals.activeFleets
                        let totalShips = activeFleets.reduce(0) { $0 + $1.ships }
                        let seaFronts = GameState.NavalFront.read(in: state)
                        let seaFights = seaFronts.count
                        let blockadedPorts = (state.ports ?? []).filter { $0.blockaded == true || $0.occupier != $0.owner || $0.value < 99.5 }.count
                        StatStrip(tiles: [
                            StatTile(label: "现役舰队", value: "\(activeFleets.count)支"),
                            StatTile(label: "总战船", value: "\(totalShips)艘"),
                            StatTile(label: "海港/封锁", value: "\((state.ports ?? []).count)/\(blockadedPorts)", warn: blockadedPorts > 0),
                            StatTile(label: "海战/船坞", value: "\(seaFights)/\((state.yards ?? []).count)", warn: seaFights > 0),
                        ])
                        NavalDoctrineCard(
                            model: model,
                            map: map,
                            state: state,
                            activeFleets: activeFleets,
                            selectedNation: $navyDoctrineNation,
                            onMessage: { nation, message, isError in
                                guard filter == "navy",
                                      let liveState = model.state,
                                      NavalDoctrineCard.effectiveNation(in: liveState, selected: navyDoctrineNation) == nation else {
                                    return false
                                }
                                released = nil
                                navyDoctrineNotice = NavalDoctrineNotice(
                                    world: model.worldID,
                                    epoch: model.worldEpoch,
                                    nation: nation,
                                    text: message,
                                    isError: isError
                                )
                                return true
                            },
                            onClearMessage: { nextNation in
                                if let notice = navyDoctrineNotice,
                                   notice.world != model.worldID
                                    || notice.epoch != model.worldEpoch
                                    || notice.nation != nextNation {
                                    navyDoctrineNotice = nil
                                }
                            }
                        )
                        if !seaFronts.isEmpty {
                            SectionLabel("海上会战 · \(seaFights) 场")
                            Group2 {
                                ForEach(seaFronts) { front in
                                    navalBattle(front, state: state, map: map)
                                    if front.id != seaFronts.last?.id { Divider2() }
                                }
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                    }
                    if filter == "navy" { fleetRoster(map, state, active: totals.activeFleets) }
                    if filter == "navy", let yards = state.yards, !yards.isEmpty {
                        SectionLabel("船坞建造队列")
                        Group2 {
                            ForEach(yards.indices, id: \.self) { i in
                                let y = yards[i]
                                HStack {
                                    Text(y.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                                    Spacer()
                                    Text(MilitaryOverview.resolvedNationName(y.nation, state: state, map: map) ?? "未明").font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1)
                                    Text("建造中 · 约 \(max(1, Int(y.months.rounded()))) 月下水").font(Theme.label).foregroundStyle(Theme.seal).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                if i != yards.indices.last { Divider2() }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.bottom, 24)
            }
            .onAppear {
                if Self.tourFilter != nil || Self.openOn != nil {
                    let target = Self.entry
                    filter = target.tab
                    landScope = target.scope
                    Self.openOn = nil
                }
            }
            .onChange(of: filter) { _, _ in
                released = nil
                navyDoctrineNotice = nil
            }
            .onChange(of: released) { _, next in
                if next != nil { navyDoctrineNotice = nil }
            }
            .onChange(of: model.worldEpoch) { _, _ in
                resetForWorldChange()
            }
            .onChange(of: model.worldID) { _, _ in
                resetForWorldChange()
            }
            .task(id: generalsRead) {
                guard let request = generalsRead, request != generalsSource, !Task.isCancelled, filter == "overview",
                      request.world == model.worldID, request.epoch == model.worldEpoch else { return }
                let next = await model.generals()
                guard !Task.isCancelled, filter == "overview", request.month == model.panelReadDay / 30,
                      request.edit == model.panelEditRevision,
                      request.world == model.worldID, request.epoch == model.worldEpoch else { return }
                generals = next
                generalsSource = request
            }
        }
    }
}

private struct NavalDoctrineCard: View {
    private struct DoctrineScope: Equatable {
        let world: UUID
        let epoch: Int
        let nation: Int
    }

    private struct PendingRequest: Equatable {
        let scope: DoctrineScope
        let token: UUID
    }

    @ObservedObject var model: GameModel
    let map: WorldMap
    let state: GameState
    let activeFleets: [GameState.Fleet]
    @Binding var selectedNation: Int
    @State private var pendingRequest: PendingRequest?
    @Environment(\.dynamicTypeSize) private var typeSize
    let onMessage: (Int, String, Bool) -> Bool
    let onClearMessage: (Int?) -> Void

    static func liveActiveFleets(in state: GameState) -> [GameState.Fleet] {
        (state.fleets ?? []).filter { $0.status != "lost" && $0.ships > 0 }
    }

    private static func rankedNations(
        from fleets: [GameState.Fleet],
        in state: GameState
    ) -> (grouped: [Int: [GameState.Fleet]], totals: [Int: Int], nations: [Int]) {
        let grouped = Dictionary(grouping: fleets, by: \.nation)
        let totals = grouped.mapValues { list in list.reduce(0) { $0 + $1.ships } }
        let nations = grouped.keys.filter { state.nations.indices.contains($0) }.sorted { a, b in
            let left = totals[a] ?? 0, right = totals[b] ?? 0
            return left == right ? a < b : left > right
        }
        return (grouped, totals, nations)
    }

    static func effectiveNation(in state: GameState, selected: Int) -> Int? {
        let ranked = rankedNations(from: liveActiveFleets(in: state), in: state)
        guard let first = ranked.nations.first else { return nil }
        return ranked.nations.contains(selected) ? selected : first
    }

    private func isSending(for scope: DoctrineScope) -> Bool {
        pendingRequest?.scope == scope
    }

    private func matchesLiveScope(_ scope: DoctrineScope) -> GameState? {
        guard model.worldID == scope.world,
              model.worldEpoch == scope.epoch,
              let liveState = model.state,
              Self.effectiveNation(in: liveState, selected: selectedNation) == scope.nation else {
            return nil
        }
        return liveState
    }

    private func submitDoctrine(_ m: MaritimeWarfare.FleetMission, in scope: DoctrineScope) {
        guard !isSending(for: scope) else { return }
        guard matchesLiveScope(scope) != nil else {
            let liveNation = model.state.flatMap { Self.effectiveNation(in: $0, selected: selectedNation) }
            onClearMessage(liveNation)
            return
        }
        GameFeel.shared.tap()
        let pending = PendingRequest(scope: scope, token: UUID())
        onClearMessage(nil)
        pendingRequest = pending
        Task { @MainActor in
            defer {
                if pendingRequest == pending {
                    pendingRequest = nil
                }
            }
            guard pendingRequest == pending, matchesLiveScope(scope) != nil else { return }
            let err = await model.setNationNavalDoctrine(nation: scope.nation, mission: m.rawValue)
            guard pendingRequest == pending, let liveState = matchesLiveScope(scope) else { return }
            let name = MilitaryOverview.resolvedNationName(scope.nation, state: liveState, map: map) ?? "本国"
            let text = err ?? "\(name)全水师已奉行「\(m.label)」"
            let isError = err != nil
            if onMessage(scope.nation, text, isError) {
                GameFeel.shared.notify(isError ? .error : .success)
            }
        }
    }

    var body: some View {
        let ranked = Self.rankedNations(from: activeFleets, in: state)
        let nations = ranked.nations
        let chosen = nations.first.map { nations.contains(selectedNation) ? selectedNation : $0 }
        let currentScope = chosen.map { DoctrineScope(world: model.worldID, epoch: model.worldEpoch, nation: $0) }

        Group {
            if let chosen, let scope = currentScope {
                let fleets = ranked.grouped[chosen] ?? []
                let sending = isSending(for: scope)
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(sending ? "水师方略下达中" : "全军水师方略统调")
                    Group2 {
                        VStack(alignment: .leading, spacing: 10) {
                            if nations.count > 1 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 6) {
                                        ForEach(nations, id: \.self) { nid in
                                            nationChip(nid: nid, chosen: chosen, ships: ranked.totals[nid] ?? 0)
                                        }
                                    }
                                }
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 96 : 54), spacing: 6)], spacing: 6) {
                                ForEach(MaritimeWarfare.FleetMission.allCases, id: \.rawValue) { m in
                                    missionChip(m, scope: scope, fleets: fleets, sending: sending)
                                }
                            }
                            .disabled(sending)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .onDisappear { pendingRequest = nil }
        .onChange(of: currentScope) { _, next in
            if pendingRequest?.scope != next {
                pendingRequest = nil
            }
            onClearMessage(next?.nation)
        }
    }

    private func nationChip(nid: Int, chosen: Int, ships: Int) -> some View {
        let on = nid == chosen
        let name = MilitaryOverview.resolvedNationName(nid, state: state, map: map) ?? "未明"
        let label = "\(name) \(ships)艘"
        return Button {
            GameFeel.shared.tap()
            if chosen != nid {
                selectedNation = nid
                if pendingRequest?.scope.nation != nid {
                    pendingRequest = nil
                }
                onClearMessage(nid)
            } else if selectedNation != nid {
                selectedNation = nid
            }
        } label: {
            HStack(spacing: 5) {
                Circle().fill(MilitaryOverview.resolvedNationColor(nid, state: state, map: map)).frame(width: 7, height: 7)
                Text(label).font(Theme.caption).foregroundStyle(on ? Theme.tealInk : Theme.ink).monospacedDigit().lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .frame(minHeight: GiltTokens.Space.minTouch)
            .contentShape(Rectangle())
            .background(on ? Theme.mark : Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
        }
        .buttonStyle(.giltRow)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func missionChip(_ m: MaritimeWarfare.FleetMission, scope: DoctrineScope, fleets: [GameState.Fleet], sending: Bool) -> some View {
        let shortTitle: String
        switch m {
        case .patrol: shortTitle = "巡弋"
        case .escort: shortTitle = "护航"
        case .blockade: shortTitle = "封锁"
        case .raid: shortTitle = "破交"
        case .refit: shortTitle = "修整"
        }
        let allOn = !fleets.isEmpty && fleets.allSatisfy { ($0.mission ?? "patrol") == m.rawValue }
        return Button {
            submitDoctrine(m, in: scope)
        } label: {
            Text(shortTitle)
                .font(Theme.caption)
                .foregroundStyle(sending ? Theme.ink2 : (allOn ? Theme.tealInk : Theme.ink))
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .background(allOn && !sending ? Theme.mark : Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(allOn && !sending ? Theme.goldRim : Theme.hairline, lineWidth: 0.65))
        }
        .buttonStyle(.giltRow)
        .accessibilityAddTraits(allOn ? .isSelected : [])
    }
}

/// 战况: the two sides' field troops as one bar in their colours, the land each side holds of the
/// other's (sieges won), and how long the war has run.
struct WarBalance: View {
    let map: WorldMap; let state: GameState; let war: GameState.War
    var body: some View {
        let sides = WarParticipants(war, nationCount: state.nations.count)
        let attack = Self.strength(sides.attackers, in: state)
        let defense = Self.strength(sides.defenders, in: state)
        let at = attack.troops, dt = defense.troops
        let aPow = attack.power, dPow = defense.power
        let share = aPow + dPow > 0 ? aPow / (aPow + dPow) : (at + dt > 0 ? Double(at) / Double(at + dt) : 0.5)
        let troopShare = at + dt > 0 ? Double(at) / Double(at + dt) : 0.5
        let attPct = Int((share * 100).rounded())
        let defPct = 100 - attPct
        let hasTechSwing = abs(share - troopShare) >= 0.06
        let days = war.startDay >= 0 && war.startDay <= state.day ? state.day - war.startDay : 0
        let sieges = sides.sieges(in: state).count
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { g in
                ZStack {
                    HStack(spacing: 0) {
                        Rectangle().fill(color(war.attacker)).frame(width: max(2, g.size.width * share))
                        Rectangle().fill(color(war.defender))
                    }
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Theme.ink.opacity(0.25), lineWidth: 0.8))
                    // 中线刻度，便于一眼看出双方强弱优劣
                    Rectangle().fill(Theme.paper2.opacity(0.9)).frame(width: 1.5, height: 10)
                }
            }
            .frame(height: 10)
            .animation(Motion.reveal, value: share)
            HStack {
                Text("攻 \(Names.wan(at))（战力 \(attPct)%）").font(Theme.caption).foregroundStyle(Theme.ink)
                Spacer()
                Text((days >= 360 ? "\(days / 360)年\(days % 360 / 30)月" : "\(max(1, days / 30))月") + (sieges > 0 ? " · 围城\(sieges)" : ""))
                    .font(Theme.caption).foregroundStyle(sieges > 0 ? Theme.seal : Theme.ink2)
                Spacer()
                Text("守 \(Names.wan(dt))（战力 \(defPct)%）").font(Theme.caption).foregroundStyle(Theme.ink)
            }
            .monospacedDigit()
            if hasTechSwing {
                let advantaged = share > troopShare ? "攻方装备/科技/空优占优" : "守方装备/科技/空优占优"
                Text("有效战力：\(Names.wan(Int(aPow.rounded()))) vs \(Names.wan(Int(dPow.rounded()))) · \(advantaged)")
                    .font(Theme.sans(10.5))
                    .foregroundStyle(Theme.seal)
                    .monospacedDigit()
            }
        }
    }
    private static func strength(_ nations: Set<Int>, in state: GameState) -> (troops: Int, power: Double) {
        var total = 0, power = 0.0
        for a in state.armies where nations.contains(a.nation) && a.troops > 0 && a.status != "destroyed" {
            total += a.troops
            let effective = a.effectivePower ?? Double(a.troops)
            power += effective.isFinite && effective >= 0 ? effective : Double(a.troops)
        }
        return (total, power)
    }

    private func color(_ n: Int) -> Color {
        MilitaryOverview.resolvedNationColor(n, state: state, map: map)
    }
}
