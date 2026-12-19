import SwiftUI
import LieguojiCore

struct NationSheet: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let say: (String) -> Void
    let fly: (Int) -> Void
    /// 聚焦本国国名与疆域核心区（自动上移至半屏抽屉上方可视安全区正中央，绝不遮挡国名）。
    var flyNation: ((Int) -> Void)? = nil
    /// 查看都城: the page drops to its lowest stop so the map above it is seen.
    var lower: () -> Void = {}
    /// 绘制疆域: paint provinces on the map for this state.
    var paint: (Int) -> Void = { _ in }
    var placeArmy: (Int) -> Void = { _ in }
    /// 地图点选: asks the player to tap a province on the map (the page closes meanwhile and reopens).
    var pickProvince: (String, @escaping (Int) -> Void) -> Void = { _, _ in }
    /// Opens an army's page (the military tab lists the state's armies).
    var openArmy: (Int) -> Void = { _ in }
    var openFleet: (String) -> Void = { _ in }
    var openPeople: () -> Void = {}
    var openWars: () -> Void = {}
    var openTalks: () -> Void = {}
    var openReplay: (() -> Void)? = nil
    /// A secondary page opened from the nation sheet. Nil is the nation sheet itself.
    var focus: Focus? = nil
    let mapEntry: NationEntry
    let isCurrent: () -> Bool
    enum Focus { case people, wars, talks }
    @Environment(\.hasBackBar) private var hasBackBar
    @Environment(\.drawerSettled) private var drawerSettled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var showBody: Bool {
        StatisticsRead.OpeningBudget.shouldMountDeferredSection(
            settled: drawerSettled, reducedMotion: reduceMotion,
            interacting: focus != nil || tab != .overview || overviewSub != nil)
    }
    @Environment(\.panelSubPage) private var panelSubPage
    @State private var subPageOwner = UUID()
    @State private var pickingLivelihood = false
    @State private var treeWasPresented = false
    struct TreePick: Identifiable { let id: String; let name: String }
    @State private var goldText = ""
    @State private var destinyValue = 0.0
    @State private var levyProvince = -1
    /// 任命: the office whose candidates are listed.
    struct AppointTarget: Identifiable { let office: String; var post: GameModel.PostInfo? = nil; var id: String { office } }
    @State private var cultureChoice = ""
    @State private var pactYears = 10
    @State private var giftText = "500"
    @State private var nationDraft: EnvoyTerms?
    @State private var cedeProvince = -1
    @State private var religionChoice = ""
    private typealias DateMark = NationPageRead.DateMark
    // 各行捕获抽屉时只持有不可变快照的引用。
    private final class Reading {
        let key: NationPageRead
        let info: NationInfo
        let start: DateMark
        let end: DateMark

        init(key: NationPageRead, info: NationInfo, start: DateMark, end: DateMark) {
            self.key = key
            self.info = info
            self.start = start
            self.end = end
        }
    }
    // 空数组是已读结果。来回切页时，同一轮的空国史、空官职表也无需再读。
    private struct Supplement {
        let key: NationPageRead
        let start: DateMark
        var end: DateMark
        var spirits: NationalSpirits.NationSpiritsSnapshot?
        var posts: [GameModel.PostInfo]?
        var history: [GameState.Event]?
        var regime: (history: [String], trait: String)?
    }
    @State private var reading: Reading?
    @State private var supplement: Supplement?
    @State private var failedRead: NationPageRead?
    @State private var showSpiritBreakdown = false

    private var readKey: NationPageRead {
        .init(owner: model.nationReportOwner(nation),
              publishedDay: model.panelReadDay, edit: refreshNonce)
    }
    private var shownReading: Reading? {
        guard let reading, let day = model.state?.day, day >= reading.end.day,
              reading.key.mayDisplay(whileReading: readKey, currentEdit: refreshNonce) else { return nil }
        return reading
    }
    private var info: NationInfo? { shownReading?.info }
    private var failed: Bool { failedRead == readKey }
    private var shownSupplement: Supplement? {
        // Keep the previous section on screen while this same page refreshes.
        // Never use a previous report as a cache hit for the new request.
        guard let supplement, let current = shownReading, let day = model.state?.day,
              supplement.key.mayDisplay(whileReading: current.key, currentEdit: refreshNonce),
              day >= supplement.end.day else { return nil }
        return supplement
    }
    private var postList: [GameModel.PostInfo] { shownSupplement?.posts ?? [] }
    private var history: [GameState.Event] { shownSupplement?.history ?? [] }
    private var regime: (history: [String], trait: String) { shownSupplement?.regime ?? ([], "") }
    private var extraRead: NationPageRead.Extra? {
        guard showBody else { return nil }
        let current = shownReading
        return readKey.extra(ready: current?.key, focused: focus != nil, alive: current?.info.alive == true,
                             overviewHome: tab == .overview && overviewSub == nil, court: tab == .court,
                             history: tab == .govern && governSub == "history",
                             profile: tab == .overview && overviewSub == .profile)
    }
    /// 分类：精简为五页（概览 / 朝政 / 军事 / 外交 / 治理），免横滑翻找；重型子模块收进极简二级菜单秒开不卡顿。
    enum Tab: String, CaseIterable { case overview = "概览", court = "朝政", military = "军事", diplomacy = "外交", govern = "治理" }
    enum OverviewSub: String, Identifiable {
        case wonders, exploration, ambitions, mercenaries, techCulture, financeTrade, profile
        var id: String { rawValue }
        var title: String {
            switch self {
            case .wonders: return "天下奇观与大工程"
            case .exploration: return "四海探索与古迹远征"
            case .ambitions: return "霸业使命与黄金盛世"
            case .mercenaries: return "天下雇佣兵团"
            case .techCulture: return "科技、信誉与文化"
            case .financeTrade: return "财政账本与特产商贸"
            case .profile: return "国势五维、档案与国史"
            }
        }
    }
    @State private var tab: Tab = .overview
    @State private var overviewSub: OverviewSub? = nil
    @State private var governSub = "decrees"
    @State private var confirmWarNeighbors = false
    @State private var pressMenu: PressMenu?
    @State private var flash: String?
    /// The screenshot tour opens the page on a given tab.
    static var tourTab: Tab?
    /// 地图点选战略核打击目标后，国家抽屉重新打开时跨实例承接待确认目标州。
    static var pendingNukeTarget: (nation: Int, province: Int)?
    @State private var confirmNukeProvince: Int? = nil
    static var tourGovernSub: String?
    /// CI 巡游：载入后直接打开第一个世家的族谱（从真实入口进出族谱）。
    static var tourFamily = false
    @State private var nameText = ""
    @State private var capitalProvince = -1
    @State private var customColor = Theme.seal
    @State private var temperValue = 1.0
    @State private var temperSet = false
    @State private var provinceChoice = -1
    @State private var populationText = ""
    /// 自定义的分类（nil 为总览）与等待确认的政体。
    @State private var customPane: CustomPane?
    @State private var styleConfirm: String?
    /// CI 巡游：自定义页直接打开某一类。
    static var tourPane: CustomPane?
    // 首屏只挂一个弹窗入口。仅在实际展示过族谱后重读。
    @State private var editor: Editor?
    private enum Editor: Identifiable {
        case family(TreePick)
        case appoint(AppointTarget)
        case person(NationInfo.Person)
        case diplomacy(Pick)
        case number(NumberEdit)
        case party(PartyEdit)
        case house, enthrone, breakdown

        var id: String {
            switch self {
            case .family(let tree): return "family-\(tree.id)"
            case .appoint(let target): return "appoint-\(target.id)"
            case .person(let person): return "person-\(person.key)"
            case .diplomacy(let pick): return "diplomacy-\(pick.id)"
            case .number(let edit): return "number-\(edit.id)"
            case .party(let party): return "party-\(party.id)"
            case .house: return "house"
            case .enthrone: return "enthrone"
            case .breakdown: return "breakdown"
            }
        }
    }
    struct NumberEdit: Identifiable { let id = UUID(); let title: String; let unit: String; let value: Double; let apply: (Double) async -> String? }
    struct PartyEdit: Identifiable { let id: Int; let name: String; let seats: Int }
    @State private var newHouseProvince = -1
    @State private var newHouseSurname = ""
    @State private var target = -1
    @State private var transitionConfirm: NationInfo.PolityDetail.Transition?
    @State private var ultimatumDemand = "tribute"
    @State private var covertKind = "fundRebels"
    @State private var refreshNonce = 0
    @State private var showAllCourtLogs = false
    enum Pick: String, Identifiable {
        case war = "宣战", alliance = "缔结盟约", vassal = "收为附庸", annex = "吞并"
        case pact = "互不侵犯条约", marriage = "王室联姻", trade = "通商协定", defense = "共同防御条约"
        case gift = "赠送金帛", cede = "割让州郡", ultimatum = "发出最后通牒", covert = "谍报暗动", coalition = "反霸权包围网"
        var id: String { rawValue }
        var envoyKind: String? {
            switch self {
            case .war: return "war"
            case .pact: return "pact"
            case .marriage: return "marriage"
            case .alliance: return "alliance"
            case .trade: return "trade"
            case .defense: return "defense"
            case .gift: return "gift"
            case .ultimatum: return "ultimatum"
            case .covert: return "covert"
            case .annex, .vassal, .coalition, .cede: return nil
            }
        }
        var prompt: String {
            switch self {
            case .war: return "选择目标国家"; case .alliance: return "选择结盟国家"; case .vassal: return "选择成为附庸的国家"; case .annex: return "选择被吞并的国家（全部领土并入本国）"
            case .pact: return "选择缔约国家与年限，期内双方不会相互宣战"; case .marriage: return "两国王室联姻，国库足额时拨礼金 150 金，十年免战并互留王位宣称"
            case .trade: return "双方互开商埠，每月财政各额外增收 6%"; case .defense: return "任一方遇袭时，缔约伙伴自动出兵协防"
            case .gift: return "选择受赠国家与金额（大幅提升双边好感）"; case .cede: return "选择割让的州郡与接收国家"
            case .ultimatum: return "要求对方割地、纳贡或称臣，遭拒时可能立即开战。"
            case .covert: return "暗中资助敌国叛军或离间其朝堂世家（有败露风险）"
            case .coalition: return "选择要联手遏制的霸主，号召对其敌视的诸国签署共同防御"
            }
        }
        var icon: String {
            switch self {
            case .war: return "flag.2.crossed"; case .alliance: return "person.2.fill"; case .vassal: return "crown"; case .annex: return "map"
            case .pact: return "doc.text"; case .marriage: return "heart.circle"; case .trade: return "shippingbox.fill"; case .defense: return "shield.lefthalf.filled"
            case .gift: return "dollarsign.circle"; case .cede: return "rectangle.portrait.and.arrow.right"
            case .ultimatum: return "flame.fill"; case .covert: return "eye.slash"; case .coalition: return "person.3.fill"
            }
        }
        var hostile: Bool { self == .war || self == .annex || self == .ultimatum || self == .covert }
    }

    var body: some View {
        if let map = model.map, let state = model.state, state.nations.indices.contains(nation) {
            let meta = nation < map.meta.nations.count ? map.meta.nations[nation] : nil
            let s = state.nations[nation]
            let key = readKey
            // The overview's supplement starts only when its own row comes into view.
            let extra: NationPageRead.Extra? = extraRead.flatMap { $0.section == .spirits ? nil : $0 }
            let shownInfo = info ?? (key.edit == 0 ? model.cachedNationInfo(nation, maxAgeDays: 0) : nil)
            let section = displayedSection(canCustomize: shownInfo?.alive ?? s.alive)
            ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Spacer().frame(height: 0).id("nationSheetTop")
                    if let focus {
                        ViewBoundary { focusPage(focus, info: shownInfo, map: map, state: state, meta: meta) }
                    } else {
                    let lex = LocalizationEngine.lexicon(culture: shownInfo?.culture ?? s.culture ?? meta?.culture, polity: shownInfo?.polity ?? s.polity ?? meta?.polity, style: shownInfo?.style)
                    SheetHeader(title: s.name ?? shownInfo?.name ?? meta?.name ?? "", subtitle: s.alive ? "\(s.provinces) \(lex.adminUnit) · \(s.cities) 城" : "已亡", color: MilitaryOverview.resolvedNationColor(nation, state: state, map: map), seal: "龙")
                    readingDate(state)
                    // 首屏沿用已同步的四项数值，月度收支与国库编辑等详情到达后再开放。
                    StatStrip(tiles: [
                        StatTile(label: "疆域", value: "\(s.provinces)\(lex.adminUnit)", edit: s.alive ? { paint(nation) } : nil),
                        StatTile(label: "人口", value: Names.wan(s.population), edit: s.alive ? {
                            editor = .number(NumberEdit(title: "全国人口", unit: "人", value: Double(s.population)) { v in await model.scaleTotal(nation, key: "population", value: v) })
                        } : nil),
                        StatTile(label: "兵力", value: Names.wan(s.troops), edit: s.alive ? {
                            editor = .number(NumberEdit(title: "全国兵力", unit: "人", value: Double(s.troops)) { v in await model.scaleTotal(nation, key: "troops", value: v) })
                        } : nil),
                        StatTile(label: "国库", value: Names.wan(Int(s.gold)), warn: (shownInfo?.goldPerMonth ?? 0) < 0, edit: s.alive ? {
                            guard let now = model.state, now.nations.indices.contains(nation),
                                  now.nations[nation].id == s.id, now.nations[nation].alive else { return }
                            editor = .number(NumberEdit(title: "国库", unit: "金", value: now.nations[nation].gold) { v in
                                await model.editNation(nation, gold: v, destiny: nil, polity: nil)
                            })
                        } : nil),
                    ], showBottomRule: false)
                    NationTabs(tab: $tab, courtTitle: lex.courtTabTitle)
                    if tab == .overview, overviewSub == nil {
                        quickActions(state: state, map: map, owner: key.owner)
                    }
                    if let shownInfo {
                        tabContent(shownInfo, map, state)
                    } else if showBody {
                        PanelPending(failed: failed, busy: true) { Task { await reload() } }
                    } else {
                        Group2 {
                            InkBusy(text: "正在调阅国情奏报…")
                                .padding(16)
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }
                    }
                }
                .padding(.bottom, 44)
            }
            .scrollContentBackground(.hidden)
            .ignoresSafeArea(.container, edges: .bottom)
            .environment(\.nationReading, true)
            .pressMenuHost($pressMenu)
            .paperToast($flash)
            // The title and live state strip are already usable. Mounting a
            // second report while the drawer moves would invalidate both again.
            .task(id: showBody ? key.primary(ready: shownReading?.key, failed: failedRead) : nil) {
                guard showBody else { return }
                let request = readKey
                if shownReading?.key != request && failedRead != request { await loadReading(request) }
                guard !Task.isCancelled, request == readKey else { return }
                if Self.tourFamily, editor == nil, let h = info?.court?.houses.first(where: { $0.id != nil }), let id = h.id { editor = .family(TreePick(id: id, name: h.name)) }
            }
            .task(id: extra) {
                if let extra { await loadSupplement(extra) }
            }
            .onChange(of: panelSubPage) { previous, _ in
                previous?.clear(owner: subPageOwner)
                attachSubPageBar(section)
            }
            .onChange(of: section) { _, next in syncSubPageBar(next) }
            .onChange(of: overviewSub) { _, next in
                if next != nil {
                    withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { scrollProxy.scrollTo("nationSheetTop", anchor: .top) }
                }
            }
            .onChange(of: tab) { _, next in
                if next != .overview { overviewSub = nil }
                withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { scrollProxy.scrollTo("nationSheetTop", anchor: .top) }
            }
            .onAppear {
                guard isCurrent() else { return }
                if let identity = mapIdentity {
                    mapEntry.begin(page: subPageOwner, identity: identity, camera: cameraRequests)
                }
                if let t = Self.tourTab {
                    tab = t
                    if let sub = Self.tourGovernSub { governSub = sub }
                    customPane = Self.tourPane
                }
                if let pending = Self.pendingNukeTarget, pending.nation == nation {
                    Self.pendingNukeTarget = nil
                    tab = .military
                    confirmNukeProvince = pending.province
                }
                attachSubPageBar(section)
                if drawerSettled { settleMapEntry() }
            }
            .onChange(of: drawerSettled) { _, settled in
                if settled { settleMapEntry() }
            }
            .onDisappear {
                panelSubPage?.clear(owner: subPageOwner)
                leaveMapEntry()
            }
            .sheet(item: $editor, onDismiss: {
                guard treeWasPresented else { return }
                treeWasPresented = false
                Task { await reload() }
            }) { choice in
                ViewBoundary { editorContent(choice, map: map, state: state, s: s, meta: meta) }
            }
            .gameDialog(
                item: $confirmNukeProvince,
                title: { _ in "确认实施战略核打击？" },
                message: { targetProv in
                    let pName = map.meta.provinces.indices.contains(targetProv) ? map.meta.provinces[targetProv].name : "该州"
                    let oIdx = state.owners.indices.contains(targetProv) ? state.owners[targetProv] : -1
                    let oName = (oIdx >= 0 && oIdx < map.meta.nations.count) ? map.meta.nations[oIdx].name : "无主之地"
                    return "将消耗 1 枚战略核弹打击「\(oName) · \(pName)」，重创守军与城防并推升世界紧张度。"
                },
                seal: "核",
                actions: { targetProv in
                    let pName = map.meta.provinces.indices.contains(targetProv) ? map.meta.provinces[targetProv].name : "目标州郡"
                    return [
                        .destructive("确认核打击：\(pName)") {
                            Task {
                                let err = await model.nuclearStrike(attacker: nation, province: targetProv)
                                if let err {
                                    flash = err
                                    GameFeel.shared.notify(.error)
                                } else {
                                    lower()
                                    fly(targetProv)
                                    flash = "战略核打击已命中「\(pName)」！"
                                    GameFeel.shared.notify(.warning)
                                    refreshNonce &+= 1
                                }
                            }
                        }
                    ]
                }
            )
            }
        }
    }

    @ViewBuilder private func editorContent(_ choice: Editor, map: WorldMap, state: GameState,
                                            s: GameState.Nation, meta: WorldMeta.Nation?) -> some View {
        switch choice {
        case .family(let tree):
            FamilyTreeSheet(model: model, family: tree.id, name: tree.name)
                .onAppear { treeWasPresented = true }
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .appoint(let target):
            AppointSheet(model: model, nation: nation, office: target.office, post: target.post, who: info) { person, name in
                editor = nil
                if let post = target.post {
                    Task { await run(success: "已任命\(name)为\(post.title)") { await model.appointPost(nation, post: post.id, person: person) } }
                } else {
                    Task { await run(success: "已任命\(name)为\((target.office.hasPrefix("WarCommander") ? "征伐主将" : Self.title(String(target.office.split(separator: ":").first ?? ""), info)))") { await model.appointOffice(nation, office: target.office, person: person) } }
                }
            }
            .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        case .person(let p):
            PersonEditor(person: p) { skills, traits, first, last, age in
                editor = nil
                Task {
                    await run(success: "\(p.name)已修改") {
                        if let e = await model.renamePerson(p.key, first: first, last: last, age: age) { return e }
                        return await model.editPerson(p.key, skills: skills, traits: traits)
                    }
                }
            }
            .presentationDetents([.fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        case .diplomacy(let pick):
            ViewBoundary { pickSheet(pick, map, state) }.presentationDetents([.medium]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        case .number(let e):
            NumberEditSheet(title: e.title, unit: e.unit, value: e.value) { v in
                editor = nil
                Task { await run(success: "\(e.title)已改为 \(Int(v))\(e.unit)") { await e.apply(v) } }
            }
            .presentationDetents([.height(370)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        case .party(let p):
            PartyEditSheet(name: p.name, seats: p.seats) { name, seats in
                editor = nil
                Task { await run(success: "\(name)已修改") { await model.editParty(nation, party: p.id, name: name, seats: seats) } }
            }
            .presentationDetents([.height(340)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        case .house:
            ViewBoundary {
                let lex = LocalizationEngine.lexicon(culture: info?.culture ?? s.culture ?? meta?.culture, polity: info?.polity ?? s.polity ?? meta?.polity, style: info?.style)
                let owned = state.owners.indices.filter { state.owners[$0] == nation && $0 < map.meta.provinces.count }
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "扶立新\(lex.houseUnitLabel)", subtitle: lex.isRepublican ? "在指定\(lex.adminUnit)设立新地方派系与财团" : "赐封\(lex.adminUnit)，册立新门阀", seal: "政")
                    Group2 {
                        PaperMenu(title: "选定\(lex.adminUnit)", items: owned.map { ($0, map.meta.provinces[$0].name) }, selection: $newHouseProvince)
                    }
                    .padding(.horizontal, 16)
                    TextField("", text: $newHouseSurname, prompt: Text("名称／族姓（留空按本国文化自动取名）").foregroundColor(Theme.ink2.opacity(0.6)))
                        .paperField().padding(.horizontal, 16)
                    SealButton(title: lex.isRepublican ? "核准设立" : "颁诏册立", disabled: !owned.contains(newHouseProvince)) {
                        let p = newHouseProvince
                        let s = newHouseSurname.trimmingCharacters(in: .whitespacesAndNewlines)
                        editor = nil
                        Task {
                            await run(success: "新\(lex.houseUnitLabel)已设立") {
                                await model.edit("createHouse", ["n": nation, "province": p, "surname": s.isEmpty ? NSNull() as Any : s as Any])
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 22)
            }
            .presentationDetents([.height(340)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        case .enthrone:
            EnthroneSheet(model: model, nation: nation, stateName: meta?.name ?? info?.name ?? "", culture: info?.culture ?? s.culture, polity: info?.polity ?? s.polity, style: info?.style) { personId, name in
                editor = nil
                Task { await run(success: "已推举\(name)就任执政") { await model.enthronePerson(nation, person: personId) } }
            }
            .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        case .breakdown:
            NationBreakdownSheet(model: model, nation: nation, nationName: s.name ?? info?.name ?? meta?.name ?? "")
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        }
    }

    @ViewBuilder private func focusPage(_ page: Focus, info: NationInfo?, map: WorldMap, state: GameState, meta: WorldMeta.Nation?) -> some View {
        let title = page == .people ? "人物" : page == .wars ? "战争" : "外交"
        SheetHeader(title: title, subtitle: meta?.name ?? info?.name, color: meta.map { Names.color($0.color) }, seal: page == .people ? "人" : page == .wars ? "战" : "交")
        readingDate(state)
        if let info {
            switch page {
            case .people: peoplePage(info.people ?? [])
            case .wars: warPage(info, map)
            case .talks: diplomacyTab(info, map, state, startExpanded: true)
            }
        } else {
            PanelPending(failed: failed, busy: true) { Task { await reload() } }
        }
    }
    /// 人物: five identity groups, each open. Extra roles already in the data (总督、战时统帅) open the same way.
    @ViewBuilder private func peoplePage(_ list: [NationInfo.Person]) -> some View {
        // Office sections under the polity's own titles (丞相、总理、战酋…), as the court shows them.
        let polity = info
        let sections: [(String, [NationInfo.Person])] = [
            (info?.ruler?.title ?? "君主", list.filter { $0.role == "君主" }),
            ("继承人", list.filter { $0.role == "继承人" }),
            (info?.heads?.premierTitle ?? Self.title("Chancellor", polity), list.filter { $0.role == "行政首脑" }),
            (Self.title("Steward", polity), list.filter { $0.role == "财政主管" }),
            (Self.title("Marshal", polity), list.filter { $0.role == "常备军统帅" }),
        ]
        LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                FoldSection(section.0, expanded: true) { peopleList(section.1, empty: "无") }
            }
            let governors = list.filter { $0.role.hasPrefix("总督") }
            if !governors.isEmpty { FoldSection(Self.title("Governor", polity) + "（\(governors.count)）", expanded: governors.count <= 6) { peopleList(governors, empty: "无") } }
            let commanders = list.filter { $0.role == "战时统帅" }
            if !commanders.isEmpty { FoldSection("战时统帅", expanded: true) { peopleList(commanders, empty: "无") } }
        }
    }
    @ViewBuilder private func warPage(_ info: NationInfo, _ map: WorldMap) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("国际宣战理由按目录登记的六条：\(WarText.internationalCasus.map { WarText.casusBelli($0) }.joined(separator: "、"))。编号 4、5 没有登记。")
                .font(Theme.label).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset).fixedSize(horizontal: false, vertical: true)
            Text("战争目标：索取若干省、占领若干省、吞并全境、附庸。目录另外允许索取赔款，以及迫使目标改信本国宗教。")
                .font(Theme.label).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset).fixedSize(horizontal: false, vertical: true)
            Text("结束原文：\(WarText.endReasons.filter { $0.0 != 9 }.map(\.1).joined(separator: "、"))，另有首都沦陷。进行中的战争不写还没发生的结束原因。")
                .font(Theme.label).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset).fixedSize(horizontal: false, vertical: true)
            Group2 {
                if info.wars.isEmpty { Row(label: "战争", value: "暂无战争") }
                ForEach(info.wars) { war in
                    warCard(war, map)
                    if war.id != info.wars.last?.id { Divider2() }
                }
            }
            .padding(.horizontal, 16)
        }
    }
    private struct SpiritMetricItem: Identifiable {
        let id: String
        let title: String
        let val: String
        let good: Bool
    }

    @ViewBuilder
    private func nationalSpiritsOverviewCard(_ snap: NationalSpirits.NationSpiritsSnapshot) -> some View {
        let agg = snap.aggregate
        let summaryMetrics: [SpiritMetricItem] = {
            var list: [SpiritMetricItem] = []
            func addPct(_ t: String, _ v: Double, inv: Bool = false) {
                guard abs(v) >= 0.5 else { return }
                let iv = Int(v.rounded())
                list.append(SpiritMetricItem(id: t, title: t, val: "\(iv > 0 ? "+" : "")\(iv)%", good: inv ? (v < 0) : (v > 0)))
            }
            addPct("进攻", agg.attackPct)
            addPct("防御", agg.defensePct)
            addPct("破城", (agg.siegeMult - 1.0) * 100.0)
            addPct("城防韧性", (agg.fortResistMult - 1.0) * 100.0)
            addPct("驻防固守", agg.garrisonDefensePct)
            addPct("机动", (agg.speedMult - 1.0) * 100.0)
            addPct("空军", agg.airAttackPct)
            addPct("补给耗损", (agg.supplyDrainMult - 1.0) * 100.0, inv: true)
            addPct("非战损耗", (agg.attritionMult - 1.0) * 100.0, inv: true)
            addPct("工业", (agg.icMult - 1.0) * 100.0)
            addPct("商贸", (agg.tradeIncomeMult - 1.0) * 100.0)
            addPct("兵源", (agg.manpowerMult - 1.0) * 100.0)
            addPct("动员", (agg.mobilizationSpeedMult - 1.0) * 100.0)
            if abs(agg.unrestDelta) >= 0.5 {
                let iv = Int(agg.unrestDelta.rounded())
                list.append(SpiritMetricItem(id: "动荡", title: "动荡", val: "\(iv > 0 ? "+" : "")\(iv)", good: iv < 0))
            }
            return list
        }()
        let breakdownRows = snap.breakdown ?? []
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "国家精神与多维修正", icon: .chronicle, trailing: "\(snap.spirits.count) 项生效")

            if !summaryMetrics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(summaryMetrics) { m in
                            HStack(spacing: 4) {
                                Text(m.title).font(Theme.sans(11)).foregroundStyle(Theme.ink2)
                                Text(m.val).font(Theme.sans(11.5, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(m.good ? Theme.jade : Theme.seal)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background((m.good ? Theme.jade : Theme.seal).opacity(0.09), in: Capsule())
                        }
                    }
                }
            }

            if !breakdownRows.isEmpty {
                Button {
                    GiltHaptics.shared.selection()
                    withAnimation(Motion.tap) { showSpiritBreakdown.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(showSpiritBreakdown ? "收起修正来源明细" : "展开修正来源明细（\(breakdownRows.count) 项维度）")
                            .font(Theme.sans(12, weight: .medium))
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 4)
                        Text(showSpiritBreakdown ? "收起 ▴" : "查看 ▾")
                            .font(Theme.sans(11))
                            .foregroundStyle(Theme.ink2)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.paperLight.opacity(0.85), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                }
                .buttonStyle(PressStyle())

                if showSpiritBreakdown {
                    LazyVStack(spacing: 6) {
                        ForEach(breakdownRows) { row in
                            let rc = row.positive ? Theme.jade : Theme.seal
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(row.label)
                                        .font(Theme.sans(11.5, weight: .semibold))
                                        .foregroundStyle(Theme.ink)
                                    Spacer(minLength: 4)
                                    Text("合计 \(row.totalText)")
                                        .font(Theme.sans(11.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(rc)
                                }
                                ForEach(row.contributions) { item in
                                    let ic = item.positive ? Theme.jade : Theme.seal
                                    HStack(spacing: 6) {
                                        Text(item.badge)
                                            .font(Theme.serif(10))
                                            .foregroundStyle(Theme.onAccent)
                                            .frame(width: 17, height: 17)
                                            .background(ic.opacity(0.85), in: Circle())
                                        Text(item.sourceName)
                                            .font(Theme.sans(10.8))
                                            .foregroundStyle(Theme.ink2)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(item.valueText)
                                            .font(Theme.sans(10.8, weight: .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(ic)
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.6))
                        }
                    }
                }
            }

            LazyVStack(spacing: 8) {
                ForEach(snap.spirits) { sp in
                    let accent = sp.isNegative ? Theme.seal : Theme.jade
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(sp.badge)
                                .font(Theme.serif(13))
                                .foregroundStyle(Theme.onAccent)
                                .frame(width: 24, height: 24)
                                .background(accent, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            Text(sp.name)
                                .font(Theme.serif(14.5))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(sp.remainingDays.map { "余 \($0) 日" } ?? "常驻国情")
                                .font(Theme.sans(10.5))
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink2)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Theme.wash, in: Capsule())
                        }
                        Text(sp.description)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                        if !sp.tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 5) {
                                    ForEach(sp.tags.indices, id: \.self) { index in
                                        let tg = sp.tags[index]
                                        let tc = tg.positive ? Theme.jade : Theme.seal
                                        Text(tg.text)
                                            .font(Theme.sans(10.5, weight: .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(tc)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2.5)
                                            .background(tc.opacity(0.10), in: Capsule(style: .continuous))
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(accent.opacity(0.24), lineWidth: 0.75))
                }
            }
        }
        .padding(12)
        .background(Theme.wash.opacity(0.42), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
    }

    // 各节直连外层 LazyVStack；ViewBoundary 在该节进入可视区时才执行构建。
    // 不把整份概览套在同一个 VStack 中，也不靠定时插入下半页分摊开销。
    @ViewBuilder private func overviewTab(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        if let sub = overviewSub {
            let ovLex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
            if !(hasBackBar && panelSubPage != nil) {
                EditorialSubPageBar(parentTitle: "概览", title: sub.title) {
                    withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = nil }
                }
            }
            ViewBoundary { overviewSubContent(sub, info: info, map: map, state: state, ovLex: ovLex) }
        } else {
            ViewBoundary { overviewLead(info, map, state) }
            ViewBoundary {
                NationCommandDeckView(
                    model: model,
                    nationIndex: nation,
                    day: state.day,
                    warCount: info.wars.count,
                    allianceName: info.alliance?.name,
                    onSwitchTab: { target in
                        switch target {
                        case "military": tab = .military
                        case "diplomacy": tab = .diplomacy
                        case "govern": tab = .govern
                        case "financeTrade": overviewSub = .financeTrade
                        default: break
                        }
                    },
                    onSay: { msg in say(msg) }
                )
            }
            if info.alive {
                let request = extraRead
                ViewBoundary { overviewBrief(info, map, state) }
                    .task(id: request) {
                        guard let request, request.section == .spirits else { return }
                        await loadSupplement(request)
                    }
            }
            if info.alive, let snap = shownSupplement?.spirits, !snap.spirits.isEmpty {
                ViewBoundary { nationalSpiritsOverviewCard(snap) }
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
            ViewBoundary { overviewAssessment(info) }
            if let parties = info.parties, !parties.isEmpty {
                ViewBoundary { overviewParliament(parties) }
            }
            SectionLabel("治国方略与大工程")
            ViewBoundary { overviewWorks(info) }
            SectionLabel("国情卷宗 · 二级详览")
            ViewBoundary { overviewDossier(info) }
        }
    }

    @ViewBuilder private func overviewLead(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        let ovLex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
        let sNat = state.nations[nation]
        let capital = NationLiveSeat.resolve(nation: nation, state: state, map: map)
        let capLine = capital.map { "都城 \($0.name)" } ?? "都城未定"
        let myFleets = (state.fleets ?? []).lazy.filter { $0.nation == nation && $0.status != "lost" }
        let rulerSummary: String = {
            var base = "中枢摄理"
            if let r = info.ruler {
                let display = (r.styledName ?? r.name).trimmingCharacters(in: .whitespaces)
                let title = r.title.trimmingCharacters(in: .whitespaces)
                base = (!title.isEmpty && !display.contains(title)) ? "\(title) \(display)" : display
            }
            if let h = info.heads, let pm = h.premierName, !pm.isEmpty, pm != info.ruler?.name {
                return "\(base) · \(h.premierTitle) \(pm)"
            }
            return base
        }()
        let postureSummary: String = {
            let navy = myFleets.isEmpty ? "" : " · 水师 \(myFleets.reduce(0) { $0 + $1.ships }) 艘"
            if !info.wars.isEmpty {
                return "交战 \(info.wars.count) 场 · 拥兵 \(Names.wan(sNat.troops))\(navy)"
            }
            return "四境承平 · 拥兵 \(Names.wan(sNat.troops))\(navy)"
        }()
        VStack(alignment: .leading, spacing: 14) {
            let pendingAgenda: NationInfo.CourtAgenda? = (info.agenda != nil && (info.agenda?.cooldownDays ?? 0) == 0) ? info.agenda : nil
            let gaLeft = info.grand?.goldenAgeLeft ?? 0
            if !info.wars.isEmpty {
                EditorialFocusLead(
                    eyebrow: "战事告急 · \(info.wars.count) 场交锋" + (gaLeft > 0 ? " · 黄金盛世余\(gaLeft)月" : ""),
                    headline: "\(info.name)正值战时",
                    detail: "\(capLine) · \(rulerSummary) · \(postureSummary)",
                    urgent: true,
                    actionTitle: "查看战况与军事",
                    onAction: { withAnimation(Motion.tap) { tab = .military } }
                )
            } else if let ag = pendingAgenda {
                EditorialFocusLead(
                    eyebrow: "待决议案 · \(ag.tag ?? ovLex.agendaTag)" + (gaLeft > 0 ? " · 黄金盛世余\(gaLeft)月" : ""),
                    headline: ag.title,
                    detail: ag.desc,
                    urgent: true,
                    actionTitle: "前往\(ovLex.courtTabTitle)表决",
                    onAction: { withAnimation(Motion.tap) { tab = .court } }
                )
            } else if gaLeft > 0 {
                EditorialFocusLead(
                    eyebrow: "黄金盛世 · 尚余 \(gaLeft) 个月 · 岁入+25% 攻+16%",
                    headline: "\(rulerSummary)",
                    detail: "\(capLine) · \(sNat.provinces) \(ovLex.adminUnit) \(sNat.cities) 城 · \(postureSummary)",
                    urgent: true
                )
            } else {
                EditorialFocusLead(
                    eyebrow: "\(info.styleLabel ?? Names.polity[info.polity] ?? info.polity) · \(Names.culture[info.culture] ?? info.culture)",
                    headline: "\(rulerSummary)",
                    detail: "\(capLine) · \(sNat.provinces) \(ovLex.adminUnit) \(sNat.cities) 城 · \(postureSummary)",
                    urgent: false
                )
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    // The map, current nation and live capital are already available before
    // the full court report. Do not move the controls when the reply arrives.
    private func quickActions(state: GameState, map: WorldMap, owner: NationPageRead.Owner) -> some View {
        let capital = NationLiveSeat.resolve(nation: nation, state: state, map: map)
        return HStack(spacing: 8) {
            EditorialTactileButton(title: "国力", icon: .info, compact: true, fullWidth: true) {
                guard isCurrent(), owner == readKey.owner,
                      model.state?.nations.indices.contains(nation) == true else { return }
                editor = .breakdown
            }
            if state.nations[nation].alive {
                if let capital {
                    EditorialTactileButton(title: "都城", icon: .locate, compact: true, fullWidth: true) {
                        guard isCurrent(), owner == readKey.owner, let current = model.state, let currentMap = model.map,
                              NationLiveSeat.resolve(nation: nation, state: current, map: currentMap) == capital else { return }
                        let city = currentMap.meta.cities[capital.city]
                        lower()
                        model.controller.showPlace(x: Double(city.x), y: Double(city.y))
                    }
                }
                EditorialTactileButton(title: "划疆", icon: .brush, compact: true, fullWidth: true) {
                    guard isCurrent(), owner == readKey.owner, let live = model.state,
                          live.nations.indices.contains(nation), live.nations[nation].alive else { return }
                    paint(nation)
                }
                EditorialTactileButton(title: "放兵", icon: .military, accent: true, compact: true, fullWidth: true) {
                    guard isCurrent(), owner == readKey.owner, let live = model.state,
                          live.nations.indices.contains(nation), live.nations[nation].alive else { return }
                    placeArmy(nation)
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder private func overviewBrief(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        let ovLex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
        let sNat = state.nations[nation]
        let stab = info.polityDetail?.stability ?? 60
        let rep = info.reputation?.score ?? 50
        let seaStr: String = {
            if let sc = info.seaTransport?.controlScore, (info.seaTransport?.totalPorts ?? 0) > 0 || (state.fleets ?? []).contains(where: { $0.nation == nation && $0.status != "lost" }) {
                return "\(sc)%"
            }
            return "内陆"
        }()
        let heir = info.people?.first(where: { $0.role == "继承人" })
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                miniBriefCell(title: "国运", value: "\(Int(info.destiny))", warn: info.destiny < 35)
                Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 22)
                miniBriefCell(title: "安定", value: "\(stab)%", warn: stab < 40)
                Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 22)
                miniBriefCell(title: "信誉", value: "\(rep)", warn: rep < 35)
                Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 22)
                miniBriefCell(title: "制海", value: seaStr, warn: (info.seaTransport?.blockadedPorts ?? 0) > 0)
            }
            .padding(.vertical, 6)
            .overlay(Rectangle().fill(Theme.hairline).frame(height: 0.75), alignment: .top)

            HStack(spacing: 8) {
                let nMeta = map.meta.nations.indices.contains(nation) ? map.meta.nations[nation] : nil
                let nId = nMeta?.id ?? "n-\(nation)"
                let nTitle = sNat.name ?? info.name
                let pinned = model.dossierDock.tabs.contains(where: { $0.id == "nation:\(nId)" })
                Button {
                    GiltHaptics.shared.selection()
                    if pinned {
                        model.dossierDock.remove("nation:\(nId)")
                        say("已从左侧竖签取下「\(nTitle)」")
                    } else {
                        model.dossierDock.pin(DossierTabItem(
                            id: "nation:\(nId)",
                            kind: .nation,
                            entityId: "\(nation)",
                            title: MapLayers.stateLabel(nTitle, full: false),
                            subtitle: "\(sNat.provinces)\(ovLex.adminUnit) · \(Names.wan(sNat.troops))兵",
                            accentHex: nMeta?.color,
                            summaryLines: [
                                "人口 \(Names.wan(sNat.population)) · 兵力 \(Names.wan(sNat.troops))",
                                "国运 \(Int(info.destiny)) · 安定 \(stab)% · 信誉 \(rep)"
                            ],
                            customLore: nil
                        ), expand: false)
                        say("已钉入左侧竖签：收起抽屉可随时对比查看")
                    }
                } label: {
                    HStack(spacing: 4) {
                        PhosphorIcon(glyph: pinned ? .check : .plus, size: 12, weight: .light)
                        Text(pinned ? "已钉入竖签" : "钉入左侧竖签对比")
                            .font(Theme.caption)
                    }
                    .foregroundStyle(pinned ? Theme.tealInk : Theme.ink2)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(pinned ? Theme.tealInk.opacity(0.08) : Theme.wash.opacity(0.45), in: Capsule())
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                Spacer(minLength: 0)
            }

            if let h = heir {
                let mil = h.skills.count > 1 ? Int(h.skills[1]) : 50
                let adm = h.skills.count > 3 ? Int(h.skills[3]) : 50
                HStack(spacing: 6) {
                    Text(ovLex.isRepublican ? "候任" : "储君").font(Theme.caption).foregroundStyle(Theme.goldDeep)
                    Text("\(h.name)（\(HistoryRosterLabel.age(h.age, evidence: h.ageEvidence))）").font(Theme.caption).foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    Text("武\(mil) · 政\(adm)").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder private func overviewAssessment(_ info: NationInfo) -> some View {
        let ovLex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
        VStack(alignment: .leading, spacing: 14) {
            if info.rulerEval != nil || info.realmStrain != nil {
                VStack(alignment: .leading, spacing: 7) {
                    if let re = info.rulerEval, !re.summary.isEmpty {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(re.label)
                                    .font(Theme.label)
                                    .foregroundStyle(re.tier < 0 ? Theme.seal : Theme.ink)
                                Text(re.summary.replacingOccurrences(of: "\(re.label) · ", with: ""))
                                    .font(Theme.caption)
                                    .foregroundStyle(re.tier < 0 ? Theme.seal.opacity(0.88) : Theme.ink2)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            if info.alive && re.tier <= -1 {
                                EditorialTactileButton(
                                    title: ovLex.isRepublican ? "弹劾免职" : "废立更君",
                                    icon: .gavel,
                                    accent: true,
                                    solid: true,
                                    compact: true
                                ) {
                                    Task { await run { await model.nationDecree(nation, kind: "deposeMonarch") } }
                                }
                            }
                        }
                    }
                    if let st = info.realmStrain, !st.summary.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(st.label)
                                .font(Theme.label)
                                .foregroundStyle(st.level > 0 ? Theme.seal : Theme.ink)
                            Text(st.summary.replacingOccurrences(of: "\(st.label) · ", with: ""))
                                .font(Theme.caption)
                                .foregroundStyle(st.level > 0 ? Theme.seal.opacity(0.88) : Theme.ink2)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(.top, 2)
            }

            // 三档赋税直控条（一触即效）
            if info.alive {
                let curTax = info.taxPolicy ?? "normal"
                let taxNote = curTax == "light" ? "轻徭薄赋 · 岁入 −20% · 国运与人丁稳增 · 压低腐化"
                    : curTax == "heavy" ? "战时重敛 · 岁入 +30% · 国运与人丁折损 · 腐化抬升"
                    : "常平正税 · 财政与民生均衡稳态"
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        ForEach([("light", "轻徭薄赋"), ("normal", "常平正税"), ("heavy", "战时重敛")], id: \.0) { key, title in
                            let on = curTax == key
                            EditorialTactileButton(title: title, accent: key == "heavy", solid: on, compact: true, fullWidth: true) {
                                guard !on else { return }
                                Task { await run(success: "税制已改为「\(title)」") { await model.setTax(nation, key) } }
                            }
                        }
                    }
                    Text(taxNote)
                        .font(Theme.caption)
                        .foregroundStyle(curTax == "heavy" ? Theme.seal : Theme.ink2)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            EditorialDivider()
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder private func overviewParliament(_ parties: [NationInfo.Party]) -> some View {
        let sortedP = parties.sorted { $0.seats > $1.seats }
        let rulingP = sortedP.first
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PhosphorIcon(glyph: .polity, size: 15, weight: .light).foregroundStyle(Theme.ink2)
                Text("议会席位").font(Theme.serif(15.5)).tracking(1.4).foregroundStyle(Theme.ink)
                if let r = rulingP {
                    Text("执政 · \(r.name) \(r.seats)席").font(Theme.sans(12.5)).foregroundStyle(Theme.tealInk).monospacedDigit()
                }
                Spacer()
                Button {
                    GiltHaptics.shared.selection()
                    withAnimation(Motion.tap) { tab = .court }
                } label: {
                    HStack(spacing: 3) {
                        Text("议政").font(Theme.sans(12.5))
                        PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light)
                    }
                    .foregroundStyle(Theme.ink2)
                }
                .buttonStyle(.giltRow)
            }
            GeometryReader { g in
                HStack(spacing: 1.5) {
                    ForEach(Array(sortedP.enumerated()), id: \.offset) { i, p in
                        let shade: Color = i == 0 ? Theme.seal : i == 1 ? Theme.ink : i == 2 ? Theme.ink2 : Theme.ink.opacity(0.24)
                        Rectangle().fill(shade).frame(width: max(3, g.size.width * CGFloat(p.seats) / 100))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            .frame(height: 5)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder private func overviewWorks(_ info: NationInfo) -> some View {
        let gs = info.grand
        let wonderSub = (gs?.wonderBuilding.isEmpty == false)
            ? "兴建中：\(gs!.wonderBuilding)（余 \(gs!.wonderMonthsLeft) 月）"
            : ((gs?.wondersOwned ?? 0) > 0 ? "本国实控 \(gs!.wondersOwned) 座传世奇观" : "12 座传世奇观可动工兴建，享全局光环")
        let wonderBadge: String? = (gs?.wonderBuilding.isEmpty == false) ? "在建中"
            : ((gs?.wondersOwned ?? 0) > 0 ? "\(gs!.wondersOwned) 座" : "新玩法")
        let missionClaimable = gs?.missionsClaimable ?? 0
        let missionSub = (gs?.goldenAgeLeft ?? 0) > 0
            ? "黄金盛世生效中（余 \(gs!.goldenAgeLeft) 月）· 霸业 \(gs?.missionsClaimed ?? 0)/\(gs?.missionsTotal ?? 8)"
            : "已完成 \(gs?.missionsClaimed ?? 0)/\(gs?.missionsTotal ?? 8) 项历史霸业，达标即可领赏与启盛世"
        let missionBadge: String? = missionClaimable > 0 ? "可领赏 \(missionClaimable)"
            : ((gs?.goldenAgeCanStart ?? false) ? "可启盛世" : ((gs?.goldenAgeLeft ?? 0) > 0 ? "盛世中" : nil))
        let expActive = gs?.expeditionActive ?? ""
        let expDone = gs?.expeditionsDone ?? 0
        let expTotal = gs?.expeditionsTotal ?? 10
        let expSub = !expActive.isEmpty
            ? "远征勘探中：\(expActive) · 已发掘 \(expDone)/\(expTotal) 处古迹"
            : (expDone > 0 ? "本国已发掘 \(expDone)/\(expTotal) 处传世秘境古迹，享永久加成" : "10 处传世秘境古迹待探索，发掘可得宝藏、科技与永久加成")
        let expBadge: String? = !expActive.isEmpty ? "探索中" : (expDone > 0 ? "\(expDone)/\(expTotal)" : "远征")
        Group2 {
            EditorialSubMenuRow(
                title: "天下奇观与大工程",
                subtitle: wonderSub,
                badge: wonderBadge,
                accentBadge: (gs?.wonderBuilding.isEmpty == false) || (gs?.wondersOwned ?? 0) > 0,
                icon: .sparkle
            ) { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = .wonders } }
            Divider2()
            EditorialSubMenuRow(
                title: "四海探索与古迹远征",
                subtitle: expSub,
                badge: expBadge,
                accentBadge: !expActive.isEmpty || expDone > 0,
                icon: .compass
            ) { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = .exploration } }
            Divider2()
            EditorialSubMenuRow(
                title: "霸业使命与黄金盛世",
                subtitle: missionSub,
                badge: missionBadge,
                accentBadge: missionClaimable > 0 || (gs?.goldenAgeCanStart ?? false) || (gs?.goldenAgeLeft ?? 0) > 0,
                icon: .medal
            ) { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = .ambitions } }
            Divider2()
            EditorialSubMenuRow(
                title: "天下雇佣兵团",
                subtitle: "6 支百战精锐佣兵，重金直募都城即刻投入实战",
                badge: "应急精兵",
                accentBadge: !info.wars.isEmpty,
                icon: .shieldStar
            ) { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = .mercenaries } }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder private func overviewDossier(_ info: NationInfo) -> some View {
        let techLvlSum = (info.tech ?? []).reduce(0) { $0 + $1.level }
        let hasChain = info.activeChain != nil
        Group2 {
            EditorialSubMenuRow(
                title: "科技、信誉与文化学说",
                subtitle: [info.cultureDoctrine?.title, Names.religion[info.religion], techLvlSum > 0 ? "四科总级 \(techLvlSum)" : nil].compactMap { $0 }.joined(separator: " · "),
                badge: hasChain ? "待决事件" : (info.reputation.map { "信誉 \($0.score)" }),
                accentBadge: hasChain,
                icon: .culture
            ) { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = .techCulture } }
            Divider2()
            EditorialSubMenuRow(
                title: "财政账本与特产商贸",
                subtitle: "月净入 \(Int(info.goldPerMonth).formatted()) 金 · 国库 \(Names.wan(Int(info.gold))) · 商路与国债",
                badge: info.goldPerMonth < 0 ? "赤字" : nil,
                accentBadge: info.goldPerMonth < 0,
                icon: .economy
            ) { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = .financeTrade } }
            Divider2()
            EditorialSubMenuRow(
                title: "国势五维、档案与国史",
                subtitle: "点改君主/都城/政体/国运/生计 · 国力走势 · 历代国史",
                badge: history.isEmpty ? nil : "\(history.count) 条史记",
                accentBadge: false,
                icon: .chronicle
            ) { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = .profile } }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder
    private func overviewSubContent(_ sub: OverviewSub, info: NationInfo, map: WorldMap, state: GameState, ovLex: LocalizationEngine.Lexicon) -> some View {
        let metaTint = nation < map.meta.nations.count ? Names.color(map.meta.nations[nation].color) : Theme.seal
        switch sub {
        case .wonders:
            NationWondersSubPage(
                model: model,
                nation: nation,
                alive: info.alive,
                onLocateProvince: { pIdx in
                    if map.meta.provinces.indices.contains(pIdx) {
                        let pr = map.meta.provinces[pIdx]
                        lower()
                        model.controller.showPlace(x: Double(pr.x), y: Double(pr.y))
                        fly(pIdx)
                    }
                },
                onMessage: { flash = $0 },
                onRefreshParent: { await reload() }
            )
        case .exploration:
            NationExplorationSubPage(
                model: model,
                nation: nation,
                alive: info.alive,
                onLocateProvince: { pIdx in
                    if map.meta.provinces.indices.contains(pIdx) {
                        let pr = map.meta.provinces[pIdx]
                        lower()
                        model.controller.showPlace(x: Double(pr.x), y: Double(pr.y))
                        fly(pIdx)
                    }
                },
                onMessage: { flash = $0 },
                onRefreshParent: { await reload() }
            )
        case .ambitions:
            NationAmbitionsSubPage(
                model: model,
                nation: nation,
                alive: info.alive,
                onMessage: { flash = $0 },
                onRefreshParent: { await reload() }
            )
        case .mercenaries:
            NationMercenariesSubPage(
                model: model,
                nation: nation,
                alive: info.alive,
                tint: metaTint,
                onMessage: { flash = $0 },
                onRefreshParent: { await reload() }
            )
        case .techCulture:
            VStack(alignment: .leading, spacing: 18) {
                if let gsTitle = info.grandStrategyTitle, !gsTitle.isEmpty {
                    SectionLabel("时代分代锁与国家大战略")
                    Group2 {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                if let era7 = info.eraSevenTitle, !era7.isEmpty {
                                    PaperTag(text: era7, color: Theme.gold, size: 11)
                                }
                                if let cal = info.dualCalendar, !cal.isEmpty {
                                    Text(cal).font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                                }
                                Spacer()
                                PaperTag(text: gsTitle, color: Theme.seal, size: 11)
                            }
                            if let lockNote = info.eraSevenLockNote, !lockNote.isEmpty {
                                Text(lockNote).font(Theme.caption).foregroundStyle(Theme.ink2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                            if let gsSum = info.grandStrategySummary, !gsSum.isEmpty {
                                Text(gsSum).font(Theme.sans(13)).foregroundStyle(Theme.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                            EditorialDivider()
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(HistoricalDepthV176.GrandStrategy.allCases) { gs in
                                    let active = (info.grandStrategy == gs.rawValue)
                                    Button {
                                        GiltHaptics.shared.selection()
                                        Task {
                                            let res = await model.setGrandStrategy(nation: nation, strategy: gs.rawValue)
                                            flash = res.reason
                                            await reload()
                                        }
                                    } label: {
                                        Text(gs.title)
                                            .font(Theme.label)
                                            .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                            .frame(maxWidth: .infinity)
                                            .frame(minHeight: 44)
                                            .background(active ? Theme.mark : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(active ? Theme.tealInk : Theme.line, lineWidth: 0.75))
                                    }
                                    .buttonStyle(PressStyle())
                                }
                            }
                        }
                        .padding(.horizontal, 4).padding(.vertical, 12)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                NationDepthSection(model: model, nation: nation, info: info, onReload: { await reload() }, onMessage: { flash = $0 })
                if info.cultureDoctrine != nil || !(info.creedEffect ?? "").isEmpty {
                    SectionLabel("文化学说与国教圣地")
                    Group2 {
                        VStack(alignment: .leading, spacing: 14) {
                            if let doc = info.cultureDoctrine {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 7) {
                                        PhosphorIcon(glyph: .culture, size: 15, weight: .light).foregroundStyle(Theme.ink)
                                        Text(doc.title).font(Theme.serif(15)).foregroundStyle(Theme.ink)
                                        Spacer()
                                        if let culName = Names.culture[info.culture] {
                                            Text(culName).font(Theme.sans(12)).foregroundStyle(Theme.ink2)
                                        }
                                    }
                                    Text(doc.summary).font(Theme.sans(13)).foregroundStyle(Theme.ink2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                                    Text(doc.effectLine).font(Theme.sans(12.5)).foregroundStyle(Theme.ink).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            if let creedText = info.creedEffect, !creedText.isEmpty {
                                if info.cultureDoctrine != nil { EditorialDivider() }
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 7) {
                                        PhosphorIcon(glyph: .religion, size: 15, weight: .light).foregroundStyle(Theme.ink)
                                        Text(Names.religion[info.religion] ?? info.religion).font(Theme.serif(15)).foregroundStyle(Theme.ink)
                                        Spacer()
                                        if info.holdsHolySite == true {
                                            PaperTag(text: "圣地庇佑", color: Theme.seal, size: 11)
                                        }
                                    }
                                    Text(creedText).font(Theme.sans(13)).foregroundStyle(Theme.ink2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            if Faith.catalog[info.religion] != nil {
                                EditorialDivider()
                                FaithCard(religion: info.religion, state: model.state, map: map, effect: info.creedEffect, shares: info.faiths)
                            }
                        }
                        .padding(.horizontal, 4).padding(.vertical, 12)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
        case .financeTrade:
            LazyVStack(alignment: .leading, spacing: 12) {
                SectionLabel("财政收支与国债")
                FinanceSection(model: model, nation: nation, day: state.day, say: { flash = $0 })
                SectionLabel("特产与对外商贸")
                TradeSection(model: model, map: map, nation: nation, day: state.day)
            }
        case .profile:
            VStack(alignment: .leading, spacing: 18) {
                if let p = info.power, p.count >= 2 {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("国力走势").font(Theme.sans(12)).foregroundStyle(Theme.ink2)
                            let change = (p.last ?? 0) - (p.first ?? 0)
                            let pctStr = String(format: "%.0f%%", abs(change) / max(1, p.first ?? 1) * 100)
                            EditorialValueText((change >= 0 ? "+" : "−") + pctStr, size: 22, color: change < 0 ? Theme.seal : Theme.ink)
                            Text(p.count >= 24 ? "近 \(p.count / 12) 年" : "近 \(p.count) 个月").font(Theme.sans(11.5)).foregroundStyle(Theme.ink2)
                        }
                        Sparkline(values: p).frame(height: 44)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                if let sway = info.sway, !sway.isEmpty {
                    let warCount = info.wars.count
                    let lostProvs = info.court?.lost ?? 0
                    let season = WorldSeason.of(month: state.date.month)
                    SectionLabel("国势五维 · \(season.fullName)")
                    Group2 {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 10) {
                                Text(season.fullName).font(Theme.sans(13, weight: .medium)).foregroundStyle(Theme.ink)
                                Text(season.summary).font(Theme.sans(12.5)).foregroundStyle(Theme.ink2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 4).padding(.vertical, 12)
                            if warCount > 0 || lostProvs > 0 {
                                Divider2()
                                let exhaustion = min(100, warCount * 18 + lostProvs * 12 + (info.polityDetail?.defeatShock ?? 0))
                                HStack(spacing: 8) {
                                    PhosphorIcon(glyph: .war, size: 15, weight: .light).foregroundStyle(exhaustion >= 40 ? Theme.seal : Theme.ink2)
                                    Text("战事疲弊").font(Theme.sans(14)).foregroundStyle(Theme.ink2)
                                    Spacer()
                                    Text(exhaustion >= 60 ? "兵疲民困 · \(exhaustion)%" : exhaustion >= 30 ? "军需吃紧 · \(exhaustion)%" : "尚可持久 · \(exhaustion)%")
                                        .font(Theme.sans(13.5, weight: exhaustion >= 40 ? .medium : .regular))
                                        .foregroundStyle(exhaustion >= 40 ? Theme.seal : Theme.ink)
                                        .monospacedDigit()
                                }
                                .padding(.horizontal, 4).padding(.vertical, 12)
                            }
                            ForEach(Array(sway.enumerated()), id: \.offset) { _, row in
                                Divider2()
                                let g: PhosphorGlyph = row.name.contains("军") ? .military : row.name.contains("守") ? .fortress : row.name.contains("财") ? .economy : row.name.contains("民") ? .house : .crown
                                HStack(spacing: 12) {
                                    PhosphorIcon(glyph: g, size: 15, weight: .light).foregroundStyle(Theme.ink2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(row.name).font(Theme.sans(14, weight: .medium)).foregroundStyle(Theme.ink)
                                        Text(row.text).font(Theme.sans(12)).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                    Spacer(minLength: 8)
                                    EditorialValueText(row.value, size: 17, color: Theme.ink)
                                }
                                .padding(.horizontal, 4).padding(.vertical, 12)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                SectionLabel("国家档案（轻点可改）")
                Group2 {
                    if let r = info.ruler {
                        let eraSuffix: String = {
                            if let e = r.eraYearText, !e.isEmpty { return " · \(e)" }
                            if let h = r.honorific, !h.isEmpty { return " · \(h)" }
                            return ""
                        }()
                        let baseRuler = (r.styledName.flatMap { $0.isEmpty ? nil : $0 }) ?? r.name
                        let displayRuler = baseRuler + "（\(HistoryRosterLabel.age(r.age, evidence: r.ageEvidence))）" + eraSuffix + (info.heads?.premierRules == true ? " · 虚位" : "")
                        EditRow(label: r.title, value: displayRuler) {
                            if let id = r.id { editor = .person(NationInfo.Person(id: id, role: r.title, name: r.name, age: r.age, female: r.female ?? false, traits: r.traits ?? [], skills: r.skills ?? [50, 50, 50, 50], ageEvidence: r.ageEvidence)) }
                        }
                        if let summary = r.traitSummary, !summary.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                PaperTag(text: "在位加成", color: Theme.ink2, size: 10)
                                Text(summary.joined(separator: " · ")).font(Theme.caption).foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).padding(.bottom, 10)
                        }
                        Divider2()
                    }
                    if let h = info.heads {
                        Row(label: h.premierTitle, value: (h.premierName ?? "出缺") + (h.premierRules ? " · 掌国政" : "") + (h.elected ? " · 大选组阁" : ""))
                        Divider2()
                    }
                    EditRow(label: "政体", value: info.styleLabel ?? Names.polity[info.polity] ?? info.polity) { overviewSub = nil; governSub = "custom"; customPane = .polity; tab = .govern }; Divider2()
                    EditRow(label: "都城", value: capitalName(map, nation < map.meta.nations.count ? map.meta.nations[nation] : nil) ?? "—") {
                        let owned = state.owners.indices.filter { state.owners[$0] == nation }
                        pickProvince("点选新都城：本国有城池的\(ovLex.adminUnit)") { p in
                            guard owned.contains(p), map.meta.cities.contains(where: { $0.province == p }) else { say("只能迁都到本国有城池的\(ovLex.adminUnit)"); GameFeel.shared.notify(.error); return }
                            Task { await run(success: "迁都\(map.meta.provinces[p].name)") { await model.setCapital(nation, province: p) } }
                        }
                    }
                    Divider2()
                    EditRow(label: "文化 · 宗教", value: "\(Names.culture[info.culture] ?? info.culture) · \(Names.religion[info.religion] ?? info.religion)") { overviewSub = nil; governSub = "custom"; customPane = .faith; tab = .govern }; Divider2()
                    EditRow(label: "月入", value: "\(Int(info.goldPerMonth).formatted()) 金" + Self.percent(info.bonus?["income"])) {
                        editor = .number(NumberEdit(title: "月入加成（%）", unit: "%", value: info.bonus?["income"] ?? 0) { v in await model.setBonus(nation, key: "income", value: v) })
                    }
                    Divider2()
                    EditRow(label: "国运", value: String(format: "%.0f", info.destiny)) {
                        editor = .number(NumberEdit(title: "国运（0–100）", unit: "", value: info.destiny) { v in await model.editNation(nation, gold: nil, destiny: v, polity: nil) })
                    }
                    Divider2()
                    EditRow(label: "生计", value: Livelihood.name(info.livelihood ?? "")) { pickingLivelihood = true }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .gameChoiceDialog(
                    isPresented: $pickingLivelihood,
                    title: "生计（民族特性）",
                    seal: "民",
                    actions: {
                        Livelihood.all.map { l in
                            .normal(l.name, subtitle: l.note, selected: info.livelihood == l.key) {
                                Task { await run { await model.setLivelihood(nation, l.key) } }
                            }
                        }
                    }
                )

                if !regime.history.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            ForEach(Array(regime.history.suffix(6).enumerated()), id: \.offset) { i, p in
                                if i > 0 { InkIcon(glyph: .chevronRight, size: 10, weight: 1.8).foregroundStyle(Theme.ink2) }
                                Text(p).font(Theme.label).foregroundStyle(i == min(5, regime.history.count - 1) ? Theme.seal : Theme.ink2)
                            }
                        }
                        if !regime.trait.isEmpty { Text(regime.trait).font(Theme.label).foregroundStyle(Theme.ink2) }
                    }
                    .padding(.horizontal, Theme.Layout.sectionInset)
                }

                SectionLabel("国史编年（最近 20 条）")
                Group2 {
                    Button { withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { overviewSub = nil; governSub = "history"; tab = .govern } } label: {
                        HStack(spacing: 8) {
                            ArtEmblem(image: BundleArt.sealChronicle, size: 24, fallback: .chronicle)
                            Text("查看历代执政世系、强势评级与完整史册").font(Theme.body).foregroundStyle(Theme.seal)
                            Spacer()
                            InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.seal)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    if !history.isEmpty { Divider2() }
                    if history.isEmpty { Row(label: "国史", value: shownSupplement?.history == nil ? "正在读取" : "尚无记载") }
                    ForEach(Array(history.prefix(20).enumerated()), id: \.offset) { i, e in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("第\(e.day + 1)日").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                                Text(e.text).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 6)
                            if let p = e.province, map.meta.provinces.indices.contains(p) {
                                Button {
                                    GiltHaptics.shared.selection()
                                    lower()
                                    let pr = map.meta.provinces[p]
                                    model.controller.showPlace(x: Double(pr.x), y: Double(pr.y))
                                    fly(p)
                                } label: {
                                    InkIcon(glyph: .locate, size: 13, weight: 1.7).foregroundStyle(Theme.seal)
                                        .padding(7).background(Theme.seal.opacity(0.08), in: Circle())
                                        .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 9)
                        if i < min(history.count, 20) - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }
    @ViewBuilder private func courtTab(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        let lex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
        LazyVStack(alignment: .leading, spacing: 20) {
                if info.alive {
                    // 0. 最高抉择与 AI 施政总览 + 御批朝政实录
                    if let court = info.court {
                        aiGovernanceSection(info: info, court: court, lex: lex)
                    }
                    // 1. 页顶单一核心待办：当期大政议案（紧凑上提，首屏直见深墨主按钮与后果，零套娃）
                    if let ag = info.agenda {
                        let cd = ag.cooldownDays ?? 0
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(alignment: .center, spacing: 10) {
                                CourtBadge(mark: .council)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cd > 0 ? "休会 · 余 \(cd) 日" : (ag.tag ?? lex.agendaTag))
                                        .font(Theme.caption)
                                        .tracking(1.0)
                                        .foregroundStyle(cd > 0 ? Theme.ink2 : Theme.tealInk)
                                    Text(cd > 0 ? (ag.resolvedTitle ?? ag.title) : ag.title)
                                        .font(Theme.serif(17.5))
                                        .tracking(1.0)
                                        .foregroundStyle(Theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                            }

                            if cd > 0 {
                                Text(ag.resolvedOutcome ?? "本期议案已表决通过，待下届议期呈递新案。")
                                    .font(Theme.label).foregroundStyle(Theme.ink2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(ag.desc)
                                    .font(Theme.label).foregroundStyle(Theme.ink2).lineSpacing(2.5).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 12) {
                                    Text("力主 · \(ag.support)").font(Theme.caption).foregroundStyle(Theme.ink)
                                    Text("阻挠 · \(ag.oppose)").font(Theme.caption).foregroundStyle(Theme.seal)
                                    Spacer()
                                }
                                if let choices = ag.choices, !choices.isEmpty {
                                    VStack(spacing: 10) {
                                        ForEach(Array(choices.enumerated()), id: \.element.id) { idx, ch in
                                            if idx == 0 {
                                                // 主决策按钮：松烟暖墨深底 + 宣纸白字，直接写明核心后果
                                                EditorialInkButton(
                                                    title: ch.label,
                                                    consequence: ch.tag,
                                                    emphasized: false
                                                ) {
                                                    Task { await run { await model.nationDecree(nation, kind: ch.id) } }
                                                }
                                                Text(ch.detail)
                                                    .font(Theme.sans(12)).foregroundStyle(Theme.ink2)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .padding(.bottom, 2)
                                            } else {
                                                EditorialActionRow(
                                                    title: ch.label,
                                                    detail: ch.detail,
                                                    consequence: ch.tag,
                                                    icon: ch.tone == "force" ? .gavel : ch.tone == "compromise" ? .scales : .edict,
                                                    accentConsequence: ch.tone == "force"
                                                ) {
                                                    Task { await run { await model.nationDecree(nation, kind: ch.id) } }
                                                }
                                                if idx < choices.count - 1 { EditorialDivider() }
                                            }
                                        }
                                    }
                                    .padding(.top, 2)
                                } else {
                                    EditorialInkButton(title: lex.forceActionLabel, consequence: ag.effect) {
                                        Task { await run { await model.nationDecree(nation, kind: ag.id) } }
                                    }
                                }
                            }
                            EditorialDivider()
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }

                    // 2. 中枢双轨执政（平铺宣纸 + 1px 淡墨纵线分割，零杂色胶囊与帝制漏网词）
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 16) {
                            Button {
                                if let r = info.ruler, let id = r.id {
                                    editor = .person(NationInfo.Person(id: id, role: r.title, name: r.name, age: r.age, female: r.female ?? false, traits: r.traits ?? [], skills: r.skills ?? [50, 50, 50, 50], ageEvidence: r.ageEvidence))
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        Text(info.ruler?.title ?? lex.leaderTitle)
                                            .font(Theme.sans(12, weight: .medium)).foregroundStyle(Theme.seal)
                                        if let era = info.ruler?.eraYearText, !era.isEmpty {
                                            Text(era).font(Theme.sans(11.5)).foregroundStyle(Theme.ink2)
                                        } else if let hon = info.ruler?.honorific, !hon.isEmpty {
                                            Text(hon).font(Theme.sans(11.5)).foregroundStyle(Theme.ink2)
                                        }
                                        if info.heads?.premierRules == true {
                                            Text("虚位").font(Theme.sans(11)).foregroundStyle(Theme.ink2)
                                        }
                                    }
                                    Text(info.ruler?.styledName ?? info.ruler?.name ?? "空缺")
                                        .font(Theme.serif(18)).tracking(0.8).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                                    if let r = info.ruler {
                                        Text("\(HistoryRosterLabel.age(r.age, evidence: r.ageEvidence)) · 点按编辑").font(Theme.sans(12)).foregroundStyle(Theme.ink2).monospacedDigit()
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)

                            if let h = info.heads {
                                Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 52)
                                Button {
                                    if let hid = h.premierHouseId, !hid.isEmpty {
                                        editor = .family(TreePick(id: hid, name: info.court?.actualRuler?.houseName ?? lex.houseUnitLabel))
                                    } else {
                                        editor = .appoint(AppointTarget(office: "Chancellor"))
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 6) {
                                            Text(h.premierTitle)
                                                .font(Theme.sans(12, weight: .medium))
                                                .foregroundStyle(h.premierRules ? Theme.seal : Theme.ink2)
                                            if h.premierRules { Text("实权").font(Theme.sans(11)).foregroundStyle(Theme.seal) }
                                        }
                                        Text(h.premierName ?? "出缺")
                                            .font(Theme.serif(18)).tracking(0.8).foregroundStyle(Theme.ink).lineLimit(1)
                                        Text(info.court?.actualRuler?.houseName.map { "\($0) · 谱系" } ?? (h.elected ? "议会推举" : "中枢辅政"))
                                            .font(Theme.sans(12)).foregroundStyle(Theme.ink2).lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                            }
                        }

                        if let summary = info.ruler?.traitSummary, !summary.isEmpty {
                            Text("执政实效  ·  " + summary.joined(separator: "  ·  "))
                                .font(Theme.sans(12.5)).foregroundStyle(Theme.ink2).monospacedDigit().lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        EditorialDivider()
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)

                    // 3. 议会与政党格局（共和 / 立宪制前置展开）
                    if let parties = info.parties, !parties.isEmpty {
                        parliamentSection(info: info, parties: parties)
                    }

                    // 4. 四方权力与主导方
                    if let cp = info.courtPower {
                        let pillars = (cp.pillars?.count == 4 ? cp.pillars! : lex.pillarShort)
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .center, spacing: 10) {
                                CourtBadge(mark: .authority)
                                Text(cp.title ?? lex.powerBalanceTitle)
                                    .font(Theme.kai(17)).foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 2)
                                PaperTag(text: "主导 · \(cp.dominant)", color: Theme.goldDeep, size: 11)
                            }
                            if let reg = cp.regency, !reg.isEmpty {
                                HStack(spacing: 8) {
                                    PhosphorIcon(glyph: .crown, size: 14, weight: .light).foregroundStyle(Theme.seal)
                                    Text(reg).font(Theme.sans(12.5)).foregroundStyle(Theme.seal).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            if let warn = cp.imbalance, !warn.isEmpty {
                                HStack(spacing: 8) {
                                    PhosphorIcon(glyph: .warning, size: 14, weight: .light).foregroundStyle(Theme.seal)
                                    Text(warn).font(Theme.sans(12.5)).foregroundStyle(Theme.seal).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            GeometryReader { g in
                                let w = g.size.width
                                HStack(spacing: 2) {
                                    Rectangle().fill(Theme.seal).frame(width: max(4, w * CGFloat(cp.crown) / 100))
                                    Rectangle().fill(Theme.ink).frame(width: max(4, w * CGFloat(cp.houses) / 100))
                                    Rectangle().fill(Theme.ink2).frame(width: max(4, w * CGFloat(cp.military) / 100))
                                    Rectangle().fill(Theme.ink.opacity(0.24)).frame(width: max(4, w * CGFloat(cp.council) / 100))
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                            }
                            .frame(height: 5)
                            HStack(spacing: 6) {
                                powerPillarChip(pillars[0], pct: cp.crown, color: Theme.seal, code: "crown")
                                powerPillarChip(pillars[1], pct: cp.houses, color: Theme.ink, code: "houses")
                                powerPillarChip(pillars[2], pct: cp.military, color: Theme.ink2, code: "military")
                                powerPillarChip(pillars[3], pct: cp.council, color: Theme.ink.opacity(0.32), code: "council")
                            }
                            Text("\(cp.effect) · 轻点任一方可扶植调衡")
                                .font(Theme.sans(12.5)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                            EditorialDivider()
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }

                    // 5. 政体个性、政局安定与政变风险仪（平铺极简 + 更迭选项默认折叠）
                    if let pd = info.polityDetail {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Text(info.styleLabel ?? Names.polity[info.polity] ?? info.polity)
                                    .font(Theme.serif(16)).tracking(1.2).foregroundStyle(Theme.ink)
                                PaperTag(text: pd.camp + "阵营", color: Theme.ink2, size: 11)
                                PaperTag(text: pd.fiefRule, color: Theme.ink2, size: 11)
                                Spacer()
                            }
                            Text(pd.summary).font(Theme.sans(13)).foregroundStyle(Theme.ink2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            Text(pd.traitLine).font(Theme.sans(12.5)).foregroundStyle(Theme.seal)
                            StabilityRiskMeter(stability: pd.stability, risk: pd.coupRisk, level: pd.coupLevel)
                            if let shock = pd.defeatShock, shock >= 5 {
                                HStack(spacing: 8) {
                                    PaperTag(text: "战败震荡 −\(shock)%", color: Theme.seal, size: 11)
                                    if let mood = pd.mood {
                                        Text("民心 \(mood >= 0 ? "+\(mood)" : "\(mood)")").font(Theme.sans(12.5)).foregroundStyle(mood < -20 ? Theme.seal : Theme.ink2).monospacedDigit()
                                    }
                                    Spacer()
                                }
                            }
                            Text("主导风向 · \(pd.pressure)（\(pd.likelyPath)）")
                                .font(Theme.sans(12.5)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                            EditorialDivider()
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)

                        if !pd.transitions.isEmpty {
                            FoldSection("政体更迭与政变（\(pd.transitions.count) 项）", expanded: false, summary: "立宪 · 政变 · 革命 · 复辟") {
                                Group2 {
                                    ForEach(Array(pd.transitions.enumerated()), id: \.element.id) { idx, tr in
                                        Button {
                                            GiltHaptics.shared.selection()
                                            transitionConfirm = tr
                                        } label: {
                                            HStack(spacing: 10) {
                                                InkIcon(glyph: tr.dramatic ? .war : .polity, size: 17, weight: 1.75, accent: (tr.dramatic ? Theme.seal : Theme.jade).opacity(0.24))
                                                    .foregroundStyle(tr.dramatic ? Theme.seal : Theme.jade)
                                                    .frame(width: 28, height: 28)
                                                    .background((tr.dramatic ? Theme.seal : Theme.jade).opacity(0.09), in: Circle())
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(tr.title).font(Theme.body).foregroundStyle(Theme.ink)
                                                    Text(tr.subtitle).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                                                }
                                                Spacer(minLength: 4)
                                                InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(tr.dramatic ? Theme.seal : Theme.jade)
                                            }
                                            .padding(.horizontal, 14).padding(.vertical, 10)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.giltRow)
                                        if idx < pd.transitions.count - 1 { Divider2() }
                                    }
                                }
                                .padding(.horizontal, Theme.Layout.pageInset)
                            }
                            .gameDialog(
                                item: $transitionConfirm,
                                title: { $0.title },
                                message: { $0.subtitle },
                                seal: "政",
                                actions: { tr in
                                    [
                                        tr.dramatic
                                            ? .destructive("确认执行：\(tr.title)") {
                                                Task { await run { await model.regimeTransition(nation, action: tr.id) } }
                                            }
                                            : .primary("确认执行：\(tr.title)") {
                                                Task { await run { await model.regimeTransition(nation, action: tr.id) } }
                                            }
                                    ]
                                }
                            )
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            GiltHaptics.shared.selection()
                            Task { await run(success: "已为\(lex.adminPlural)补齐\(lex.governorTitle)") { await model.edit("nationDiplomacyOrder", ["n": nation, "kind": "fillGovernors"]) } }
                        } label: { paneAction("补齐\(lex.governorTitle)", "person.badge.plus") }.buttonStyle(PressStyle())
                        Button {
                            GiltHaptics.shared.selection()
                            editor = .enthrone
                        } label: { paneAction(lex.successionAction, "crown") }.buttonStyle(PressStyle())
                        Button {
                            GiltHaptics.shared.selection()
                            openPeople()
                        } label: { paneAction("人物录", "person") }.buttonStyle(PressStyle())
                    }
                    .padding(.horizontal, 16)
                }
                if let court = info.court, info.alive { FoldSection(lex.courtSectionTitle, expanded: true) { courtView(court, map) } }
                if let court = info.court, info.alive, !court.houses.isEmpty {
                    FoldSection("\(lex.housesSectionTitle)（\(court.houses.count)）", expanded: court.houses.count <= 3, summary: "\(court.houses.count) 家\(lex.houseUnitLabel)") { housesSection(court) }
                }
                if let list = info.court?.governorList, !list.isEmpty, info.alive {
                    let filled = list.filter { $0.holder != nil }.count
                    FoldSection("\(lex.adminPlural)\(lex.governorTitle)（\(filled)/\(list.count)）", expanded: false, summary: filled == list.count ? "全部满员" : "空缺 \(list.count - filled) \(lex.adminUnit)") {
                        Group2 {
                            ForEach(Array(list.enumerated()), id: \.offset) { i, g in
                                Button { editor = .appoint(AppointTarget(office: "Governor:\(g.province)")) } label: {
                                    HStack(spacing: 10) {
                                        Text(g.name).font(Theme.body).foregroundStyle(Theme.ink).frame(width: 96, alignment: .leading).lineLimit(1).minimumScaleFactor(0.8)
                                        Text(g.holder ?? "空缺").font(Theme.body).foregroundStyle(g.holder == nil ? Theme.ink2 : Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                                        Spacer()
                                        if let fit = g.fit {
                                            Text(fit >= 0.4 ? "称职" : fit >= 0 ? "平庸" : "失职").font(Theme.label)
                                                .foregroundStyle(fit >= 0.4 ? Theme.jade : fit >= 0 ? Theme.ink2 : Theme.seal)
                                        }
                                        InkIcon(glyph: .chevronRight, size: 12, weight: 1.6).foregroundStyle(Theme.ink2)
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                                if i < list.count - 1 { Divider2() }
                            }
                            Text("称职的\(lex.governorTitle)每月为本\(lex.adminUnit)增税至多 12%，并压低地方动荡。轻点即可改任。").font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, 14).padding(.vertical, 8)
                        }
                        .padding(.horizontal, 16)
                    }
                }
                if let u = info.court?.rebellion, info.alive {
                    FoldSection("叛乱形势", expanded: u.open, summary: u.open ? "有起事之虞" : "尚属安定") {
                        Group2 {
                            HStack(spacing: 10) {
                                InkIcon(glyph: u.open ? .fire : .peace, size: 15, weight: 1.7).foregroundStyle(u.open ? Theme.seal : Theme.jade).frame(width: Theme.Layout.iconGutter, alignment: .center)
                                Text(u.status).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 6)
                                if let d = u.destiny { Text("国运 \(Int(d))").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit() }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            ForEach(Array(u.provinces.enumerated()), id: \.offset) { _, p in
                                Divider2()
                                HStack(spacing: 10) {
                                    Text(p.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                                    Spacer()
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.ink.opacity(0.1))
                                        Capsule().fill(p.chance >= 40 ? Theme.seal : Theme.ink.opacity(0.55)).frame(width: 70 * CGFloat(min(100, p.chance)) / 100)
                                    }
                                    .frame(width: 70, height: 4)
                                    Text("\(p.chance)%").font(Theme.label).foregroundStyle(u.open ? Theme.ink : Theme.ink2).monospacedDigit().frame(width: 40, alignment: .trailing)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 7)
                            }
                            Text("国运越低、离都城越远的\(lex.adminUnit)越易起事；称职的\(lex.governorTitle)可压低动荡。派系异动见「\(lex.housesSectionTitle)」。").font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, 14).padding(.vertical, 8).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 16)
                    }
                }
                if !postList.isEmpty {
                    let filledPosts = postList.filter { $0.holder != nil }.count
                    FoldSection("\(lex.officialsSectionTitle)（\(filledPosts)/\(postList.count)）", expanded: false, summary: "在任 \(filledPosts) 席") {
                        Group2 {
                            ForEach(Array(postList.enumerated()), id: \.offset) { i, p in
                                Button { editor = .appoint(AppointTarget(office: "post-" + p.id, post: p)) } label: {
                                    HStack(spacing: 10) {
                                        Text(p.title).font(Theme.body).foregroundStyle(Theme.ink).frame(width: 108, alignment: .leading).lineLimit(1).minimumScaleFactor(0.8)
                                        Text(p.holder?.name ?? "空缺").font(Theme.body).foregroundStyle(p.holder == nil ? Theme.ink2 : Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                                        Spacer()
                                        if let v = p.value { Text("\(["魅", "军", "外", "政"][min(3, max(0, p.skill))])\(Int(v))").font(Theme.caption).foregroundStyle(v >= 60 ? Theme.jade : v < 40 ? Theme.seal : Theme.ink2).monospacedDigit() }
                                        InkIcon(glyph: p.effect == "gold" ? .economy : p.effect == "morale" ? .military : .crown, size: 13, weight: 1.6).foregroundStyle(Theme.ink2).frame(width: Theme.Layout.iconGutter, alignment: .center)
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                                if let person = p.holder, person.key >= 0 {
                                    Button { editor = .person(person) } label: { Row(label: "修改" + person.name + "的属性", value: "能力与天赋 ›") }.buttonStyle(.giltRow)
                                }
                                if i < postList.count - 1 { Divider2() }
                            }
                            Text("称职的官员每月增国库、国运或各军士气；不称职则相反。").font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, 14).padding(.vertical, 8)
                        }
                        .padding(.horizontal, 16)
                    }
                }
        }
    }
    @ViewBuilder private func militaryTab(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        // 军事: the forces at a glance (strength, armies, battles, morale), what they are made of, every
        // army with its arm, state and morale (tap to open), the fleets, and the wars as cards.
        let mine = state.armies.indices.filter { state.armies[$0].nation == nation }
        let troops = mine.reduce(0) { $0 + state.armies[$1].troops }
        let morale = mine.isEmpty ? 0 : mine.reduce(0) { $0 + state.armies[$1].morale } / mine.count
        let fighting = mine.filter { state.armies[$0].status == "fighting" }.count
        let fleets = (state.fleets ?? []).filter { $0.nation == nation }
        let tint = nation < map.meta.nations.count ? Names.color(map.meta.nations[nation].color) : Theme.ink2
        LazyVStack(alignment: .leading, spacing: 14) {
            StatStrip(tiles: [
                StatTile(label: "总兵力", value: Names.wan(troops)),
                StatTile(label: "军队", value: "\(mine.count)支"),
                StatTile(label: "交战", value: "\(fighting)支", warn: fighting > 0),
                StatTile(label: "士气", value: "\(morale)", fraction: Double(morale) / 100, warn: morale < 40),
            ])
            if let iq = info.tacticalIQ {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("军队战术谋略").font(Theme.serif(15)).tracking(1.0).foregroundStyle(Theme.ink)
                        PaperTag(text: "\(iq.label) · \(iq.score)分", color: iq.tier < 0 ? Theme.seal : Theme.ink, size: 10.5)
                        Spacer(minLength: 4)
                        Text("主帅 \(iq.commanderName)(武\(iq.commanderMilitary)) · 君主武\(iq.rulerMilitary)")
                            .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1)
                    }
                    InkBar(fraction: Double(iq.score) / 100.0, color: iq.tier < 0 ? Theme.seal : Theme.ink.opacity(0.62), track: Theme.hairline, height: 2.5)
                    HStack(alignment: .center, spacing: 8) {
                        Text(iq.summary).font(Theme.caption).foregroundStyle(iq.tier < 0 ? Theme.seal : Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        if info.alive && iq.tier <= -1 {
                            EditorialTactileButton(title: "赴朝换将", icon: .crown, accent: true, solid: false, compact: true) {
                                withAnimation(Motion.tap) { tab = .court }
                            }
                        }
                    }
                    EditorialDivider()
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            NationMilitaryControlBar(
                model: model,
                nation: nation,
                alive: info.alive,
                onPlaceArmy: { placeArmy(nation) },
                onToast: { flash = $0 },
                onReload: { await reload() }
            )
            StrategicNuclearCard(
                model: model,
                map: map,
                state: state,
                nation: nation,
                alive: info.alive,
                refreshNonce: refreshNonce,
                onPickProvince: { prompt, _ in
                    pickProvince(prompt) { picked in
                        NationSheet.pendingNukeTarget = (nation, picked)
                    }
                },
                onFocusProvince: { p in
                    lower()
                    fly(p)
                },
                onToast: { flash = $0 },
                onDidMutate: {
                    refreshNonce &+= 1
                }
            )
            // 前线战局简报（合围/断粮警报 + 正在进行的围城与近海封锁）
            let encCount = mine.filter { state.armies[$0].encircled == true }.count
            let cutCount = mine.filter { state.armies[$0].supplyState == "cut" || state.armies[$0].seaSupplyCut == true }.count
            let mySieges = state.sieges.filter { $0.nation == nation }.count
            let underSiege = state.sieges.filter { state.owners.indices.contains($0.province) && state.owners[$0.province] == nation }.count
            if !info.wars.isEmpty || encCount > 0 || cutCount > 0 || mySieges > 0 || underSiege > 0 {
                Group2 {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text("前线态势").font(Theme.serif(14.5)).foregroundStyle(Theme.ink)
                            Spacer()
                            if mySieges > 0 { PaperTag(text: "攻城 \(mySieges) 处", color: Theme.jade, size: 10) }
                            if underSiege > 0 { PaperTag(text: "遭围 \(underSiege) 城", color: Theme.seal, size: 10) }
                            if encCount > 0 { PaperTag(text: "\(encCount) 军合围", color: Theme.seal, size: 10) }
                            if cutCount > 0 { PaperTag(text: "\(cutCount) 军断粮", color: Theme.seal, size: 10) }
                        }
                        let alertLine: String = {
                            if encCount > 0 { return "警告：有 \(encCount) 支前线军团深陷敌境合围（攻防 −22%、耗粮加倍），请火速策应解围或破港通援！" }
                            if cutCount > 0 { return "后勤告急：\(cutCount) 支军团粮道受阻或遭海上封锁，建议就地扎营或派舰护航。" }
                            if underSiege > 0 { return "本国 \(underSiege) 处城池正遭敌军围攻，宜调主力驰援解围。" }
                            if mySieges > 0 { return "我军正围攻敌国 \(mySieges) 座城池；若派水师封锁敌沿海港，攻城速度可再提速 35%。" }
                            return "前线粮道畅通，士气齐整，可随时协同舰队发动两栖或陆路攻势。"
                        }()
                        Text(alertLine)
                            .font(Theme.caption)
                            .foregroundStyle((encCount > 0 || cutCount > 0 || underSiege > 0) ? Theme.seal : Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            if info.alive {
                Group2 {
                    EditorialSubMenuRow(
                        title: "天下雇佣兵团",
                        subtitle: "6 支百战精锐佣兵 · 即刻集结都城投入实战",
                        badge: "重金直募",
                        accentBadge: !info.wars.isEmpty,
                        icon: .shieldStar
                    ) {
                        withAnimation(Motion.tap) {
                            overviewSub = .mercenaries
                            tab = .overview
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            if !mine.isEmpty {
                // 集团军群、五部职能编制与战神谱实时加持总览
                let groupRows: [(name: String, count: Int, troops: Int, bonus: Int, composition: String, synergy: String)] = {
                    var mapGrp = [String: (count: Int, troops: Int, bonus: Int, composition: String, synergy: String)]()
                    for idx in mine {
                        let a = state.armies[idx]
                        guard let g = a.armyGroup, !g.isEmpty else { continue }
                        var cur = mapGrp[g] ?? (0, 0, a.groupBonus ?? 6, a.groupComposition ?? "", a.groupSynergy ?? "")
                        cur.count += 1; cur.troops += a.troops; cur.bonus = max(cur.bonus, a.groupBonus ?? 6)
                        if cur.composition.isEmpty, let comp = a.groupComposition { cur.composition = comp }
                        if cur.synergy.isEmpty, let syn = a.groupSynergy { cur.synergy = syn }
                        mapGrp[g] = cur
                    }
                    return mapGrp.map { ($0.key, $0.value.count, $0.value.troops, $0.value.bonus, $0.value.composition, $0.value.synergy) }
                        .sorted { $0.troops != $1.troops ? $0.troops > $1.troops : $0.name < $1.name }
                }()
                let branchRows: [(label: String, note: String, count: Int, troops: Int)] = {
                    var mapBr = [String: (note: String, count: Int, troops: Int)]()
                    for idx in mine {
                        let a = state.armies[idx]
                        let lbl = a.branchLabel ?? "野战主力"
                        var cur = mapBr[lbl] ?? (a.branchNote ?? "", 0, 0)
                        cur.count += 1; cur.troops += a.troops
                        mapBr[lbl] = cur
                    }
                    return mapBr.map { ($0.key, $0.value.note, $0.value.count, $0.value.troops) }
                        .sorted { $0.troops != $1.troops ? $0.troops > $1.troops : $0.label < $1.label }
                }()
                let nationWarGod = mine.compactMap { state.armies[$0].warGodAura }.first
                let milLex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)

                FoldSection("\(milLex.militaryFormationTitle)与职能分部", expanded: true, summary: groupRows.isEmpty ? "\(branchRows.count) 类职能分部" : "\(groupRows.count) 支集团军 · \(branchRows.count) 类分部") {
                    Group2 {
                        VStack(alignment: .leading, spacing: 10) {
                            if let wg = nationWarGod, !wg.isEmpty {
                                let natCul = model.map?.meta.nations.indices.contains(nation) == true ? model.map!.meta.nations[nation].culture : nil
                                HStack(alignment: .top, spacing: 8) {
                                    ArtEmblem(image: BundleArt.warCrest(for: natCul), size: 28, fallback: .military)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("战神谱在阵加持").font(Theme.caption).foregroundStyle(Theme.seal)
                                        Text(wg).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 6)
                                Divider2()
                            }
                            if !groupRows.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("战区集团军协同（同战区 2 支以上友军自动成群）").font(Theme.caption).foregroundStyle(Theme.ink2)
                                    ForEach(groupRows, id: \.name) { g in
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 8) {
                                                PaperTag(text: "总协同+\(g.bonus)%", color: Theme.seal, size: 11)
                                                Text(g.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                                                Spacer(minLength: 4)
                                                Text("\(g.count) 支 · \(Names.wan(g.troops))").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                                            }
                                            if !g.composition.isEmpty || !g.synergy.isEmpty {
                                                Text([g.composition, g.synergy].filter { !$0.isEmpty }.joined(separator: " · "))
                                                    .font(Theme.caption).foregroundStyle(Theme.jade).lineLimit(1).minimumScaleFactor(0.82)
                                            }
                                        }
                                    }
                                }
                                Divider2()
                            }
                            VStack(alignment: .leading, spacing: 7) {
                                Text("常备军职能分部").font(Theme.caption).foregroundStyle(Theme.ink2)
                                ForEach(branchRows, id: \.label) { b in
                                    HStack(alignment: .top, spacing: 8) {
                                        PaperTag(text: b.label, color: Theme.jade, size: 11)
                                        VStack(alignment: .leading, spacing: 1) {
                                            HStack {
                                                Text("\(b.count) 支 · \(Names.wan(b.troops))").font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
                                                Spacer()
                                            }
                                            if !b.note.isEmpty {
                                                Text(b.note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 14)
                    }
                    .padding(.horizontal, 16)
                }

                // 兵种构成: troops by arm, as one bar and a legend with each arm's piece.
                let byUnit = Dictionary(grouping: mine, by: { state.armies[$0].unit })
                    .map { (unit: $0.key, troops: $0.value.reduce(0) { $0 + state.armies[$1].troops }, count: $0.value.count) }
                    .sorted { $0.troops != $1.troops ? $0.troops > $1.troops : $0.unit < $1.unit }
                FoldSection("兵种构成", expanded: false) {
                    Group2 {
                        VStack(alignment: .leading, spacing: 10) {
                            GeometryReader { g in
                                HStack(spacing: 1.5) {
                                    ForEach(Array(byUnit.enumerated()), id: \.offset) { i, u in
                                        Rectangle().fill(tint.opacity(1 - Double(min(i, 5)) * 0.14)).frame(width: max(2, (g.size.width - CGFloat(byUnit.count - 1) * 1.5) * CGFloat(u.troops) / CGFloat(max(1, troops))))
                                    }
                                }
                                .frame(width: g.size.width, alignment: .leading)
                                .clipShape(Capsule())
                            }
                            .frame(height: 10)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                                ForEach(Array(byUnit.enumerated()), id: \.offset) { i, u in
                                    HStack(spacing: 6) {
                                        UnitMark(unit: u.unit, color: tint.opacity(1 - Double(min(i, 5)) * 0.14)).frame(width: 22, height: 22)
                                        Text(Names.unit[u.unit] ?? u.unit).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                                        Spacer(minLength: 2)
                                        Text("\(u.count)支 · \(Int((Double(u.troops) / Double(max(1, troops)) * 100).rounded()))%").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 14)
                    }
                    .padding(.horizontal, 16)
                }
            }
            FoldSection("军队（\(mine.count) 支 · \(Names.wan(troops))）", expanded: true) {
                Group2 {
                    if mine.isEmpty { Row(label: "军队", value: "暂无军队") }
                    let sorted = Array(mine.sorted { state.armies[$0].troops > state.armies[$1].troops }.prefix(30))
                    ForEach(Array(sorted.enumerated()), id: \.offset) { k, i in
                        let a = state.armies[i]
                        let status: (String, Color) = a.status == "fighting" ? ("交战", Theme.seal) : a.status == "retreating" ? ("撤退", Theme.goldDeep) : a.travel == "moving" ? ("行军", Theme.jade) : ("驻守", Theme.ink2)
                        Button { [world = model.worldID, epoch = model.worldEpoch] in
                            guard model.worldID == world, model.worldEpoch == epoch, !a.id.isEmpty,
                                  let current = model.resolveArmy(id: a.id, fallback: i),
                                  current.army.nation == a.nation else {
                                flash = "军团已变动，请核对最新名册。"
                                return
                            }
                            openArmy(current.index)
                        } label: {
                            HStack(spacing: 10) {
                                UnitMark(unit: a.unit, color: tint).frame(width: 30, height: 30)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(a.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                                        if let br = a.branchLabel, !br.isEmpty { PaperTag(text: br, color: Theme.jade, size: 10) }
                                        let lexMil = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
                                        if a.banner != nil { PaperTag(text: a.banner == "ruler" ? (lexMil.isRepublican ? "元首" : "御驾") : "帅旗", size: 10) }
                                    }
                                    HStack(spacing: 6) {
                                        PaperTag(text: status.0, color: status.1, size: 10)
                                        if a.encircled == true { PaperTag(text: "陷入合围", color: Theme.seal, size: 10) }
                                        if a.embarked == true { PaperTag(text: "登船渡海", color: Theme.jade, size: 10) }
                                        if let ld = a.landingDays, ld > 0 { PaperTag(text: "两栖抢滩\(ld)日", color: Theme.seal, size: 10) }
                                        if a.seaSupplyCut == true { PaperTag(text: "海路断补", color: Theme.seal, size: 10) }
                                        else if a.supplyState == "cut" { PaperTag(text: "断粮", color: Theme.seal, size: 10) }
                                        if let grp = a.armyGroup, !grp.isEmpty {
                                            Text(grp).font(Theme.caption).foregroundStyle(Theme.seal).lineLimit(1)
                                        } else {
                                            Text(Names.unit[a.unit] ?? a.unit).font(Theme.caption).foregroundStyle(Theme.ink2)
                                        }
                                        if map.meta.provinces.indices.contains(a.province) { Text("· " + map.meta.provinces[a.province].name).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1) }
                                    }
                                }
                                Spacer(minLength: 6)
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(Names.wan(a.troops)).font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.ink.opacity(0.1))
                                        Capsule().fill(a.morale < 30 ? Theme.seal : Theme.jade).frame(width: 46 * CGFloat(min(100, max(0, a.morale))) / 100)
                                    }
                                    .frame(width: 46, height: 4)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        if k < sorted.count - 1 { Divider2() }
                    }
                    if mine.count > 30 { Text("另有 \(mine.count - 30) 支较小的军队").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().padding(.horizontal, 14).padding(.vertical, 8) }
                }
                .padding(.horizontal, 16)
            }
            if let st = info.seaTransport, (st.totalPorts > 0 || !fleets.isEmpty) {
                let escortCnt = fleets.filter { $0.escorting == true }.count
                let blockCnt = fleets.filter { $0.blockading == true }.count
                Group2 {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .anchor, size: 15, weight: 1.85).foregroundStyle(Theme.jade)
                            Text("海运运力与制海权").font(Theme.section).foregroundStyle(Theme.ink)
                        }
                        WrapLayout(spacing: 6) {
                            if let sc = st.controlScore {
                                PaperTag(text: "制海 \(sc)% · \(st.controlLabel ?? "")", color: sc >= 65 ? Theme.jade : sc < 40 ? Theme.seal : Theme.gold, size: 10)
                            }
                            PaperTag(text: "运力 \(st.used)/\(st.capacity) 船队", color: st.capacity == 0 ? Theme.seal : (st.used >= st.capacity ? Theme.goldDeep : Theme.jade), size: 11)
                        }
                        HStack(spacing: 8) {
                            Text("可用海港 \(st.unblockedPorts)/\(st.totalPorts)").font(Theme.caption).foregroundStyle(st.blockadedPorts > 0 ? Theme.seal : Theme.ink2).monospacedDigit()
                            Spacer()
                            if info.alive {
                                Button {
                                    GiltHaptics.shared.selection()
                                    Task { await run { await model.nationDecree(nation, kind: "navalDockyard") } }
                                } label: {
                                    Text("扩建船坞 +2").font(Theme.caption).foregroundStyle(Theme.jade)
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Theme.jade.opacity(0.09), in: Capsule())
                                        .overlay(Capsule().stroke(Theme.jade.opacity(0.28), lineWidth: 0.7))
                                        .frame(minHeight: GiltTokens.Space.minTouch)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        if st.blockadedPorts > 0 || escortCnt > 0 || blockCnt > 0 {
                            WrapLayout(spacing: 6) {
                                if st.blockadedPorts > 0 { PaperTag(text: "\(st.blockadedPorts)港遭封锁", color: Theme.seal, size: 10) }
                                if escortCnt > 0 { PaperTag(text: "\(escortCnt)舰护航", color: Theme.jade, size: 10) }
                                if blockCnt > 0 { PaperTag(text: "\(blockCnt)舰封锁敌港", color: Theme.ink, size: 10) }
                            }
                        }
                        Text("陆军须自未封锁海港登船渡海；无战舰护航的运兵船队易遭敌水师海上截杀，近海友军舰队可提供两栖抢滩舰炮火力支援。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }
                .padding(.horizontal, 16)
            }
            if !fleets.isEmpty {
                FoldSection("水师舰队（\(fleets.count) 支 · \(fleets.reduce(0) { $0 + $1.ships }) 艘）", expanded: true) {
                    Group2 {
                        ForEach(Array(fleets.enumerated()), id: \.offset) { k, f in
                            let cls = FleetText.classes(f)
                            Button { [world = model.worldID, epoch = model.worldEpoch] in
                                guard model.worldID == world, model.worldEpoch == epoch, !f.id.isEmpty,
                                      let current = model.resolveFleet(id: f.id, fallback: nil),
                                      current.fleet.nation == f.nation else {
                                    flash = "舰队已变动，请核对最新名册。"
                                    return
                                }
                                GiltHaptics.shared.selection()
                                openFleet(f.id)
                            } label: {
                                HStack(spacing: 10) {
                                    UnitMark(unit: "Fleet", color: tint).frame(width: 34, height: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(f.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                                            PaperTag(text: f.blockading == true ? "封锁敌港" : f.escorting == true ? "护航掩护" : FleetText.mission(f.mission), color: f.blockading == true ? Theme.seal : Theme.jade, size: 10)
                                        }
                                        let admSuffix = (f.admiral.flatMap { $0.isEmpty ? nil : " · 提督\($0)" }) ?? ""
                                        Text("主\(cls.h)/快\(cls.l)/炮\(cls.g) · 水兵 \(Names.wan(f.crew))\(admSuffix)")
                                            .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                    Spacer(minLength: 6)
                                    VStack(alignment: .trailing, spacing: 4) {
                                        Text("\(f.ships) 艘").font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                                        InkBar(fraction: f.hull, color: f.hull < 0.35 ? Theme.danger : tint, height: 4).frame(width: 44)
                                    }
                                    InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.ink2)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if k < fleets.count - 1 { Divider2() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            if !info.wars.isEmpty {
                FoldSection("战事（\(info.wars.count)）", expanded: true) {
                    Group2 {
                        ForEach(info.wars) { war in
                            warCard(war, map)
                            if war.id != info.wars.last?.id { Divider2() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }
    @ViewBuilder func diplomacyTab(_ info: NationInfo, _ map: WorldMap, _ state: GameState, startExpanded: Bool = true) -> some View {
        // 外交: each relation as a row of state chips in its colour (tap a chip to open that state), then
        // treaties, then the state's own acts.
        let groups: [(title: String, glyph: InkGlyph, color: Color, nations: [Int], note: (Int) -> String?)] = [
            ("交战", .war, Theme.seal, info.enemies, { _ in nil }),
            ("同盟" + (info.alliance.map { "·" + $0.name } ?? ""), .alliance, Theme.tealInk, (info.alliance?.members ?? []).filter { $0 != nation }, { _ in nil }),
            ("宗主", .crown, Theme.ink, info.overlord >= 0 ? [info.overlord] : [], { _ in nil }),
            ("附庸", .fortress, Theme.jade, info.vassals, { _ in nil }),
            ("停战", .peace, Theme.ink2, (info.truces ?? []).map(\.nation), { n in (info.truces ?? []).first { $0.nation == n }.map { "余\($0.years)年" } }),
            ("条约", .diplomacy, Theme.goldDeep, (info.treaties ?? []).map(\.nation), { n in (info.treaties ?? []).first { $0.nation == n }.map { DiplomacyOverview.treatyLabel($0.kind) + " · 余\(max(1, $0.years))年" } }),
            ("王位宣称", .crown, Theme.goldDeep, (info.claims ?? []).map(\.nation), { n in (info.claims ?? []).first { $0.nation == n }.map { "宣称 · 余\($0.years)年" } }),
        ]
        let shown = groups.filter { !$0.nations.isEmpty }
        LazyVStack(alignment: .leading, spacing: 14) {
            if info.alive {
                HStack(spacing: 10) {
                    if !info.enemies.isEmpty {
                        Button {
                            GiltHaptics.shared.selection()
                            Task { await run(success: "已与全部敌国停战") { await model.edit("nationDiplomacyOrder", ["n": nation, "kind": "peaceAll"]) } }
                        } label: { paneAction("全面停战（\(info.enemies.count)）", "hand.raised") }.buttonStyle(PressStyle())
                    }
                    Button {
                        GiltHaptics.shared.selection()
                        confirmWarNeighbors = true
                    } label: { paneAction("向周边邻国宣战", "flag.2.crossed") }.buttonStyle(PressStyle())
                }
                .padding(.horizontal, 16)
                .gameDialog(
                    isPresented: $confirmWarNeighbors,
                    title: "向周边邻国四面出击？",
                    message: "不会攻击盟友、宗主、附庸或停战期内国家。",
                    seal: "战",
                    actions: {
                        [
                            .destructive("即刻向至多 4 个邻国宣战") {
                                Task { await run(success: "已向周边邻国宣战") { await model.edit("nationDiplomacyOrder", ["n": nation, "kind": "warNeighbors"]) } }
                            }
                        ]
                    }
                )
            }
            FoldSection("外交关系", expanded: startExpanded) {
                Group2 {
                    if shown.isEmpty {
                        Row(label: "外交", value: "与天下诸国相安无事")
                    }
                    ForEach(Array(shown.enumerated()), id: \.offset) { idx, g in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                InkIcon(glyph: g.glyph, size: 14, weight: 1.7, accent: g.color.opacity(0.24)).foregroundStyle(g.color)
                                Text(g.title).font(Theme.body).foregroundStyle(Theme.ink)
                                PaperTag(text: "\(g.nations.count)", color: g.color)
                                Spacer()
                            }
                            FlowChips(items: g.nations.filter { $0 >= 0 && $0 < map.meta.nations.count }.map { n in
                                (n, map.meta.nations[n].name, Names.color(map.meta.nations[n].color), g.note(n))
                            }) { other in
                                let otherName = map.meta.nations[other].name
                                let capProv = map.meta.cities.indices.contains(map.meta.nations[other].capital) ? map.meta.cities[map.meta.nations[other].capital].province : 0
                                let isEnemy = info.enemies.contains(other)
                                var items: [PressMenuItem] = [
                                    PressMenuItem(title: "飞往\(otherName)都城", symbol: "map") { lower(); fly(capProv) },
                                ]
                                if info.alive {
                                    if isEnemy {
                                        items.append(PressMenuItem(title: "与\(otherName)立即议和", symbol: "scroll") {
                                            Task { await run(success: "已与\(otherName)议和") { await model.makePeace(nation, other) } }
                                        })
                                    } else if info.overlord < 0 {
                                        items.append(PressMenuItem(title: "向\(otherName)宣战", symbol: "flag.2.crossed", destructive: true) {
                                            Task { await run(success: "已向\(otherName)宣战") { await model.declareWar(nation, on: other) } }
                                        })
                                    }
                                }
                                pressMenu = PressMenu(title: otherName, subtitle: g.note(other) ?? g.title, items: items)
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        if idx < shown.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, 16)
            }
            // 周边及天下强国实力对比（一眼洞悉强弱，轻点直达外交与定位）
            let myTroops = max(1, state.nations[nation].troops)
            let rivals = state.nations.indices
                .filter { $0 != nation && state.nations[$0].alive && $0 < map.meta.nations.count }
                .sorted {
                    let wa = info.enemies.contains($0) ? 1 : 0, wb = info.enemies.contains($1) ? 1 : 0
                    if wa != wb { return wa > wb }
                    let sa = state.nations[$0].troops + state.nations[$0].provinces * 600
                    let sb = state.nations[$1].troops + state.nations[$1].provinces * 600
                    return sa != sb ? sa > sb : $0 < $1
                }
                .prefix(5)
            if !rivals.isEmpty {
                FoldSection("列强兵势对比（前 \(rivals.count) 强）", expanded: startExpanded, summary: "兵力与疆域速览") {
                    Group2 {
                        ForEach(Array(rivals.enumerated()), id: \.element) { idx, other in
                            let ot = state.nations[other]
                            let om = map.meta.nations[other]
                            let isEnemy = info.enemies.contains(other)
                            let isAlly = (info.alliance?.members.contains(other) == true)
                            let safeMyTroops = max(1, myTroops)
                            let ratio = myTroops > 0 ? (Double(ot.troops) / Double(safeMyTroops)) : (ot.troops > 0 ? 2.0 : 1.0)
                            let cmpText = ratio >= 1.35 ? "强于我" : ratio <= 0.72 ? "弱于我" : "势均"
                            let cmpColor: Color = ratio >= 1.35 ? Theme.seal : ratio <= 0.72 ? Theme.jade : Theme.ink2
                            Button {
                                GiltHaptics.shared.selection()
                                let capProv = map.meta.cities.indices.contains(om.capital) ? map.meta.cities[om.capital].province : 0
                                var items: [PressMenuItem] = [
                                    PressMenuItem(title: "飞往\(om.name)都城", symbol: "map") { lower(); fly(capProv) }
                                ]
                                if info.alive {
                                    if isEnemy {
                                        items.append(PressMenuItem(title: "与\(om.name)立即议和", symbol: "scroll") {
                                            Task { await run(success: "已与\(om.name)议和") { await model.makePeace(nation, other) } }
                                        })
                                    } else if info.overlord < 0 && !isAlly {
                                        items.append(PressMenuItem(title: "向\(om.name)宣战", symbol: "flag.2.crossed", destructive: true) {
                                            Task { await run(success: "已向\(om.name)宣战") { await model.declareWar(nation, on: other) } }
                                        })
                                    }
                                }
                                pressMenu = PressMenu(title: om.name, subtitle: "\(ot.provinces) 州 · 兵力 \(Names.wan(ot.troops))", items: items)
                            } label: {
                                HStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(Names.color(om.color)).frame(width: 8, height: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(om.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                                            if isEnemy { PaperTag(text: "交战", color: Theme.seal, size: 10) }
                                            else if isAlly { PaperTag(text: "同盟", color: Theme.jade, size: 10) }
                                        }
                                        Text("\(ot.provinces) 州 · 人口 \(Names.wan(ot.population))").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                                    }
                                    Spacer(minLength: 4)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(Names.wan(ot.troops)).font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
                                        Text(cmpText).font(Theme.caption).foregroundStyle(cmpColor)
                                    }
                                }
                                .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if idx < rivals.count - 1 { Divider2() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            if info.alive { FoldSection("国家行为", expanded: startExpanded) { actions(info, map) } }
        }
    }
    /// 概览顶部国政简报四格单元（纯宣纸平铺，轻量化零负担）。
    private func miniBriefCell(title: String, value: String, warn: Bool) -> some View {
        VStack(spacing: 2) {
            EditorialValueText(value, size: 14.5, color: warn ? Theme.seal : Theme.ink)
            Text(title).font(Theme.caption).foregroundStyle(Theme.ink2)
        }
        .frame(maxWidth: .infinity)
    }

    /// The capital's city name (the legend's capital is a city index).
    func capitalName(_ map: WorldMap, _ n: WorldMeta.Nation?) -> String? {
        guard let n, map.meta.cities.indices.contains(n.capital) else { return nil }
        let c = map.meta.cities[n.capital]
        let province = map.meta.provinces.indices.contains(c.province) ? map.meta.provinces[c.province].name : ""
        return c.name.isEmpty ? province : (province.isEmpty || province == c.name ? c.name : "\(c.name)（\(province)）")
    }
    static func hex(_ c: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int((max(0, min(1, r)) * 255).rounded()), Int((max(0, min(1, g)) * 255).rounded()), Int((max(0, min(1, b)) * 255).rounded()))
    }
    /// 国色 choices: the original's map palette.
    static let palette = ["#C0392B", "#E67E22", "#F1C40F", "#A0B83C", "#27AE60", "#16A085", "#2E86C1", "#5B4BA0",
                          "#8E44AD", "#D35490", "#A0522D", "#7F8C8D", "#E8A5A0", "#F5CBA7", "#A9DFBF", "#AED6F1"]
    static func partyColor(_ i: Int) -> Color {
        [Color(red: 0.75, green: 0.2, blue: 0.15), Color(red: 0.2, green: 0.4, blue: 0.65), Color(red: 0.85, green: 0.6, blue: 0.2), Color(red: 0.3, green: 0.55, blue: 0.3), Color(red: 0.5, green: 0.35, blue: 0.6)][i % 5]
    }
    static func temperName(_ t: Double) -> String { t >= 1.3 ? "好战" : t >= 1.1 ? "进取" : t > 0.9 ? "持重" : t > 0.75 ? "温和" : "求和" }
    static func stanceColor(_ s: String) -> Color {
        switch s { case "宗室", "掌权": return Theme.seal; case "名义宗室": return Color(red: 0.62, green: 0.45, blue: 0.18); case "拥戴": return Theme.jade; case "谋逆": return Color(red: 0.45, green: 0.08, blue: 0.08); case "离心": return Color(red: 0.72, green: 0.45, blue: 0.15); default: return Theme.ink2 }
    }
    /// The forms of government (engine Regimes.styles): label, and what they bring.
    static let styles: [(id: String, label: String, note: String)] = [
        ("absolute", "君主专制", "王国 · 国王独断"), ("constitutional", "君主立宪", "王国 · 议会与党派"),
        ("dualMonarchy", "二元君主立宪", "王国 · 君主握实权、议会参政"),
        ("empire", "帝制", "帝国 · 皇帝"), ("junta", "军政府", "国 · 最高统帅"),
        ("fascist", "法西斯", "国 · 领袖 · 国家法西斯党"), ("nazi", "国家社会主义", "国 · 元首 · 纳粹党"),
        ("democratic", "民主共和", "共和国 · 总统 · 多党选举"), ("semiPresidential", "半总统共和", "共和国 · 总统与总理共治"),
        ("communist", "人民共和（共产主义）", "人民共和国 · 主席 · 一党执政"),
        ("oligarchic", "寡头共和", "共和国 · 执政官 · 元老与商会"), ("technocracy", "专家官僚制", "共和国 · 首席执政官 · 精英治国"),
        ("directorate", "督政府", "共和国 · 首席督政官 · 委员会"),
        ("federal", "联邦共和", "联邦 · 联邦主席 · 多党"),
        ("theocracy", "政教合一", "教宗国 / 哈里发国 / 法王领"), ("tribal", "部落联盟", "部族 · 酋长或可汗"),
        ("feudal", "封建王国", "王国 · 君主"),
        ("elective", "选侯君主", "王国 · 选王"),
        ("sultanate", "苏丹国", "苏丹国 · 苏丹"),
        ("principality", "公国", "公国 · 大公"),
        ("regency", "摄政", "王国 · 摄政王"),
        ("tsardom", "沙皇专制", "沙皇国 · 沙皇"),
        ("shogunate", "幕府", "幕府 · 征夷大将军"),
        ("despotism", "专制帝国", "帝国 · 君主"),
        ("citystate", "城邦共和", "城邦 · 执政官 · 多党"),
        ("merchant", "商业共和", "共和国 · 总督 · 多党"),
        ("parliamentary", "议会共和", "共和国 · 总理 · 多党"),
        ("presidential", "总统共和", "共和国 · 总统 · 多党"),
        ("socialist", "社会主义", "社会主义共和国 · 总书记 · 劳动党执政"),
        ("dictatorship", "独裁", "国 · 元首"),
        ("council", "革命委员会", "共和国 · 委员长 · 革命党执政"),
        ("confederation", "邦联", "邦联 · 邦联主席 · 多党"),
        ("union", "联合王国", "联合王国 · 君主 · 多党"),
        ("caliphate", "哈里发国", "哈里发国 · 哈里发"),
        ("papacy", "教宗国", "教宗国 · 教宗"),
        ("lamaism", "政教合一", "国 · 法王"),
        ("order", "骑士团国", "骑士团国 · 大团长"),
        ("khanate", "汗国", "汗国 · 可汗"),
        ("chiefdom", "酋邦", "酋邦 · 大酋长"),
    ]
    static let officeTitle = ["Chancellor": "宰相", "Steward": "司农", "Marshal": "大将军", "Governor": "总督"]
    static let officeDuty = ["Chancellor": "总理朝政 · 增国库", "Steward": "掌钱粮 · 增国库", "Marshal": "统率三军", "Governor": "治一州 · 增税收、压叛乱"]
    /// 官称随政体: the same three offices and the governor under each polity's own titles.
    static let titlesByPolity: [String: [String: String]] = [
        "Empire": ["Chancellor": "丞相", "Steward": "大司农", "Marshal": "太尉", "Governor": "刺史"],
        "Kingdom": ["Chancellor": "宰相", "Steward": "司农", "Marshal": "大将军", "Governor": "总督"],
        "Republic": ["Chancellor": "总理", "Steward": "财政部长", "Marshal": "国防部长", "Governor": "州长"],
        "Federation": ["Chancellor": "联邦总理", "Steward": "联邦财长", "Marshal": "联邦军司令", "Governor": "州长"],
        "Theocracy": ["Chancellor": "枢机首辅", "Steward": "圣库总管", "Marshal": "圣殿统领", "Governor": "主教"],
        "Tribal": ["Chancellor": "大长老", "Steward": "掌粮官", "Marshal": "战酋", "Governor": "部族头人"],
    ]
    /// 官称: the form of government first, then the culture for a monarchy, then the polity.
    static let titlesByStyle: [String: [String: String]] = [
        "communist": ["Chancellor": "总理", "Steward": "财政人民委员", "Marshal": "国防人民委员", "Governor": "省委书记"],
        "socialist": ["Chancellor": "总理", "Steward": "财政人民委员", "Marshal": "国防人民委员", "Governor": "省委书记"],
        "council": ["Chancellor": "革委会主任", "Steward": "财经委员", "Marshal": "军事委员", "Governor": "地方委员"],
        "fascist": ["Chancellor": "内阁首相", "Steward": "经济大臣", "Marshal": "帝国元帅", "Governor": "大区长官"],
        "nazi": ["Chancellor": "帝国总理", "Steward": "经济部长", "Marshal": "帝国元帅", "Governor": "大区长官"],
        "junta": ["Chancellor": "国务总理", "Steward": "军需总监", "Marshal": "总参谋长", "Governor": "军管专员"],
        "dictatorship": ["Chancellor": "国务总理", "Steward": "财政总监", "Marshal": "总参谋长", "Governor": "专员"],
        "sultanate": ["Chancellor": "大维齐尔", "Steward": "迪万长官", "Marshal": "大埃米尔", "Governor": "帕夏"],
        "caliphate": ["Chancellor": "大维齐尔", "Steward": "迪万长官", "Marshal": "大埃米尔", "Governor": "埃米尔"],
        "shogunate": ["Chancellor": "老中", "Steward": "勘定奉行", "Marshal": "侍大将", "Governor": "大名"],
        "tsardom": ["Chancellor": "首席大臣", "Steward": "国库大臣", "Marshal": "陆军元帅", "Governor": "督军"],
        "khanate": ["Chancellor": "断事官", "Steward": "掌帑官", "Marshal": "万户长", "Governor": "千户长"],
        "papacy": ["Chancellor": "枢机国务卿", "Steward": "圣库总管", "Marshal": "教廷卫队长", "Governor": "主教"],
        "order": ["Chancellor": "副团长", "Steward": "司库骑士", "Marshal": "元帅骑士", "Governor": "分团长"],
        "merchant": ["Chancellor": "首席议员", "Steward": "财务官", "Marshal": "舰队统帅", "Governor": "商站总督"],
        "citystate": ["Chancellor": "首席执政", "Steward": "财务官", "Marshal": "将军", "Governor": "督政"],
        "dualMonarchy": ["Chancellor": "帝国首相", "Steward": "财政大臣", "Marshal": "皇家元帅", "Governor": "省督"],
        "semiPresidential": ["Chancellor": "内阁总理", "Steward": "财政部长", "Marshal": "国防部长", "Governor": "州长"],
        "technocracy": ["Chancellor": "首席委员", "Steward": "计委主任", "Marshal": "防务总监", "Governor": "行政专员"],
        "directorate": ["Chancellor": "首席督政", "Steward": "财政督政", "Marshal": "军务督政", "Governor": "地方督政"],
    ]
    static let titlesByCulture: [String: [String: String]] = [
        "japanese": ["Chancellor": "关白", "Steward": "勘定奉行", "Marshal": "征夷大将军", "Governor": "国守"],
        "korean": ["Chancellor": "领议政", "Steward": "户曹判书", "Marshal": "都元帅", "Governor": "观察使"],
        "vietnamese": ["Chancellor": "丞相", "Steward": "户部尚书", "Marshal": "大将军", "Governor": "镇守"],
        "arab": ["Chancellor": "大维齐尔", "Steward": "迪万长官", "Marshal": "大埃米尔", "Governor": "瓦利"],
        "egyptian": ["Chancellor": "维齐尔", "Steward": "司库", "Marshal": "大将军", "Governor": "州长"],
        "persian": ["Chancellor": "大维齐尔", "Steward": "司库", "Marshal": "斯帕赫巴德", "Governor": "萨特拉普"],
        "turkic": ["Chancellor": "大维齐尔", "Steward": "财政官", "Marshal": "大埃米尔", "Governor": "贝伊"],
        "mongol": ["Chancellor": "中书令", "Steward": "掌帑官", "Marshal": "万户长", "Governor": "达鲁花赤"],
        "tibetan": ["Chancellor": "大论", "Steward": "粮官", "Marshal": "大将", "Governor": "节儿"],
        "indian": ["Chancellor": "迪万", "Steward": "司库", "Marshal": "军事统帅", "Governor": "纳瓦卜"],
        "roman": ["Chancellor": "执政官", "Steward": "财务官", "Marshal": "军团统帅", "Governor": "行省总督"],
        "greek": ["Chancellor": "首席执政", "Steward": "司库", "Marshal": "将军", "Governor": "督政"],
        "english": ["Chancellor": "首席大臣", "Steward": "财政大臣", "Marshal": "元帅", "Governor": "郡长"],
        "french": ["Chancellor": "首相", "Steward": "财政总监", "Marshal": "大元帅", "Governor": "省督"],
        "german": ["Chancellor": "宰相", "Steward": "财政大臣", "Marshal": "陆军元帅", "Governor": "邦伯"],
        "spanish": ["Chancellor": "首席大臣", "Steward": "财政大臣", "Marshal": "总司令", "Governor": "总督"],
        "portuguese": ["Chancellor": "首席大臣", "Steward": "财政大臣", "Marshal": "总司令", "Governor": "总督"],
        "italian": ["Chancellor": "首席大臣", "Steward": "财务官", "Marshal": "雇佣军统帅", "Governor": "执政"],
        "dutch": ["Chancellor": "大议长", "Steward": "财政官", "Marshal": "执政统帅", "Governor": "省督"],
        "slavic": ["Chancellor": "首席大臣", "Steward": "国库大臣", "Marshal": "军统帅", "Governor": "督军"],
        "polish": ["Chancellor": "大法官", "Steward": "国库总管", "Marshal": "大盖特曼", "Governor": "沃伊沃达"],
        "hungarian": ["Chancellor": "帕拉丁", "Steward": "司库", "Marshal": "总司令", "Governor": "伊什潘"],
        "norse": ["Chancellor": "首席大臣", "Steward": "司库", "Marshal": "元帅", "Governor": "雅尔"],
        "aztec": ["Chancellor": "蛇女官", "Steward": "税吏长", "Marshal": "鹰武士统帅", "Governor": "城邦之主"],
        "inca": ["Chancellor": "大祭司", "Steward": "结绳总管", "Marshal": "大将", "Governor": "四方总督"],
    ]
    static func title(_ office: String, _ who: NationInfo?) -> String {
        if let t = who?.customTitles?[office] { return t }
        if let t = titlesByStyle[who?.style ?? ""]?[office] { return t }
        if who?.polity == "Kingdom" || who?.polity == "Empire", let t = titlesByCulture[who?.culture ?? ""]?[office] { return t }
        return titlesByPolity[who?.polity ?? ""]?[office] ?? officeTitle[office] ?? office
    }
    /// 朝堂: governance gauge, the three central offices with their holders' fit, local rule, war
    /// commanders and the noble houses by influence.
    @ViewBuilder private func courtView(_ c: NationInfo.Court, _ map: WorldMap) -> some View {
        VStack(spacing: 10) {
            StatStrip(tiles: [
                StatTile(label: "施政", value: "\(Int((c.governance * 100).rounded()))", fraction: c.governance, warn: c.governance < 0.3, edit: {
                    editor = .number(NumberEdit(title: "施政（0–100；-1 恢复自动）", unit: "", value: c.governance * 100) { v in await model.editCourt(nation, key: "governance", value: v) })
                }),
                StatTile(label: "中枢增收", value: String(format: "%+.0f%%", (c.centralIncome - 1) * 100), warn: c.centralIncome < 1),
                StatTile(label: "地方官", value: "\(c.governors)/\(c.provinces)", fraction: c.provinces > 0 ? Double(c.governors) / Double(c.provinces) : 0),
                StatTile(label: "国策", value: Self.temperName(c.temper ?? 1), warn: (c.temper ?? 1) > 1.25, edit: { governSub = "custom"; customPane = .temper; tab = .govern }),
            ])
            if let traits = c.traits, !traits.isEmpty {
                // 国家特性 (the original's state traits), each with what it does.
                Group2 {
                    ForEach(Array(traits.enumerated()), id: \.offset) { i, t in
                        if i > 0 { Divider2() }
                        HStack(spacing: 12) {
                            Text(t.name).font(Theme.body).foregroundStyle(Theme.ink)
                            Spacer(minLength: 8)
                            Text(t.text).font(Theme.caption).foregroundStyle(Theme.ink2).multilineTextAlignment(.trailing)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 16)
            }
            // 三公: one compact row each — the polity's title, the holder, how well he serves. Tap to
            // appoint; press and hold to change the holder's abilities.
            Group2 {
                ForEach(Array(c.offices.enumerated()), id: \.offset) { i, o in
                    let person = info?.people?.first(where: { $0.id == o.person })
                    Button { if !PressGuard.consume() { editor = .appoint(AppointTarget(office: o.office)) } } label: {
                        HStack(spacing: 10) {
                            Text(Self.title(o.office, info)).font(Theme.body).foregroundStyle(o.name.isEmpty ? Theme.ink2 : Theme.onSemanticFill).lineLimit(1).minimumScaleFactor(0.6)
                                .frame(width: 70, height: 26).background(o.name.isEmpty ? Theme.wash : Theme.seal, in: Capsule(style: .continuous))
                                .overlay(Capsule(style: .continuous).stroke(o.name.isEmpty ? Theme.hairline : Color.clear, lineWidth: 0.75))
                            Text(o.name.isEmpty ? "空缺" : o.name).font(Theme.body).foregroundStyle(o.name.isEmpty ? Theme.ink2 : Theme.ink).lineLimit(1)
                            if !o.name.isEmpty { Text("\(HistoryRosterLabel.age(o.age, evidence: o.ageEvidence))").font(Theme.caption).foregroundStyle(Theme.ink2) }
                            Spacer(minLength: 6)
                            if !o.name.isEmpty {
                                // Fit −1…1: how well the holder's skills suit the office.
                                PaperTag(text: o.fit >= 0.4 ? "称职" : o.fit >= 0 ? "平庸" : "失职", color: o.fit >= 0.4 ? Theme.jade : o.fit >= 0 ? Theme.ink2 : Theme.seal)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .pressMenu({
                        var items = [PressMenuItem(title: "改任他人", symbol: "person.crop.circle.badge.plus") { editor = .appoint(AppointTarget(office: o.office)) }]
                        if let person, person.key >= 0 { items.append(PressMenuItem(title: "修改能力与天赋", symbol: "slider.horizontal.3") { editor = .person(person) }) }
                        return PressMenu(title: Self.title(o.office, info), subtitle: o.name.isEmpty ? "空缺" : o.name, items: items)
                    }, present: { pressMenu = $0 })
                    if i < c.offices.count - 1 { Divider2() }
                }
                Divider2()
                let lexCourt = LocalizationEngine.lexicon(culture: info?.culture, polity: info?.polity, style: info?.style)
                PaperSwitch(title: "亲自任免（\(lexCourt.isRepublican ? "政府" : "朝廷")不再自行换人）", on: Binding(get: { c.manual ?? false }, set: { on in Task { await run(success: on ? "官员由你亲自任免" : "\(lexCourt.isRepublican ? "政府" : "朝廷")恢复自主任免") { await model.setCourtManual(nation, manual: on) } } }))
            }
            .padding(.horizontal, 16)
            if c.occupied > 0 || c.lost > 0 || !c.commanders.isEmpty {
                Group2 {
                    if c.occupied > 0 || c.lost > 0 {
                        HStack {
                            if c.occupied > 0 {
                                HStack(spacing: 5) {
                                    InkIcon(glyph: .command, size: 14, weight: 1.7)
                                    Text("占他国 \(c.occupied) 州")
                                }
                                .foregroundStyle(Theme.jade)
                            }
                            Spacer()
                            if c.lost > 0 {
                                HStack(spacing: 5) {
                                    InkIcon(glyph: .retreat, size: 14, weight: 1.7)
                                    Text("失地 \(c.lost) 州")
                                }
                                .foregroundStyle(Theme.seal)
                            }
                        }
                        .font(Theme.body).padding(.horizontal, 16).padding(.vertical, 9)
                        if !c.commanders.isEmpty { Divider2() }
                    }
                    ForEach(Array(c.commanders.enumerated()), id: \.offset) { i, w in
                        let person = info?.people?.first(where: { $0.id == w.person })
                        Button { if !PressGuard.consume() { editor = .appoint(AppointTarget(office: "WarCommander:\(w.enemy)")) } } label: {
                            HStack(spacing: 10) {
                                InkIcon(glyph: .war, size: 14, weight: 1.75).foregroundStyle(Theme.seal)
                                Text("征讨").font(Theme.label).foregroundStyle(Theme.ink2)
                                if map.meta.nations.indices.contains(w.enemy) { NationChip(map: map, nation: w.enemy).scaleEffect(0.85, anchor: .leading) }
                                Spacer()
                                Text(w.name).font(Theme.body).foregroundStyle(Theme.ink)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        .pressMenu({
                            guard let person, person.key >= 0 else { return nil }
                            return PressMenu(title: "征讨主将", subtitle: w.name, items: [PressMenuItem(title: "修改能力与天赋", symbol: "slider.horizontal.3") { editor = .person(person) }])
                        }, present: { pressMenu = $0 })
                        if i < c.commanders.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
    /// 世家: the noble houses and what they do — their members fill the offices, their land is their
    /// fief, and a house estranged from the ruling one rises in arms (谋逆).
    @ViewBuilder private func housesSection(_ c: NationInfo.Court) -> some View {
        let fiefAllowed = c.allowsFiefs ?? true
        let lex = LocalizationEngine.lexicon(culture: info?.culture, polity: info?.polity, style: info?.style)
        VStack(spacing: 8) {
            Text(fiefAllowed
                 ? "\(lex.houseUnitLabel)执掌官职与领地（\(c.fiefRule ?? lex.fiefRuleLabel)）；关系 ≤ −50 且势力 ≥ 200、有封地者可能举兵异动。点按看族谱，长按赐封／削权／改关系。"
                 : "当前政体（\(c.fiefRule ?? lex.fiefRuleLabel)）不设封建封地，各\(lex.houseUnitLabel)影响力源于公职与资本。点按看谱系，长按资助／制衡。")
                .font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if !c.houses.isEmpty {
                Group2 {
                    ForEach(Array(c.houses.enumerated()), id: \.offset) { i, h in
                        Button {
                            if !PressGuard.consume(), let id = h.id { editor = .family(TreePick(id: id, name: h.name)) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 7) {
                                    Text(h.name).font(Theme.body).foregroundStyle(Theme.ink)
                                    let rawStance = h.stance ?? (h.ruling ? (lex.isRepublican ? "执政系" : "宗室") : nil)
                                    if let stance = rawStance {
                                        let shownStance = (lex.isRepublican && stance == "宗室") ? "执政系" : stance
                                        PaperTag(text: shownStance, color: Self.stanceColor(stance), size: 11)
                                    }
                                    if let foe = h.rival { Text("宿敌 " + foe).font(Theme.caption).foregroundStyle(Theme.seal).lineLimit(1) }
                                    Spacer(minLength: 4)
                                    Text(fiefAllowed ? "\(h.members)人 · \(h.provinces)\(lex.adminUnit)" : "\(h.members)人 · 势\(Int(h.influence))").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                                    if let hist = h.history, hist.count >= 2 {
                                        Sparkline(values: hist).frame(width: 48, height: 18)
                                    } else {
                                        InkBar(fraction: min(1, max(0, h.influence / 1000)), color: h.ruling ? Theme.seal : Theme.ink.opacity(0.6), height: 4)
                                            .frame(width: 48)
                                    }
                                }
                                if let summary = h.keyMembers, !summary.isEmpty {
                                    HStack(spacing: 6) {
                                        Text(summary).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                        if fiefAllowed, (h.fiefCooldown ?? 0) > 0 {
                                            Text("· 封地冷却 \(h.fiefCooldown ?? 0)月").font(Theme.caption).foregroundStyle(Theme.seal.opacity(0.8))
                                        }
                                        if h.allowFemale == true { Text("· 男女平等").font(Theme.caption).foregroundStyle(Theme.jade) }
                                    }
                                } else if let head = h.headName, !head.isEmpty {
                                    HStack(spacing: 8) {
                                        Text("代表：\(head)").font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                        if h.allowFemale == true { Text("男女平等继承").font(Theme.caption).foregroundStyle(Theme.jade) }
                                    }
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        .pressMenu({
                            guard let id = h.id else { return nil }
                            var items = [PressMenuItem(title: "查看谱系、往来与改名", symbol: "person.3") { editor = .family(TreePick(id: id, name: h.name)) }]
                            if fiefAllowed {
                                let cd = h.fiefCooldown ?? 0
                                items.append(PressMenuItem(title: cd > 0 ? "封赏一\(lex.adminUnit)（冷却余 \(cd) 月）" : "封赏一\(lex.adminUnit)领地（势力 +25，关系 +15）", symbol: "map") {
                                    Task { await run { await model.grantFief(nation, family: id) } }
                                })
                                if !h.ruling && h.provinces > 0 {
                                    items.append(PressMenuItem(title: "收回领地（关系 −30 · 谨防激变！）", symbol: "flame", destructive: true) {
                                        Task { await run { await model.revokeFief(nation, family: id) } }
                                    })
                                }
                            }
                            if !h.ruling {
                                items.append(PressMenuItem(title: lex.isRepublican ? "资助结好（势力 +40，关系 +20）" : "赏赐安抚（势力 +40，关系 +20）", symbol: "seal") {
                                    Task { await run(success: "已资助\(h.name)") { await model.edit("houseDiplomacy", ["a": id, "b": NSNull(), "kind": "favor"]) } }
                                })
                                items.append(PressMenuItem(title: lex.isRepublican ? "审查制衡（势力 −60，关系 −25）" : "削夺权柄（势力 −60，关系 −25）", symbol: "bolt.slash", destructive: true) {
                                    Task { await run(success: "已制衡\(h.name)") { await model.edit("houseDiplomacy", ["a": id, "b": NSNull(), "kind": "suppress"]) } }
                                })
                                items.append(PressMenuItem(title: "修改协作关系（现 \(Int(h.relation ?? 0))）", symbol: "slider.horizontal.3") {
                                    editor = .number(NumberEdit(title: h.name + (lex.isRepublican ? "与执政阵营关系（-100–100）" : "对宗室关系（-100–100）"), unit: "", value: h.relation ?? 0) { v in await model.editCourt(nation, key: "house:" + id, value: v) })
                                })
                            }
                            return PressMenu(title: h.name, subtitle: fiefAllowed ? "\(h.members) 人 · \(h.provinces) \(lex.adminUnit) · 势力 \(Int(h.influence))" : "\(h.members) 人 · \(lex.fiefRuleLabel) · 势力 \(Int(h.influence))", items: items)
                        }, present: { pressMenu = $0 })
                        if i < c.houses.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, 16)
            }
            if info?.alive == true, let state = model.state, let map = model.map {
                let owned = state.owners.indices.filter { state.owners[$0] == nation && $0 < map.meta.provinces.count }
                if let firstOwned = owned.first {
                    Button {
                        GiltHaptics.shared.selection()
                        newHouseProvince = firstOwned
                        newHouseSurname = ""
                        editor = .house
                    } label: {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .house, size: 15, weight: 1.8)
                            Text("扶立新\(lex.houseUnitLabel)").font(Theme.body)
                        }
                        .foregroundStyle(Theme.seal)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(Theme.paper2.opacity(0.85), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).stroke(Theme.seal.opacity(0.35)))
                    }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    /// 置顶议会与政党格局组件（共和国/联邦/立宪国默认直接展开在「议政」页最顶部）。
    @ViewBuilder private func parliamentSection(info: NationInfo, parties: [NationInfo.Party]) -> some View {
        let topParty = parties.max(by: { $0.seats < $1.seats })
        FoldSection("议会与政党格局（\(parties.count) 党 · \(info.styleLabel ?? "")）", expanded: true, summary: topParty.map { "执政：\($0.name)（\($0.seats)席）" }) {
            Group2 {
                // 议席分布条
                GeometryReader { g in
                    HStack(spacing: 1) {
                        ForEach(Array(parties.enumerated()), id: \.offset) { i, p in
                            Rectangle().fill(Self.partyColor(i)).frame(width: max(2, g.size.width * CGFloat(p.seats) / 100))
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10).padding(.horizontal, 16).padding(.top, 12)
                if info.alive {
                    HStack(spacing: 8) {
                        Button {
                            GiltHaptics.shared.selection()
                            Task { await run { await model.regimeTransition(nation, action: "snapElection") } }
                        } label: {
                            Text("提前大选").font(Theme.caption).foregroundStyle(Theme.seal)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Theme.seal.opacity(0.08), in: Capsule())
                                .overlay(Capsule().stroke(Theme.seal.opacity(0.28), lineWidth: 0.8))
                                .frame(minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        Button {
                            GiltHaptics.shared.selection()
                            Task { await run { await model.partyAction(nation, party: -1, action: "found") } }
                        } label: {
                            Text("扶立新党").font(Theme.caption).foregroundStyle(Theme.jade)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Theme.jade.opacity(0.08), in: Capsule())
                                .overlay(Capsule().stroke(Theme.jade.opacity(0.28), lineWidth: 0.8))
                                .frame(minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        Spacer()
                        Text("点按操控政党").font(Theme.caption).foregroundStyle(Theme.ink2)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 16).padding(.top, 8)
                }
                ForEach(Array(parties.sorted { $0.seats > $1.seats }.enumerated()), id: \.offset) { i, p in
                    let index = parties.firstIndex { $0.name == p.name } ?? 0
                    Button {
                        if info.alive {
                            pressMenu = PressMenu(
                                title: p.name,
                                subtitle: "\(p.line ?? "议会政党") · 现占 \(p.seats) 席",
                                items: [
                                    PressMenuItem(title: "扶持增席（+12 席）", symbol: "arrow.up.circle") {
                                        Task { await run { await model.partyAction(nation, party: index, action: "boost") } }
                                    },
                                    PressMenuItem(title: "任命组阁执政", symbol: "crown") {
                                        Task { await run { await model.partyAction(nation, party: index, action: "appoint") } }
                                    },
                                    PressMenuItem(title: "自定义党名与议席", symbol: "pencil") {
                                        editor = .party(PartyEdit(id: index, name: p.name, seats: p.seats))
                                    },
                                    PressMenuItem(title: "查禁此党（国运 −3）", symbol: "xmark.octagon", destructive: true) {
                                        Task { await run { await model.partyAction(nation, party: index, action: "ban") } }
                                    },
                                ]
                            )
                        } else {
                            editor = .party(PartyEdit(id: index, name: p.name, seats: p.seats))
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Circle().fill(Self.partyColor(index)).frame(width: 10, height: 10)
                            Text(p.name).font(Theme.body).foregroundStyle(Theme.ink)
                            if let line = p.line { Text(line).font(Theme.caption).foregroundStyle(Self.partyColor(index)).padding(.horizontal, 5).padding(.vertical, 1).overlay(Capsule().stroke(Self.partyColor(index).opacity(0.6))) }
                            if i == 0 { PaperTag(text: "执政") }
                            Spacer()
                            Text("\(p.seats) 席").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                            InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.seal.opacity(0.75))
                        }
                        .padding(.horizontal, 16).padding(.top, 7).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    if let policies = p.policies { Text(policies.joined(separator: " · ")).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8).padding(.leading, 34).padding(.trailing, 16).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6) }
                }
                if let top = topParty, let effect = top.effect {
                    Text("执政 · \(top.name)（\(top.line ?? "")）：\(effect)。每四年改选，可随时扶持、组阁、查禁或扶立新党。").font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, 16).padding(.bottom, 10).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func readingDate(_ state: GameState) -> some View {
        if let value = shownReading,
           let note = value.start.notice(through: value.end, including: shownSupplement?.start,
                                         until: shownSupplement?.end, currentDay: state.day) {
            Text(note).font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                .padding(.horizontal, Theme.Layout.pageInset).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var mapIdentity: NationEntry.Identity? {
        guard model.controller.activeWorldID == model.worldID, !model.controller.replayLocked,
              !model.replayActive, let state = model.state, state.nations.indices.contains(nation) else { return nil }
        return .init(world: model.worldID, epoch: model.worldEpoch, nation: nation, nationID: state.nations[nation].id)
    }

    private var cameraRequests: NationEntry.Camera {
        let c = model.controller
        return .init(touch: c.lastUserTouchTime, interacting: c.isInteracting,
                     province: c.focus?.id, nation: c.focusNation?.id, point: c.focusPoint?.id,
                     pan: c.panAboveSheet?.id, spotlight: c.spotlight?.id,
                     zoom: c.zoomRequest?.id, orientation: c.orientationRequest?.id)
    }

    private func settleMapEntry() {
        guard isCurrent(), let current = mapIdentity else { return }
        let action = mapEntry.settle(page: subPageOwner, current: current, camera: cameraRequests, overview: focus == nil)
        guard action != .ignore else { return }
        let controller = model.controller
        if controller.relationsNation != nation { controller.relationsNation = nation }
        // Even an empty report must retire the previous country's highlights.
        updateRelations(info ?? (refreshNonce == 0 ? model.cachedNationInfo(nation, maxAgeDays: 0) : nil))
        guard action == .highlightAndCenter else { return }
        if let flyNation {
            flyNation(nation)
        } else if let state = model.state, let map = model.map,
                  let seat = NationLiveSeat.resolve(nation: nation, state: state, map: map) {
            fly(seat.province)
        }
    }

    private func leaveMapEntry() {
        // The drawer keeps its page mounted through dismissal. A replacement
        // page may already have taken over, including one for the same nation.
        let c = model.controller
        guard let departing = mapEntry.leave(page: subPageOwner), departing.world == model.worldID,
              departing.epoch == model.worldEpoch, c.activeWorldID == departing.world,
              !c.replayLocked, !model.replayActive else { return }
        if c.relationsNation != nil { c.relationsNation = nil }
        if !c.relations.isEmpty { c.relations = [:] }
    }

    private var readDate: DateMark? {
        guard let state = model.state, state.nations.indices.contains(nation) else { return nil }
        return DateMark(day: state.day, text: state.pureDateText)
    }

    // 编辑与重试走同一个任务入口，旧任务即使晚到也不能覆盖编辑后的内容。
    private func reload() async { refreshNonce &+= 1 }

    private func loadReading(_ key: NationPageRead) async {
        guard !Task.isCancelled, key == readKey, let start = readDate else { return }
        let fresh: NationInfo?
        if key.edit == 0, let cached = model.cachedNationInfo(nation, maxAgeDays: 0) {
            fresh = cached
        } else {
            fresh = await model.nationInfo(nation)
        }
        guard let end = readDate,
              key.accepts(current: readKey, started: start.day, finished: end.day,
                          cancelled: Task.isCancelled, firstRead: shownReading == nil) else { return }
        guard let fresh else {
            failedRead = key
            return
        }
        if failedRead != nil { failedRead = nil }
        reading = Reading(key: key, info: fresh, start: start, end: end)
        if isCurrent(), let current = mapIdentity, model.controller.relationsNation == nation,
           mapEntry.acceptsReading(page: subPageOwner, current: current) {
            updateRelations(fresh)
        }
    }

    private func loadSupplement(_ request: NationPageRead.Extra) async {
        guard !Task.isCancelled, request == extraRead, let start = readDate else { return }
        let key = request.key
        let visible = shownSupplement
        var next = visible.flatMap { $0.key == key ? $0 : nil } ?? Supplement(key: key, start: start, end: start)
        switch request.section {
        case .spirits:
            guard next.spirits == nil else { return }
            if key.edit == 0, let cached = model.cachedNationalSpirits(nation, maxAgeDays: 0) {
                next.spirits = cached
            } else {
                next.spirits = await model.nationalSpirits(nation)
            }
        case .posts:
            guard next.posts == nil else { return }
            next.posts = await model.posts(nation)
        case .history, .profile:
            let needsRegime = request.section == .profile && next.regime == nil
            guard needsRegime || next.history == nil else { return }
            if next.history == nil { next.history = await model.nationHistory(nation) }
            if needsRegime {
                guard !Task.isCancelled, request == extraRead, let now = model.state?.day, now >= start.day else { return }
                next.regime = await model.regime(nation)
            }
        }
        guard let end = readDate, request == extraRead,
              key.accepts(current: readKey, started: start.day, finished: end.day, cancelled: Task.isCancelled) else { return }
        next.end = end
        supplement = next
    }
    private func updateRelations(_ info: NationInfo?) {
        let next = relationColors(info)
        if model.controller.relations != next { model.controller.relations = next }
    }

    /// StateRelationsHighlighter colours（克制古典矿物色：朱砂 / 靛蓝 / 黛绿 / 紫檀，拒绝刺眼纯霓虹色）。
    private func relationColors(_ info: NationInfo?) -> [Int: UInt32] {
        guard let info else { return [:] }
        var out = [Int: UInt32]()
        for e in info.enemies where e >= 0 { out[e] = 0xb53a2d }
        for m in info.alliance?.members ?? [] where m >= 0 && m != nation { out[m] = 0x3a648f }
        for v in info.vassals where v >= 0 { out[v] = 0x45735c }
        if info.overlord >= 0 { out[info.overlord] = 0x7c5070 }
        return out
    }
    private func names(_ list: [Int], _ map: WorldMap) -> String { list.filter { $0 >= 0 && $0 < map.meta.nations.count }.map { map.meta.nations[$0].name }.joined(separator: "、") }
    func warCard(_ war: NationInfo.War, _ map: WorldMap) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(war.casusBelli.isEmpty ? "战争" : war.casusBelli).font(Theme.section).foregroundStyle(Theme.seal)
                Spacer()
                Text(war.side == 0 ? "发起方" : war.side == 1 ? "防御方" : "中立").font(Theme.label).foregroundStyle(Theme.ink2)
            }
            if !war.goals.isEmpty { Text("战争目标：" + war.goals.joined(separator: "、")).font(Theme.label).foregroundStyle(Theme.ink2) }
            ForEach(Array(war.sides.enumerated()), id: \.offset) { i, side in
                Text("\(i == 0 ? "进攻方" : "防守方")：\(names(side.nations, map))（阵亡 \(Int(side.losses).formatted())）").font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
            }
            if let score = war.score {
                // Attacker's view; shown from this nation's side.
                let mine = war.side == 1 ? -score : score
                HStack(spacing: 8) {
                    Text("战争分数").font(Theme.label).foregroundStyle(Theme.ink2)
                    InkBar(fraction: min(1, abs(mine) / 100), color: mine >= 0 ? Theme.jade : Theme.seal, track: Theme.ink.opacity(0.08), height: 6)
                    Text("\(mine >= 0 ? "+" : "")\(Int(mine))").font(Theme.body).foregroundStyle(mine >= 0 ? Theme.jade : Theme.seal).monospacedDigit()
                }
            }
            HStack {
                Text("持续 \(Int(war.months) / 12) 年 \(Int(war.months) % 12) 月").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                Spacer()
                let oppSide = 1 - war.side
                if war.side >= 0, war.sides.indices.contains(oppSide), let enemy = war.sides[oppSide].nations.first(where: { $0 >= 0 }) {
                    Button("停战") { Task { await run { await model.makePeace(nation, enemy) } } }
                        .font(Theme.body).padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Theme.jade.opacity(0.12), in: Capsule()).foregroundStyle(Theme.jade).buttonStyle(.giltRow)
                }
            }
        }
        .padding(14)
    }
    /// 人物: monarch, heir, office holders with age, traits and the four skills.
    func peopleList(_ list: [NationInfo.Person], empty: String = "暂无记录") -> some View {
        Group2 {
            if list.isEmpty { Row(label: "人物", value: empty) }
            ForEach(Array(list.enumerated()), id: \.offset) { i, p in
                // One compact card: name and age with a small brush to edit, the four skills as short
                // numbers, the traits as tags (their full descriptions are in the editor).
                Button { if p.key >= 0 { editor = .person(p) } } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(p.name).font(Theme.section).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                        // A governor's province (the role is 总督·某州) as a small tag after the name.
                        if p.role.hasPrefix("总督·") { Text(String(p.role.dropFirst(3))).font(Theme.caption).foregroundStyle(Theme.seal).lineLimit(1) }
                        else if list.count > 1 && p.role != "君主" { Text(p.role).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1) }
                        Text("\(p.female ? "女" : "男") · \(HistoryRosterLabel.age(p.age, evidence: p.ageEvidence))").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                        Spacer()
                        if p.skills.count == 4 {
                            Text("魅\(Int(p.skills[0])) 军\(Int(p.skills[1])) 外\(Int(p.skills[2])) 政\(Int(p.skills[3]))").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                        }
                        if p.key >= 0 { InkIcon(glyph: .brush, size: 12, weight: 1.7).foregroundStyle(Theme.seal.opacity(0.75)) }
                    }
                    if !p.traits.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(p.traits, id: \.self) { t in
                                    Text(t).font(Theme.caption).foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(Theme.paper2, in: Capsule()).overlay(Capsule().stroke(Theme.line))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
                .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                if p.historicalTitle != nil || p.relationNote != nil || p.rosterBirthYear != nil || p.historyEpisodes != nil {
                    PersonRecordRow(name: p.name, lines: PersonRecordLines(
                        role: p.role, historicalTitle: p.historicalTitle, relation: p.relationNote,
                        recordedBirthYear: p.rosterBirthYear, episodes: p.historyEpisodes))
                        .id(p.key)
                }
                if i < list.count - 1 { Divider2() }
            }
        }
        .padding(.horizontal, 16)
    }

    /// 五页主体：概览 / 朝政 / 军事 / 外交 / 治理（内含政令、疆土、史册、定制四子项）。
    @ViewBuilder private func tabContent(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        switch tab {
        case .overview:
            overviewTab(info, map, state)
        case .court: ViewBoundary { courtTab(info, map, state) }
        case .military: ViewBoundary { militaryTab(info, map, state) }
        case .diplomacy: ViewBoundary { diplomacyTab(info, map, state) }
        case .govern: ViewBoundary { governTab(info, map, state) }
        }
    }

    @ViewBuilder private func governTab(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ChipPicker(items: [
                ("decrees", "政令"),
                ("territory", "疆土"),
                ("history", "史册"),
                ("custom", "定制"),
            ], selection: $governSub, style: .pill)
            .padding(.horizontal, Theme.Layout.pageInset)
            switch governSub {
            case "territory":
                NationTerritoryTab(
                    model: model,
                    nation: nation,
                    alive: info.alive,
                    day: state.day,
                    culture: info.culture,
                    polity: info.polity,
                    style: info.style,
                    onFly: { p in lower(); fly(p) },
                    onAppointGovernor: { p in editor = .appoint(AppointTarget(office: "Governor:\(p)")) },
                    onToast: { flash = $0 },
                    onReload: { await reload() },
                    onPresentMenu: { pressMenu = $0 }
                )
            case "history":
                NationHistoryTab(
                    model: model,
                    nation: nation,
                    map: map,
                    history: history,
                    fly: fly,
                    lower: lower,
                    onOpenReplay: openReplay
                )
            case "custom":
                if info.alive { ViewBoundary { customView(info, map, state) } }
                else { Text("此国已亡，无可设定。").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, 20) }
            default:
                NationDecreesTab(
                    model: model,
                    nation: nation,
                    info: info,
                    onToast: { flash = $0 },
                    onReload: { await reload() },
                    onEnthrone: { editor = .enthrone }
                )
            }
        }
    }
    /// 自定义：以前十几节设置从上到下排成一长条，要一直往下翻；现在先是一屏放得下的分类格（每格写着现状），
    /// 点进去只显示这一类，顶部一排分类签可直接跳到别的类，左上“自定义”回到总览。
    enum CustomPane: String, CaseIterable, Identifiable {
        case identity = "国号国色", capital = "都城疆域", treasury = "国库国运", bonus = "国家加成", polity = "政体"
        case faith = "文化宗教", temper = "国策性情", traits = "国家特性", army = "军队兵种", offices = "官职称号"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .identity: return "paintpalette"; case .capital: return "building.columns"; case .treasury: return "banknote"
            case .bonus: return "chart.line.uptrend.xyaxis"; case .polity: return "crown"; case .faith: return "books.vertical"
            case .temper: return "flame"; case .traits: return "seal"; case .army: return "shield.lefthalf.filled"; case .offices: return "person.text.rectangle"
            }
        }
    }
    @ViewBuilder private func customView(_ info: NationInfo, _ map: WorldMap, _ state: GameState) -> some View {
        let owned = state.owners.indices.filter { state.owners[$0] == nation && $0 < map.meta.provinces.count }
        let current = map.meta.nations.indices.contains(nation) ? map.meta.nations[nation] : nil
        if let pane = customPane {
            VStack(alignment: .leading, spacing: 12) {
                customBar(pane)
                ViewBoundary { customPaneBody(pane, info, map, state, owned: owned, current: current) }
                    .id(pane)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                // 2.8.4 新增：天命笔 · 上帝导演神迹台（一键天降雄主 / 天降神兵 / 天赐巨帑 / 共主邦联 / 大乱分裂）
                Group2 {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 6) {
                            ArtEmblem(image: BundleArt.sealCourt, size: 24, fallback: .crown)
                            Text("天命笔 · 上帝导演神迹台").font(Theme.section).foregroundStyle(Theme.ink)
                            Spacer()
                            Text("即点即应").font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                miracleButton(title: "天降雄主", note: "四维95+·国运95", glyph: .crown, tint: Theme.seal) {
                                    Task { await run { await model.nationDecree(nation, kind: "miracle:ruler") } }
                                }
                                miracleButton(title: "天降神兵", note: "3支满编精锐禁军", glyph: .military, tint: Theme.seal) {
                                    Task { await run { await model.nationDecree(nation, kind: "miracle:legions") } }
                                }
                                miracleButton(title: "天赐巨帑", note: "+5000金·满仓清腐", glyph: .economy, tint: Theme.jade) {
                                    Task { await run { await model.nationDecree(nation, kind: "miracle:treasury") } }
                                }
                                miracleButton(title: "共主邦联", note: "联姻邻邦合为一脉", glyph: .marriage, tint: Theme.jade) {
                                    Task { await run { await model.nationDecree(nation, kind: "miracle:personalUnion") } }
                                }
                                miracleButton(title: "藩镇分裂", note: "立即引爆内战割据", glyph: .fire, tint: Theme.ink) {
                                    Task { await run { await model.triggerCivilWar(nation) } }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                }
                .padding(.horizontal, 16)

                Text("点一类进入修改；改动立即生效。").font(Theme.label).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(CustomPane.allCases) { p in customCard(p, summary: customSummary(p, info, map, current: current, owned: owned.count), tint: p == .identity ? current.map { Names.color($0.color) } : nil) }
                }
                .padding(.horizontal, 16)
            }
        }
    }
    /// 每格的现状（一行）。
    private func customSummary(_ p: CustomPane, _ info: NationInfo, _ map: WorldMap, current: WorldMeta.Nation?, owned: Int) -> String {
        switch p {
        case .identity: return current?.name ?? info.name
        case .capital: return "\(capitalName(map, current) ?? "无都城") · \(owned)州"
        case .treasury: return "国库\(Names.wan(Int(info.gold))) · 国运\(Int(info.destiny))"
        case .bonus:
            let set = Self.bonuses.filter { (info.bonus?[$0.key] ?? 0) != 0 }.count
            return set == 0 ? "未设加成" : "已设 \(set) 项"
        case .polity: return Self.styles.first { $0.id == (info.style ?? "") }?.label ?? info.styleLabel ?? "—"
        case .faith: return "\(Names.culture[info.culture] ?? info.culture) · \(Names.religion[info.religion] ?? info.religion)"
        case .temper: return Self.temperName(info.court?.temper ?? 1)
        case .traits:
            let on = (info.allTraits ?? []).filter { $0.on }.count
            return "已开 \(on)/\((info.allTraits ?? []).count) 项"
        case .army: return "放置新军 · 征兵 · 兵种"
        case .offices: return "宰辅与将帅的称号"
        }
    }
    private func selectCustomPane(_ next: CustomPane?) {
        guard next != customPane else { return }
        GiltHaptics.shared.selection()
        withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { customPane = next }
    }

    private func customCard(_ p: CustomPane, summary: String, tint: Color?) -> some View {
        Button { selectCustomPane(p) } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                        .fill(tint == nil ? Theme.paper : tint!.opacity(0.88))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                    InkIcon(glyph: GameActionLabel.glyph(for: p.symbol) ?? .edict, size: 16, weight: 1.7)
                        .foregroundStyle(tint == nil ? Theme.ink : Theme.onAccent)
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.rawValue).font(Theme.serif(14.5)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(summary).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light).foregroundStyle(Theme.ink2.opacity(0.65))
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
    /// 分类页顶栏：返回总览，与一排可横滑的分类签（直接跳到别的类，不用退回去再找）。
    private func customBar(_ pane: CustomPane) -> some View {
        HStack(spacing: 10) {
            if !(hasBackBar && panelSubPage != nil) {
                Button { selectCustomPane(nil) } label: {
                    HStack(spacing: 3) { InkIcon(glyph: .chevronRight, size: 13, weight: 1.8).rotationEffect(.degrees(180)); Text("总览").font(Theme.body) }
                        .foregroundStyle(Theme.tealInk).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                Rectangle().fill(Theme.line).frame(width: 0.8, height: 18)
            }
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(CustomPane.allCases) { p in
                            Button { selectCustomPane(p) } label: {
                                Text(p.rawValue).font(Theme.label).foregroundStyle(p == pane ? Theme.onAccent : Theme.ink)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(p == pane ? Theme.commandSurface : Theme.paper2.opacity(0.75), in: Capsule())
                                    .overlay(Capsule().stroke(p == pane ? Theme.commandSurface : Theme.line))
                                    .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle(variant: .subtle))
                            .accessibilityAddTraits(p == pane ? .isSelected : [])
                            .id(p)
                        }
                    }
                    .padding(.vertical, 1).padding(.trailing, 8)
                }
                .clipped()
                .onAppear { reader.scrollTo(pane, anchor: .center) }
                .onChange(of: pane) { _, p in
                    withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { reader.scrollTo(p, anchor: .center) }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }
    /// 一个分类里的卡片：统一内边距与行距（与 Row / EditRow / Divider2 的 16pt 水平基线严丝合缝对齐）。
    private func paneCard<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        Group2 { VStack(alignment: .leading, spacing: 12) { content() }.padding(.horizontal, 16).padding(.vertical, 14) }.padding(.horizontal, Theme.Layout.pageInset)
    }
    private func paneNote(_ text: String) -> some View {
        Text(text).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private func customPaneBody(_ pane: CustomPane, _ info: NationInfo, _ map: WorldMap, _ state: GameState, owned: [Int], current: WorldMeta.Nation?) -> some View {
        switch pane {
        case .identity:
            paneCard {
                HStack(spacing: 10) {
                    TextField("", text: $nameText, prompt: Text(current?.name ?? "国号").foregroundColor(Theme.ink2.opacity(0.6))).paperField()
                    Button {
                        let t = nameText
                        Task { await run(success: "国号改为\(t)") { await model.editIdentity(nation, name: t, color: nil) } }
                        nameText = ""
                    } label: { Text("更名").font(Theme.body).foregroundStyle(nameText.isEmpty ? Theme.ink2 : Theme.seal).frame(width: 52, height: 40) }
                    .buttonStyle(.giltRow).disabled(nameText.isEmpty)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 8) {
                    ForEach(Self.palette, id: \.self) { hex in
                        let on = current?.color.uppercased() == hex
                        Button { GiltHaptics.shared.selection(); Task { await run(success: "国色已更改") { await model.editIdentity(nation, name: nil, color: hex) } } } label: {
                            Circle().fill(Names.color(hex)).frame(height: 30)
                                .overlay(Circle().stroke(on ? Theme.ink : Theme.line, lineWidth: on ? 2.5 : 1))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                // 自选国色：系统调色板，选好后点“用此色”。
                HStack(spacing: 10) {
                    ColorPicker("自选颜色", selection: $customColor, supportsOpacity: false).font(Theme.body).foregroundStyle(Theme.ink)
                    Button {
                        let hex = Self.hex(customColor)
                        Task { await run(success: "国色已更改") { await model.editIdentity(nation, name: nil, color: hex) } }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(customColor)
                                .frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(Theme.ink.opacity(0.28), lineWidth: 0.85))
                            Text("用此色")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Theme.wash, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 0.9))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    Text("国家旌旗纹章印记（显示于国家页卷首大印）").font(Theme.label).foregroundStyle(Theme.ink2)
                    let emblemChoices: [String] = ["龙", "鹰", "鼎", "狮", "狼", "樱", "剑", "日", "月", "莲", "凰", "聖"]
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                        ForEach(emblemChoices, id: \.self) { sym in
                            let on: Bool = (info.emblem ?? "国") == sym
                            Button {
                                GiltHaptics.shared.selection()
                                Task { await run(success: "旌旗纹章已改为「\(sym)」") { await model.nationDecree(nation, kind: "emblem:\(sym)") } }
                            } label: {
                                SealFace(text: sym, size: 30, color: on ? Theme.tealInk : Theme.ink2.opacity(0.65))
                                    .padding(3)
                                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(on ? Theme.tealInk : Color.clear, lineWidth: 1.5))
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
            }
            .onAppear { if let c = current?.color { customColor = Names.color(c) } }
            NationExtrasView(model: model, nation: nation, info: info, who: info, part: .naming, say: { flash = $0 }, reload: { await reload() })
        case .capital:
            paneCard {
                Row(label: "现今都城", value: capitalName(map, current) ?? "—").font(Theme.body).padding(.horizontal, -16)
                // 迁都在地图上点选：页面让开，玩家点本国有城池的州郡后回到这里。
                HStack(spacing: 10) {
                    Button {
                        pickProvince("点选新都城：本国有城池的州郡") { p in
                            guard owned.contains(p), map.meta.cities.contains(where: { $0.province == p }) else { say("只能迁都到本国有城池的州郡"); GameFeel.shared.notify(.error); return }
                            Task { await run(success: "迁都\(map.meta.provinces[p].name)") { await model.setCapital(nation, province: p) } }
                        }
                    } label: { paneAction("地图上选新都城", "hand.tap") }.buttonStyle(PressStyle())
                    Button { paint(nation) } label: { paneAction("绘制疆域", "paintbrush.pointed") }.buttonStyle(PressStyle())
                }
            }
            paneCard {
                PaperMenu(title: "州郡", items: [(-1, "选择本国州郡")] + owned.map { ($0, map.meta.provinces[$0].name) }, selection: $provinceChoice).padding(.horizontal, -16)
                if provinceChoice >= 0 {
                    HStack(spacing: 10) {
                        Text("人口").font(Theme.body).foregroundStyle(Theme.ink2)
                        TextField("", text: $populationText, prompt: Text("例如 50000").foregroundColor(Theme.ink2.opacity(0.6))).keyboardType(.numberPad).multilineTextAlignment(.trailing).paperField()
                        Text("人").font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                    HStack(spacing: 8) {
                        SealButton(title: "定人口", disabled: Double(populationText) == nil) {
                            let p = provinceChoice, v = Double(populationText)
                            Task { await run(success: "人口已改") { await model.editProvince(p, population: v, fortress: nil) } }
                            populationText = ""
                        }
                        SealButton(title: "筑要塞") { let p = provinceChoice; Task { await run(success: "已筑要塞") { await model.editProvince(p, population: nil, fortress: true) } } }
                        SealButton(title: "拆要塞") { let p = provinceChoice; Task { await run(success: "已拆要塞") { await model.editProvince(p, population: nil, fortress: false) } } }
                    }
                } else {
                    paneNote("选一个州郡后可改人口、筑或拆要塞。")
                }
            }
        case .treasury:
            paneCard {
                HStack {
                    Text("国库").font(Theme.body).foregroundStyle(Theme.ink)
                    Spacer()
                    TextField("", text: $goldText, prompt: Text("\(Int(info.gold))").foregroundColor(Theme.ink2.opacity(0.6)))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).paperField(width: 130)
                    Text("金").font(Theme.body).foregroundStyle(Theme.ink2)
                }
                PaperSlider(title: "国运", value: $destinyValue, range: 0...100, step: 1) { "\(Int($0))" }
                SealButton(title: "颁行") {
                    let gold = Double(goldText)
                    Task { await run(success: "国库与国运已修改") { await model.editNation(nation, gold: gold, destiny: destinyValue, polity: nil) } }
                    goldText = ""
                }
            }
            .onAppear { destinyValue = info.destiny }
        case .bonus:
            Group2 {
                VStack(spacing: 0) {
                    ForEach(Array(Self.bonuses.enumerated()), id: \.offset) { i, b in
                        EditRow(label: b.label, value: Self.percent(info.bonus?[b.key], zero: "无") + " · " + b.note) {
                            // 引擎自己的范围（Regimes.setBonus），滑条正好覆盖它（支持小国最高 +300% 强兵富国加成）。
                            let r = b.key == "income" ? "-50–300" : b.key == "growth" ? "-20–100" : b.key == "speed" ? "-50–150" : "-50–300"
                            editor = .number(NumberEdit(title: b.label + "（\(r)%）", unit: "%", value: info.bonus?[b.key] ?? 0) { v in await model.setBonus(nation, key: b.key, value: v) })
                        }
                        if i < Self.bonuses.count - 1 { Divider2() }
                    }
                }
            }
            .padding(.horizontal, 16)
            paneNote("点一项用滑条调整；加成直接改变推演里的收入、战力、人口增长与行军。").padding(.horizontal, Theme.Layout.sectionInset)
        case .polity:
            paneCard {
                paneNote("改行后国号与元首称号随之改变；改变基本政体如同革命，国库与国运受损，会先问一次。")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Self.styles, id: \.id) { s in
                        let on = s.id == (info.style ?? "")
                        Button { if !on { GiltHaptics.shared.selection(); styleConfirm = s.id } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.label).font(Theme.body).foregroundStyle(on ? Theme.onAccent : Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                                Text(s.note).font(Theme.caption).foregroundStyle(on ? Theme.onAccent.opacity(0.86) : Theme.ink2).lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
                            .background(on ? Theme.commandSurface : Theme.paper2, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(on ? Theme.tealInk : Theme.line))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            .gameDialog(
                item: $styleConfirm,
                title: { id in "改行\(Self.styles.first { $0.id == id }?.label ?? "")？" },
                message: { _ in "国号与元首称号随之改变；改变基本政体国库与国运受损。" },
                seal: "制",
                actions: { id in
                    [
                        .destructive("改行") {
                            if let s = Self.styles.first(where: { $0.id == id }) {
                                Task { await run(success: "已改行\(s.label)") { await model.setStyle(nation, style: id) } }
                            }
                        }
                    ]
                }
            )
        case .faith:
            paneCard {
                PaperMenu(title: "文化", items: Names.cultureIds.map { ($0, Names.culture[$0] ?? $0) }, selection: $cultureChoice).padding(.horizontal, -16)
                PaperMenu(title: "宗教", items: Names.religion.keys.sorted().map { ($0, Names.religion[$0] ?? $0) }, selection: $religionChoice).padding(.horizontal, -16)
                SealButton(title: "颁行", disabled: cultureChoice == info.culture && religionChoice == info.religion) {
                    let c = cultureChoice, r = religionChoice
                    Task { await run(success: "文化与宗教已更改") { await model.editNation(nation, gold: nil, destiny: nil, polity: nil, culture: c, religion: r) } }
                }
            }
            .onAppear { cultureChoice = info.culture; religionChoice = info.religion }
        case .temper:
            paneCard {
                PaperSwitch(title: "自定义好战程度", on: Binding(get: { temperSet }, set: { on in
                    temperSet = on
                    let v = temperValue
                    Task { await run { await model.setTemper(nation, on ? v : nil) } }
                })).padding(.horizontal, -16)
                if temperSet {
                    PaperSlider(title: Self.temperName(temperValue), value: $temperValue, range: 0.6...1.6, step: 0.05) { String(format: "%.2f", $0) }
                    SealButton(title: "定下国策") { let v = temperValue; Task { await run(success: "国策已定：\(Self.temperName(v))") { await model.setTemper(nation, v) } } }
                } else {
                    paneNote("现由君主性情与政体决定：\(Self.temperName(info.court?.temper ?? 1))。打开后可自己定下好战程度，影响宣战与出兵的积极程度。")
                }
            }
            .onAppear { temperValue = info.court?.temper ?? 1 }
        case .traits:
            NationExtrasView(model: model, nation: nation, info: info, who: info, part: .traits, say: { flash = $0 }, reload: { await reload() })
        case .army:
            paneCard {
                Button { placeArmy(nation) } label: { paneAction("在地图上放置新军", "plus.circle") }.buttonStyle(PressStyle())
                HStack(spacing: 10) {
                    PaperMenu(title: "征兵于", items: [(-1, "选择州郡")] + owned.map { ($0, map.meta.provinces[$0].name) }, selection: $levyProvince).padding(.horizontal, -16)
                    SealButton(title: "征兵", disabled: levyProvince < 0) {
                        let p = levyProvince
                        Task { await run(success: "已征募新军") { await model.addArmy(nation, province: p) } }
                    }
                    .frame(width: 84)
                }
            }
            NationExtrasView(model: model, nation: nation, info: info, who: info, part: .units, say: { flash = $0 }, reload: { await reload() })
        case .offices:
            NationExtrasView(model: model, nation: nation, info: info, who: info, part: .titles, say: { flash = $0 }, reload: { await reload() })
        }
    }
    /// 分类页里的主要操作（图标 + 字，等宽两格）。
    private func paneAction(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: 16, weight: 1.7)
            Text(title).font(Theme.body).lineLimit(1).minimumScaleFactor(0.8)
        }
            .foregroundStyle(Theme.ink).frame(maxWidth: .infinity).frame(height: 42)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.line, lineWidth: 0.9))
            .shadow(color: Theme.shadowSoft, radius: 0, y: 1.5)
    }

    private func powerPillarChip(_ label: String, pct: Int, color: Color, code: String) -> some View {
        Button {
            GiltHaptics.shared.selection()
            Task { await run { await model.nationDecree(nation, kind: "balancePower:\(code)") } }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Circle().fill(color).frame(width: 5.5, height: 5.5)
                    Text(label).font(Theme.sans(11.5)).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.75)
                }
                EditorialValueText("\(pct)%", size: 16, color: color == Theme.seal ? Theme.seal : Theme.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(color == Theme.seal ? Theme.seal.opacity(0.42) : Theme.line, lineWidth: 0.85))
            .shadow(color: Theme.shadowSoft, radius: 0, y: 1)
        }
        .buttonStyle(PressStyle())
    }

    private func miracleButton(title: String, note: String, glyph: InkGlyph, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            GiltHaptics.shared.selection()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    InkIcon(glyph: glyph, size: 15, weight: 1.8, accent: tint.opacity(0.24)).foregroundStyle(tint)
                    Text(title).font(Theme.label).foregroundStyle(Theme.ink)
                }
                Text(note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(tint.opacity(0.28), lineWidth: 0.8))
        }
        .buttonStyle(PressStyle())
    }
    /// 国家行为 (CultureNationActions47)：分为「邦交与条约」和「军事与博弈」两大区，层次分明。
    private func actions(_ info: NationInfo, _ map: WorldMap) -> some View {
        let lex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
        let vassal = info.overlord >= 0
        return VStack(alignment: .leading, spacing: 10) {
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("邦交与条约").font(Theme.caption).foregroundStyle(Theme.ink2)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        action("缔结盟约", "person.2.fill", Theme.ink, disabled: vassal) { target = -1; editor = .diplomacy(.alliance) }
                        action("退出同盟", "person.badge.minus", Theme.ink, disabled: info.alliance == nil) { Task { await run { await model.alliance(nation, with: -1) } } }
                        action("互不侵犯", "doc.text", Theme.ink, disabled: false) { target = -1; editor = .diplomacy(.pact) }
                        action("通商协定", "shippingbox.fill", Theme.ink, disabled: false) { target = -1; editor = .diplomacy(.trade) }
                        action("共同防御", "shield.lefthalf.filled", Theme.ink, disabled: vassal) { target = -1; editor = .diplomacy(.defense) }
                        action(lex.isRepublican ? "联姻缔约" : "王室联姻", "heart.circle", Theme.ink, disabled: false) { target = -1; editor = .diplomacy(.marriage) }
                        action("赠送金帛", "dollarsign.circle", Theme.ink, disabled: false) { target = -1; editor = .diplomacy(.gift) }
                        action("解除附庸", "link.badge.plus", Theme.ink, disabled: !vassal) { Task { await run { await model.releaseVassal(nation) } } }
                    }
                }
                .padding(.horizontal, 4).padding(.vertical, 14)
                Divider2()
                VStack(alignment: .leading, spacing: 10) {
                    Text("军事与博弈").font(Theme.caption).foregroundStyle(Theme.ink2)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        action("宣战", "flag.2.crossed", Theme.seal, disabled: vassal) { target = -1; editor = .diplomacy(.war) }
                        action("最后通牒", "flame.fill", Theme.seal, disabled: vassal) { target = -1; editor = .diplomacy(.ultimatum) }
                        action("反霸包围网", "person.3.fill", Theme.seal, disabled: vassal) { target = -1; editor = .diplomacy(.coalition) }
                        action("收为附庸", "crown", Theme.ink, disabled: vassal) { target = -1; editor = .diplomacy(.vassal) }
                        action("吞并", "map", Theme.seal, disabled: false) { target = -1; editor = .diplomacy(.annex) }
                        action("割让\(lex.adminUnit)", "rectangle.portrait.and.arrow.right", Theme.seal, disabled: false) { target = -1; cedeProvince = -1; editor = .diplomacy(.cede) }
                        action("谍报资敌", "eye.slash", Theme.ink, disabled: false) { target = -1; editor = .diplomacy(.covert) }
                        action("触发内战", "flame", Theme.seal, disabled: false) { Task { await run { await model.triggerCivilWar(nation) } } }
                        action("煽动叛乱", "flame.fill", Theme.seal, disabled: !info.alive) { Task { await run { await model.inciteRebellion(nation) } } }
                        action("绘制疆域", "paintbrush.pointed.fill", Theme.ink, disabled: false) { paint(nation) }
                    }
                }
                .padding(.horizontal, GiltTokens.Space.cardPadding).padding(.vertical, 14)
                Divider2()
                PaperSwitch(title: "自主外交\(info.worldAuto ? "" : "（全局已关闭）")", on: Binding(get: { info.auto }, set: { on in Task { await run { await model.setAutoDiplomacy(nation, on) } } }))
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            if vassal { Text("附庸国无法自主行使外交权力，需独立").font(Theme.label).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset) }
        }
    }
    private func action(_ title: String, _ icon: String, _ color: Color, disabled: Bool, _ perform: @escaping () -> Void) -> some View {
        let isHostile = (color == Theme.seal || color == Theme.danger)
        return Button {
            GiltHaptics.shared.selection()
            perform()
        } label: {
            GameActionLabel(title: title, symbol: icon).font(Theme.sans(13.5, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8).padding(.vertical, 4)
                .foregroundStyle(disabled ? Theme.ink2 : (isHostile ? Theme.seal : Theme.ink))
                .background(disabled ? Theme.wash : (isHostile ? Theme.seal.opacity(0.06) : Theme.paperLight),
                            in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                    .strokeBorder(disabled ? Theme.hairline : (isHostile ? Theme.seal.opacity(0.42) : Theme.line), lineWidth: 0.9))
                .shadow(color: disabled ? Color.clear : Theme.shadowSoft, radius: 0, y: 1.5)
        }
        .buttonStyle(PressStyle()).disabled(disabled)
    }
    private func pickSheet(_ pick: Pick, _ map: WorldMap, _ state: GameState) -> some View {
        let others = state.nations.indices.filter { $0 != nation && state.nations[$0].alive && $0 < map.meta.nations.count }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: pick.rawValue, subtitle: pick.prompt)
                Group2 {
                    NationGrid(map: map, nations: others, selection: $target).padding(14)
                    if pick == .pact || pick == .trade || pick == .defense {
                        Divider2()
                        ChipPicker(items: [(5, "五年"), (10, "十年"), (20, "二十年")], selection: $pactYears).padding(12)
                    }
                    if pick == .ultimatum {
                        Divider2()
                        ChipPicker(items: [("tribute", "索要十年岁币"), ("province", "割让边境一州"), ("vassal", "迫其称臣附庸")], selection: $ultimatumDemand).padding(12)
                    }
                    if pick == .covert {
                        Divider2()
                        ChipPicker(items: [("fundRebels", "资助敌国叛军"), ("sowDiscord", "离间朝堂世家")], selection: $covertKind).padding(12)
                    }
                    if pick == .gift {
                        Divider2()
                        HStack {
                            Text("金额").font(Theme.body).foregroundStyle(Theme.ink)
                            Spacer()
                            TextField("", text: $giftText).keyboardType(.numberPad).multilineTextAlignment(.trailing).paperField(width: 110)
                            Text("金").font(Theme.body).foregroundStyle(Theme.ink2)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    }
                    if pick == .cede {
                        Divider2()
                        PaperMenu(title: "州郡", items: [(-1, "选择本国州郡")] + state.owners.indices.filter { state.owners[$0] == nation && $0 < map.meta.provinces.count }.map { ($0, map.meta.provinces[$0].name) }, selection: $cedeProvince)
                    }
                    Divider2()
                    Button {
                        prepareDiplomacy(pick)
                    } label: {
                        GameActionLabel(title: (pick.envoyKind == nil ? "确认" : "核对") + pick.rawValue, symbol: pick.icon).font(Theme.section).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .foregroundStyle(target < 0 ? Theme.ink2 : pick.hostile ? Theme.seal : Theme.jade)
                    }
                    .buttonStyle(.giltRow).disabled(target < 0)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .sheet(item: $nationDraft) { terms in
            Group {
                if terms.kind == "war" {
                    WarCompareSheet(model: model, attacker: terms.source, defender: terms.target, onConfirm: {
                        guard nationDraft?.id == terms.id, model.worldID == terms.world,
                              model.worldEpoch == terms.epoch, let live = model.state,
                              terms.matches(live) else { nationDraft = nil; return }
                        nationDraft = nil
                        editor = nil
                        Task { @MainActor in
                            guard model.worldID == terms.world, model.worldEpoch == terms.epoch,
                                  let latest = model.state, terms.matches(latest) else { return }
                            await run { await model.declareWar(terms.source, on: terms.target) }
                        }
                    }, onCancel: { nationDraft = nil })
                } else {
                    EnvoyReview(model: model, terms: terms, selected: $nationDraft, say: { outcome in
                        editor = nil
                        flash = outcome
                        refreshNonce &+= 1
                    })
                }
            }
            .presentationDetents([.medium, .fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
    }

    private func prepareDiplomacy(_ pick: Pick) {
        let t = target, province = cedeProvince
        guard let live = model.state, live.nations.indices.contains(nation), live.nations.indices.contains(t),
              live.nations[nation].alive, live.nations[t].alive, t != nation else { return }
        if let kind = pick.envoyKind {
            nationDraft = EnvoyTerms(world: model.worldID, epoch: model.worldEpoch, source: nation, target: t,
                                     kind: kind, sourceID: live.nations[nation].id, targetID: live.nations[t].id,
                                     years: pactYears, gold: Double(giftText) ?? 0, demand: ultimatumDemand, covert: covertKind)
            return
        }
        editor = nil
        Task { await run {
            switch pick {
            case .vassal: return await model.makeVassal(t, of: nation)
            case .annex: return await model.annex(t, by: nation)
            case .coalition: return await model.formCoalition(nation, against: t)
            case .cede:
                if province < 0 { return "请选择要割让的州郡" }
                return await model.grant(province: province, to: t)
            default: return "请重新选择外交行动。"
            }
        } }
    }
    /// Runs a command; a refusal shows its reason, a success the chronicle line.
    /// Runs a state-level order; a failure says why, a success says `success` (or the newest chronicle line).
    /// 最高抉择与 AI 施政总览 + 御批朝政实录（宋版宣纸美学）。
    @ViewBuilder private func aiGovernanceSection(info: NationInfo, court: NationInfo.Court, lex: LocalizationEngine.Lexicon) -> some View {
        let autoOn = court.aiAutoGovern ?? info.autoStrategy ?? (info.globalAutoGovern ?? true)
        let profile = court.aiProfile
        let logs = court.aiCourtLog ?? []

        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("最高抉择与 AI 施政")
            Group2 {
                VStack(alignment: .leading, spacing: 12) {
                    if let profile {
                        // 1. 最高决策者抬头 + 朱砂印章性格徽标
                        HStack(alignment: .center, spacing: 10) {
                            Text(String(profile.archetype.prefix(2)))
                                .font(Theme.serif(13))
                                .foregroundStyle(Theme.goldDeep)
                                .frame(width: 34, height: 34)
                                .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.goldRim, lineWidth: 0.9))
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(profile.rulerTitle)
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.seal)
                                    Text(profile.rulerName)
                                        .font(Theme.serif(17))
                                        .foregroundStyle(Theme.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                }
                                HStack(spacing: 6) {
                                    PaperTag(text: profile.archetype, color: Theme.seal, size: 10.5)
                                    Text(autoOn ? "AI 自主施政中" : "已切换为人工亲理")
                                        .font(Theme.caption)
                                        .foregroundStyle(autoOn ? Theme.jade : Theme.ink2)
                                }
                            }
                            Spacer(minLength: 4)
                        }

                        // 2. 四维能力对齐条（武略 / 政务 / 外交 / 威望）
                        HStack(spacing: 0) {
                            aiAttrCell(label: "武略", value: profile.military)
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 28)
                            aiAttrCell(label: "政务", value: profile.administrative)
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 28)
                            aiAttrCell(label: "外交", value: profile.diplomatic)
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 28)
                            aiAttrCell(label: "威望", value: profile.charisma)
                        }
                        .padding(.vertical, 8)
                        .background(Theme.paper.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))

                        // 3. 执政性格评语
                        if !profile.summary.isEmpty {
                            Text(profile.summary)
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        // 4. 性格天赋标签 + 当前 AI 施政重心
                        if !profile.traits.isEmpty {
                            WrapLayout(spacing: 6) {
                                ForEach(profile.traits, id: \.self) { tr in
                                    PaperTag(text: tr, color: Theme.ink2, size: 10.5)
                                }
                            }
                        }
                        if !profile.priorities.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                Text("当前重心").font(Theme.caption).foregroundStyle(Theme.ink2).padding(.top, 2)
                                WrapLayout(spacing: 6) {
                                    ForEach(profile.priorities, id: \.self) { pr in
                                        Text(pr)
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.seal)
                                            .padding(.horizontal, 8).padding(.vertical, 2.5)
                                            .background(Theme.seal.opacity(0.08), in: Capsule(style: .continuous))
                                            .overlay(Capsule(style: .continuous).stroke(Theme.seal.opacity(0.28), lineWidth: 0.65))
                                    }
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            InkIcon(glyph: .crown, size: 16, weight: 1.7).foregroundStyle(Theme.seal)
                            Text("中枢由\(info.ruler?.title ?? lex.leaderTitle)\(info.ruler?.styledName ?? info.ruler?.name ?? "")统摄大政")
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 4)
                        }
                    }

                    Divider2()

                    // 5. AI 全权理政一键切换
                    PaperSwitch(
                        title: "AI 全权理政（自主决断朝议、国策、基建与军备）",
                        on: Binding(
                            get: { autoOn },
                            set: { on in
                                Task {
                                    await run(success: on ? "已开启本国 AI 全权理政" : "已切为人工亲理朝政") {
                                        await model.nationDecree(nation, kind: on ? "strategyAuto:on" : "strategyAuto:off")
                                    }
                                }
                            }
                        )
                    )
                    .padding(.horizontal, -14)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            // 6. 御批朝政实录
            if !logs.isEmpty {
                let shownLogs = showAllCourtLogs ? logs : Array(logs.prefix(6))
                HStack(alignment: .firstTextBaseline) {
                    SectionLabel("御批朝政实录（\(logs.count) 条）", inset: false)
                    Spacer()
                    if logs.count > 6 {
                        Button {
                            GiltHaptics.shared.selection()
                            withAnimation(Motion.panel) { showAllCourtLogs.toggle() }
                        } label: {
                            Text(showAllCourtLogs ? "收起实录" : "查看全部 \(logs.count) 条")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.seal)
                        }
                        .buttonStyle(.giltRow)
                    }
                }
                .padding(.horizontal, Theme.Layout.sectionInset)

                Group2 {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(shownLogs.enumerated()), id: \.element.id) { idx, entry in
                            let tone = Self.courtLogCategoryColor(entry.category)
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .center, spacing: 7) {
                                    PaperTag(text: entry.category, color: tone, size: 10.5)
                                    Text(entry.title)
                                        .font(Theme.body)
                                        .foregroundStyle(Theme.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                    Spacer(minLength: 4)
                                    Text(entry.yearText)
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink2)
                                        .monospacedDigit()
                                }
                                Text(entry.detail)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .lineSpacing(2.5)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !entry.decisionMaker.isEmpty {
                                    Text("裁断 · \(entry.decisionMaker)")
                                        .font(Theme.sans(11))
                                        .foregroundStyle(Theme.ink2.opacity(0.82))
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            if idx < shownLogs.count - 1 { Divider2() }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }

    private func aiAttrCell(label: String, value: Int) -> some View {
        VStack(spacing: 2) {
            Text(label).font(Theme.caption).foregroundStyle(Theme.ink2)
            Text("\(value)")
                .font(Theme.serif(16.5))
                .foregroundStyle(value >= 75 ? Theme.seal : value >= 55 ? Theme.ink : Theme.ink2)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    private static func courtLogCategoryColor(_ category: String) -> Color {
        switch category {
        case "抉择", "诏令", "军备": return Theme.seal
        case "工程", "基建", "科技": return Theme.jade
        default: return Theme.ink2
        }
    }

    /// 只看当前显示的页签，离开定制时记住的分类不能接管其它页的返回动作。
    private enum DisplayedSection: Equatable {
        case tab(Tab), overview(OverviewSub), govern(String), custom(CustomPane)
    }

    private func displayedSection(canCustomize: Bool) -> DisplayedSection {
        guard focus == nil else { return .tab(tab) }
        if tab == .overview, let overviewSub { return .overview(overviewSub) }
        if tab == .govern {
            if governSub == "custom", canCustomize, let customPane { return .custom(customPane) }
            return .govern(governSub)
        }
        return .tab(tab)
    }

    private func attachSubPageBar(_ section: DisplayedSection) {
        let panel: Panel
        switch focus {
        case .people: panel = .people(nation)
        case .wars: panel = .nationWars(nation)
        case .talks: panel = .nationTalks(nation)
        case nil: panel = .nation(nation)
        }
        panelSubPage?.attach(owner: subPageOwner, panelID: panel.id)
        syncSubPageBar(section)
    }

    private func syncSubPageBar(_ section: DisplayedSection) {
        guard let bar = panelSubPage else { return }
        let currentTab = $tab
        switch section {
        case .overview(let sub):
            let current = $overviewSub
            bar.set(owner: subPageOwner, parentTitle: "概览", title: sub.title) {
                guard currentTab.wrappedValue == .overview, current.wrappedValue == sub else { return }
                withAnimation(Motion.tap) { current.wrappedValue = nil }
            }
        case .custom(let pane):
            let category = $governSub
            let current = $customPane
            bar.set(owner: subPageOwner, parentTitle: "定制总览", title: pane.rawValue) {
                guard currentTab.wrappedValue == .govern, category.wrappedValue == "custom",
                      current.wrappedValue == pane else { return }
                withAnimation(Motion.fade) { current.wrappedValue = nil }
            }
        case .tab, .govern:
            bar.set(owner: subPageOwner)
        }
    }

    private func run(success: String? = nil, _ command: () async -> String?) async {
        if let reason = await command() { flash = reason; GameFeel.shared.notify(.error) }
        else { flash = success ?? model.state?.events.last?.text ?? "已执行"; GameFeel.shared.notify(.success) }
        refreshNonce &+= 1
    }
}

/// 国家页分类: five editorial underline tabs with polity-aware second tab title (朝政 / 议政 / 国政 / 国务 / 军政 / 教政 / 部政).
struct NationTabs: View {
    @Binding var tab: NationSheet.Tab
    var courtTitle: String = "朝政"
    var body: some View {
        ChipPicker(items: NationSheet.Tab.allCases.map { t in (t, t == .court ? courtTitle : t.rawValue) }, selection: $tab)
            .padding(.horizontal, Theme.Layout.pageInset)
    }
}

extension NationSheet {
    /// 国家加成: what each one changes in the rules.
    static let bonuses: [(key: String, label: String, note: String)] = [
        ("income", "财政加成", "每月国库增收"), ("attack", "进攻加成", "军队伤害"), ("defense", "防守加成", "承受伤害减少"),
        ("growth", "人口增长", "每年州郡人口"), ("speed", "行军速度", "全国军队"),
    ]
    static func percent(_ v: Double?, zero: String = "") -> String {
        guard let v, v != 0 else { return zero.isEmpty ? "" : zero }
        return (zero.isEmpty ? "（" : "") + (v > 0 ? "+" : "") + "\(Int(v))%" + (zero.isEmpty ? "）" : "")
    }
}
