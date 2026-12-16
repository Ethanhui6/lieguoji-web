import SwiftUI
import LieguojiCore

/// 生计 (the original's 民族特性): what each does to income and growth (Monthly factors).
enum Livelihood {
    static let all: [(key: String, name: String, note: String)] = [
        ("Agriculture", "农耕", "收入 +3%"), ("Nomadic", "游牧", "收入 +1%"), ("Maritime", "海洋", "收入 +4%，海战加成"),
        ("FishAndHunting", "渔猎", "收入 +2%"), ("Commercial", "商贸", "收入 +5%"), ("Other", "其他", "无加成"),
    ]
    static func name(_ key: String) -> String { all.first { $0.key == key }?.name ?? (key.isEmpty ? "—" : key) }
}

/// One state's treasury and ledger (engine financeInfo).
struct FinanceOverview: Decodable {
    let gold: Double; let net: Double; let taxes: Double; let hoard: Double; let army: Double; let battle: Double; let trade: Double
    let policy: String; let policyName: String; let record: [Double]
    var corruption: Double? = nil; var corruptionLevel: String? = nil
    var debt: Double? = nil; var interest: Double? = nil; var debtLevel: Int? = nil; var debtMonths: Double? = nil
    // v38.0.8 / v38.0.9 宏观经济四维拆账、通胀、劳力动员与海疆海峡指标
    var agriculture: Double? = nil; var industry: Double? = nil; var commerce: Double? = nil; var maritime: Double? = nil
    var straitTolls: Double? = nil; var raidingPrize: Double? = nil
    var priceIndex: Double? = nil; var purchasingPower: Double? = nil
    var mobilizationPct: Double? = nil; var workforceEff: Double? = nil
    var creditRating: String? = nil
    var industrialMode: String? = nil; var industrialModeName: String? = nil
    var seaControlPct: Int? = nil; var controlledStraits: [String]? = nil
}

/// 财政: the treasury with its two-year trend, where the month's money comes from and goes, how a
/// full or empty treasury weighs on battle, and the tax policy (a choice with real effects).
struct FinanceSection: View {
    @ObservedObject var model: GameModel
    let nation: Int; let day: Int
    var say: (String) -> Void = { _ in }
    @State private var info: FinanceOverview?
    @State private var failed = false
    @State private var attempt = 0
    var body: some View {
        Group2 {
            if let f = info {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("国库").font(Theme.label).foregroundStyle(Theme.ink2)
                        Text(Names.wan(Int(f.gold))).font(Theme.title).foregroundStyle(f.gold < 0 ? Theme.seal : Theme.ink).monospacedDigit()
                    }
                    Spacer()
                    Sparkline(values: f.record).frame(width: 120, height: 34)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                Divider2()
                if let agri = f.agriculture, let ind = f.industry, let com = f.commerce, let sea = f.maritime {
                    AlignedMetaRow(label: "农业地税", value: "+\(Int(agri).formatted()) 金", icon: .economy)
                    Divider2()
                    AlignedMetaRow(label: "工坊与工业", value: "+\(Int(ind).formatted()) 金", icon: .economy)
                    Divider2()
                    AlignedMetaRow(label: "商路与关税", value: "+\(Int(com).formatted()) 金", icon: .goods)
                    if sea > 0 || (f.seaControlPct ?? 0) > 0 {
                        Divider2()
                        let straitNote = (f.straitTolls ?? 0) > 0 ? "（含海峡税 +\(Int(f.straitTolls ?? 0))）" : ""
                        AlignedMetaRow(label: "海疆与海峡收益", value: "+\(Int(sea).formatted()) 金\(straitNote)", icon: .anchor, valueColor: Theme.jade)
                    }
                    if let inf = f.priceIndex {
                        Divider2()
                        let pp = f.purchasingPower ?? 1.0
                        AlignedMetaRow(
                            label: "物价通胀（购买力）",
                            value: "\(String(format: "%.1f", inf))%（×\(String(format: "%.2f", pp))）",
                            icon: .economy,
                            valueColor: inf >= 12 ? Theme.seal : Theme.ink
                        )
                    }
                    if let mob = f.mobilizationPct, let eff = f.workforceEff {
                        Divider2()
                        AlignedMetaRow(
                            label: "兵役占劳力（生产效率）",
                            value: "\(String(format: "%.1f", mob))%（\(Int((eff * 100).rounded()))%）",
                            icon: .military,
                            valueColor: eff < 0.85 ? Theme.seal : Theme.ink
                        )
                    }
                    if let straits = f.controlledStraits, !straits.isEmpty {
                        Divider2()
                        HStack(spacing: 8) {
                            PaperTag(text: "实控海峡", color: Theme.jade, size: 10)
                            Text(straits.joined(separator: "、") + " · 制海权 \(f.seaControlPct ?? 0)%")
                                .font(Theme.caption).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    }
                } else {
                    AlignedMetaRow(label: "土地税收", value: "+\(Int(f.taxes).formatted()) 金", icon: .economy)
                    if f.hoard < 0.999 {
                        Divider2()
                        AlignedMetaRow(label: "国库过盈（递减）", value: "×\(String(format: "%.2f", f.hoard))", icon: .economy, valueColor: Theme.seal)
                    }
                    Divider2()
                    AlignedMetaRow(label: "贸易增收", value: "+\(Int(f.trade).formatted()) 金", icon: .goods)
                }
                Divider2()
                AlignedMetaRow(label: "军费开支", value: "−\(Int(f.army).formatted()) 金", icon: .military, valueColor: f.army > f.taxes ? Theme.seal : Theme.ink)
                Divider2()
                AlignedMetaRow(
                    label: "每月净入",
                    value: (f.net - f.army >= 0 ? "+" : "") + "\(Int(f.net - f.army).formatted()) 金",
                    icon: .economy,
                    valueColor: (f.net - f.army) < 0 ? Theme.seal : Theme.jade
                )
                Divider2()
                AlignedMetaRow(label: "国库对战力", value: "×\(String(format: "%.2f", f.battle))", icon: .war, valueColor: f.battle < 1 ? Theme.seal : Theme.ink)
                Divider2()
                if let c = f.corruption {
                    // 腐化度: the original's four levels, its cost to the income, and the two orders.
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("腐化度").font(Theme.label).foregroundStyle(Theme.ink2)
                            Spacer()
                            Text("\(f.corruptionLevel ?? "") · \(Int(c))").font(Theme.body).foregroundStyle(c >= 40 ? Theme.seal : Theme.ink)
                        }
                        InkBar(fraction: min(100, c) / 100, color: c >= 65 ? Theme.seal : c >= 40 ? Theme.seal.opacity(0.65) : Theme.jade, height: 5)
                            .animation(Motion.panel, value: c)
                        Text(c > 15 ? "每月收入约 −\(Int(c / 2.5))%" + (c >= 65 ? "，国运逐月下降" : "") + "。国土越大、税越重、施政越差，腐化越深。" : "吏治清明，收入不受影响。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                        HStack(spacing: 10) {
                            Button { Task { await corruption(lower: true) } } label: { SecondaryLabel(title: "降低腐败", symbol: "checkmark.seal") }
                            Button { Task { await corruption(lower: false) } } label: { SecondaryLabel(title: "加深腐败", symbol: "exclamationmark.triangle") }
                        }
                        .buttonStyle(PressStyle())
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                }
                // 国债: what is owed, what it costs a month, how the lenders see it.
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .economy, size: 15, weight: 1.7).foregroundStyle(Theme.seal.opacity(0.8))
                        Text("国债").font(Theme.label).foregroundStyle(Theme.ink2)
                        PaperTag(text: ["信用良好", "负债尚可", "债务沉重", "濒临破产"][min(3, max(0, f.debtLevel ?? 0))], color: (f.debtLevel ?? 0) >= 2 ? Theme.seal : (f.debtLevel ?? 0) == 1 ? Theme.ink2 : Theme.jade)
                        if let rating = f.creditRating, !rating.isEmpty {
                            PaperTag(text: "评级 \(rating)", color: (rating == "D" || rating == "CCC" || rating == "B") ? Theme.seal : Theme.jade, size: 10)
                        }
                        Spacer()
                        Text(Names.wan(Int(f.debt ?? 0))).font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit().contentTransition(.numericText())
                    }
                    if (f.debt ?? 0) > 0 { Text("每月利息 \(Int(f.interest ?? 0)) 金，相当于 \(Int(f.debtMonths ?? 0)) 个月收入；超过 48 个月将国家破产。").font(Theme.caption).foregroundStyle(Theme.ink2) }
                    HStack(spacing: 10) {
                        Button { Task { await debt(borrow: true) } } label: { SecondaryLabel(title: "举债一年岁入", symbol: "arrow.down.circle") }
                        Button { Task { await debt(borrow: false) } } label: { SecondaryLabel(title: "偿还国债", symbol: "arrow.up.circle") }
                    }
                    .buttonStyle(PressStyle())
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    Text("税制").font(Theme.label).foregroundStyle(Theme.ink2)
                    ChipPicker(items: Self.policies.map { ($0.0, $0.1) }, selection: Binding(get: { f.policy }, set: { v in choose(v) }))
                    Text(Self.policies.first { $0.0 == f.policy }?.2 ?? "").font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    Text("工业与动员体制").font(Theme.label).foregroundStyle(Theme.ink2)
                    ChipPicker(
                        items: Self.industrialModes.map { ($0.0, $0.1) },
                        selection: Binding(get: { f.industrialMode ?? "balanced" }, set: { v in chooseIndustrial(v) })
                    )
                    Text(Self.industrialModes.first { $0.0 == (f.industrialMode ?? "balanced") }?.2 ?? "")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            } else {
                PanelPending(failed: failed) { attempt += 1 }
            }
        }
        .padding(.horizontal, 16)
        .task(id: "\(nation)-\(day / 30)-\(attempt)") { info = await model.financeInfo(nation); failed = info == nil }
    }
    @State private var note: String?
    private func corruption(lower: Bool) async {
        let before = Int(info?.corruption ?? 0), refused = await model.changeCorruption(nation, lower: lower)
        info = await model.financeInfo(nation)
        say(refused ?? (lower ? "整肃吏治：腐化度 \(before) → \(Int(info?.corruption ?? 0))" : "腐化度 \(before) → \(Int(info?.corruption ?? 0))"))
        GameFeel.shared.notify(refused == nil ? .success : .error)
    }
    private func debt(borrow: Bool) async {
        let before = Int(info?.debt ?? 0), refused = await model.changeDebt(nation, borrow: borrow)
        info = await model.financeInfo(nation)
        say(refused ?? "国债 \(Names.wan(before)) → \(Names.wan(Int(info?.debt ?? 0)))")
        GameFeel.shared.notify(refused == nil ? .success : .error)
    }
    /// Sets the tax policy, then reloads the ledger.
    private func choose(_ policy: String) {
        Task { await apply(policy) }
    }
    private func apply(_ policy: String) async {
        let refused = await model.setTax(nation, policy)
        info = await model.financeInfo(nation)
        say(refused ?? "税制改为\(Self.policies.first { $0.0 == policy }?.1 ?? "")")
        GameFeel.shared.notify(refused == nil ? .success : .error)
    }
    static let policies = [("light", "轻徭薄赋", "收入 −20%，国运每月 +0.1，人口增长加快"), ("normal", "常税", "均衡征收，物价平稳"), ("heavy", "重税", "收入 +30%，国运每月 −0.15，通胀与民怨缓慢上升")]
    static let industrialModes = [
        ("civilian", "民生建设", "农业商贸 +18%，物价缓降，适合和平休养"),
        ("balanced", "农工并重", "农工商均衡发展，通胀与军费维持常态"),
        ("war", "战时工业", "工业 +25%、军费 −12%，民用商税 −12%，通胀缓慢抬升"),
        ("total", "全面总动员", "倾国备战军费 −22%，民用 −28% 且劳力与通胀承压"),
    ]
    private func chooseIndustrial(_ modeKey: String) {
        Task {
            let refused = await model.setIndustrialMode(nation, modeKey)
            info = await model.financeInfo(nation)
            say(refused ?? "工业体制切换为「\(Self.industrialModes.first { $0.0 == modeKey }?.1 ?? modeKey)」")
            GameFeel.shared.notify(refused == nil ? .success : .error)
        }
    }
    private func line(_ label: String, _ value: String, warn: Bool = false, strong: Bool = false) -> some View {
        HStack {
            Text(label).font(Theme.body).foregroundStyle(Theme.ink2)
            Spacer()
            Text(value).font((strong ? Theme.section : Theme.body)).foregroundStyle(warn ? Theme.seal : Theme.ink).monospacedDigit()
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
    }
}

/// A small ink line of values (the treasury's last two years).
struct Sparkline: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            if values.count >= 2, let lo = values.min(), let hi = values.max() {
                let span = max(1, hi - lo)
                Path { p in
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(values.count - 1), y: g.size.height * (1 - CGFloat((v - lo) / span)))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                .stroke((values.last ?? 0) >= (values.first ?? 0) ? Theme.jade : Theme.seal, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            } else {
                Text("记录中").font(Theme.caption).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// One state's specialties and trade (engine tradeInfo).
struct TradeOverview: Decodable {
    struct Good: Decodable {
        let name: String
        let provinces: Int
        var tier: String? = nil
        var effect: String? = nil
        var monopoly: Bool? = nil
    }
    struct Partner: Decodable {
        let nation: Int
        let goods: [String]
        var treaty: Bool? = nil
    }
    struct PhysicalRoute: Decodable {
        let partnerName: String
        let kind: String
        let origin: String
        let destination: String
        let goods: [String]
        let netValue: Double
        var straitTolls: Double? = nil
        var raidedLoss: Double? = nil
        var straits: [String]? = nil
        var status: String? = nil
    }
    let goods: [Good]; let partners: [Partner]; let rate: Double; let income: Double
    var bonusSummary: String? = nil
    var monopolies: [String]? = nil
    var straitTolls: Double? = nil
    var raidingPrize: Double? = nil
    var raidedLoss: Double? = nil
    var routes: [PhysicalRoute]? = nil
}

/// 特产与贸易: 分级物产（民生/战略/珍品）、垄断红利、实质国力加成与商约往来。
struct TradeSection: View {
    @ObservedObject var model: GameModel
    let map: WorldMap; let nation: Int; let day: Int
    @State private var info: TradeOverview?
    @State private var failed = false
    @State private var attempt = 0
    private func tierColor(_ tier: String?) -> Color {
        switch tier {
        case "珍品": return Theme.goldDeep
        case "战略": return Theme.seal
        default: return Theme.jade
        }
    }
    var body: some View {
        Group2 {
            if let info {
                AlignedMetaRow(
                    label: "贸易增收",
                    value: "每月 +\(Int(info.income).formatted()) 金（+\(String(format: "%.1f", info.rate))%）",
                    icon: .goods,
                    valueColor: Theme.seal
                )
                if let summary = info.bonusSummary, !summary.isEmpty {
                    Divider2()
                    HStack(spacing: 8) {
                        PaperTag(text: "特产国力", color: Theme.jade, size: 10)
                        Text(summary).font(Theme.caption).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
                if let monos = info.monopolies, !monos.isEmpty {
                    Divider2()
                    HStack(spacing: 8) {
                        PaperTag(text: "天下垄断", color: Theme.seal, size: 10)
                        Text(monos.joined(separator: "、") + "（占天下 40%+ 产区，每项额外 +3% 商税）")
                            .font(Theme.caption).foregroundStyle(Theme.seal).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("本国物产（\(info.goods.count) 类）").font(Theme.label).foregroundStyle(Theme.ink2)
                        Spacer()
                        Text("产区").font(Theme.caption).foregroundStyle(Theme.ink2).frame(width: 44, alignment: .trailing)
                    }
                    ForEach(info.goods.prefix(10).indices, id: \.self) { i in
                        let g = info.goods[i]
                        let tone = tierColor(g.tier)
                        HStack(spacing: 8) {
                            Text(g.name).font(Theme.body).foregroundStyle(Theme.ink).frame(minWidth: 44, alignment: .leading)
                            if let tier = g.tier { PaperTag(text: tier, color: tone, size: 10) }
                            if g.monopoly == true { PaperTag(text: "垄断", color: Theme.seal, size: 10) }
                            Spacer(minLength: 4)
                            if let eff = g.effect, !eff.isEmpty {
                                Text(eff).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            Text("\(g.provinces)州").font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                if !info.partners.isEmpty {
                    Divider2()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("通商邻邦与商约伙伴").font(Theme.label).foregroundStyle(Theme.ink2).padding(.horizontal, 14).padding(.top, 8)
                        ForEach(info.partners.indices, id: \.self) { i in
                            let p = info.partners[i]
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(p.nation >= 0 && p.nation < map.meta.nations.count ? map.meta.nations[p.nation].name : "").font(Theme.body).foregroundStyle(Theme.ink)
                                if p.treaty == true { PaperTag(text: "商约", color: Theme.jade, size: 10) }
                                Spacer()
                                Text(p.goods.isEmpty ? "互通有无" : p.goods.joined(separator: "、")).font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 6)
                        }
                    }
                    .padding(.bottom, 6)
                }
                if let routes = info.routes, !routes.isEmpty {
                    Divider2()
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("实体海陆商路（\(routes.count) 条）").font(Theme.label).foregroundStyle(Theme.ink2)
                            Spacer()
                            if (info.straitTolls ?? 0) > 0 {
                                PaperTag(text: "海峡税 +\(Int(info.straitTolls ?? 0))", color: Theme.jade, size: 10)
                            }
                            if (info.raidingPrize ?? 0) > 0 {
                                PaperTag(text: "破交战利 +\(Int(info.raidingPrize ?? 0))", color: Theme.seal, size: 10)
                            }
                        }
                        ForEach(routes.indices, id: \.self) { i in
                            let rt = routes[i]
                            let isBad = (rt.status == "破交袭扰" || rt.status == "封锁断航")
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    PaperTag(text: rt.kind, color: rt.kind == "远洋海路" ? Theme.jade : Theme.ink2, size: 10)
                                    Text("\(rt.origin) ↔ \(rt.destination)（\(rt.partnerName)）")
                                        .font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.82)
                                    Spacer(minLength: 4)
                                    Text("+\(Int(rt.netValue))金").font(Theme.body).foregroundStyle(isBad ? Theme.seal : Theme.jade).monospacedDigit()
                                }
                                HStack(spacing: 6) {
                                    Text(rt.goods.joined(separator: "·")).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                    if let sts = rt.straits, !sts.isEmpty {
                                        Text("经 \(sts.joined(separator: "、"))").font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    if let st = rt.status, st != "畅通" {
                                        Text(st).font(Theme.caption).foregroundStyle(isBad ? Theme.seal : Theme.ink2)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
            } else {
                PanelPending(failed: failed) { attempt += 1 }
            }
        }
        .padding(.horizontal, 16)
        .task(id: "\(nation)-\(day / 30)-\(attempt)") { info = await model.tradeInfo(nation); failed = info == nil }
    }
}

/// 族谱: a house by generations — header summary (ruling/influence/wealth/fiefs/inheritance/rename),
/// each member with head/heir/office/spouse/parent/traits, collateral branch, and full member actions.
/// 数据与分代在 LieguojiCore.FamilyTree（宽容解码、去重、防环），此处只负责展示与操作。
struct FamilyTreeSheet: View {
    @ObservedObject var model: GameModel
    let family: String; let name: String
    /// 载入中 / 载入失败（可重试）/ 已载入。
    private enum Load { case loading, failed, loaded(FamilyTree) }
    @State private var load = Load.loading
    /// 当前浏览中的家族（可从「世家往来」跳转至联姻或敌对世家并随时返回）。
    @State private var activeFamily: String
    @State private var activeName: String
    /// 每次请求的序号：只采用最后一次请求的结果，先发后到的旧结果不覆盖新结果。
    @State private var request = 0
    /// 正在执行的成员操作：执行期间不再接受新的操作，避免连点重复婚配、重复添丁。
    @State private var busy = false
    /// 族谱操作: the member or related house whose actions are offered.
    @State private var pressMenu: PressMenu?
    @State private var flash: String?
    @State private var editing: NationInfo.Person?
    @State private var ageEdit: FamilyTree.Member?
    @State private var renamingHouse = false
    @State private var newSurname = ""

    init(model: GameModel, family: String, name: String) {
        self.model = model
        self.family = family
        self.name = name
        _activeFamily = State(initialValue: family)
        _activeName = State(initialValue: name)
    }

    private var tree: FamilyTree? { if case .loaded(let t) = load { return t }; return nil }
    private var displayTitle: String {
        if let lbl = tree?.displayLabel, !lbl.isEmpty { return lbl }
        if let s = tree?.surname, !s.isEmpty { return NamingCatalog.houseLabel(s) }
        return activeName
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if activeFamily != family {
                    Button {
                        GameFeel.shared.tap()
                        switchFamily(to: family, name: name)
                    } label: {
                        HStack(spacing: 4) {
                            InkIcon(glyph: .chevronRight, size: 12, weight: 1.8).rotationEffect(.degrees(180))
                            Text("返回\(name)").font(Theme.label)
                        }
                        .foregroundStyle(Theme.seal)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Theme.seal.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(Theme.seal.opacity(0.25), lineWidth: 0.8))
                    }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, 22).padding(.top, 12)
                }
                SheetHeader(
                    title: displayTitle,
                    subtitle: tree.map { t in
                        let realm = t.nationName.isEmpty ? "" : "\(t.nationName) · "
                        return "\(realm)本支 \(t.members.count) 人" + (t.collaterals.isEmpty ? "" : " · 旁系 \(t.collaterals.count) 人")
                    } ?? "族谱",
                    seal: "谱"
                )
                switch load {
                case .loading:
                    InkBusy(text: "载入……").frame(maxWidth: 200).frame(maxWidth: .infinity).padding(30)
                case .failed:
                    VStack(spacing: 12) {
                        Text("族谱未能载入：这一家族可能已不存在，或世界已切换。").font(Theme.body).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
                        Button { Task { await reload() } } label: {
                            Text("重试").font(Theme.body).foregroundStyle(Theme.seal).padding(.horizontal, 18).padding(.vertical, 8)
                                .overlay(Capsule().stroke(Theme.seal.opacity(0.6), lineWidth: 1))
                        }
                        .buttonStyle(PressStyle())
                    }
                    .frame(maxWidth: .infinity).padding(24)
                case .loaded(let tree) where tree.members.isEmpty && tree.collaterals.isEmpty:
                    Text("族中已无可考之人。").font(Theme.body).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity).padding(24)
                case .loaded(let tree):
                    houseSummary(tree)
                    if !tree.relations.isEmpty {
                        relationsSection(tree)
                    }
                    ForEach(tree.generations.indices, id: \.self) { g in
                        SectionLabel("第\(FamilyTree.numeral(g + 1))代")
                        let genMembers = tree.generations[g]
                        let genSet = Set(genMembers.map(\.id))
                        // 血缘成对展示：外娶/入赘配偶挂接在对应本家血脉旁，不再冒充本族同代兄弟姐妹单独占行
                        let marriedInHidden = Set(genMembers.compactMap { m -> Int? in
                            guard m.id != tree.head, !m.natalHouse.isEmpty, m.father == 0, m.mother == 0 else { return nil }
                            guard m.spouse > 0, genSet.contains(m.spouse) else { return nil }
                            return m.id
                        })
                        let primaryMembers = genMembers.filter { !marriedInHidden.contains($0.id) }
                        Group2 {
                            ForEach(primaryMembers) { m in
                                row(m, tree, showParent: g > 0)
                                if let sp = tree.spouse(of: m), marriedInHidden.contains(sp.id) {
                                    spouseCompanionRow(sp, tree)
                                }
                                if m.id != primaryMembers.last?.id { Divider2() }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    if !tree.collaterals.isEmpty {
                        SectionLabel("旁系宗亲")
                        Group2 {
                            ForEach(tree.collaterals) { m in
                                row(m, tree, showParent: false)
                                if m.id != tree.collaterals.last?.id { Divider2() }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    if !tree.events.isEmpty {
                        SectionLabel("本族纪事")
                        Group2 {
                            ForEach(Array(tree.events.prefix(8).enumerated()), id: \.offset) { idx, e in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("第 \(e.day + 1) 日").font(Theme.caption).foregroundStyle(Theme.ink2)
                                    Text(e.text).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16).padding(.vertical, 8)
                                if idx < min(tree.events.count, 8) - 1 { Divider2() }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .task(id: activeFamily) { await reload() }
        .pressMenuHost($pressMenu)
        .paperToast($flash)
        .sheet(item: $editing) { p in
            PersonEditor(person: p) { skills, traits, first, last, age in
                editing = nil
                perform {
                    let e = await model.renamePerson(p.key, first: first, last: last, age: age)
                    return (e == nil ? await model.editPerson(p.key, skills: skills, traits: traits) : e, "\(p.name)已修改")
                }
            }
            .presentationDetents([.fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        }
        .sheet(item: $ageEdit) { m in
            NumberEditSheet(title: m.name + "的局内年龄", unit: "岁", value: m.age, range: 0...110) { v in
                ageEdit = nil
                let age = Int(v.rounded())
                perform { (await model.renamePerson(m.id, first: nil, last: nil, age: age), "\(m.name)已改为\(age)岁") }
            }
            .presentationDetents([.height(370)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        }
        .sheet(isPresented: $renamingHouse) {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "修改族姓", subtitle: "本家成员姓氏随之更易", seal: "姓")
                TextField("", text: $newSurname, prompt: Text(tree?.surname ?? "族姓").foregroundColor(Theme.ink2.opacity(0.6))).paperField().padding(.horizontal, 22)
                SealButton(title: "颁行", disabled: newSurname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    let s = newSurname.trimmingCharacters(in: .whitespacesAndNewlines)
                    renamingHouse = false
                    perform { (await model.edit("editFamily", ["family": activeFamily, "surname": s, "influence": NSNull(), "strip": 0]), "族姓已改为\(s)") }
                }
                .padding(.horizontal, 22)
            }
            .padding(.bottom, 20)
            .presentationDetents([.height(270)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        }
    }
    private func switchFamily(to id: String, name: String) {
        activeFamily = id
        activeName = name
        load = .loading
    }
    /// 家族概览卡：宗室/世家地位、势力与财富、封地、朝廷恩威、女性继承开关与改族姓。
    private func houseSummary(_ tree: FamilyTree) -> some View {
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    let isModernInst = !tree.allowsFiefs && !tree.isImperialNoSurname && NamingCatalog.isInstitutionalLabel(displayTitle)
                    PaperTag(text: tree.isImperialNoSurname ? "皇室" : (tree.ruling ? (isModernInst ? "执政阵营" : "宗室") : (tree.governing ? "掌权世家" : (isModernInst ? "政治派系" : "世家"))),
                             color: (tree.ruling || tree.governing) ? Theme.seal : Theme.ink)
                    if let h = tree.headMember { Text("\(tree.isImperialNoSurname ? "当朝天皇" : (isModernInst ? "领袖" : "家主")) \(h.name)").font(Theme.label).foregroundStyle(Theme.ink).lineLimit(1) }
                    Spacer()
                    if !tree.isImperialNoSurname && !isModernInst {
                        Button {
                            newSurname = tree.surname
                            renamingHouse = true
                        } label: {
                            HStack(spacing: 3) {
                                InkIcon(glyph: .brush, size: 12, weight: 1.7)
                                Text("改族姓").font(Theme.label)
                            }
                            .foregroundStyle(Theme.seal)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Theme.sealWash, in: Capsule())
                        }
                        .buttonStyle(PressStyle()).disabled(busy)
                    }
                }
                if tree.isImperialNoSurname {
                    Text("日本皇室直系无氏姓，以宫号分枝；皇后、皇太子妃与亲王妃保有公卿／华族出身外姓。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.gold)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 12) {
                            Text("势力 \(Int(tree.influence))").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                            Text("财富 \(Int(tree.wealth))").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                            Text(tree.allowsFiefs ? "封地 \(tree.provinces.count) 州" : "无封建封地").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                        }
                        if tree.governing && !tree.ruling {
                            Text("当前为摄政／幕府实际掌权世家").font(Theme.caption).foregroundStyle(Theme.seal)
                        } else if tree.fiefCooldown > 0 {
                            Text("赐封／削藩冷却中（余 \(tree.fiefCooldown) 月）").font(Theme.caption).foregroundStyle(Theme.seal.opacity(0.85))
                        }
                    }
                    Spacer(minLength: 4)
                    if tree.influenceHistory.count >= 2 {
                        Sparkline(values: tree.influenceHistory).frame(width: 82, height: 26)
                    }
                }
                if !tree.provinces.isEmpty {
                    Text("所领：\(tree.provinces.prefix(6).joined(separator: "、"))\(tree.provinces.count > 6 ? "等" : "")")
                        .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2)
                }
                if tree.allowsFiefs, let natIdx = model.map?.meta.nations.firstIndex(where: { $0.id == tree.nationId }) {
                    HStack(spacing: 8) {
                        Button {
                            GameFeel.shared.tap()
                            perform { (await model.grantFief(natIdx, family: activeFamily), "已赐封一州封地") }
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .region, size: 13, weight: 1.8)
                                Text(tree.fiefCooldown > 0 ? "封赏冷却(\(tree.fiefCooldown)月)" : "赐封一州").font(Theme.label)
                            }
                            .foregroundStyle(Theme.jade)
                            .frame(maxWidth: .infinity).frame(height: 32)
                            .background(Theme.jade.opacity(0.09), in: Capsule())
                            .overlay(Capsule().stroke(Theme.jade.opacity(0.3)))
                        }
                        .buttonStyle(PressStyle()).disabled(busy || tree.fiefCooldown > 0)
                        if !tree.ruling && !tree.provinces.isEmpty {
                            Button {
                                GameFeel.shared.tap()
                                perform { (await model.revokeFief(natIdx, family: activeFamily), "已削藩收回封地") }
                            } label: {
                                HStack(spacing: 4) {
                                    InkIcon(glyph: .war, size: 13, weight: 1.8)
                                    Text("削藩夺地").font(Theme.label)
                                }
                                .foregroundStyle(Theme.seal)
                                .frame(maxWidth: .infinity).frame(height: 32)
                                .background(Theme.seal.opacity(0.09), in: Capsule())
                                .overlay(Capsule().stroke(Theme.seal.opacity(0.3)))
                            }
                            .buttonStyle(PressStyle()).disabled(busy)
                        }
                    }
                }
                if !tree.ruling {
                    HStack(spacing: 8) {
                        Button {
                            GameFeel.shared.tap()
                            perform { (await model.edit("houseDiplomacy", ["a": activeFamily, "b": NSNull(), "kind": "favor"]), "已赏赐安抚（势力 +40，关系 +20）") }
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .edict, size: 13, weight: 1.8)
                                Text("赏赐安抚").font(Theme.label)
                            }
                            .foregroundStyle(Theme.jade)
                            .frame(maxWidth: .infinity).frame(height: 32)
                            .background(Theme.jade.opacity(0.09), in: Capsule())
                            .overlay(Capsule().stroke(Theme.jade.opacity(0.3)))
                        }
                        .buttonStyle(PressStyle()).disabled(busy)
                        Button {
                            GameFeel.shared.tap()
                            perform { (await model.edit("houseDiplomacy", ["a": activeFamily, "b": NSNull(), "kind": "suppress"]), "已削夺权柄（势力 −60，关系 −25）") }
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .war, size: 13, weight: 1.8)
                                Text("削夺权柄").font(Theme.label)
                            }
                            .foregroundStyle(Theme.seal)
                            .frame(maxWidth: .infinity).frame(height: 32)
                            .background(Theme.seal.opacity(0.09), in: Capsule())
                            .overlay(Capsule().stroke(Theme.seal.opacity(0.3)))
                        }
                        .buttonStyle(PressStyle()).disabled(busy)
                    }
                }
                if tree.allowsFiefs || tree.ruling {
                    Divider2()
                    PaperSwitch(title: "允许女性继承（家主／王位）", on: Binding(
                        get: { tree.allowFemale },
                        set: { v in
                            perform { (await model.edit("editFamily", ["family": activeFamily, "surname": NSNull(), "influence": NSNull(), "strip": 0, "allowFemale": v ? 1 : 0]), v ? "已允许女性继承" : "已改为男系优先继承") }
                        }
                    ))
                }
            }
            .padding(14)
        }
        .padding(.horizontal, 16)
    }
    /// 世家往来：同国各世家与外邦姻亲的关系网，点任一家可撮合联姻、斡旋结好、挑拨离间或查看其族谱。
    @ViewBuilder private func relationsSection(_ tree: FamilyTree) -> some View {
        SectionLabel("世家往来")
        Group2 {
            ForEach(Array(tree.relations.enumerated()), id: \.element.id) { idx, rel in
                Button {
                    guard !busy else { return }
                    pressMenu = PressMenu(
                        title: "\(displayTitle) × \(rel.name)",
                        subtitle: "\(rel.label) · 关系 \(rel.score > 0 ? "+" : "")\(Int(rel.score))\(rel.nation.isEmpty ? "" : " · \(rel.nation)")",
                        items: [
                            PressMenuItem(title: "撮合两家联姻（关系 +25）", symbol: "heart.circle") {
                                perform { (await model.edit("marryHouses", ["a": activeFamily, "b": rel.id]), "\(displayTitle)与\(rel.name)喜结秦晋之好") }
                            },
                            PressMenuItem(title: "斡旋修好（关系 +25）", symbol: "person.2.fill") {
                                perform { (await model.edit("houseDiplomacy", ["a": activeFamily, "b": rel.id, "kind": "befriend"]), "两家关系 +25") }
                            },
                            PressMenuItem(title: "挑拨离间（关系 −30）", symbol: "flame", destructive: true) {
                                perform { (await model.edit("houseDiplomacy", ["a": activeFamily, "b": rel.id, "kind": "estrange"]), "两家关系 −30") }
                            },
                            PressMenuItem(title: "查看\(rel.name)族谱", symbol: "person.3") {
                                switchFamily(to: rel.id, name: rel.name)
                            },
                        ]
                    )
                } label: {
                    HStack(spacing: 8) {
                        Text(rel.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                        if rel.ruling { PaperTag(text: "宗室", color: Theme.seal, size: 11) }
                        if !rel.nation.isEmpty { Text(rel.nation).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1) }
                        Spacer(minLength: 4)
                        PaperTag(text: rel.label, color: Self.relationColor(rel), size: 11)
                        Text("\(rel.score > 0 ? "+" : "")\(Int(rel.score))").font(Theme.label)
                            .foregroundStyle(rel.score >= 20 ? Theme.jade : rel.score <= -20 ? Theme.seal : Theme.ink2)
                            .monospacedDigit().frame(minWidth: 30, alignment: .trailing)
                        InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.seal.opacity(busy ? 0.3 : 0.7))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                if idx < tree.relations.count - 1 { Divider2() }
            }
        }
        .padding(.horizontal, 16)
    }
    private static func relationColor(_ rel: FamilyTree.Relation) -> Color {
        if rel.married && rel.score >= 15 { return Theme.jade }
        if rel.score >= 55 { return Theme.jade }
        if rel.score >= 20 { return Theme.jade.opacity(0.85) }
        if rel.score <= -55 { return Theme.seal }
        if rel.score <= -20 { return Theme.seal.opacity(0.88) }
        return rel.married ? Theme.gold : Theme.ink2
    }
    /// 血缘树外戚配偶挂接行（以淡朱砂姻亲引导线紧贴挂于对应本家成员下方，清楚呈现出身外姓）。
    private func spouseCompanionRow(_ sp: FamilyTree.Member, _ tree: FamilyTree) -> some View {
        Button {
            if sp.alive && !busy { pressMenu = actions(sp, tree) }
        } label: {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(Theme.seal.opacity(0.32))
                    .frame(width: 2, height: 14)
                    .padding(.leading, 10)
                PhosphorIcon(glyph: .marriage, size: 12.5, weight: .light)
                    .foregroundStyle(Theme.gold)
                Text(sp.name)
                    .font(Theme.body)
                    .foregroundStyle(sp.alive ? Theme.ink : Theme.ink2.opacity(0.6))
                    .lineLimit(1)
                if !sp.natalHouse.isEmpty {
                    Text(tree.isImperialNoSurname ? "外戚 · \(NamingCatalog.houseLabel(sp.natalHouse))" : "出身 \(NamingCatalog.houseLabel(sp.natalHouse))")
                        .font(Theme.sans(11))
                        .foregroundStyle(Theme.gold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Theme.goldWash, in: Capsule())
                }
                Spacer(minLength: 4)
                Text(sp.alive ? "\(sp.female ? "女" : "男") · \(HistoryRosterLabel.age(sp.age, evidence: sp.ageEvidence))" : "已故")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Theme.paper.opacity(0.45))
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }
    private func row(_ m: FamilyTree.Member, _ tree: FamilyTree, showParent: Bool) -> some View {
        Button {
            if m.alive && !busy { pressMenu = actions(m, tree) }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(m.name).font(Theme.section).foregroundStyle(m.alive ? Theme.ink : Theme.ink2.opacity(0.6)).lineLimit(1).layoutPriority(1)
                    if m.id == tree.head {
                        Text(tree.isImperialNoSurname ? "天皇" : "家主").font(Theme.caption).foregroundStyle(Theme.seal).padding(.horizontal, 6).padding(.vertical, 1).background(Theme.sealWash, in: Capsule()).overlay(Capsule().strokeBorder(Theme.seal.opacity(0.36), lineWidth: 0.6))
                    } else if m.id == tree.heir {
                        Text(tree.isImperialNoSurname ? "皇储" : "继承人").font(Theme.caption).foregroundStyle(Theme.jade).padding(.horizontal, 6).padding(.vertical, 1).background(Theme.jadeWash, in: Capsule()).overlay(Capsule().strokeBorder(Theme.jade.opacity(0.36), lineWidth: 0.6))
                    }
                    if !m.branchTitle.isEmpty {
                        Text(m.branchTitle).font(Theme.caption).foregroundStyle(Theme.gold).padding(.horizontal, 6).padding(.vertical, 1).background(Theme.goldWash, in: Capsule())
                    } else if m.collateral {
                        Text("旁系").font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, 5).padding(.vertical, 1).overlay(Capsule().stroke(Theme.line))
                    }
                    if !m.title.isEmpty { Text(m.title).font(Theme.caption).foregroundStyle(Theme.seal).lineLimit(1) }
                    Spacer(minLength: 4)
                    if let s = tree.spouse(of: m) { Text("配 \(s.name)").font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1) }
                    Text(m.alive ? "\(m.female ? "女" : "男") · \(HistoryRosterLabel.age(m.age, evidence: m.ageEvidence))" : "已故").font(Theme.label).foregroundStyle(Theme.ink2).fixedSize()
                    if m.alive { InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.seal.opacity(busy ? 0.3 : 0.7)) }
                }
                let parentNote: String? = showParent ? tree.parent(of: m).map { "\($0.female ? "母" : "父") \($0.name)" } : nil
                let natalNote: String? = m.natalHouse.isEmpty ? nil : "出身 \(NamingCatalog.houseLabel(m.natalHouse))"
                let traitsNote: String? = m.traits.isEmpty ? nil : m.traits.prefix(3).joined(separator: "·")
                let parts = [parentNote, natalNote, traitsNote].compactMap { $0 }
                if !parts.isEmpty {
                    Text(parts.joined(separator: "  ·  ")).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }
    /// 重新读取族谱；只有最后一次请求的结果会被采用。
    private func reload() async {
        request &+= 1
        let mine = request
        if tree == nil { load = .loading }
        let t = await model.familyTree(activeFamily)
        guard mine == request, !Task.isCancelled else { return }
        load = t.map { .loaded($0) } ?? .failed
    }
    /// 族谱操作 on a living member.
    private func actions(_ m: FamilyTree.Member, _ tree: FamilyTree) -> PressMenu {
        var items = [PressMenuItem(title: "修改姓名、能力与天赋", symbol: "slider.horizontal.3") {
            editing = NationInfo.Person(id: m.id, role: m.title.isEmpty ? (m.id == tree.head ? "家主" : m.id == tree.heir ? "继承人" : "族人") : m.title, name: m.name, age: m.age, female: m.female, traits: m.traits, skills: m.skills, ageEvidence: m.ageEvidence)
        }, PressMenuItem(title: "设定年龄", symbol: "calendar") { ageEdit = m }]
        if !m.collateral && m.id != tree.head {
            items.append(PressMenuItem(title: "立为家主", symbol: "crown") { act(m, "promoteHead", "\(m.name)已立为家主") })
            if m.id != tree.heir {
                items.append(PressMenuItem(title: "指定为继承人", symbol: "person.badge.key") { act(m, "setHeir", "已指定\(m.name)为继承人") })
            }
        }
        // 配偶不在族谱里（外嫁、记录缺失）时，交给引擎判定能否添丁。
        if m.spouse == 0 || tree.spouse(of: m)?.alive == false { items.append(PressMenuItem(title: "为其婚配", symbol: "heart") { act(m, "spouse", "婚配已成") }) }
        else { items.append(PressMenuItem(title: "添一子女", symbol: "figure.and.child.holdinghands") { act(m, "child", "家添新丁") }) }
        items.append(PressMenuItem(title: "处死", symbol: "xmark.seal", destructive: true) { act(m, "kill", "\(m.name)已被处死") })
        let roleLabel = m.title.isEmpty ? (m.id == tree.head ? "家主" : m.id == tree.heir ? "继承人" : m.collateral ? "旁系" : "族人") : m.title
        let sk = m.skills.count >= 4 ? " · 魅\(Int(m.skills[0])) 军\(Int(m.skills[1])) 外\(Int(m.skills[2])) 政\(Int(m.skills[3]))" : ""
        return PressMenu(title: m.name, subtitle: "\(roleLabel) · \(m.female ? "女" : "男") \(HistoryRosterLabel.age(m.age, evidence: m.ageEvidence))\(sk)", items: items)
    }
    private func act(_ m: FamilyTree.Member, _ action: String, _ success: String) {
        perform { (await model.familyAction(m.id, action: action), success) }
    }
    /// 执行一项操作：返回（错误原因或 nil，成功提示），结束后重读族谱。
    private func perform(_ op: @escaping @MainActor () async -> (String?, String)) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            let (e, success) = await op()
            flash = e ?? success; GameFeel.shared.notify(e == nil ? .success : .error)
            await reload()
            busy = false
        }
    }
}
