import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// 共用索引的冷建只进一次。后来的词条排队时若已切页，不再做下一次检索。
private actor ChronicleIndexReader {
    static let shared = ChronicleIndexReader()

    func search(_ query: String, kind: String) -> (EncyclopediaIndex.IndexStats, [EncyclopediaIndex.Entry])? {
        guard !Task.isCancelled else { return nil }
        let index = EncyclopediaIndex.shared
        var stats = index.stats
        if stats.totalEntries == 0 {
            stats = index.rebuild(hotPackRoot: HotPackManager.rootURL)
        }
        guard !Task.isCancelled else { return nil }
        return (stats, index.search(query: query, kind: EncyclopediaIndex.EntryKind(rawValue: kind), limit: 40))
    }
}

struct ChronicleSheet: View {
    @ObservedObject var model: GameModel
    var fly: (Int) -> Void = { _ in }
    var openReplay: (Int?) -> Void = { _ in }
    private var mountDetails: Bool {
        StatisticsRead.OpeningBudget.shouldMountDeferredSection(
            settled: drawerSettled, reducedMotion: annalsReduceMotion, interacting: page != "annals")
    }

    init(model: GameModel, fly: @escaping (Int) -> Void = { _ in }, openReplay: @escaping (Int?) -> Void = { _ in }) {
        self.model = model
        self.fly = fly
        self.openReplay = openReplay
        let key = model.panelSnapshotKey(tab: "all")
        if let cached = model.recentChronicle, StatisticsRead.OpeningBudget.isFresh(cached: cached.key, current: key) {
            _entries = State(initialValue: cached.entries)
            _entriesSource = State(initialValue: (WorldSessionKey(id: key.world, epoch: key.epoch), key.tab, key.revision))
        }
    }
    @State private var page = "annals"
    @State private var category = "all"
    @State private var entries: [ChronicleEntry] = []
    @State private var entriesSource: (world: WorldSessionKey, category: String, revision: UInt64)?
    @Environment(\.drawerSettled) private var drawerSettled
    @Environment(\.accessibilityReduceMotion) private var annalsReduceMotion
    @State private var open: String?
    @State private var limit = 80
    /// 岁纪 counts every kind of record, whatever category is listed below.
    @State private var digest: [ChronicleEntry] = []
    @State private var digestSource: (world: WorldSessionKey, revision: UInt64)?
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
    @State private var encStats: EncyclopediaIndex.IndexStats?
    @State private var sailingYear: Int? = nil
    @State private var filterYear: Int?
    @State private var exportedChronicle: ExportFile? = nil
    @State private var freedomBusyWorld: WorldSessionKey? = nil
    @State private var freedomGeneration: UInt64 = 0
    @State private var exportBusyWorld: WorldSessionKey? = nil
    @State private var exportGeneration: UInt64 = 0
    @State private var derivedCache = PanelOpenPolicy.ChronicleDerivedCache<ChronicleEntry>()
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
    private var annalsReady: Bool {
        entriesSource?.world == worldKey && entriesSource?.category == category
    }

    private enum Reading: Equatable {
        case annals(WorldSessionKey, String, Int, UInt64)
        case era(WorldSessionKey, Int)
        case tracker(WorldSessionKey, Int, String)
        case encyclopedia(WorldSessionKey, String, String)
    }

    private var activeReading: Reading? {
        guard mountDetails, page == "encyclopedia" || model.state != nil else { return nil }
        switch page {
        case "annals": return .annals(worldKey, category, model.panelReadDay / 30, model.panelEditRevision)
        case "era": return .era(worldKey, model.panelReadDay / 10)
        case "tracker" where !isFreedomBusy:
            return .tracker(worldKey, model.panelReadDay / 10, model.activeHistoricalFreedom)
        case "encyclopedia": return .encyclopedia(worldKey, encKind, encQuery)
        default: return nil
        }
    }

    private func load(_ reading: Reading) async {
        guard !Task.isCancelled, reading == activeReading else { return }
        let revision = model.stateRevision
        switch reading {
        case let .annals(_, requested, _, _):
            if annalsReady && entriesSource?.revision == revision { return }
            let key = model.panelSnapshotKey(tab: requested)
            if let cached = model.recentChronicle, StatisticsRead.OpeningBudget.isFresh(cached: cached.key, current: key) {
                entries = cached.entries
                entriesSource = (worldKey, requested, revision)
                return
            }
            let result = await model.chronicle(requested)
            guard !Task.isCancelled, reading == activeReading else { return }
            if StatisticsRead.OpeningBudget.isFresh(cached: key, current: model.panelSnapshotKey(tab: requested)) {
                model.recentChronicle = (key, result)
            }
            entries = result
            entriesSource = (worldKey, requested, revision)
        case .era:
            // 长卷与要闻用同一份纪事。仅在推演快照完全相同时共用，勿按天数猜测。
            let history: [ChronicleEntry]
            if entriesSource?.world == worldKey, entriesSource?.category == "all",
               entriesSource?.revision == revision {
                history = entries
            } else {
                history = await model.chronicle("all")
            }
            guard !Task.isCancelled, reading == activeReading else { return }
            let replay = await model.replayTimeline()
            guard !Task.isCancelled, reading == activeReading else { return }
            digest = history
            digestSource = (worldKey, revision)
            timeline = replay
        case .tracker:
            let res = await model.historicalEventStatuses()
            guard !Task.isCancelled, reading == activeReading else { return }
            trackerItems = res.items
            trackerLoaded = true
        case let .encyclopedia(_, kind, query):
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 135_000_000) }
            guard !Task.isCancelled, reading == activeReading,
                  let result = await ChronicleIndexReader.shared.search(query, kind: kind),
                  !Task.isCancelled, reading == activeReading else { return }
            encStats = result.0
            encResults = result.1
        }
    }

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

    private func matchesNationQuery(_ nid: Int, query: String) -> Bool {
        if liveNationName(nid, full: true)?.localizedCaseInsensitiveContains(query) == true { return true }
        if liveNationName(nid, full: false)?.localizedCaseInsensitiveContains(query) == true { return true }
        guard let map = model.map, map.meta.nations.indices.contains(nid) else { return false }
        return map.meta.nations[nid].name.localizedCaseInsensitiveContains(query)
    }

    private var shown: [ChronicleEntry] {
        guard annalsReady else { return [] }
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if nationFilter == nil && filterYear == nil && query.isEmpty { return entries }
        var matched = [Int: Bool]()
        return entries.filter { entry in
            if let year = filterYear, yearOf(entry.day) != year { return false }
            if let nation = nationFilter, !entry.nations.contains(nation) { return false }
            return query.isEmpty
                || entry.text.localizedCaseInsensitiveContains(query)
                || entry.reason.localizedCaseInsensitiveContains(query)
                || entry.nations.contains { nid in
                    if let found = matched[nid] { return found }
                    let found = matchesNationQuery(nid, query: query)
                    matched[nid] = found
                    return found
                }
        }
    }
    private func yearLabel(_ year: Int) -> String { year > 0 ? "\(year)" : "前\(year < 0 ? -year : 1)" }
    private var filterName: String? {
        guard let n = nationFilter else { return nil }
        return liveNationName(n, full: false)
    }

    private func resetForWorldChange() {
        derivedCache.invalidate()
        entries = []
        entriesSource = nil
        open = nil
        limit = 80
        digest = []
        digestSource = nil
        timeline = nil
        nationFilter = nil
        filterYear = nil
        sailingYear = nil
        keyword = ""
        trackerItems = []
        trackerLoaded = false
        trackerKindFilter = "all"
        encStats = nil
        encResults = []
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
        return PanelOpenPolicy.yearOf(
            day: day,
            stateDay: s.day,
            displayYear: s.displayYear,
            month: s.date.month,
            dayOfMonth: s.date.day
        )
    }

    private func resolveAnnalsDerived(cap: Int) -> PanelOpenPolicy.ChronicleDerived<ChronicleEntry> {
        guard annalsReady else {
            return PanelOpenPolicy.ChronicleDerived(shownCount: 0, newestID: nil, groups: [])
        }
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let state = model.state
        let key = PanelOpenPolicy.ChronicleCacheKey(
            worldID: worldKey.id,
            worldEpoch: worldKey.epoch,
            revision: entriesSource?.revision ?? 0,
            category: category,
            query: query,
            filterYear: filterYear,
            nationFilter: nationFilter,
            cap: cap,
            stateDay: state?.day ?? 0,
            displayYear: state?.displayYear ?? 1,
            dateMonth: state?.date.month ?? 1,
            dateDay: state?.date.day ?? 1,
            entryCount: entries.count
        )
        let unfiltered = nationFilter == nil && filterYear == nil && query.isEmpty
        var matched = [Int: Bool]()
        return derivedCache.resolve(
            key: key,
            entries: entries,
            idOf: \.id,
            yearOf: { yearOf($0.day) },
            matches: { entry in
                if unfiltered { return true }
                if let year = filterYear, yearOf(entry.day) != year { return false }
                if let nation = nationFilter, !entry.nations.contains(nation) { return false }
                return query.isEmpty
                    || entry.text.localizedCaseInsensitiveContains(query)
                    || entry.reason.localizedCaseInsensitiveContains(query)
                    || entry.nations.contains { nid in
                        if let found = matched[nid] { return found }
                        let found = matchesNationQuery(nid, query: query)
                        matched[nid] = found
                        return found
                    }
            }
        )
    }

    var body: some View {
        let reading = activeReading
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
        .task(id: reading) {
            if let reading { await load(reading) }
        }
    }

    @ViewBuilder
    private func annalsBody(onJumpYear: @escaping (Int) -> Void) -> some View {
        let cap = StatisticsRead.OpeningBudget.chronicleEntryLimit(
            settled: drawerSettled, reducedMotion: annalsReduceMotion,
            cachedFresh: annalsReady && entriesSource?.revision == model.stateRevision, requestedLimit: limit)
        let derived = resolveAnnalsDerived(cap: cap)
        let groups = derived.groups
        let newestId = derived.newestID
        let shownTotal = derived.shownCount

        // Gilt Frontispiece 史册顶部唯一 1pt 淡金空心重点卡（零填充零投影 + 迷你金线盾徽 + 交互青回放入口）
        GiltOutlinedCard(padding: 13) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    replayBannerHeading(fixedText: false)
                    VStack(spacing: 8) {
                        replayBannerActions(fullWidth: true)
                    }
                }
            } else if !mountDetails {
                VStack(alignment: .leading, spacing: 10) {
                    replayBannerHeading(fixedText: false)
                    HStack(spacing: 8) { replayBannerActions(fullWidth: true) }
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
                           count: shownTotal)
            .padding(.horizontal, Theme.Layout.pageInset)
        ChipPicker(items: Self.categories, selection: $category)
            .padding(.horizontal, Theme.Layout.pageInset)

        if mountDetails && groups.count >= 5 {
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

            if mountDetails && shownTotal > limit {
                Button {
                    GameFeel.shared.tap()
                    withAnimation(Motion.panel) { limit += 80 }
                } label: {
                    SecondaryLabel(title: "加载更早史册（余 \(shownTotal - limit) 条）", symbol: "book.pages")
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
                .overlay(Capsule(style: .continuous).stroke(Theme.goldRim, lineWidth: 0.85))
                .contentShape(Capsule(style: .continuous))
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
            .overlay(Capsule(style: .continuous).stroke(Theme.ink.opacity(0.28), lineWidth: 0.75))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    private static func peaceTagColor(_ tag: String) -> Color {
        if tag.hasPrefix("全境并吞") || tag.hasPrefix("割地") { return Theme.seal }
        if tag.hasPrefix("赔款") || tag.hasPrefix("称臣") || tag.hasPrefix("改奉") { return Theme.goldDeep }
        if tag.hasPrefix("停战") || tag.hasPrefix("白和") { return Theme.jade }
        return Theme.ink2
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
                        if e.kind == "diplomacy" || e.kind == "war" {
                            let peaceTags = PeaceSummaryFormatter.extractClauseBadges(text: e.text, reason: e.reason)
                            if !peaceTags.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 5) {
                                        ForEach(peaceTags, id: \.self) { tag in
                                            PaperTag(text: tag, color: Self.peaceTagColor(tag), size: 11)
                                                .fixedSize()
                                        }
                                    }
                                }
                            }
                        }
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

        if digestSource?.world == worldKey, let tl = timeline, tl.frames.count >= 2 {
            ChronicleDynastyScroll(timeline: tl) { day in
                GameFeel.shared.tap()
                openReplay(day)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            if let opening = tl.frames.first, let latest = tl.frames.last, opening.day != latest.day {
                ChronicleEraCompareCard(timeline: tl, opening: opening, latest: latest)
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
        } else if digestSource?.world == worldKey {
            Group2 {
                Row(label: "兴衰长卷", value: "推演满 30 天并留存历史帧后自动生成")
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        ChronicleDigest(entries: digest, yearOf: yearOf, yearText: yearLabel) { year in
            guard let digestSource, digestSource.world == worldKey else { return }
            filterYear = year
            keyword = ""
            nationFilter = nil
            category = "all"
            entries = digest
            open = nil
            limit = 80
            entriesSource = (worldKey, "all", digestSource.revision)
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
            // 仅在推演台仍可见时，由 busy 解除后的页面任务刷新一次。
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
        let activeItems = filteredAll.filter { $0.decision?.awaiting == true }
            + filteredAll.filter { $0.status == "ready" || $0.status == "pending" }
        let settledItems = filteredAll.filter {
            ($0.status == "fired" || $0.status == "obsolete") && $0.decision?.awaiting != true
        }.sorted { ($0.decision?.day ?? $0.decision?.delayedDay ?? 0) > ($1.decision?.day ?? $1.decision?.delayedDay ?? 0) }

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
                    Text("当前分类没有待发生的事件。")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                        .padding(Theme.Layout.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                } else {
                    LazyVStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                        ForEach(activeItems) { item in
                            trackerEventCard(item)
                        }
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
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(settledItems) { item in
                            trackerEventCard(item)
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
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
                    trailing: encStats.map { "已录 \($0.totalEntries) 条" } ?? "索引中"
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
                        ("scenario", encStats.map { "剧本(\($0.scenarioCount))" } ?? "剧本"),
                        ("city", "城池古今名"),
                        ("event", encStats.map { "大事(\($0.eventCount))" } ?? "大事"),
                        ("spirit", "国家精神"),
                        ("figure", "人物"),
                    ],
                    selection: $encKind
                )
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            VStack(alignment: .leading, spacing: 10) {
                if encStats == nil {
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
            badgeText = item.decision?.awaiting == true ? "待你抉择" : "已入史册"
            badgeColor = item.decision?.awaiting == true ? Theme.seal : Theme.jade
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

            if let decision = item.decision {
                let lines = HistoryDecisionText.lines(
                    title: decision.title, historical: decision.historical, manual: decision.manual,
                    day: decision.day, awaiting: decision.awaiting, changes: decision.changes,
                    reason: decision.reason, delayedDay: decision.delayedDay,
                    participants: decision.participants, diversionNote: decision.diversionNote
                )
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                EventTriggerNote(reason: decision.triggerReason, firstDelay: decision.reason,
                                 latestBlock: decision.lastBlockReason, recovery: decision.recoveryReason)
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
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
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
                            Capsule(style: .continuous)
                                .fill(Theme.ink.opacity(0.07))
                            Capsule(style: .continuous)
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
