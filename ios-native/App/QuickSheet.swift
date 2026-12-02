import SwiftUI
import LieguojiCore

/// 长按地图的快捷面板: everything a player can do to one province, on one page.
struct ProvinceQuickSheet: View {
    @ObservedObject var model: GameModel
    let province: Int
    var openProvince: () -> Void = {}
    var openNation: (Int) -> Void = { _ in }
    var openArmy: (Int) -> Void = { _ in }
    var close: () -> Void = {}

    private struct Choice: Identifiable { let id = UUID(); let title: String; let items: [(String, () -> Void)] }
    private enum NationAction: Identifiable { case army, grant, region, war, restore, annex, vassal, ally; var id: Int { hashValue } }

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
    /// 分类（记住上次停的那一类）。
    enum QuickTab: String, CaseIterable { case army = "军队", land = "疆域", revolt = "叛乱", people = "民生", culture = "文化", disaster = "天灾", nation = "国家" }
    @AppStorage("quick.tab") private var tabRaw = QuickTab.army.rawValue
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
    /// A rising or a restoration is best seen on the map: the page gets out of the way.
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
            let isCapital = nation.map { map.meta.cities.indices.contains($0.capital) && map.meta.cities[$0.capital].province == province } ?? false
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 极简古籍风顶栏：与国家/州郡页统一 20pt 左右留白 + 真实篆印 + 1px 淡墨分割线
                    HStack(alignment: .center, spacing: 12) {
                        SealFace(text: "令", size: 38, color: Theme.seal)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 7) {
                                if let nation {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(Names.color(nation.color))
                                        .frame(width: 4, height: 18)
                                }
                                Text(p.name)
                                    .font(Theme.serif(22))
                                    .tracking(1.0)
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                            }
                            Text([nation?.name, isCapital ? "都城" : nil, "\(here.count) 支军队"].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    .padding(.top, 18)

                    EditorialDivider()
                        .padding(.horizontal, Theme.Layout.pageInset)

                    // 与国家页/史记页 1:1 对齐的朱砂下划线书签栏
                    EditorialTabStrip(
                        items: QuickTab.allCases.map { ($0, $0.rawValue) },
                        selection: Binding(get: { tab }, set: { GameFeel.shared.tap(); tabRaw = $0.rawValue })
                    )
                    .padding(.horizontal, Theme.Layout.pageInset)

                    Group {
                    switch tab {
                    case .army:
                    section("放置军队") {
                        HStack(spacing: 10) {
                            Glyph.icon("军队", size: 15)
                            Text(armyNation >= 0 && map.meta.nations.indices.contains(armyNation) ? map.meta.nations[armyNation].name : nation?.name ?? "—")
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Spacer()
                            EditorialTactileButton(title: "换国家", icon: .swap, compact: true) { target = -1; picking = .army }
                        }
                        slider("数量", value: Binding(get: { Double(count) }, set: { count = Int($0) }), 1...30, text: "\(count) 支")
                        tiles {
                            tile("放下军队", "shield.lefthalf.filled") {
                                let n = armyNation >= 0 ? armyNation : owner, c = count
                                Task {
                                    let e = await model.addArmy(n, province: province, count: c)
                                    if e == nil { model.playMuster(nation: n, province: province, count: c) }
                                    report(e, "\(c) 支军队已集结")
                                }
                            }
                            tile("遣散本州军队", "xmark.shield", destructive: true) { confirm = Confirm(title: "遣散\(p.name)的全部军队？", verb: "遣散") { act("本州军队已遣散") { await model.clearArmies(province) } } }
                            tile("连续放置", "hand.draw") {
                                model.controller.placeCount = count
                                model.controller.placingArmy = true
                                model.controller.paintNation = armyNation >= 0 ? armyNation : owner
                                close()
                            }
                        }
                    }
                    section("军令") {
                        let own = state.armies.indices.filter { state.armies[$0].nation == owner }
                        tiles {
                            tile("全军来援", "arrow.down.to.line") {
                                Task { let out = await model.rts(armies: own, to: province, defend: false); report(out.ok ? nil : out.reason, "\(own.count) 支军队开赴\(p.name)"); if out.ok { close() } }
                            }
                            tile("全军固守", "shield") {
                                Task { let out = await model.rts(armies: own, to: province, defend: true); report(out.ok ? nil : out.reason, "\(own.count) 支军队奉命固守"); if out.ok { close() } }
                            }
                            tile("本州军队", "list.bullet") {
                                let list = state.armies.enumerated().filter { $0.element.province == province }
                                choice = Choice(title: "\(p.name)的军队", items: list.map { i, a in ("\(a.name) · \(Names.wan(a.troops))", { openArmy(i) }) })
                            }
                        }
                    }
                    case .land:
                    section("疆域") {
                        tiles {
                            tile("划入他国", "paintbrush.pointed") { target = -1; picking = .grant }
                            tile("连片划入", "square.dashed") { target = -1; picking = .region }
                            tile("定为都城", "star") { act("已迁都\(p.name)") { await model.setCapital(owner, province: province) } }
                            tile("和平立国", "leaf") { act("新国已立") { await model.foundNation(province, war: false) } }
                            tile("举兵立国", "flag.2.crossed", destructive: true) { confirm = Confirm(title: "在\(p.name)举兵立国？", verb: "举兵") { act("新国已立") { await model.foundNation(province, war: true) } } }
                            tile(info?.kinds.contains { $0.0 == "要塞" } == true ? "拆除要塞" : "筑要塞", "building.columns") {
                                let on = info?.kinds.contains { $0.0 == "要塞" } != true
                                act(on ? "要塞已筑" : "要塞已拆") { await model.editProvince(province, population: nil, fortress: on) }
                            }
                            tile("定为圣地", "sparkles") { act("已定为圣地") { await model.setHolyProvince(province) } }
                            tile("城防锁定 +", "lock.shield") { defense = min(10, defense + 1); let d = defense; act("城防锁定为 \(d)") { await model.edit("setProvinceDefense", ["province": province, "level": d]) } }
                            tile("城防自动", "lock.open") { defense = 1; act("城防恢复自动") { await model.edit("setProvinceDefense", ["province": province, "level": NSNull()]) } }
                            tile("人口锁定", "lock") { act("人口已锁定") { await model.edit("lockPopulation", ["province": province, "lock": 1]) } }
                            tile("人口解锁", "lock.open.display") { act("人口已解锁") { await model.edit("lockPopulation", ["province": province, "lock": 0]) } }
                        }
                    }
                    case .revolt:
                    let isModernEra = ["ww1", "ww2", "modern"].contains(state.historicalEra ?? "")
                    section(isModernEra ? "起义与独立" : "叛乱与复国") {
                        slider("波及州数", value: Binding(get: { Double(size) }, set: { size = Int($0) }), 1...40, text: "\(size) 州")
                        tiles {
                            tile(isModernEra ? "民众抗争" : "农民起义", "flame", destructive: true) { rise("peasant") }
                            tile(isModernEra ? "军政兵变" : "军阀割据", "person.badge.shield.checkmark", destructive: true) { rise("warlord") }
                            if !isModernEra {
                                tile("宗教起义", "moon.stars", destructive: true) { rise("holy") }
                            }
                            tile(isModernEra ? "独立运动" : "藩镇独立", "flag", destructive: true) { rise("secession") }
                            tile("旧邦复国", "arrow.uturn.backward.circle") { target = -1; picking = .restore }
                            tile("随机起事", "dice") { rise(nil) }
                            tile("全国煽动", "megaphone", destructive: true) { confirm = Confirm(title: "在\(nation?.name ?? "该国")全国煽动叛乱？", verb: "煽动") { act("叛乱已煽动") { await model.inciteRebellion(owner) } } }
                        }
                    }
                    case .people:
                    section("民生") {
                        slider("人口", value: $population, 10_000...20_000_000, step: 10_000, text: Names.wan(Int(population)))
                        slider("存粮", value: $grain, 0...20_000_000, step: 10_000, text: Names.wan(Int(grain)))
                        tiles {
                            tile("应用人口存粮", "checkmark.seal") {
                                let a = population, b = grain
                                act("民生已修改") {
                                    if let e = await model.editProvince(province, population: a, fortress: nil) { return e }
                                    return await model.setProvinceGrain(province, grain: b)
                                }
                            }
                            tile("更换特产", "leaf.circle") {
                                var items = Array(Trade.goods.enumerated()).map { i, n in option(n, "特产改为\(n)") { await model.setSpecialty(province, i) } }
                                items.append(option("恢复本地特产", "已恢复本地特产") { await model.setSpecialty(province, nil) })
                                choice = Choice(title: "特产", items: items)
                            }
                        }
                    }
                    case .culture:
                    section("文化与信仰") {
                        tiles {
                            tile("更改文化", "text.book.closed") {
                                choice = Choice(title: "本地文化", items: Names.culture.keys.sorted().map { k in option(Names.culture[k] ?? k, "本地文化已更改") { await model.setCityCulture(province, k) } })
                            }
                            tile("更改信仰", "hands.sparkles") {
                                choice = Choice(title: "本地信仰", items: Names.religion.keys.filter { $0 != "none" }.sorted().map { k in option(Names.religion[k] ?? k, "本地信仰已更改") { await model.setProvinceFaith(province, religion: k) } })
                            }
                        }
                    }
                    case .disaster:
                    section("天灾") {
                        tiles {
                            tile("降下瘟疫", "allergens", destructive: true) { act("瘟疫已降") { await model.provinceDisaster(province, kind: "plague") } }
                            tile("降下饥荒", "drop.degreesign.slash", destructive: true) { act("饥荒已降") { await model.provinceDisaster(province, kind: "famine") } }
                            tile("平息灾情", "cross.case") { act("灾情已平") { await model.provinceDisaster(province, kind: nil) } }
                        }
                    }
                    case .nation:
                    if owner >= 0, let nation {
                        section("所属国家 · \(nation.name)") {
                            tiles {
                                tile("国家详情", "building.columns") { openNation(owner) }
                                tile("州郡详情", "map") { openProvince() }
                                tile("向他国宣战", "flag.2.crossed", destructive: true) { target = -1; picking = .war }
                                tile("停止全部战争", "hand.raised") {
                                    let wars = state.wars.filter { $0.attacker == owner || $0.defender == owner }
                                    Task {
                                        var failed: String?
                                        for w in wars { if let e = await model.makePeace(w.attacker, w.defender) { failed = e } }
                                        report(wars.isEmpty ? "该国没有战争" : failed, "已停战 \(wars.count) 场")
                                    }
                                }
                                tile("与他国结盟", "link") { target = -1; picking = .ally }
                                tile("退出同盟", "person.2.slash", destructive: true) { confirm = Confirm(title: "\(nation.name)退出同盟？", verb: "退出") { act("已退出同盟") { await model.leaveAlliance(owner) } } }
                                tile("归附他国", "person.2") { target = -1; picking = .vassal }
                                tile("被他国吞并", "arrow.triangle.merge", destructive: true) { target = -1; picking = .annex }
                                tile("更改政体", "building.2") {
                                    let isModern = ["ww1", "ww2", "modern"].contains(state.historicalEra ?? "")
                                    let ancientOnly: Set<String> = ["feudal", "shogunate", "khanate", "chiefdom", "tribal", "order", "principality", "citystate", "caliphate", "papacy", "lamaism", "elective", "sultanate"]
                                    let allowedStyles = isModern ? Regimes.styles.filter { !ancientOnly.contains($0.id) } : Regimes.styles
                                    choice = Choice(title: "政体", items: allowedStyles.map { s in option(s.label, "政体改为\(s.label)") { await model.setStyle(owner, style: s.id) } })
                                }
                                tile("颁行制度", "scroll") {
                                    let isModern = ["ww1", "ww2", "modern"].contains(state.historicalEra ?? "")
                                    let ancientReforms: Set<String> = ["keju", "fubing", "juntian", "tuntian", "heqin", "fengjian"]
                                    let allowedReforms = isModern ? Regimes.reforms.filter { !ancientReforms.contains($0.id) } : Regimes.reforms
                                    choice = Choice(title: "颁行制度", items: allowedReforms.map { f in option("\(f.name)（\(f.text)）", "已颁行\(f.name)") { await model.setReform(owner, reform: f.id, on: true) } })
                                }
                                tile("和平主义", "leaf") { act("该国转趋和平") { await model.setTemper(owner, 0.6) } }
                                tile("穷兵黩武", "bolt", destructive: true) { act("该国转趋好战") { await model.setTemper(owner, 1.6) } }
                                tile("强兵 +150%", "bolt.shield") { act("该国攻守均 +150%（以小博大）") {
                                    if let e = await model.setBonus(owner, key: "attack", value: 150) { return e }
                                    return await model.setBonus(owner, key: "defense", value: 150)
                                } }
                                tile("广纳奇才", "person.badge.plus") { act("奇才入朝听用") { await model.nationDecree(owner, kind: "recruitTalent") } }
                                tile("敕封名将", "crown") { act("已敕封本国统帅") { await model.nationDecree(owner, kind: "promoteCommander") } }
                                tile("国库大增", "banknote") {
                                    let gold = state.nations.indices.contains(owner) ? state.nations[owner].gold : 0
                                    act("国库 +5000") { await model.editNation(owner, gold: gold + 5000, destiny: nil, polity: nil) }
                                }
                                tile("国运 +20", "sun.max") {
                                    let d = state.nations.indices.contains(owner) ? state.nations[owner].destiny : 50
                                    act("国运已提升") { await model.editNation(owner, gold: nil, destiny: min(100, d + 20), polity: nil) }
                                }
                                tile("国运 −20", "cloud.bolt", destructive: true) {
                                    let d = state.nations.indices.contains(owner) ? state.nations[owner].destiny : 50
                                    act("国运已削减") { await model.editNation(owner, gold: nil, destiny: max(0, d - 20), polity: nil) }
                                }
                            }
                        }
                    } else {
                        Text("无主之地，没有所属国家。").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, 22)
                    }
                    }
                    }
                    .id(tab)
                    .transition(.opacity.combined(with: .offset(y: 6)))
                    .animation(Motion.fade, value: tab)
                }
                .padding(.bottom, 24)
            }
            .paperToast($flash)
            .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
                Button(confirm?.verb ?? "确定", role: .destructive) { let c = confirm; confirm = nil; c?.run() }
                Button("取消", role: .cancel) { confirm = nil }
            }
            .task { await reload() }
            .sheet(item: $choice) { c in
                ScrollView {
                    VStack(spacing: 0) {
                        SheetHeader(title: c.title, seal: "择")
                        Group2 {
                            ForEach(Array(c.items.enumerated()), id: \.offset) { i, item in
                                if i > 0 { Divider2() }
                                Button { choice = nil; item.1() } label: {
                                    HStack { Text(item.0).font(Theme.section).foregroundStyle(Theme.ink); Spacer() }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.bottom, 20)
                }
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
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
                            Group2 { NationGrid(map: map, nations: pool, selection: $target) }.padding(.horizontal, 16)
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
                                case .restore:
                                    let s = size
                                    Task {
                                        let e = await model.restoreNation(province, nation: t, size: s)
                                        if let e { report(e, "") } else { GameFeel.shared.notify(.warning); close() }
                                    }
                                }
                            }
                            .padding(.horizontal, 22)
                        }
                    }
                    .padding(.bottom, 20)
                }
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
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
        }
    }
    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View { quickSection(title, content) }
    private func slider(_ title: String, value: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 1, text: String) -> some View { quickSlider(title, value: value, range, step: step, text: text) }
    private func tiles<C: View>(@ViewBuilder _ content: () -> C) -> some View { quickGrid(content) }
    private func tile(_ title: String, _ symbol: String, destructive: Bool = false, _ action: @escaping () -> Void) -> some View { quickTile(title, symbol, destructive: destructive, action) }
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
                                    .foregroundStyle(f.on ? Theme.seal : Theme.ink)
                                Text(f.name).font(Theme.serif(14.5)).foregroundStyle(f.on ? Theme.seal : Theme.ink).lineLimit(1)
                            }
                            Text(f.text).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(11).frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                        .background(f.on ? Theme.seal.opacity(0.06) : Theme.wash.opacity(0.48), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(f.on ? Theme.seal.opacity(0.32) : Theme.hairline, lineWidth: 0.65))
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }
}

/// 长按地图时指下晕开的双重水墨朱砂涟漪：外圈朱印波纹、内圈淡墨晕开与朱砂落点。
struct PressRipple: View {
    @State private var grown = false
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Theme.ink.opacity(0.18), Theme.seal.opacity(0.06), .clear], center: .center, startRadius: 0, endRadius: 48))
                .frame(width: 96, height: 96)
                .scaleEffect(grown ? 1.15 : 0.25).opacity(grown ? 0 : 0.9)
            Circle().stroke(Theme.seal, lineWidth: 2.6).frame(width: 96, height: 96)
                .scaleEffect(grown ? 1.05 : 0.22).opacity(grown ? 0 : 0.92)
            Circle().stroke(Theme.ink.opacity(0.45), lineWidth: 1.2).frame(width: 68, height: 68)
                .scaleEffect(grown ? 1.25 : 0.18).opacity(grown ? 0 : 0.75)
            Circle().fill(Theme.seal).frame(width: 8, height: 8)
                .scaleEffect(grown ? 0.3 : 1.15).opacity(grown ? 0 : 0.95)
        }
        .onAppear { withAnimation(Motion.panel) { grown = true } }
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
