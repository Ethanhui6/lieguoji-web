import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// 名册既读推演中的国名，也读地图里的备用名。两份原数组随面板保留，
/// 即使同日改名或换入同规模地图，也不会复用上一次排序里的国家下标。
struct NationRosterSource: Equatable {
    let nations: [GameState.Nation]
    let metadata: [WorldMeta.Nation]

    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.metadata.count == rhs.metadata.count, lhs.nations == rhs.nations else { return false }
        return lhs.metadata.withUnsafeBufferPointer { previous in
            rhs.metadata.withUnsafeBufferPointer { $0.baseAddress == previous.baseAddress }
        }
    }
}

struct NationsSheet: View {
    private struct RankingKey: Equatable {
        let source: NationRosterSource
        let query: String
        let sortBy: String
        let livingOnly: Bool
    }
    private struct RankedNation: Identifiable {
        let id: Int
        let metric: Double
    }
    private struct Ranking {
        let rows: [RankedNation]
        let aliveCount: Int
    }
    @State private var rankings = PanelReading<RankingKey, Ranking>()
    @State private var search = ""
    @State private var livingOnly = true
    @State private var sortBy = "power"
    @ObservedObject var model: GameModel
    let select: (Int) -> Void

    private func ranking(_ state: GameState, map: WorldMap) -> Ranking {
        let key = RankingKey(source: NationRosterSource(nations: state.nations, metadata: map.meta.nations),
                             query: search.trimmingCharacters(in: .whitespacesAndNewlines),
                             sortBy: sortBy, livingOnly: livingOnly)
        return rankings.read(key) {
            var rows = [RankedNation]()
            rows.reserveCapacity(state.nations.count)
            var aliveCount = 0
            for (i, nation) in state.nations.enumerated() {
                if nation.alive { aliveCount += 1 }
                guard !key.livingOnly || nation.alive,
                      let name = MilitaryOverview.resolvedNationName(i, state: state, map: map),
                      key.query.isEmpty || name.localizedCaseInsensitiveContains(key.query) else { continue }
                let value: Double
                switch key.sortBy {
                case "provinces": value = Double(nation.provinces)
                case "troops": value = Double(nation.troops)
                default: value = nation.compositePower ?? Double(nation.provinces * 120 + nation.troops / 25)
                }
                rows.append(RankedNation(id: i, metric: value))
            }
            rows.sort { $0.metric == $1.metric ? $0.id < $1.id : $0.metric > $1.metric }
            return Ranking(rows: rows, aliveCount: aliveCount)
        }
    }

    var body: some View {
        if let map = model.map, let state = model.state {
            let result = ranking(state, map: map)
            let order = result.rows
            let world = model.worldID, epoch = model.worldEpoch
            ScrollView {
                LazyVStack(spacing: 16) {
                    let worldEra = HistoricalEra(rawValue: state.historicalEra ?? "") ?? .medieval
                    let aliveCount = result.aliveCount
                    SheetHeader(title: "列国", subtitle: "\(aliveCount) 国并立 · \(worldEra.isColdWeaponEra ? "含军备代阶与综合国力" : "含军备代阶与工业国力")", seal: "龙")
                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            PhosphorIcon(glyph: .search, size: 15, weight: .light).foregroundStyle(Theme.ink2)
                            TextField("", text: $search, prompt: Text("搜索国名……").foregroundColor(Theme.ink2.opacity(0.72)))
                                .font(Theme.body).foregroundStyle(Theme.ink).tint(Theme.seal)
                        }
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(Theme.paperLight, in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).stroke(Theme.line, lineWidth: 0.85))
                        ChipPicker(items: [("power", "综合国力"), ("provinces", "疆土州郡"), ("troops", "常备兵力")], selection: $sortBy)
                        ChipPicker(items: [(true, "现存"), (false, "全部（含已亡）")], selection: $livingOnly, style: .pill)
                        if order.isEmpty { Text("没有符合条件的国家").font(Theme.label).foregroundStyle(Theme.ink2) }
                    }.padding(.horizontal, Theme.Layout.pageInset)
                    // 每个国家固定一个行视图，分隔线不再额外决定列表子项数量。
                    let cardShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                    LazyVStack(spacing: 0) {
                        let maxMetric = max(1, order.first?.metric ?? 1)
                        let lastOrderId = order.last?.id
                        ForEach(order) { row in
                            let i = row.id
                            let s = state.nations[i]
                            let meta = map.meta.nations.indices.contains(i) ? map.meta.nations[i] : nil
                            let culture = s.culture ?? meta?.culture ?? ""
                            let polity = s.polity ?? meta?.polity ?? ""
                            let nLex = LocalizationEngine.lexicon(culture: culture, polity: polity, style: nil)
                            let nColor = MilitaryOverview.resolvedNationColor(i, state: state, map: map)
                            let name = MilitaryOverview.resolvedNationName(i, state: state, map: map) ?? "未明"
                            let metricVal = row.metric
                            Button {
                                guard model.worldID == world, model.worldEpoch == epoch,
                                      let live = model.state, live.nations.indices.contains(i),
                                      live.nations[i].id == s.id else { return }
                                // Opening the detail already provides navigation feedback.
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
                            .overlay(alignment: .bottom) {
                                if i != lastOrderId { Divider2().allowsHitTesting(false) }
                            }
                        }
                    }
                    .background(GiltTokens.Palette.surfaceRaised, in: cardShape)
                    .clipShape(cardShape)
                    .overlay(cardShape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: GiltTokens.Space.hairline).allowsHitTesting(false))
                    .shadow(color: GiltTokens.Palette.shadowSoft, radius: 8, y: 3)
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                .padding(.bottom, 36)
            }
            .environment(\.nationReading, true)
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
            let total = max(1, state.owners.reduce(0) { $0 + ($1 >= 0 ? 1 : 0) })
            let powers = state.nations.indices.filter {
                state.nations[$0].alive && ($0 < map.meta.nations.count || state.nations[$0].name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            }
            .sorted { a, b in
                let pa = state.nations[a].provinces, pb = state.nations[b].provinces
                return pa != pb ? pa > pb : a < b
            }
            .prefix(4)
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("天下大势").font(Theme.section).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(state.nations.reduce(0) { $0 + ($1.alive ? 1 : 0) }) 国 · \(state.wars.count) 场战争").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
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
                            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(nationColor(n, state: state, map: map)).frame(width: 10, height: 10)
                            Text(nationName(n, state: state, map: map)).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer()
                            Text("\(Int((Double(state.nations[n].provinces) / Double(max(1, total)) * 100).rounded()))%").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                        }
                    }
                }
                .padding(GiltTokens.Space.cardPadding)
            }
        }
    }
}
