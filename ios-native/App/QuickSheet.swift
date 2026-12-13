import SwiftUI
import LieguojiCore

/// UI 2.0 州郡天命台 V2（长按快捷面板全面重构）：
/// 精装州郡状态微仪卡 + 分段选择 + 6 大专业模块 + 全强类型 Phosphor 双态图标，零字符串兜底。
struct ProvinceQuickSheet: View {
    @ObservedObject var model: GameModel
    let province: Int
    let world: SIMD2<Double>
    var openProvince: () -> Void = {}
    var openNation: (Int) -> Void = { _ in }
    var openArmy: (Int) -> Void = { _ in }
    var close: () -> Void = {}

    private struct Choice: Identifiable { let id = UUID(); let title: String; let items: [(String, () -> Void)] }
    private enum NationAction: Identifiable { case army, grant, region, war, restore, annex, vassal, ally, gift; var id: Int { hashValue } }

    @State private var info: ProvinceInfo?
    @State private var flash: String?
    @State private var count = 3
    @State private var size = 6
    @State private var population = 0.0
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
    private struct Confirm { let title: String; let verb: String; let run: () -> Void }
    @State private var confirm: Confirm?

    private func report(_ e: String?, _ ok: String) { flash = e ?? ok; GameFeel.shared.notify(e == nil ? .success : .error) }
    private func reload() async {
        info = await model.provinceInfo(province)
        if let info {
            population = max(10_000, min(20_000_000, Double(info.population)))
            grain = max(0, min(20_000_000, info.grain))
            if let defVal = info.defense, defVal.isFinite {
                defense = max(1, min(10, Int(defVal.rounded())))
            }
        }
    }
    private func act(_ ok: String, _ body: @escaping () async -> String?) {
        Task { report(await body(), ok); await reload() }
    }
    private func option(_ title: String, _ ok: String, _ body: @escaping () async -> String?) -> (String, () -> Void) { (title, { act(ok, body) }) }
    private func rise(_ kind: String?) {
        Task {
            let e = await model.greatRebellion(province, size: size, kind: kind)
            if let e { report(e, "") } else { GameFeel.shared.notify(.warning); close() }
        }
    }

    var body: some View {
        if let map = model.map, let state = model.state, map.meta.provinces.indices.contains(province) {
            let p = map.meta.provinces[province]
            let owner = state.owners.indices.contains(province) ? state.owners[province] : p.nation
            let nation = map.meta.nations.indices.contains(owner) ? map.meta.nations[owner] : nil
            let here = state.armies.filter { $0.province == province }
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

                    // 精装州郡实时状态微仪卡（一眼掌握驻军、城防、人口、存粮）
                    FolioCard(accent: nation.map { Names.color($0.color) } ?? Theme.gold, padding: 12) {
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                FolioMetricPill(label: "本州驻军", value: here.isEmpty ? "空城" : "\(here.count)军·\(Names.wan(totalTroops))", glyph: .military, tint: here.isEmpty ? Theme.ink2 : Theme.tealInk)
                                FolioMetricPill(label: "城防等级", value: "Lv.\(defense)", glyph: .fortress, tint: Theme.gold)
                            }
                            HStack(spacing: 8) {
                                FolioMetricPill(label: "户籍人口", value: Names.wan(Int(population)), glyph: .users, tint: Theme.ink)
                                FolioMetricPill(label: "地方存粮", value: Names.wan(Int(grain)), glyph: .goods, tint: Theme.jade)
                            }
                            HStack(spacing: 8) {
                                EditorialTactileButton(title: "州郡详览", icon: .region, compact: true, fullWidth: true) { openProvince() }
                                if owner >= 0 {
                                    EditorialTactileButton(title: "国政朝堂", icon: .nation, accent: true, compact: true, fullWidth: true) { openNation(owner) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)

                    // UI 2.0 弹性滑块分段器（强类型 Phosphor 图标 + 朱砂流体下划线）
                    AtlasSegmentBar(
                        items: QuickTab.allCases.map { AtlasSegmentItem(value: $0, title: $0.rawValue, glyph: $0.glyph) },
                        selection: Binding(get: { tab }, set: { tabRaw = $0.rawValue }),
                        style: .ribbonUnderline
                    )
                    .padding(.horizontal, Theme.Layout.pageInset)

                    Group {
                        switch tab {
                        case .army:
                            armySection(map: map, state: state, p: p, owner: owner, nation: nation)
                        case .land:
                            landSection(p: p, owner: owner)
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
            .paperToast($flash)
            .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
                Button(confirm?.verb ?? "确定", role: .destructive) { let c = confirm; confirm = nil; c?.run() }
                Button("取消", role: .cancel) { confirm = nil }
            }
            .task { await reload() }
            .sheet(item: $choice) { c in
                ScrollView {
                    VStack(spacing: 10) {
                        SheetHeader(title: c.title, seal: "择")
                        Group2 {
                            ForEach(Array(c.items.enumerated()), id: \.offset) { i, item in
                                if i > 0 { Divider2() }
                                Button { choice = nil; item.1() } label: {
                                    HStack { Text(item.0).font(Theme.section).foregroundStyle(Theme.ink); Spacer() }.padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }
                    .padding(.bottom, 24)
                }
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
            }
            .sheet(item: $picking) { action in
                let pool: [Int] = state.nations.indices.filter { i in
                    guard i < map.meta.nations.count else { return false }
                    switch action {
                    case .restore: return !state.nations[i].alive
                    case .army: return state.nations[i].alive
                    default: return state.nations[i].alive && i != owner
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        SheetHeader(title: Self.pickTitle(action, size), subtitle: pool.isEmpty ? "没有可选的国家" : nil, seal: "择")
                        if !pool.isEmpty {
                            Group2 { NationGrid(map: map, nations: pool, selection: $target) }.padding(.horizontal, Theme.Layout.pageInset)
                            SealButton(title: "确定", disabled: target < 0) {
                                let t = target
                                picking = nil
                                switch action {
                                case .army: armyNation = t
                                case .grant: act("已划入他国") { await model.grant(province: province, to: t) }
                                case .region: let s = size; act("\(s) 州已划入") { await model.grantRegion(province, size: s, to: t) }
                                case .annex: act("已被吞并") { await model.annex(owner, by: t) }
                                case .vassal: act("已归附") { await model.makeVassal(owner, of: t) }
                                case .ally: act("已结盟") { await model.alliance(owner, with: t) }
                                case .war: act("战端已开") { await model.declareWar(owner, on: t) }
                                case .gift: act("已馈赠 3000 金") { await model.gift(owner, to: t, gold: 3000) }
                                case .restore:
                                    let s = size
                                    Task {
                                        let e = await model.restoreNation(province, nation: t, size: s)
                                        if let e { report(e, "") } else { GameFeel.shared.notify(.warning); close() }
                                    }
                                }
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
            }
        }
    }

    // MARK: - 6 大模块内容视图

    private func orderRoster(_ snapshot: GameState, owner: Int, name: String, defend: Bool) {
        let ids = Set(snapshot.armies.lazy.filter {
            $0.nation == owner && $0.troops > 0 && $0.status != "destroyed" && !$0.id.isEmpty
        }.map(\.id))
        guard !ids.isEmpty else { report("该国没有可调遣的军团。", ""); return }
        Task { [session = model.worldID, epoch = model.worldEpoch] in
            guard model.worldID == session, model.worldEpoch == epoch, let live = model.state else { return }
            guard live.owners.indices.contains(province), live.owners[province] == owner else {
                report("本州归属已变化，请重新核对。", "")
                return
            }
            let current = live.armies.indices.filter { i in
                let a = live.armies[i]
                return ids.contains(a.id) && a.nation == owner && a.troops > 0 && a.status != "destroyed"
            }
            guard current.count == ids.count else { report("军团名册已变化，请重新核对。", ""); return }
            let result = await model.rts(armies: current, to: province, defend: defend)
            guard model.worldID == session, model.worldEpoch == epoch else { return }
            report(result.ok ? nil : result.reason, "\(current.count) 支军队" + (defend ? "奉命固守" : "开赴\(name)"))
            if result.ok { close() }
        }
    }

    @ViewBuilder
    private func armySection(map: WorldMap, state: GameState, p: WorldMeta.Province, owner: Int, nation: WorldMeta.Nation?) -> some View {
        quickSection("整军布防") {
            FolioCard(padding: 13) {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        PhosphorIcon(glyph: .flag, size: 15, weight: .light).foregroundStyle(Theme.tealInk)
                        Text(armyNation >= 0 && map.meta.nations.indices.contains(armyNation) ? map.meta.nations[armyNation].name : nation?.name ?? "—")
                            .font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                        EditorialTactileButton(title: "换归属国", icon: .swap, compact: true) { target = -1; picking = .army }
                    }
                    quickSlider("集结规模", value: Binding(get: { Double(count) }, set: { count = Int($0) }), 1...30, text: "\(count) 支")
                }
            }
            quickGrid {
                FolioActionTile(title: "放下军队", glyph: .military, tint: Theme.tealInk) {
                    let n = armyNation >= 0 ? armyNation : owner, c = count
                    Task {
                        let e = await model.addArmy(n, province: province, count: c, at: world)
                        if e == nil { model.playMuster(nation: n, province: province, count: c, at: world) }
                        report(e, "\(c) 支军队已集结")
                    }
                }
                FolioActionTile(title: "连续布兵", glyph: .brush, tint: Theme.jade) {
                    model.controller.placeCount = count
                    model.controller.placingArmy = true
                    model.controller.paintNation = armyNation >= 0 ? armyNation : owner
                    close()
                }
                FolioActionTile(title: "遣散本州", glyph: .trash, destructive: true) {
                    confirm = Confirm(title: "遣散\(p.name)的全部军队？", verb: "遣散") { act("本州军队已遣散") { await model.clearArmies(province) } }
                }
                FolioActionTile(title: "全军来援", glyph: .march, tint: Theme.tealInk) {
                    orderRoster(state, owner: owner, name: p.name, defend: false)
                }
                FolioActionTile(title: "全军固守", glyph: .fortress, tint: Theme.jade) {
                    orderRoster(state, owner: owner, name: p.name, defend: true)
                }
                FolioActionTile(title: "检阅本州", glyph: .shieldStar, tint: Theme.gold) {
                    let list = state.armies.filter { $0.province == province && $0.troops > 0 && $0.status != "destroyed" }
                    let session = model.worldID, epoch = model.worldEpoch
                    choice = Choice(title: "\(p.name)的驻军", items: list.map { a in
                        ("\(a.name) · \(Names.wan(a.troops))", {
                            guard session == model.worldID, epoch == model.worldEpoch, !a.id.isEmpty,
                                  let current = model.resolveArmy(id: a.id, fallback: nil),
                                  current.army.nation == a.nation, current.army.province == province else {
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
                quickGrid {
                    FolioActionTile(title: "军事学说", glyph: .compass, tint: Theme.gold) {
                        choice = Choice(title: "切换军事学说", items: MilitaryDoctrines.DoctrineId.allCases.map { doc in
                            let def = MilitaryDoctrines.spec(doc)
                            return option("\(def.name)（\(def.shortTag)）", "学说切换为\(def.name)") { await model.setMilitaryDoctrine(nation: owner, doctrineId: doc.rawValue) }
                        })
                    }
                    FolioActionTile(title: "强兵+150%", glyph: .lightning, tint: Theme.tealInk) {
                        act("该国攻守均 +150%") {
                            if let e = await model.setBonus(owner, key: "attack", value: 150) { return e }
                            return await model.setBonus(owner, key: "defense", value: 150)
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
    private func landSection(p: WorldMeta.Province, owner: Int) -> some View {
        quickSection("疆域划界与城建") {
            quickGrid {
                FolioActionTile(title: "划入他国", glyph: .brush, tint: Theme.ink) { target = -1; picking = .grant }
                FolioActionTile(title: "连片划入", glyph: .region, tint: Theme.ink) { target = -1; picking = .region }
                FolioActionTile(title: "定为都城", glyph: .star, tint: Theme.gold) { act("已迁都\(p.name)") { await model.setCapital(owner, province: province) } }
                FolioActionTile(title: "和平立国", glyph: .peace, tint: Theme.jade) { act("新国已立") { await model.foundNation(province, war: false) } }
                FolioActionTile(title: "举兵立国", glyph: .war, destructive: true) {
                    confirm = Confirm(title: "在\(p.name)举兵立国？", verb: "举兵") { act("新国已立") { await model.foundNation(province, war: true) } }
                }
                FolioActionTile(title: info?.kinds.contains { $0.0 == "要塞" } == true ? "拆除要塞" : "筑修要塞", glyph: .fortress, tint: Theme.gold) {
                    let on = info?.kinds.contains { $0.0 == "要塞" } != true
                    act(on ? "要塞已筑" : "要塞已拆") { await model.editProvince(province, population: nil, fortress: on) }
                }
                FolioActionTile(title: "城防 +1", glyph: .shieldStar, tint: Theme.jade) {
                    defense = min(10, defense + 1); let d = defense
                    act("城防锁定为 Lv.\(d)") { await model.edit("setProvinceDefense", ["province": province, "level": d]) }
                }
                FolioActionTile(title: "城防自动", glyph: .refresh, tint: Theme.ink2) {
                    defense = 1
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
                quickGrid {
                    FolioActionTile(title: "对外宣战", glyph: .war, destructive: true) { target = -1; picking = .war }
                    FolioActionTile(title: "全部停战", glyph: .peace, tint: Theme.jade) {
                        let wars = state.wars.filter { $0.attacker == owner || $0.defender == owner }
                        Task {
                            var failed: String?
                            for w in wars { if let e = await model.makePeace(w.attacker, w.defender) { failed = e } }
                            report(wars.isEmpty ? "该国没有战争" : failed, "已停战 \(wars.count) 场")
                        }
                    }
                    FolioActionTile(title: "缔结同盟", glyph: .alliance, tint: Theme.jade) { target = -1; picking = .ally }
                    FolioActionTile(title: "退出同盟", glyph: .close, destructive: true) {
                        confirm = Confirm(title: "\(nation.name)退出同盟？", verb: "退出") { act("已退出同盟") { await model.leaveAlliance(owner) } }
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
                        confirm = Confirm(title: "在\(nation.name)引爆全面内战？", verb: "引爆") { act("内战已爆发") { await model.triggerCivilWar(owner) } }
                    }
                    FolioActionTile(title: "转趋和平", glyph: .peace, tint: Theme.jade) { act("该国转趋和平") { await model.setTemper(owner, 0.6) } }
                    FolioActionTile(title: "穷兵黩武", glyph: .lightning, destructive: true) { act("该国转趋好战") { await model.setTemper(owner, 1.6) } }
                    FolioActionTile(title: "进入国政", glyph: .nation, tint: Theme.tealInk) { openNation(owner) }
                }
            }
        } else {
            FolioCard { Text("无主之地，尚无所属国家。可前往「疆域」页先和平立国或划归列国。").font(Theme.body).foregroundStyle(Theme.ink2) }
                .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    @ViewBuilder
    private func revoltSection(nation: WorldMeta.Nation?, owner: Int, isModernEra: Bool) -> some View {
        quickSection(isModernEra ? "起义与独立浪潮" : "叛乱与旧邦复国") {
            FolioCard(padding: 13) {
                quickSlider("波及州数", value: Binding(get: { Double(size) }, set: { size = Int($0) }), 1...40, text: "\(size) 州")
            }
            quickGrid {
                FolioActionTile(title: isModernEra ? "民众抗争" : "农民起义", glyph: .fire, destructive: true) { rise("peasant") }
                FolioActionTile(title: isModernEra ? "军政兵变" : "军阀割据", glyph: .military, destructive: true) { rise("warlord") }
                if !isModernEra {
                    FolioActionTile(title: "宗教起义", glyph: .religion, destructive: true) { rise("holy") }
                }
                FolioActionTile(title: isModernEra ? "独立运动" : "藩镇独立", glyph: .flag, destructive: true) { rise("secession") }
                FolioActionTile(title: "旧邦复国", glyph: .refresh, tint: Theme.gold) { target = -1; picking = .restore }
                FolioActionTile(title: "随机起事", glyph: .magicWand, tint: Theme.ink) { rise(nil) }
                FolioActionTile(title: "全国煽动", glyph: .warning, destructive: true) {
                    confirm = Confirm(title: "在\(nation?.name ?? "该国")全国煽动叛乱？", verb: "煽动") { act("叛乱已煽动") { await model.inciteRebellion(owner) } }
                }
            }
        }
    }

    @ViewBuilder
    private func peopleSection(state: GameState, owner: Int) -> some View {
        quickSection("民生、风物与文教") {
            FolioCard(padding: 13) {
                VStack(spacing: 10) {
                    quickSlider("人口", value: $population, 10_000...20_000_000, step: 10_000, text: Names.wan(Int(population)))
                    quickSlider("存粮", value: $grain, 0...20_000_000, step: 10_000, text: Names.wan(Int(grain)))
                }
            }
            quickGrid {
                FolioActionTile(title: "应用民生", glyph: .sealCheck, tint: Theme.jade) {
                    let a = population, b = grain
                    act("民生已修改") {
                        if let e = await model.editProvince(province, population: a, fortress: nil) { return e }
                        return await model.setProvinceGrain(province, grain: b)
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
            quickGrid {
                FolioActionTile(title: "降下瘟疫", glyph: .warning, destructive: true) { act("瘟疫已降") { await model.provinceDisaster(province, kind: "plague") } }
                FolioActionTile(title: "降下饥荒", glyph: .cloudRain, destructive: true) { act("饥荒已降") { await model.provinceDisaster(province, kind: "famine") } }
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
        case .region: return "连片 \(size) 州划入哪国"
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
