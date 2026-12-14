import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

struct NationsSheet: View {
    @State private var search = ""
    @State private var livingOnly = true
    @State private var sortBy = "power"
    @ObservedObject var model: GameModel
    let select: (Int) -> Void
    var body: some View {
        if let map = model.map, let state = model.state {
            let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let order = state.nations.indices.filter { i in
                guard !livingOnly || state.nations[i].alive,
                      let name = MilitaryOverview.resolvedNationName(i, state: state, map: map) else { return false }
                return query.isEmpty || name.localizedCaseInsensitiveContains(query)
            }.sorted { a, b in
                let na = state.nations[a], nb = state.nations[b]
                switch sortBy {
                case "provinces":
                    return na.provinces != nb.provinces ? na.provinces > nb.provinces : a < b
                case "troops":
                    return na.troops != nb.troops ? na.troops > nb.troops : a < b
                default:
                    let pa = na.compositePower ?? Double(na.provinces * 120 + na.troops / 25)
                    let pb = nb.compositePower ?? Double(nb.provinces * 120 + nb.troops / 25)
                    return pa != pb ? pa > pb : a < b
                }
            }
            ScrollView {
                LazyVStack(spacing: 16) {
                    let worldEra = HistoricalEra(rawValue: state.historicalEra ?? "") ?? .medieval
                    SheetHeader(title: "列国", subtitle: "\(state.nations.filter(\.alive).count) 国并立 · \(worldEra.isColdWeaponEra ? "含军备代阶与综合国力" : "含军备代阶与工业国力")", seal: "龙")
                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            PhosphorIcon(glyph: .search, size: 15, weight: .light).foregroundStyle(Theme.ink2)
                            TextField("", text: $search, prompt: Text("搜索国名……").foregroundColor(Theme.ink2.opacity(0.72)))
                                .font(Theme.body).foregroundStyle(Theme.ink).tint(Theme.seal)
                        }
                        .padding(.horizontal, 12).frame(height: 40)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.line, lineWidth: 0.85))
                        ChipPicker(items: [("power", "综合国力"), ("provinces", "疆土州郡"), ("troops", "常备兵力")], selection: $sortBy)
                        ChipPicker(items: [(true, "现存"), (false, "全部（含已亡）")], selection: $livingOnly, style: .pill)
                        if order.isEmpty { Text("没有符合条件的国家").font(Theme.label).foregroundStyle(Theme.ink2) }
                    }.padding(.horizontal, Theme.Layout.pageInset)
                    Group2 {
                        let maxMetric: Double = max(1, order.map { idx -> Double in
                            let ns = state.nations[idx]
                            switch sortBy {
                            case "provinces": return Double(ns.provinces)
                            case "troops": return Double(ns.troops)
                            default: return ns.compositePower ?? Double(ns.provinces * 120 + ns.troops / 25)
                            }
                        }.max() ?? 1)
                        ForEach(order, id: \.self) { i in
                            let s = state.nations[i]
                            let meta = map.meta.nations.indices.contains(i) ? map.meta.nations[i] : nil
                            let culture = s.culture ?? meta?.culture ?? ""
                            let polity = s.polity ?? meta?.polity ?? ""
                            let nLex = LocalizationEngine.lexicon(culture: culture, polity: polity, style: nil)
                            let nColor = MilitaryOverview.resolvedNationColor(i, state: state, map: map)
                            let name = MilitaryOverview.resolvedNationName(i, state: state, map: map) ?? "未明"
                            let metricVal: Double = {
                                switch sortBy {
                                case "provinces": return Double(s.provinces)
                                case "troops": return Double(s.troops)
                                default: return s.compositePower ?? Double(s.provinces * 120 + s.troops / 25)
                                }
                            }()
                            Button {
                                GameFeel.shared.tap()
                                select(i)
                            } label: {
                                VStack(spacing: 7) {
                                    HStack(spacing: 12) {
                                        Rectangle().fill(nColor).frame(width: 3.5, height: 40)
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(name).font(Theme.serif(16)).foregroundStyle(s.alive ? Theme.ink : Theme.ink2).lineLimit(1).minimumScaleFactor(0.75)
                                                if !s.alive { PaperTag(text: "已亡", color: Theme.ink2, size: 10.5) }
                                                else if !s.enemies.isEmpty { PaperTag(text: "交战", color: Theme.seal, size: 10.5) }
                                                if s.alive, let mt = s.milTech, mt > 0 {
                                                    PaperTag(text: "T\(mt)", color: mt >= 5 ? Theme.seal : Theme.jade, size: 10)
                                                }
                                            }
                                            let techPart: String = {
                                                guard s.alive else { return "" }
                                                var bits: [String] = []
                                                if let ic = s.ic, ic > 0 { bits.append(worldEra.isColdWeaponEra ? "兵工 \(ic)" : "IC \(ic)") }
                                                if worldEra.isModernAirEra, let air = s.airPower, air > 0 { bits.append("空优 \(air)%") }
                                                return bits.isEmpty ? "" : " · " + bits.joined(separator: " · ")
                                            }()
                                            Text("\(Names.polity[polity] ?? polity) · \(Names.culture[culture] ?? culture)\(techPart)")
                                                .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
                                        }
                                        Spacer(minLength: 8)
                                        VStack(alignment: .trailing, spacing: 3) {
                                            if sortBy == "power", let cp = s.compositePower, cp > 0 {
                                                EditorialValueText("国力 \(Int(cp.rounded()))", size: 14.5, color: Theme.ink)
                                            } else {
                                                EditorialValueText("\(s.provinces) \(nLex.adminUnit)", size: 15.5, color: Theme.ink)
                                            }
                                            Text("\(s.provinces)州 · \(Names.wan(s.troops))兵")
                                                .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                                        }
                                        PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                                            .foregroundStyle(Theme.ink2.opacity(0.72))
                                    }
                                    if s.alive && metricVal > 0 {
                                        InkBar(fraction: min(1, metricVal / maxMetric), color: nColor.opacity(0.72), track: Theme.ink.opacity(0.06), height: 2.5)
                                            .padding(.leading, 18)
                                    }
                                }
                                .padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if i != order.last { Divider2() }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                .padding(.bottom, 36)
            }
            .scrollContentBackground(.hidden)
            .ignoresSafeArea(.container, edges: .bottom)
        } else {
            VStack(spacing: 12) {
                SheetHeader(title: "列国", subtitle: "正在同步各国情报", seal: "龙")
                InkBusy(text: "正在载入世界版图与各国实力……")
                    .frame(maxWidth: 240)
                    .padding(.top, 36)
                Spacer(minLength: 0)
            }
        }
    }
}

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

    /// 统计全局仍在役的亲控陆军与亲控舰队，不受搜索或页签筛选影响，与 Core 的 releaseToAI(armyIds: []) 范围一致。
    static func manualCounts(in state: GameState) -> ManualCounts {
        let armies = state.armies.reduce(into: 0) { count, army in
            if army.manual, army.troops > 0, army.status != "destroyed" { count += 1 }
        }
        let fleets = (state.fleets ?? []).reduce(into: 0) { count, fleet in
            if fleet.manual, fleet.ships > 0, fleet.status != "lost" { count += 1 }
        }
        return ManualCounts(armies: armies, fleets: fleets)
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
    @State private var filter = "overview"
    @State private var landScope = "all"
    @State private var landSearch = ""
    /// 名将谱, reread each month of the game.
    @State private var generals: [GeneralEntry] = []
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

    private var handingBack: Bool { handBackToken != nil }

    private func resetForWorldChange() {
        generals = []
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

    @ViewBuilder private func fleetRoster(_ map: WorldMap, _ state: GameState) -> some View {
        let active = NavalDoctrineCard.liveActiveFleets(in: state)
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
                        Button {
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
            if scope == "manual" && !army.manual { continue }
            if scope == "battle" && army.status != "fighting" && army.status != "sieging" { continue }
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
            let roster = Self.roster(map, state, includeLand: filter == "land", scope: landScope, search: landSearch)
            let byNation = roster.nations
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    let landCount = state.armies.reduce(0) { $0 + ($1.troops > 0 && $1.status != "destroyed" ? 1 : 0) }
                    let seaCount = NavalDoctrineCard.liveActiveFleets(in: state).count
                    SheetHeader(title: "军事", subtitle: "\(landCount) 支陆军" + (seaCount == 0 ? "" : " · \(seaCount) 支水师舰队"), seal: "军")
                    ChipPicker(items: [("overview", "军情"), ("wars", "战局"), ("land", "陆军"), ("navy", "水师")], selection: $filter)
                        .padding(.horizontal, Theme.Layout.pageInset)
                    if filter == "land" {
                        HStack(spacing: 8) {
                            ForEach([("all", "全部陆军"), ("battle", "交战围城"), ("manual", "亲自指挥")], id: \.0) { item in
                                let on = landScope == item.0
                                EditorialTactileButton(title: item.1, solid: on, compact: true, fullWidth: true) {
                                    withAnimation(Motion.tap) { landScope = item.0 }
                                }
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                        LedgerSearch(prompt: "搜军名、将领、国家或驻地", query: $landSearch, count: roster.hits)
                    }
                    // 全军交 AI: every army and fleet the player commands goes back to the war council.
                    let manual = Self.manualCounts(in: state)
                    if manual.total > 0 {
                        manualControlBar(manual)
                    }
                    let currentNavyNation = filter == "navy"
                        ? NavalDoctrineCard.effectiveNation(in: state, selected: navyDoctrineNation)
                        : nil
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
                              notice.nation == currentNavyNation {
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
                            generals: generals,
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
                                        Button {
                                            guard let live = model.resolveArmy(id: item.armyID, fallback: item.index),
                                                  live.army.nation == n,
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
                        let activeFleets = NavalDoctrineCard.liveActiveFleets(in: state)
                        let totalShips = activeFleets.reduce(0) { $0 + $1.ships }
                        let seaFights = (state.seaBattles ?? []).count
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
                        if let sbs = state.seaBattles, !sbs.isEmpty {
                            SectionLabel("当前海上会战（\(sbs.count) 处交火海域）")
                            Group2 {
                                ForEach(Array(sbs.enumerated()), id: \.offset) { idx, sb in
                                    let na = sb.count >= 4 ? Int(sb[2]) : -1
                                    let nb = sb.count >= 4 ? Int(sb[3]) : -1
                                    let sa = sb.count >= 6 ? Int(sb[4]) : 0
                                    let sbStrength = sb.count >= 6 ? Int(sb[5]) : 0
                                    Button {
                                        GameFeel.shared.tap()
                                        if sb.count >= 2 { flyTo(sb[0], sb[1]) }
                                    } label: {
                                        HStack(spacing: 8) {
                                            InkIcon(glyph: .war, size: 15, weight: 1.75).foregroundStyle(Theme.seal)
                                            HStack(spacing: 5) {
                                                if state.nations.indices.contains(na) {
                                                    NationChip(map: map, nation: na, state: state).lineLimit(1).minimumScaleFactor(0.75)
                                                }
                                                Text("⚔").font(Theme.caption).foregroundStyle(Theme.seal)
                                                if state.nations.indices.contains(nb) {
                                                    NationChip(map: map, nation: nb, state: state).lineLimit(1).minimumScaleFactor(0.75)
                                                }
                                            }
                                            .layoutPriority(1)
                                            Spacer(minLength: 4)
                                            if sa + sbStrength > 0 {
                                                Text("\(Names.wan(sa)):\(Names.wan(sbStrength))").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).fixedSize()
                                            }
                                            PaperTag(text: "观战", color: Theme.seal, size: 10.5)
                                        }
                                        .padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.giltRow)
                                    if idx < sbs.count - 1 { Divider2() }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    if filter == "navy" { fleetRoster(map, state) }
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
                if let t = Self.tourFilter ?? Self.openOn {
                    switch t {
                    case "all", "battle", "manual":
                        filter = "land"
                        landScope = t
                    default:
                        filter = t
                    }
                    Self.openOn = nil
                }
            }
            .onChange(of: filter) { _, _ in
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
            .task(id: "\(model.worldID)-\(model.worldEpoch)-\(state.day / 30)") {
                let world = model.worldID
                let epoch = model.worldEpoch
                let next = await model.generals()
                guard !Task.isCancelled, world == model.worldID, epoch == model.worldEpoch else { return }
                generals = next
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

/// One state's standing (engine diplomacyInfo).
struct DiplomacyOverview: Decodable {
    struct Pact: Decodable { let nation: Int; let kind: String; let months: Int }
    struct Truce: Decodable { let nation: Int; let days: Int }
    struct Neighbor: Decodable { let nation: Int; let troops: Int }
    struct Reason: Decodable, Identifiable { let label: String; let delta: Int; var id: String { "\(label)-\(delta)" } }
    struct TreatyTag: Decodable, Identifiable { let kind: String; let label: String; let months: Int; var id: String { "\(kind)-\(months)" } }
    struct OpinionEntry: Decodable, Identifiable {
        let nation: Int; let score: Int; let stance: String; let hegemonThreat: Int; let troops: Int
        let neighbor: Bool; let claim: Bool; let claimedBy: Bool
        let treaties: [TreatyTag]; let reasons: [Reason]
        var id: Int { nation }
    }
    struct Hegemon: Decodable, Identifiable { let nation: Int; let threat: Int; var id: Int { nation } }
    struct MediatableWar: Decodable, Identifiable { let a: Int; let b: Int; var id: String { "\(a)-\(b)" } }
    let allies: [Int]; let overlord: Int?; let vassals: [Int]; let pacts: [Pact]; let truces: [Truce]; let enemies: [Int]; let neighbors: [Neighbor]; let troops: Int
    var opinions: [OpinionEntry]? = nil
    var hegemons: [Hegemon]? = nil
    var mediatableWars: [MediatableWar]? = nil

    static func treatyLabel(_ kind: String) -> String {
        switch kind {
        case "marriage": return "联姻"
        case "trade": return "通商"
        case "defense": return "共防"
        case "access": return "通行"
        case "tribute": return "岁币"
        default: return "互不侵犯"
        }
    }
}

/// 邦交总览: the chosen state's allies, overlord and vassals, treaties, truces, wars and neighbours.
struct DiplomacyOverviewView: View {
    @ObservedObject var model: GameModel
    let map: WorldMap; let nation: Int; let day: Int; let troops: Int
    @State private var info: DiplomacyOverview?
    @State private var failed = false
    @State private var attempt = 0
    var body: some View {
        Group2 {
            if let info {
                row("盟友", info.allies, empty: "无同盟")
                Divider2()
                if let lord = info.overlord { row("宗主", [lord], empty: ""); Divider2() }
                row("附庸", info.vassals, empty: "无附庸")
                Divider2()
                row("交战", info.enemies, empty: "无战事", warn: true)
                Divider2()
                labeled("条约", info.pacts.isEmpty ? [] : info.pacts.map { ($0.nation, DiplomacyOverview.treatyLabel($0.kind) + " · 余 \($0.months) 月") }, empty: "无条约")
                Divider2()
                labeled("停战", info.truces.map { ($0.nation, "余 \($0.days) 日") }, empty: "无停战期")
                Divider2()
                labeled("接壤", info.neighbors.sorted { $0.troops > $1.troops }.map { n in
                    let ratio = troops > 0 ? Double(n.troops) / Double(troops) : 0
                    return (n.nation, "\(Names.wan(n.troops)) 兵" + (troops > 0 ? (ratio > 1.5 ? " · 强于我" : ratio < 0.67 ? " · 弱于我" : " · 相当") : ""))
                }, empty: "无接壤国")
            } else {
                PanelPending(failed: failed) { attempt += 1 }
            }
        }
        .task(id: "\(nation)-\(day / 30)-\(attempt)") { info = await model.diplomacyInfo(nation); failed = info == nil }
    }
    private func name(_ n: Int) -> String { n >= 0 && n < map.meta.nations.count ? map.meta.nations[n].name : "无主" }
    private func color(_ n: Int) -> Color { n >= 0 && n < map.meta.nations.count ? Names.color(map.meta.nations[n].color) : Theme.ink2 }
    private func row(_ title: String, _ nations: [Int], empty: String, warn: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 44, alignment: .leading)
            if nations.isEmpty { Text(empty).font(Theme.body).foregroundStyle(Theme.ink2.opacity(0.7)) }
            else {
                Text(nations.map(name).joined(separator: "、")).font(Theme.body).foregroundStyle(warn ? Theme.seal : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
    private func labeled(_ title: String, _ items: [(Int, String)], empty: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title).font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 44, alignment: .leading)
            if items.isEmpty { Text(empty).font(Theme.body).foregroundStyle(Theme.ink2.opacity(0.7)) }
            else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(color(items[i].0)).frame(width: 10, height: 10)
                            Text(name(items[i].0)).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                            Text(items[i].1).font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

struct DiplomacySheet: View {
    @ObservedObject var model: GameModel
    let say: (String) -> Void
    /// 联动: the camera to a state's capital, its page, the wars (军事 › 战局) and its records (纪事).
    var fly: (Int) -> Void = { _ in }
    var openNation: (Int) -> Void = { _ in }
    var openWars: () -> Void = {}
    var openChronicle: (Int) -> Void = { _ in }
    @State private var tab = "board"
    @State private var attacker = 0
    @State private var defender = 1
    @State private var pickingRole: PickRole? = nil
    @State private var pairInfo: DiplomacyOverview? = nil
    @State private var pairInfoKey: PairInfoKey? = nil
    @State private var pairRefreshNonce = 0
    @State private var pendingAction: PendingAction? = nil

    private struct WorldKey: Equatable {
        let id: UUID
        let epoch: Int
    }

    private struct PairInfoKey: Equatable {
        let world: UUID
        let epoch: Int
        let nation: Int
    }

    private struct EnvoyPair: Equatable {
        let source: Int
        let target: Int
    }

    private enum PendingKind: Equatable {
        case envoy(source: Int, target: Int, declareWar: Bool)
        case warPeace(warID: Int, startDay: Int, attacker: Int, defender: Int)
    }

    private struct PendingAction: Equatable {
        let world: UUID
        let epoch: Int
        let kind: PendingKind
        let token: UUID
    }

    private enum PickRole: String, Identifiable {
        case board, source, target
        var id: String { rawValue }
        var title: String {
            switch self {
            case .board: return "切换观察国家"
            case .source: return "选择发起国"
            case .target: return "选择目标国"
            }
        }
    }

    private static func aliveNations(in state: GameState, map: WorldMap) -> [Int] {
        state.nations.indices
            .filter {
                state.nations[$0].alive
                    && MilitaryOverview.resolvedNationName($0, state: state, map: map) != nil
            }
            .sorted { state.nations[$0].provinces != state.nations[$1].provinces ? state.nations[$0].provinces > state.nations[$1].provinces : $0 < $1 }
    }

    private static func areOpposed(_ a: Int, _ b: Int, in state: GameState) -> Bool {
        guard a != b,
              state.nations.indices.contains(a),
              state.nations.indices.contains(b),
              state.nations[a].alive,
              state.nations[b].alive else { return false }
        return state.wars.contains { w in
            WarParticipants(w, nationCount: state.nations.count).opposed(a, b)
        }
    }

    private func resolvedPair(in alive: [Int]) -> EnvoyPair {
        let src = alive.contains(attacker) ? attacker : (alive.first ?? -1)
        let dst = (alive.contains(defender) && defender != src) ? defender : (alive.first { $0 != src } ?? -1)
        return EnvoyPair(source: src, target: dst)
    }

    private func syncSeats(with alive: [Int]) {
        let pair = resolvedPair(in: alive)
        if attacker != pair.source { attacker = pair.source }
        if defender != pair.target { defender = pair.target }
    }

    private func resetForWorldChange(alive: [Int]) {
        pendingAction = nil
        pickingRole = nil
        pairInfo = nil
        pairInfoKey = nil
        let first = alive.first ?? -1
        let second = alive.first { $0 != first } ?? -1
        attacker = first
        defender = second
    }

    private func runEnvoyWarAction(source: Int, target: Int, declareWar: Bool) {
        guard pendingAction == nil else { return }
        let world = model.worldID
        let epoch = model.worldEpoch
        guard let liveState = model.state, let liveMap = model.map else { return }
        let liveAlive = Self.aliveNations(in: liveState, map: liveMap)
        let livePair = resolvedPair(in: liveAlive)
        guard livePair.source == source, livePair.target == target,
              source >= 0, target >= 0, source != target else { return }
        let opposed = Self.areOpposed(source, target, in: liveState)
        if declareWar && opposed {
            say("两国当前已处于交战状态")
            GameFeel.shared.notify(.error)
            return
        }
        if !declareWar && !opposed {
            say("两国当前未处于交战状态")
            GameFeel.shared.notify(.error)
            return
        }

        GameFeel.shared.tap()
        let pending = PendingAction(
            world: world,
            epoch: epoch,
            kind: .envoy(source: source, target: target, declareWar: declareWar),
            token: UUID()
        )
        pendingAction = pending
        Task { @MainActor in
            defer {
                if pendingAction == pending { pendingAction = nil }
            }
            guard pendingAction == pending,
                  model.worldID == world,
                  model.worldEpoch == epoch,
                  tab == "actions",
                  let preState = model.state,
                  let preMap = model.map else { return }
            let prePair = resolvedPair(in: Self.aliveNations(in: preState, map: preMap))
            guard prePair.source == source, prePair.target == target else { return }
            let preOpposed = Self.areOpposed(source, target, in: preState)
            if declareWar && preOpposed {
                say("两国当前已处于交战状态")
                GameFeel.shared.notify(.error)
                return
            }
            if !declareWar && !preOpposed {
                say("两国当前未处于交战状态")
                GameFeel.shared.notify(.error)
                return
            }

            let err: String?
            if declareWar {
                err = await model.declareWar(source, on: target)
            } else {
                err = await model.makePeace(source, target)
            }

            guard pendingAction == pending,
                  model.worldID == world,
                  model.worldEpoch == epoch,
                  tab == "actions",
                  let postState = model.state,
                  let postMap = model.map else { return }
            let postPair = resolvedPair(in: Self.aliveNations(in: postState, map: postMap))
            guard postPair.source == source, postPair.target == target else { return }
            if let err {
                say(err)
                GameFeel.shared.notify(.error)
            } else {
                say(declareWar ? (postState.events.last?.text ?? "已宣战") : "两国已缔结停战和约")
                GameFeel.shared.notify(.success)
                pairRefreshNonce &+= 1
            }
        }
    }

    private func runWarPeace(_ war: GameState.War) {
        guard pendingAction == nil else { return }
        let world = model.worldID
        let epoch = model.worldEpoch
        guard let liveState = model.state,
              liveState.wars.contains(where: {
                  $0.id == war.id && $0.startDay == war.startDay
                      && $0.attacker == war.attacker && $0.defender == war.defender
              }),
              Self.areOpposed(war.attacker, war.defender, in: liveState) else {
            say("这场战争已经结束")
            GameFeel.shared.notify(.error)
            return
        }

        GameFeel.shared.tap()
        let pending = PendingAction(
            world: world,
            epoch: epoch,
            kind: .warPeace(warID: war.id, startDay: war.startDay, attacker: war.attacker, defender: war.defender),
            token: UUID()
        )
        pendingAction = pending
        Task { @MainActor in
            defer {
                if pendingAction == pending { pendingAction = nil }
            }
            guard pendingAction == pending,
                  model.worldID == world,
                  model.worldEpoch == epoch,
                  tab == "wars",
                  let preState = model.state,
                  preState.wars.contains(where: {
                      $0.id == war.id && $0.startDay == war.startDay
                          && $0.attacker == war.attacker && $0.defender == war.defender
                  }),
                  Self.areOpposed(war.attacker, war.defender, in: preState) else { return }

            let err = await model.makePeace(war.attacker, war.defender)

            guard pendingAction == pending,
                  model.worldID == world,
                  model.worldEpoch == epoch,
                  tab == "wars" else { return }
            if let err {
                say(err)
                GameFeel.shared.notify(.error)
            } else {
                say("两国议和停战")
                GameFeel.shared.notify(.success)
            }
        }
    }

    var body: some View {
        if let map = model.map, let state = model.state {
            let alive = Self.aliveNations(in: state, map: map)
            let pair = resolvedPair(in: alive)
            let worldKey = WorldKey(id: model.worldID, epoch: model.worldEpoch)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "外交", subtitle: state.wars.isEmpty ? "四海承平 · 邦交纵横" : "\(state.wars.count) 场战争进行中 · \(alive.count) 国存世", seal: "盟")
                    ChipPicker(items: [("board", "邦交总览"), ("actions", "遣使缔约"), ("wars", "列国战局")], selection: $tab)
                        .padding(.horizontal, Theme.Layout.pageInset)

                    if tab == "board" {
                        DiplomacyBoard(
                            model: model, map: map, state: state, nation: max(0, pair.source),
                            fly: fly, openNation: openNation, openWars: openWars, openChronicle: openChronicle,
                            onSwitchNation: alive.count > 1 ? { pickingRole = .board } : nil
                        )
                    } else if tab == "actions" {
                        envoyPanel(map: map, state: state, pair: pair)
                    } else {
                        warsPanel(map: map, state: state, aliveCount: alive.count)
                    }
                }
                .padding(.bottom, 24)
                .onAppear {
                    syncSeats(with: alive)
                }
                .onChange(of: attacker) { _, _ in
                    syncSeats(with: alive)
                }
                .onChange(of: alive) { _, next in
                    syncSeats(with: next)
                }
                .onChange(of: pair) { _, next in
                    if let pending = pendingAction,
                       case let .envoy(src, dst, _) = pending.kind,
                       src != next.source || dst != next.target {
                        pendingAction = nil
                    }
                    if pairInfoKey?.nation != next.source {
                        pairInfo = nil
                        pairInfoKey = nil
                    }
                }
                .onChange(of: tab) { _, _ in
                    pendingAction = nil
                }
                .onChange(of: worldKey) { _, _ in
                    resetForWorldChange(alive: alive)
                }
            }
            .task(id: "\(model.worldID)-\(model.worldEpoch)-\(tab)-\(pair.source)-\(state.day / 30)-\(pairRefreshNonce)") {
                guard tab == "actions", alive.contains(pair.source) else { return }
                let key = PairInfoKey(world: model.worldID, epoch: model.worldEpoch, nation: pair.source)
                let fetched = await model.diplomacyInfo(pair.source)
                guard !Task.isCancelled,
                      model.worldID == key.world,
                      model.worldEpoch == key.epoch,
                      tab == "actions",
                      let liveState = model.state,
                      let liveMap = model.map else { return }
                let livePair = resolvedPair(in: Self.aliveNations(in: liveState, map: liveMap))
                guard livePair.source == key.nation else { return }
                pairInfo = fetched
                pairInfoKey = fetched == nil ? nil : key
            }
            .sheet(item: $pickingRole) { role in
                nationPickerSheet(role: role, map: map, state: state, alive: alive, pair: pair)
                    .presentationDetents([.medium, .fraction(0.89)])
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .font(Theme.section)
            }
        }
    }

    // MARK: - 遣使缔约：双边对席卡片 + 实时好感态势 + 宣战/议和 + 深度条约台

    @ViewBuilder
    private func envoyPanel(map: WorldMap, state: GameState, pair: EnvoyPair) -> some View {
        let src = pair.source
        let dst = pair.target
        let validPair = src != dst && state.nations.indices.contains(src) && state.nations.indices.contains(dst)
            && state.nations[src].alive && state.nations[dst].alive
        let atWar = validPair && Self.areOpposed(src, dst, in: state)
        let activeInfo = (pairInfoKey == PairInfoKey(world: model.worldID, epoch: model.worldEpoch, nation: src)) ? pairInfo : nil
        let opinion = activeInfo?.opinions?.first(where: { $0.nation == dst })
        let busy = pendingAction != nil

        SectionLabel("往来对席（轻点切换双方）")
        Group2 {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    envoySeat(roleLabel: "发起国", nation: src, map: map, state: state) { pickingRole = .source }
                    Button {
                        guard validPair else { return }
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) {
                            attacker = dst
                            defender = src
                        }
                    } label: {
                        InkIcon(glyph: .swap, size: 15, weight: 1.85)
                            .foregroundStyle(Theme.seal)
                            .frame(width: 34, height: 34)
                            .background(Theme.seal.opacity(0.10), in: Circle())
                            .overlay(Circle().strokeBorder(Theme.seal.opacity(0.28), lineWidth: 0.8))
                    }
                    .buttonStyle(PressStyle())
                    envoySeat(roleLabel: "目标国", nation: dst, map: map, state: state) { pickingRole = .target }
                }

                if validPair {
                    Divider2()
                    HStack(spacing: 10) {
                        if let opinion {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text("双边好感").font(Theme.caption).foregroundStyle(Theme.ink2)
                                    PaperTag(
                                        text: "\(opinion.stance) \(opinion.score > 0 ? "+" : "")\(opinion.score)",
                                        color: atWar || opinion.score <= -22 ? Theme.seal : opinion.score >= 25 ? Theme.jade : Theme.ink2,
                                        size: 11
                                    )
                                }
                                OpinionGauge(score: opinion.score, height: 5)
                            }
                        } else {
                            Text(atWar ? "两国正处于交战状态" : "两国当前处于和平状态")
                                .font(Theme.label).foregroundStyle(atWar ? Theme.seal : Theme.ink2)
                            Spacer()
                        }
                        if atWar {
                            Button {
                                runEnvoyWarAction(source: src, target: dst, declareWar: false)
                            } label: {
                                HStack(spacing: 5) {
                                    InkIcon(glyph: .peace, size: 14, weight: 1.85, accent: Theme.onSemanticFill.opacity(0.3))
                                    Text("立即议和")
                                }
                                    .font(Theme.label).foregroundStyle(Theme.onSemanticFill)
                                    .padding(.horizontal, 14).frame(height: 36)
                                    .background(Theme.jade, in: Capsule())
                            }
                            .buttonStyle(PressStyle())
                            .disabled(busy)
                            .opacity(busy ? 0.6 : 1)
                        } else {
                            Button {
                                runEnvoyWarAction(source: src, target: dst, declareWar: true)
                            } label: {
                                HStack(spacing: 5) {
                                    InkIcon(glyph: .war, size: 14, weight: 1.85, accent: Theme.onSemanticFill.opacity(0.3))
                                    Text("立即宣战")
                                }
                                    .font(Theme.label).foregroundStyle(Theme.onSemanticFill)
                                    .padding(.horizontal, 14).frame(height: 36)
                                    .background(Theme.seal, in: Capsule())
                            }
                            .buttonStyle(PressStyle())
                            .disabled(busy)
                            .opacity(busy ? 0.6 : 1)
                        }
                    }
                }
            }
            .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("条约、联姻与博弈")
        DiplomaticActions(model: model, source: src, target: dst, say: say)
            .id("\(model.worldID)-\(model.worldEpoch)-\(src)-\(dst)")
            .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func envoySeat(roleLabel: String, nation: Int, map: WorldMap, state: GameState, action: @escaping () -> Void) -> some View {
        let valid = state.nations.indices.contains(nation)
            && state.nations[nation].alive
            && MilitaryOverview.resolvedNationName(nation, state: state, map: map) != nil
        let color = valid ? MilitaryOverview.resolvedNationColor(nation, state: state, map: map) : Theme.ink2
        let title = valid ? MilitaryOverview.resolvedNationShortName(nation, state: state, map: map) : "请选择"
        let provs = valid ? state.nations[nation].provinces : 0
        return Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(color).frame(width: 6, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(roleLabel).font(Theme.kai(11)).foregroundStyle(Theme.ink2)
                    Text(title).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                    if valid { Text("\(provs) 州").font(Theme.kai(10)).foregroundStyle(Theme.ink2).monospacedDigit() }
                }
                Spacer(minLength: 2)
                InkIcon(glyph: .chevronDown, size: 12, weight: 1.8).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.paper.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.ink.opacity(0.14), lineWidth: 0.85))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    // MARK: - 列国战局

    @ViewBuilder
    private func warsPanel(map: WorldMap, state: GameState, aliveCount: Int) -> some View {
        let belligerents = Set(state.wars.flatMap { [$0.attacker, $0.defender] + $0.participants.map(\.nation) }).count
        let besieged = MilitaryOverview.sieges(in: state, provinceCount: map.meta.provinces.count, nation: nil).allCount
        let busy = pendingAction != nil
        StatStrip(tiles: [
            StatTile(label: "进行战事", value: "\(state.wars.count)", warn: !state.wars.isEmpty),
            StatTile(label: "参战列国", value: "\(belligerents)"),
            StatTile(label: "围城战场", value: "\(besieged)", warn: besieged > 0),
            StatTile(label: "天下存国", value: "\(aliveCount)"),
        ])

        SectionLabel(state.wars.isEmpty ? "当前战事" : "列国战事（\(state.wars.count) 场）")
        if state.wars.isEmpty {
            Group2 { Row(label: "战事", value: "天下太平，暂无交战") }
                .padding(.horizontal, Theme.Layout.pageInset)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(state.wars) { war in
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 6) {
                            Button {
                                GameFeel.shared.tap()
                                openNation(war.attacker)
                            } label: { NationChip(map: map, nation: war.attacker, state: state) }
                            .buttonStyle(PressStyle())
                            InkIcon(glyph: .war, size: 14, weight: 1.9).foregroundStyle(Theme.seal)
                            Button {
                                GameFeel.shared.tap()
                                openNation(war.defender)
                            } label: { NationChip(map: map, nation: war.defender, state: state) }
                            .buttonStyle(PressStyle())
                            Spacer(minLength: 4)
                            LinkSeal(mark: "都", color: Theme.ink2) { fly(war.defender) }
                            Button {
                                runWarPeace(war)
                            } label: {
                                Text("议和").font(Theme.label).foregroundStyle(Theme.jade)
                                    .padding(.horizontal, 11).frame(height: 28)
                                    .background(Theme.jadeWash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.jade.opacity(0.38), lineWidth: 0.8))
                            }
                            .buttonStyle(PressStyle())
                            .disabled(busy)
                            .opacity(busy ? 0.6 : 1)
                        }
                        let meta = [war.casusBelli, war.goal].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !meta.isEmpty { Text(meta).font(Theme.label).foregroundStyle(Theme.ink2) }
                        if war.participants.count > 2 {
                            let names = war.participants.compactMap { p in
                                MilitaryOverview.resolvedNationName(p.nation, state: state, map: map)
                            }
                            if !names.isEmpty {
                                Text("参战：" + names.joined(separator: "、"))
                                    .font(Theme.caption).foregroundStyle(Theme.ink2)
                            }
                        }
                        WarBalance(map: map, state: state, war: war)
                    }
                    .padding(14)
                    .paperCard(tint: Theme.seal)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 选国弹窗

    @ViewBuilder
    private func nationPickerSheet(role: PickRole, map: WorldMap, state: GameState, alive: [Int], pair: EnvoyPair) -> some View {
        let excluded = role == .target ? pair.source : -1
        let list = alive.filter { $0 != excluded }
        let selected = role == .target ? pair.target : pair.source
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: role.title, subtitle: "按疆域规模排序，轻点即选", seal: "选")
                Group2 {
                    ForEach(Array(list.enumerated()), id: \.element) { idx, n in
                        let on = n == selected
                        let troops = state.armies.reduce(0) { $1.nation == n && $1.troops > 0 && $1.status != "destroyed" ? $0 + $1.troops : $0 }
                        let color = MilitaryOverview.resolvedNationColor(n, state: state, map: map)
                        let title = MilitaryOverview.resolvedNationName(n, state: state, map: map) ?? "未明"
                        Button {
                            GameFeel.shared.tap()
                            if role == .target { defender = n } else { attacker = n }
                            pickingRole = nil
                        } label: {
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(color).frame(width: 8, height: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title).font(Theme.section).foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                    Text("\(state.nations[n].provinces) 州 · \(Names.wan(troops)) 兵").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                                }
                                Spacer()
                                if on {
                                    PhosphorIcon(glyph: .check, size: 15, weight: .fill).foregroundStyle(Theme.seal)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(on ? Theme.tealInk.opacity(0.06) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        if idx < list.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
    }
}

/// The chronicle as a hand scroll: wooden rods, entries brushed in newest first, war in vermilion,
/// peace in jade, the newest marked with a small seal.
/// 天下大势: the great powers' share of the land, the wars and the states still standing.
struct WorldSummary: View {
    @ObservedObject var model: GameModel

    private func nationName(_ n: Int, state: GameState, map: WorldMap) -> String {
        if state.nations.indices.contains(n),
           let live = state.nations[n].name?.trimmingCharacters(in: .whitespacesAndNewlines), !live.isEmpty {
            return live
        }
        return map.meta.nations.indices.contains(n) ? map.meta.nations[n].name : "无名政权"
    }

    private func nationColor(_ n: Int, state: GameState, map: WorldMap) -> Color {
        if state.nations.indices.contains(n),
           let css = state.nations[n].color?.trimmingCharacters(in: .whitespacesAndNewlines), !css.isEmpty {
            return Names.color(css)
        }
        return map.meta.nations.indices.contains(n) ? Names.color(map.meta.nations[n].color) : Theme.ink2
    }

    var body: some View {
        if let state = model.state, let map = model.map {
            let total = max(1, state.owners.filter { $0 >= 0 }.count)
            let powers = state.nations.indices.filter {
                state.nations[$0].alive && ($0 < map.meta.nations.count || state.nations[$0].name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            }
            .sorted { a, b in
                let pa = state.nations[a].provinces, pb = state.nations[b].provinces
                return pa != pb ? pa > pb : a < b
            }
            .prefix(4)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("天下大势").font(Theme.section).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("\(state.nations.filter(\.alive).count) 国 · \(state.wars.count) 场战争").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                }
                // The land in one band, each great power its colour.
                let summaryBars: [GiltBarChartItem] = Array(powers).enumerated().map { idx, n in
                    let label = nationName(n, state: state, map: map)
                    return GiltBarChartItem(
                        id: "\(n)",
                        label: String(MapLayers.stateLabel(label, full: false).prefix(3)),
                        value: Double(state.nations[n].provinces),
                        displayValue: "\(state.nations[n].provinces)州",
                        highlighted: idx == 0
                    )
                }
                if !summaryBars.isEmpty {
                    GiltBarChart(items: summaryBars, chartHeight: 74)
                }
                ForEach(Array(powers.enumerated()), id: \.element) { i, n in
                    HStack(spacing: 8) {
                        Text(ChineseNumeral.of(i + 1)).font(Theme.label).foregroundStyle(Theme.seal).frame(width: 22)
                        RoundedRectangle(cornerRadius: 2).fill(nationColor(n, state: state, map: map)).frame(width: 10, height: 10)
                        Text(nationName(n, state: state, map: map)).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                        Text("\(Int((Double(state.nations[n].provinces) / Double(max(1, total)) * 100).rounded()))%").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                    }
                }
            }
            .padding(14)
            .paperCard()
        }
    }
}

struct ChronicleSheet: View {
    @ObservedObject var model: GameModel
    var fly: (Int) -> Void = { _ in }
    var openReplay: (Int?) -> Void = { _ in }
    @State private var page = "annals"
    @State private var category = "all"
    @State private var entries: [ChronicleEntry] = []
    @State private var annalsReady = false
    @Environment(\.accessibilityReduceMotion) private var annalsReduceMotion
    @State private var open: String?
    @State private var limit = 80
    /// 岁纪 counts every kind of record, whatever category is listed below.
    @State private var digest: [ChronicleEntry] = []
    @State private var timeline: ReplayTimelineData?
    /// 只看一国 and 搜寻: the list narrowed to one state's records or to a word.
    @State private var nationFilter: Int?
    /// 联动: another page asks for one state's records once (外交 › 史).
    static var openNation: Int?
    @State private var keyword = ""
    /// v17.4.0 / v21.0.0 史实风云推演台：形势驱动事件列表、自由度与触发分层筛选状态
    @State private var trackerItems: [HistoricalEvents.EventStatusSnapshot] = []
    @State private var trackerLoaded = false
    @State private var trackerKindFilter: String = "all"
    /// v23.0.0 局内「史典速查」多时代高速百科（剧本 / 古今城池 / 历史事件 / 国家精神 / 历代名将）
    @State private var encQuery: String = ""
    @State private var encKind: String = "all"
    @State private var encResults: [EncyclopediaIndex.Entry] = []
    @State private var encStats: EncyclopediaIndex.IndexStats = EncyclopediaIndex.shared.stats
    @State private var encReady: Bool = false
    @State private var sailingYear: Int? = nil
    @State private var filterYear: Int?
    @State private var exportedChronicle: ExportFile? = nil
    @State private var freedomBusyWorld: WorldSessionKey? = nil
    @State private var freedomGeneration: UInt64 = 0
    @State private var exportBusyWorld: WorldSessionKey? = nil
    @State private var exportGeneration: UInt64 = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct WorldSessionKey: Equatable {
        let id: UUID
        let epoch: Int
    }

    private var worldKey: WorldSessionKey {
        WorldSessionKey(id: model.worldID, epoch: model.worldEpoch)
    }

    private var isFreedomBusy: Bool { freedomBusyWorld == worldKey }
    private var isExportBusy: Bool { exportBusyWorld == worldKey }

    private enum HistoricalFreedomOption: String, CaseIterable, Identifiable {
        case strict
        case dynamic
        case sandbox

        var id: String { rawValue }
        var title: String {
            switch self {
            case .strict: return "严格史实"
            case .dynamic: return "动态推演"
            case .sandbox: return "彻底沙盒"
            }
        }
        var caption: String {
            switch self {
            case .strict: return "紧贴史实窗口与阵营锁盟，列强按历史剧本推进"
            case .dynamic: return "以真实战局形势为核，占城临城方触发大事，兼顾推演变数"
            case .sandbox: return "解除历史铁幕与阵营锁，列国依现实实力自由合纵连横"
            }
        }
    }

    private struct YearGroup: Identifiable {
        let id: Int
        var items: [ChronicleEntry]
    }

    private func liveNationName(_ index: Int, full: Bool = false) -> String? {
        if let live = model.state?.nations, live.indices.contains(index),
           let name = live[index].name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return MapLayers.stateLabel(name, full: full)
        }
        guard let map = model.map, map.meta.nations.indices.contains(index) else { return nil }
        let fallback = map.meta.nations[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fallback.isEmpty else { return nil }
        return MapLayers.stateLabel(fallback, full: full)
    }

    private func matchesNationQuery(_ entry: ChronicleEntry, query: String) -> Bool {
        for nid in entry.nations {
            if let liveFull = liveNationName(nid, full: true),
               liveFull.localizedCaseInsensitiveContains(query) {
                return true
            }
            if let liveShort = liveNationName(nid, full: false),
               liveShort.localizedCaseInsensitiveContains(query) {
                return true
            }
            if let map = model.map, map.meta.nations.indices.contains(nid),
               map.meta.nations[nid].name.localizedCaseInsensitiveContains(query) {
                return true
            }
        }
        return false
    }

    private var shown: [ChronicleEntry] {
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if nationFilter == nil && filterYear == nil && query.isEmpty { return entries }
        return entries.filter { entry in
            if let year = filterYear, yearOf(entry.day) != year { return false }
            if let nation = nationFilter, !entry.nations.contains(nation) { return false }
            return query.isEmpty
                || entry.text.localizedCaseInsensitiveContains(query)
                || entry.reason.localizedCaseInsensitiveContains(query)
                || matchesNationQuery(entry, query: query)
        }
    }
    private func yearLabel(_ year: Int) -> String { year > 0 ? "\(year)" : "前\(year < 0 ? -year : 1)" }
    private var filterName: String? {
        guard let n = nationFilter else { return nil }
        return liveNationName(n, full: false)
    }

    private func resetForWorldChange() {
        entries = []
        annalsReady = false
        open = nil
        limit = 80
        digest = []
        timeline = nil
        nationFilter = nil
        filterYear = nil
        sailingYear = nil
        keyword = ""
        trackerItems = []
        trackerLoaded = false
        trackerKindFilter = "all"
        exportedChronicle = nil
        freedomGeneration &+= 1
        freedomBusyWorld = nil
        exportGeneration &+= 1
        exportBusyWorld = nil
    }
    static let categories: [(String, String)] = [
        ("all", "要闻"), ("war", "战争"), ("territory", "领土"), ("politics", "政权"),
        ("diplomacy", "外交"), ("reform", "制度"), ("culture", "文化"), ("religion", "宗教"),
        ("family", "家族"), ("events", "人事")
    ]
    private var era: String { (model.state?.era).flatMap { $0.isEmpty ? nil : $0 } ?? "公元" }
    /// The year of a day (the calendar runs 365¼ days a year from the state's current date).
    private func yearOf(_ day: Int) -> Int {
        guard let s = model.state else { return 1 }
        let dayOfYear = Double(s.date.month - 1) * 30.44 + Double(s.date.day - 1)
        return s.displayYear + Int(((dayOfYear - Double(s.day - day)) / 365.25).rounded(.down))
    }

    private func grouped(_ list: [ChronicleEntry]) -> [YearGroup] {
        var out: [YearGroup] = []
        for e in list {
            let y = yearOf(e.day)
            if out.last?.id == y {
                out[out.count - 1].items.append(e)
            } else {
                out.append(YearGroup(id: y, items: [e]))
            }
        }
        return out
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                SheetHeader(title: "史记", subtitle: model.state?.dateText, seal: "史")

                ChipPicker(items: [("annals", "编年大事"), ("tracker", "风云推演台"), ("era", "兴衰长卷"), ("encyclopedia", "史典速查")], selection: $page)
                    .padding(.horizontal, Theme.Layout.pageInset)

                if page == "annals" {
                    ViewBoundary {
                        annalsBody { yr in
                            withAnimation(Motion.drift) {
                                scrollProxy.scrollTo("chronicle-year-\(yr)", anchor: .top)
                            }
                        }
                    }
                } else if page == "tracker" {
                    ViewBoundary { trackerBody }
                } else if page == "encyclopedia" {
                    ViewBoundary { encyclopediaBody }
                } else {
                    ViewBoundary { eraOverviewBody }
                }
            }
            .padding(.bottom, 40)
        }
        }
        .scrollIndicators(.hidden)
        .sheet(item: $exportedChronicle) { file in
            ShareSheet(items: [file.url])
        }
        .onAppear {
            if let n = Self.openNation { nationFilter = n; Self.openNation = nil }
        }
        .onChange(of: worldKey) { _, _ in resetForWorldChange() }
        .onChange(of: category) { _, _ in limit = 80; open = nil }
        .onChange(of: keyword) { _, _ in limit = 80; open = nil }
        .onChange(of: filterYear) { _, _ in limit = 80; open = nil }
        .onChange(of: nationFilter) { _, _ in limit = 80; open = nil }
        .task(id: "\(model.worldID)-\(model.worldEpoch)-\(category)-\((model.state?.day ?? 0) / 30)") {
            let reqWorld = model.worldID
            let reqEpoch = model.worldEpoch
            let requested = category
            let result = await model.chronicle(requested)
            guard !Task.isCancelled,
                  reqWorld == model.worldID,
                  reqEpoch == model.worldEpoch,
                  requested == category else { return }
            entries = result
            annalsReady = true
        }
        .task(id: "\(model.worldID)-\(model.worldEpoch)-\(page)-\((model.state?.day ?? 0) / 10)-\(model.activeHistoricalFreedom)") {
            let reqWorld = model.worldID
            let reqEpoch = model.worldEpoch
            if page == "era" {
                let history = await model.chronicle("all")
                guard !Task.isCancelled, reqWorld == model.worldID, reqEpoch == model.worldEpoch, page == "era" else { return }
                let replay = await model.replayTimeline()
                guard !Task.isCancelled, reqWorld == model.worldID, reqEpoch == model.worldEpoch, page == "era" else { return }
                digest = history
                timeline = replay
            } else if page == "tracker" {
                let res = await model.historicalEventStatuses()
                guard !Task.isCancelled, reqWorld == model.worldID, reqEpoch == model.worldEpoch, page == "tracker" else { return }
                trackerItems = res.items
                trackerLoaded = true
            }
        }
        .task(id: "\(page)|\(encKind)|\(encQuery)") {
            guard page == "encyclopedia" else { return }
            if !encQuery.isEmpty { try? await Task.sleep(nanoseconds: 135_000_000) }
            guard !Task.isCancelled else { return }
            await refreshEncyclopedia()
        }
    }

    @ViewBuilder
    private func annalsBody(onJumpYear: @escaping (Int) -> Void) -> some View {
        let allShown = shown
        let visible = Array(allShown.prefix(limit))
        let groups = grouped(visible)
        let newestId = allShown.first?.id

        // Gilt Frontispiece 史册顶部唯一 1pt 淡金空心重点卡（零填充零投影 + 迷你金线盾徽 + 交互青回放入口）
        GiltOutlinedCard(padding: 13) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    replayBannerHeading(fixedText: false)
                    VStack(spacing: 8) {
                        replayBannerActions(fullWidth: true)
                    }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) {
                        replayBannerHeading(fixedText: true)
                        Spacer(minLength: 8)
                        HStack(spacing: 8) {
                            replayBannerActions(fullWidth: false)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        replayBannerHeading(fixedText: false)
                        HStack(spacing: 8) {
                            replayBannerActions(fullWidth: true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        ChronicleFilterBar(keyword: $keyword, nation: filterName, clearNation: { nationFilter = nil },
                           year: filterYear.map { yearLabel($0) + "年" }, clearYear: { filterYear = nil },
                           count: allShown.count)
            .padding(.horizontal, Theme.Layout.pageInset)
        ChipPicker(items: Self.categories, selection: $category)
            .padding(.horizontal, Theme.Layout.pageInset)

        if groups.count >= 5 {
            SailingChronicleTOC(
                years: groups.map(\.id),
                selectedYear: $sailingYear,
                formatYear: { y in y <= 0 ? "前\(y < 0 ? -y : 1)年" : "\(y)年" },
                onSelect: { yr in onJumpYear(yr) }
            )
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        if groups.isEmpty && annalsReady {
            Group2 {
                Row(label: "史册记载", value: keyword.isEmpty && nationFilter == nil && filterYear == nil ? "尚无记载" : "未找到相符的纪事")
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        } else {
            ForEach(groups) { group in
                let y = group.id
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            let isBCE = y <= 0
                            let absY = isBCE ? (y < 0 ? -y : 1) : y
                            let eraEnded = era.hasSuffix("年") || era.hasSuffix("载")
                            Text(isBCE ? (era == "公元" ? "公元前" : "\(era)（前") : (eraEnded ? "\(era)（" : era))
                                .font(Theme.serif(15))
                                .foregroundStyle(Theme.ink)
                                .tracking(1.2)
                            Text("\(absY)")
                                .font(Theme.numeral(28))
                                .foregroundStyle(Theme.ink)
                                .monospacedDigit()
                            Text((isBCE && era != "公元") || (!isBCE && eraEnded) ? "年）" : "年")
                                .font(Theme.serif(14))
                                .foregroundStyle(Theme.ink2)
                        }
                        Spacer()
                        EditorialValueText("\(group.items.count) 记", size: 12.5, color: Theme.inkSoft)
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 10)
                    EditorialDivider()

                    ForEach(group.items) { e in
                        chronicleRow(e, isNewest: e.id == newestId)
                            .overlay(alignment: .bottom) { EditorialDivider() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .id("chronicle-year-\(y)")
            }

            if allShown.count > limit {
                Button {
                    GameFeel.shared.tap()
                    withAnimation(Motion.panel) { limit += 80 }
                } label: {
                    SecondaryLabel(title: "加载更早史册（余 \(allShown.count - limit) 条）", symbol: "book.pages")
                }
                .buttonStyle(PressStyle())
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }

    private func exportChronicle() {
        guard !isExportBusy else { return }
        GameFeel.shared.tap()
        let reqKey = worldKey
        let reqDay = model.state?.day ?? 0
        exportGeneration &+= 1
        let token = exportGeneration
        exportBusyWorld = reqKey
        Task { @MainActor in
            defer {
                if exportGeneration == token && exportBusyWorld == reqKey {
                    exportBusyWorld = nil
                }
            }
            guard worldKey == reqKey, exportGeneration == token,
                  let md = await model.native.exportChronicleMarkdown(worldTitle: "列国纪", maxEvents: 240) else { return }
            guard worldKey == reqKey, exportGeneration == token else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("lieguoji-chronicle-d\(reqDay).md")
            if (try? md.write(to: url, atomically: true, encoding: .utf8)) != nil {
                exportedChronicle = ExportFile(url: url)
            }
        }
    }

    private func replayBannerHeading(fixedText: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            FrontispieceShieldEmblem(width: 24, height: 33, mini: true)
            VStack(alignment: .leading, spacing: 3) {
                Text("山河回放")
                    .font(Theme.serif(16))
                    .foregroundStyle(Theme.ink)
                    .tracking(1.0)
                    .lineLimit(fixedText ? 1 : 2)
                    .fixedSize(horizontal: fixedText, vertical: !fixedText)
                Text("纵览版图兴替")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(fixedText ? 1 : 2)
                    .fixedSize(horizontal: fixedText, vertical: !fixedText)
            }
        }
    }

    @ViewBuilder
    private func replayBannerActions(fullWidth: Bool) -> some View {
        Button {
            exportChronicle()
        } label: {
            Text("导出")
                .font(Theme.sans(12.5, weight: .regular))
                .foregroundStyle(Theme.tealInk)
                .lineLimit(1)
                .fixedSize(horizontal: !fullWidth, vertical: false)
                .padding(.horizontal, 10)
                .frame(
                    minWidth: GiltTokens.Space.minTouch,
                    maxWidth: fullWidth ? .infinity : nil,
                    minHeight: GiltTokens.Space.minTouch
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .disabled(isExportBusy)
        .opacity(isExportBusy ? 0.55 : 1)

        Button {
            GameFeel.shared.tap()
            openReplay(nil)
        } label: {
            HStack(spacing: 3) {
                Text("回放")
                    .font(Theme.sans(13.5, weight: .regular))
                    .lineLimit(1)
                    .fixedSize(horizontal: !fullWidth, vertical: false)
                PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light)
            }
            .foregroundStyle(Theme.tealInk)
            .padding(.horizontal, 10)
            .frame(
                minWidth: GiltTokens.Space.minTouch,
                maxWidth: fullWidth ? .infinity : nil,
                minHeight: GiltTokens.Space.minTouch
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }

    @ViewBuilder
    private func chronicleActionButtons(for e: ChronicleEntry, fullWidth: Bool) -> some View {
        if let place = e.province {
            Button {
                GameFeel.shared.tap()
                fly(place)
            } label: {
                HStack(spacing: 5) {
                    PhosphorIcon(glyph: .locate, size: 13, weight: .light)
                    Text("定位舆图")
                        .font(Theme.sans(12.5, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: !fullWidth, vertical: false)
                }
                .foregroundStyle(Theme.tealInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(
                    minWidth: GiltTokens.Space.minTouch,
                    maxWidth: fullWidth ? .infinity : nil,
                    minHeight: GiltTokens.Space.minTouch
                )
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.85))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
        }
        Button {
            GameFeel.shared.tap()
            openReplay(e.day)
        } label: {
            HStack(spacing: 5) {
                PhosphorIcon(glyph: .replay, size: 13, weight: .light)
                Text("此日回放")
                    .font(Theme.sans(12.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: !fullWidth, vertical: false)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(
                minWidth: GiltTokens.Space.minTouch,
                maxWidth: fullWidth ? .infinity : nil,
                minHeight: GiltTokens.Space.minTouch
            )
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.ink.opacity(0.28), lineWidth: 0.75))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    @ViewBuilder
    private func chronicleRow(_ e: ChronicleEntry, isNewest: Bool) -> some View {
        let isOpen = open == e.id
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(annalsReduceMotion ? nil : .easeOut(duration: 0.17)) { open = isOpen ? nil : e.id }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    KindSeal(kind: .of(e.kind), size: 16).padding(.top, 3)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(e.text)
                            .font(Theme.sans(14.5))
                            .foregroundStyle(Theme.ink)
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        if isOpen, !e.reason.isEmpty {
                            Text(e.reason)
                                .font(Theme.sans(13))
                                .foregroundStyle(Theme.ink2)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 6)
                    if isNewest {
                        PaperTag(text: "新", color: Theme.tealInk, size: 11)
                    } else {
                        PhosphorIcon(glyph: .chevronDown, size: 12, weight: .light)
                            .foregroundStyle(Theme.ink2.opacity(0.65))
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .padding(.top, 5)
                    }
                }
                .frame(minHeight: GiltTokens.Space.minTouch, alignment: .top)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)

            ChronicleEntryMeta(entry: e, map: model.map, today: model.state?.day ?? e.day) { n in
                GameFeel.shared.tap()
                withAnimation(Motion.tap) { nationFilter = nationFilter == n ? nil : n }
            }
            .padding(.leading, 28)

            if isOpen {
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            chronicleActionButtons(for: e, fullWidth: true)
                        }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                chronicleActionButtons(for: e, fullWidth: false)
                                Spacer(minLength: 0)
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                chronicleActionButtons(for: e, fullWidth: true)
                            }
                        }
                    }
                }
                .padding(.leading, typeSize.isAccessibilitySize ? 0 : 28)
                .padding(.top, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 14)
        .background(isOpen ? Theme.ink.opacity(0.028) : Color.clear)
    }

    @ViewBuilder
    private var eraOverviewBody: some View {
        WorldSummary(model: model)
            .padding(.horizontal, Theme.Layout.pageInset)

        if let tl = timeline, tl.frames.count >= 2 {
            ChronicleDynastyScroll(timeline: tl) { day in
                GameFeel.shared.tap()
                openReplay(day)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            if let opening = tl.frames.first, let latest = tl.frames.last, opening.day != latest.day {
                ChronicleEraCompareCard(timeline: tl, opening: opening, latest: latest)
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
        } else {
            Group2 {
                Row(label: "兴衰长卷", value: "推演满 30 天并留存历史帧后自动生成")
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        ChronicleDigest(entries: digest, yearOf: yearOf, yearText: yearLabel) { year in
            filterYear = year
            keyword = ""
            nationFilter = nil
            category = "all"
            entries = digest
            open = nil
            limit = 80
            annalsReady = true
            page = "annals"
        }
            .padding(.horizontal, Theme.Layout.pageInset)
    }

    private struct TrackerFilterChip: Identifiable {
        let id: String
        let title: String
    }

    private static let trackerFilters: [TrackerFilterChip] = [
        TrackerFilterChip(id: "all", title: "全部"),
        TrackerFilterChip(id: "situation", title: "战局实控"),
        TrackerFilterChip(id: "causal", title: "因果链"),
        TrackerFilterChip(id: "chronicle", title: "时代编年"),
    ]

    private func selectHistoricalFreedom(_ opt: HistoricalFreedomOption) {
        guard !isFreedomBusy else { return }
        GameFeel.shared.tap()
        let reqKey = worldKey
        let freedomRaw = opt.rawValue
        freedomGeneration &+= 1
        let token = freedomGeneration
        freedomBusyWorld = reqKey
        Task { @MainActor in
            defer {
                if freedomGeneration == token && freedomBusyWorld == reqKey {
                    freedomBusyWorld = nil
                }
            }
            guard worldKey == reqKey, freedomGeneration == token else { return }
            await model.setHistoricalFreedom(freedomRaw)
            guard worldKey == reqKey, freedomGeneration == token else { return }
            let refreshed = await model.historicalEventStatuses()
            guard worldKey == reqKey, freedomGeneration == token else { return }
            trackerItems = refreshed.items
            trackerLoaded = true
        }
    }

    private func freedomOptionButton(_ opt: HistoricalFreedomOption, active: Bool, fixedText: Bool) -> some View {
        Button {
            selectHistoricalFreedom(opt)
        } label: {
            Text(opt.title)
                .font(active ? Theme.serif(14.5) : Theme.label)
                .tracking(active ? 0.8 : 0.3)
                .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                .lineLimit(fixedText ? 1 : 2)
                .fixedSize(horizontal: fixedText, vertical: !fixedText)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                        .fill(active ? Theme.mark : Theme.paperLight)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                        .strokeBorder(active ? Theme.goldRim : Theme.line, lineWidth: 0.75)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(isFreedomBusy)
        .opacity(isFreedomBusy && !active ? 0.65 : 1)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func trackerFilterChipButton(_ chip: TrackerFilterChip, selected: Bool, fixedText: Bool) -> some View {
        Button {
            GameFeel.shared.tap()
            withAnimation(Motion.tap) { trackerKindFilter = chip.id }
        } label: {
            Text(chip.title)
                .font(selected ? Theme.serif(13.5) : Theme.caption)
                .foregroundStyle(selected ? Theme.tealInk : Theme.ink2)
                .lineLimit(fixedText ? 1 : 2)
                .fixedSize(horizontal: fixedText, vertical: !fixedText)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                        .fill(selected ? Theme.mark : Theme.paperLight)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                        .strokeBorder(selected ? Theme.goldRim : Theme.hairline, lineWidth: 0.75)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var trackerBody: some View {
        let currentFreedom = HistoricalFreedomOption(rawValue: model.activeHistoricalFreedom) ?? .dynamic
        let filteredAll: [HistoricalEvents.EventStatusSnapshot] = {
            if trackerKindFilter == "all" { return trackerItems }
            if trackerKindFilter == "causal" {
                return trackerItems.filter { ($0.triggerKind ?? "chronicle") == "causal" || !($0.prerequisiteTitles ?? []).isEmpty }
            }
            return trackerItems.filter { ($0.triggerKind ?? "chronicle") == trackerKindFilter }
        }()
        let activeItems = filteredAll.filter { $0.status == "ready" || $0.status == "pending" }
        let settledItems = filteredAll.filter { $0.status == "fired" || $0.status == "obsolete" }

        VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
            VStack(alignment: .leading, spacing: 12) {
                EditorialSectionHeader(title: "史实自由度", icon: .chronicle)

                if typeSize.isAccessibilitySize {
                    VStack(spacing: 8) {
                        ForEach(HistoricalFreedomOption.allCases) { opt in
                            freedomOptionButton(opt, active: currentFreedom == opt, fixedText: false)
                        }
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            ForEach(HistoricalFreedomOption.allCases) { opt in
                                freedomOptionButton(opt, active: currentFreedom == opt, fixedText: true)
                            }
                        }
                        VStack(spacing: 8) {
                            ForEach(HistoricalFreedomOption.allCases) { opt in
                                freedomOptionButton(opt, active: currentFreedom == opt, fixedText: false)
                            }
                        }
                    }
                }

                Text(currentFreedom.caption)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            VStack(alignment: .leading, spacing: 12) {
                EditorialSectionHeader(
                    title: "风云将起 · 形势核验",
                    icon: .flag,
                    trailing: activeItems.isEmpty ? nil : "待发 \(activeItems.count) 件"
                )

                if trackerLoaded && !trackerItems.isEmpty {
                    if typeSize.isAccessibilitySize {
                        VStack(spacing: 6) {
                            ForEach(Self.trackerFilters) { chip in
                                trackerFilterChipButton(chip, selected: trackerKindFilter == chip.id, fixedText: false)
                            }
                        }
                    } else if typeSize >= .xxLarge {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                            ForEach(Self.trackerFilters) { chip in
                                trackerFilterChipButton(chip, selected: trackerKindFilter == chip.id, fixedText: false)
                            }
                        }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                ForEach(Self.trackerFilters) { chip in
                                    trackerFilterChipButton(chip, selected: trackerKindFilter == chip.id, fixedText: true)
                                }
                            }
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                                ForEach(Self.trackerFilters) { chip in
                                    trackerFilterChipButton(chip, selected: trackerKindFilter == chip.id, fixedText: false)
                                }
                            }
                        }
                    }
                }

                if !trackerLoaded {
                    Text("正在勘察天下形势与战局条件…")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                        .padding(Theme.Layout.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                } else if trackerItems.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("当前为自由演义世界")
                            .font(Theme.serif(15.5))
                            .foregroundStyle(Theme.ink)
                        Text("风云推演台实时追踪 \(HistoricalScenarios.allScenarios.count) 部官方历史剧本的占城、战线与季节形势条件；若开启官方史诗剧本，此处将逐条列示待发大事进度。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineSpacing(4)
                    }
                    .padding(Theme.Layout.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                } else if activeItems.isEmpty {
                    Text("本剧本核心历史风云均已尘埃落定或随战局变迁而改写。")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                        .padding(Theme.Layout.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                } else {
                    ForEach(activeItems.prefix(24)) { item in
                        trackerEventCard(item)
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            if !settledItems.isEmpty {
                FoldSection(
                    "已发与过期事件（\(settledItems.count)）",
                    expanded: false,
                    summary: "已触发 \(settledItems.filter { $0.status == "fired" }.count) · 改写作废 \(settledItems.filter { $0.status == "obsolete" }.count)"
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(settledItems.prefix(36)) { item in
                            trackerEventCard(item)
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }

    private func refreshEncyclopedia() async {
        let q = encQuery
        let kindRaw = encKind
        let hotRoot = HotPackManager.rootURL
        let out = await Task.detached(priority: .userInitiated) { () -> (EncyclopediaIndex.IndexStats, [EncyclopediaIndex.Entry]) in
            var st = EncyclopediaIndex.shared.stats
            if st.totalEntries == 0 {
                st = EncyclopediaIndex.shared.rebuild(hotPackRoot: hotRoot)
            }
            let k = EncyclopediaIndex.EntryKind(rawValue: kindRaw)
            let hits = EncyclopediaIndex.shared.search(query: q, kind: k, limit: 40)
            return (st, hits)
        }.value
        guard !Task.isCancelled, page == "encyclopedia", encQuery == q, encKind == kindRaw else { return }
        encStats = out.0
        encResults = out.1
        encReady = true
    }

    private func encKindBadge(_ kind: EncyclopediaIndex.EntryKind) -> (String, Color) {
        switch kind {
        case .scenario: return ("剧本", Theme.seal)
        case .city: return ("城池", Theme.jade)
        case .event: return ("大事", Theme.gold)
        case .spirit: return ("精神", Theme.ink)
        case .figure: return ("人物", Theme.ink2)
        }
    }

    @ViewBuilder
    private var encyclopediaBody: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
            VStack(alignment: .leading, spacing: 10) {
                EditorialSectionHeader(
                    title: "五千年古今史典",
                    icon: .chronicle,
                    trailing: encReady ? "已录 \(encStats.totalEntries) 条" : "索引中"
                )
                HStack(spacing: 10) {
                    InkIcon(glyph: .search, size: 15)
                        .foregroundStyle(Theme.ink2)
                    TextField("搜古今城名（如 奉天/长安/君士坦丁堡）、剧本、事件或名将…", text: $encQuery)
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    if !encQuery.isEmpty {
                        Button {
                            encQuery = ""
                        } label: {
                            InkIcon(glyph: .close, size: 14)
                                .foregroundStyle(Theme.ink2)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.giltRow)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.75))

                ChipPicker(
                    items: [
                        ("all", "全典"),
                        ("scenario", "剧本(\(encStats.scenarioCount))"),
                        ("city", "城池古今名"),
                        ("event", "大事(\(encStats.eventCount))"),
                        ("spirit", "国家精神"),
                        ("figure", "人物"),
                    ],
                    selection: $encKind
                )
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            VStack(alignment: .leading, spacing: 10) {
                if !encReady {
                    Text("正在构建跨时代城名与史典索引…")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                        .padding(Theme.Layout.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                } else if encResults.isEmpty {
                    Text("未检索到匹配词条，可尝试输入「长安」「奉天」「列宁格勒」「甲午」或「布匿战争」。")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                        .lineSpacing(4)
                        .padding(Theme.Layout.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                } else {
                    ForEach(encResults) { entry in
                        let badge = encKindBadge(entry.kind)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(entry.title)
                                    .font(Theme.serif(15.5))
                                    .foregroundStyle(Theme.ink)
                                    .tracking(0.6)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Spacer(minLength: 6)
                                Text(badge.0)
                                    .font(Theme.caption)
                                    .foregroundStyle(badge.1)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(badge.1.opacity(0.11), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            }
                            if !entry.subtitle.isEmpty {
                                Text(entry.subtitle)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.gold)
                                    .lineLimit(2)
                            }
                            Text(entry.summary)
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink2)
                                .lineSpacing(4)
                                .lineLimit(4)
                        }
                        .padding(Theme.Layout.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private func trackerEventCard(_ item: HistoricalEvents.EventStatusSnapshot) -> some View {
        let badgeText: String
        let badgeColor: Color
        switch item.status {
        case "ready":
            badgeText = "蓄势待发"
            badgeColor = Theme.seal
        case "fired":
            badgeText = "已入史册"
            badgeColor = Theme.jade
        case "obsolete":
            badgeText = "形势已改"
            badgeColor = Theme.ink2
        default:
            badgeText = "静候形势"
            badgeColor = Theme.gold
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.title)
                    .font(Theme.serif(15.5))
                    .foregroundStyle(Theme.ink)
                    .tracking(0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                Text(badgeText)
                    .font(Theme.caption)
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(badgeColor.opacity(0.11), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
            }

            HStack(spacing: 8) {
                Text(item.dateLabel)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                if let kind = item.triggerKind {
                    let kindMeta: (label: String, color: Color) = {
                        switch kind {
                        case "situation": return ("战局实控", Theme.seal)
                        case "causal":    return ("因果链", Theme.gold)
                        default:          return ("时代编年", Theme.ink2)
                        }
                    }()
                    Text(kindMeta.label)
                        .font(Theme.caption)
                        .foregroundStyle(kindMeta.color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(kindMeta.color.opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                }
                Spacer(minLength: 4)
                if !item.conditions.isEmpty {
                    let metCount = item.conditions.filter(\.met).count
                    EditorialValueText("条件 \(metCount)/\(item.conditions.count)", size: 12, color: metCount == item.conditions.count ? Theme.jade : Theme.ink2)
                }
            }

            if let prog = item.overallProgress, item.status == "pending" || item.status == "ready" {
                let clamped = max(0.0, min(1.0, prog))
                let pct = Int((clamped * 100).rounded())
                let barColor = item.status == "ready" ? Theme.seal : (clamped >= 0.75 ? Theme.jade : Theme.gold)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("达成进度")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                        Spacer()
                        EditorialValueText("\(pct)%", size: 12, color: barColor)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(Theme.wash)
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(barColor)
                                .frame(width: max(clamped > 0.01 ? 4 : 0, geo.size.width * CGFloat(clamped)))
                        }
                    }
                    .frame(height: 5)
                }
            }

            if let prereqs = item.prerequisiteTitles, !prereqs.isEmpty {
                Text("前置因果：" + prereqs.joined(separator: "、"))
                    .font(Theme.caption)
                    .foregroundStyle(Theme.gold)
                    .lineSpacing(3)
            }

            if !item.conditions.isEmpty {
                EditorialDivider()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(item.conditions.indices, id: \.self) { idx in
                        let c = item.conditions[idx]
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle()
                                    .fill(c.met ? Theme.jade : Theme.ink2.opacity(0.45))
                                    .frame(width: 6, height: 6)
                                    .offset(y: -1)
                                Text(c.label)
                                    .font(Theme.label)
                                    .foregroundStyle(c.met ? Theme.ink : Theme.ink2)
                                Spacer(minLength: 6)
                                Text(c.detail)
                                    .font(Theme.caption)
                                    .foregroundStyle(c.met ? Theme.jade : Theme.ink2)
                                    .multilineTextAlignment(.trailing)
                            }
                            if let ratio = c.progressRatio, !c.met, ratio > 0.01 && ratio < 0.999 {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .fill(Theme.wash)
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .fill(Theme.gold.opacity(0.85))
                                            .frame(width: max(3, geo.size.width * CGFloat(max(0, min(1, ratio)))))
                                    }
                                }
                                .frame(height: 3)
                                .padding(.leading, 14)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                .strokeBorder(item.status == "ready" ? Theme.seal.opacity(0.38) : Theme.hairline, lineWidth: item.status == "ready" ? 1.0 : 0.75)
        )
    }
}

/// 纪事页「列国兴衰时间长卷」：平铺于宣纸之上，真实朱砂「史」章 + 极细 1px 分割线，点击直达回放。
struct ChronicleDynastyScroll: View {
    let timeline: ReplayTimelineData
    var onSelectDay: (Int) -> Void

    private var sampledFrames: [ReplayTimelineData.Frame] {
        let all = timeline.frames
        guard all.count > 28 else { return all }
        let step = max(1, all.count / 24)
        var out: [ReplayTimelineData.Frame] = []
        for (i, f) in all.enumerated() {
            if i == 0 || i == all.count - 1 || f.major || i % step == 0 {
                out.append(f)
            }
        }
        return out
    }

    private func nationColor(_ idx: Int) -> Color {
        guard idx >= 0, idx < timeline.nations.count else { return Theme.ink2 }
        return Names.color(timeline.nations[idx].color)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                CourtBadge(mark: .history, size: 28)
                Text("列国兴衰长卷").font(Theme.serif(16)).foregroundStyle(Theme.ink).tracking(1.6)
                Spacer(minLength: 4)
                EditorialValueText("共 \(timeline.frames.count) 帧", size: 12.5, color: Theme.ink2)
            }
            EditorialDivider()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(sampledFrames) { f in
                        Button {
                            onSelectDay(f.day)
                        } label: {
                            VStack(spacing: 5) {
                                GeometryReader { geo in
                                    let slices = f.topPowers ?? [ReplayTimelineData.PowerSlice(i: f.topNation, p: max(1, f.topProvinces))]
                                    let total = max(1, slices.reduce(0) { $0 + max(1, $1.p) })
                                    VStack(spacing: 0.5) {
                                        ForEach(slices.prefix(5)) { sl in
                                            Rectangle()
                                                .fill(nationColor(sl.i))
                                                .frame(height: max(3, geo.size.height * CGFloat(sl.p) / CGFloat(total)))
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .strokeBorder(f.major ? Theme.seal : Theme.hairline, lineWidth: f.major ? 1.1 : 0.65)
                                    )
                                }
                                .frame(width: 26, height: 60)

                                Text(MapLayers.stateLabel(f.topName, full: false))
                                    .font(Theme.sans(10.5))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                    .frame(width: 40)
                                Text(f.year > 0 ? "\(f.year)" : "前\(f.year < 0 ? -f.year : 1)")
                                    .font(Theme.numeral(11.5))
                                    .foregroundStyle(f.major ? Theme.seal : Theme.ink2)
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 4)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.vertical, 2)
            }
            EditorialDivider()
        }
        .padding(.vertical, 6)
    }
}

/// v38.6.7 古今疆域势力对比卡：基于真实回放首尾帧，左右拖拽弹性中轴直览开局与当世强权消长。
private struct ChronicleEraCompareCard: View {
    let timeline: ReplayTimelineData
    let opening: ReplayTimelineData.Frame
    let latest: ReplayTimelineData.Frame

    private func formatYear(_ y: Int) -> String {
        y > 0 ? "\(y)年" : "前\(y < 0 ? -y : 1)年"
    }

    private func nationName(_ idx: Int, fallback: String) -> String {
        guard idx >= 0, idx < timeline.nations.count else { return fallback }
        return MapLayers.stateLabel(timeline.nations[idx].name, full: false)
    }

    private func nationColor(_ idx: Int) -> Color {
        guard idx >= 0, idx < timeline.nations.count else { return Theme.ink2 }
        return Names.color(timeline.nations[idx].color)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("古今版图消长")
                    .font(Theme.serif(15))
                    .foregroundStyle(Theme.ink)
                    .tracking(1.0)
                Spacer(minLength: 4)
                Text("左右拖拽对比 · 双击复位")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
            }
            ElasticImageCompare(
                leadingLabel: "开局 · \(formatYear(opening.year))",
                trailingLabel: "今世 · \(formatYear(latest.year))",
                height: 146
            ) {
                eraBoard(frame: opening, bgTint: Theme.paper)
            } trailing: {
                eraBoard(frame: latest, bgTint: Theme.paperLight)
            }
        }
    }

    private func eraBoard(frame: ReplayTimelineData.Frame, bgTint: Color) -> some View {
        let slices = Array((frame.topPowers ?? [ReplayTimelineData.PowerSlice(i: frame.topNation, p: max(1, frame.topProvinces))]).prefix(4))
        let maxP = max(1, slices.map(\.p).max() ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 22)
            ForEach(slices) { sl in
                let label = nationName(sl.i, fallback: MapLayers.stateLabel(frame.topName, full: false))
                let frac = max(0.08, min(1.0, CGFloat(sl.p) / CGFloat(maxP)))
                HStack(spacing: 8) {
                    Text(label)
                        .font(Theme.sans(11))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .frame(width: 60, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Theme.ink.opacity(0.07))
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(nationColor(sl.i).opacity(0.84))
                                .frame(width: geo.size.width * frac)
                        }
                    }
                    .frame(height: 11)
                    Text("\(sl.p)州")
                        .font(Theme.numeral(10.8))
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 38, alignment: .trailing)
                }
            }
            Spacer(minLength: 2)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(bgTint)
    }
}
