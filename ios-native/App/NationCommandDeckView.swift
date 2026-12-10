import SwiftUI
import LieguojiCore

/// v38.1.8：从 3,709 行 `NationSheet` 拆出的「一屏三栏治国总台」（军政大权 / 财政商海 / 外交方略）。
/// 严格遵循 `docs/UI_DESIGN_SPEC.md` 宣纸三色与 TW-Kai 唯一字族铁律，让玩家点开任意国家 1–2 步内直达核心治国决策。
struct NationCommandDeckView: View {
    @ObservedObject var model: GameModel
    let nationIndex: Int
    let day: Int
    let warCount: Int
    let allianceName: String?
    let onSwitchTab: (String) -> Void
    let onSay: (String) -> Void

    @State private var finance: FinanceOverview?
    @State private var activeDeckTab: Int = 0
    @State private var busy = false
    @Namespace private var deckNS
    @Namespace private var taxNS
    @Namespace private var indNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let taxOptions: [(key: String, title: String)] = [
        ("light", "轻税"), ("normal", "常税"), ("heavy", "重税"),
    ]
    private let indOptions: [(key: String, title: String)] = [
        ("civilian", "民生"), ("balanced", "均衡"), ("war", "战时"), ("total", "总动员"),
    ]

    private var activeFinance: FinanceOverview? {
        finance ?? model.cachedFinanceInfo(nationIndex)
    }

    var body: some View {
        let curFinance = activeFinance
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("一屏治国总台")
                    .font(Theme.section)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                if let rating = curFinance?.creditRating, !rating.isEmpty {
                    PaperTag(
                        text: "信用 \(rating)",
                        color: (rating == "D" || rating == "CCC" || rating == "B") ? Theme.seal : Theme.jade,
                        size: 10
                    )
                }
                if let sea = curFinance?.seaControlPct, sea > 0 {
                    PaperTag(text: "制海 \(sea)%", color: Theme.jade, size: 10)
                }
            }

            HStack(spacing: 6) {
                deckButton(index: 0, title: "军政大权", glyph: .polity)
                deckButton(index: 1, title: "财政商海", glyph: .economy)
                deckButton(index: 2, title: "外交方略", glyph: .diplomacy)
            }

            Divider2()

            if activeDeckTab == 0 {
                polityMilitaryDeck
            } else if activeDeckTab == 1 {
                financeMaritimeDeck
            } else {
                diplomacyDeck
            }
        }
        .padding(12)
        .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
        )
        .padding(.horizontal, 16)
        .task(id: "\(nationIndex)-\(day / 15)") {
            if let exact = model.cachedFinanceInfo(nationIndex, maxAgeDays: 0) {
                if finance == nil { finance = exact }
                return
            }
            finance = await model.financeInfo(nationIndex)
        }
    }

    private func deckButton(index: Int, title: String, glyph: InkGlyph) -> some View {
        let active = (activeDeckTab == index)
        return Button {
            GameFeel.shared.tap()
            withAnimation(reduceMotion ? nil : Motion.tap) { activeDeckTab = index }
        } label: {
            HStack(spacing: 4) {
                InkIcon(glyph: glyph, size: 13, weight: active ? 1.9 : 1.5, filled: active)
                Text(title)
                    .font(Theme.label)
                    .lineLimit(1)
            }
            .foregroundStyle(active ? Theme.tealInk : Theme.ink2)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                        .fill(Theme.mark)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                .strokeBorder(Theme.goldRim, lineWidth: 0.95)
                        )
                        .matchedGeometryEffect(id: "deckSel", in: deckNS)
                } else {
                    RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                        .fill(Theme.paper)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                .strokeBorder(Theme.hairline, lineWidth: 0.7)
                        )
                }
            }
        }
        .buttonStyle(PressStyle())
    }

    @ViewBuilder
    private var polityMilitaryDeck: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Text("税制").font(Theme.caption).foregroundStyle(Theme.ink2).frame(width: 32, alignment: .leading)
                ForEach(taxOptions.indices, id: \.self) { i in
                    let item = taxOptions[i]
                    let on = (activeFinance?.policy == item.key)
                    quickPill(title: item.title, active: on, groupNS: taxNS, matchId: "taxSel") {
                        await applyTax(item.key, label: item.title)
                    }
                }
            }
            HStack(spacing: 5) {
                Text("工业").font(Theme.caption).foregroundStyle(Theme.ink2).frame(width: 32, alignment: .leading)
                ForEach(indOptions.indices, id: \.self) { i in
                    let item = indOptions[i]
                    let on = ((activeFinance?.industrialMode ?? "balanced") == item.key)
                    quickPill(title: item.title, active: on, groupNS: indNS, matchId: "indSel") {
                        await applyIndustrial(item.key, label: item.title)
                    }
                }
            }
            if let mob = activeFinance?.mobilizationPct, let eff = activeFinance?.workforceEff {
                let effColor = eff < 0.85 ? Theme.seal : Theme.ink2
                HStack(spacing: 4) {
                    Text("兵役占劳力").font(Theme.caption).foregroundStyle(effColor)
                    EditorialValueText(String(format: "%.1f%%", mob), size: 12.5, color: effColor)
                    Text("· 民用效率").font(Theme.caption).foregroundStyle(effColor)
                    EditorialValueText("\(Int((eff * 100).rounded()))%", size: 12.5, color: effColor)
                    Spacer(minLength: 4)
                    Button {
                        GameFeel.shared.tap()
                        onSwitchTab("military")
                    } label: {
                        Text("点兵军务 →").font(Theme.caption).foregroundStyle(Theme.tealInk)
                    }
                    .buttonStyle(.giltSubtle)
                }
            }
        }
    }

    @ViewBuilder
    private var financeMaritimeDeck: some View {
        if let f = activeFinance {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    metricChip(title: "国库", value: Names.wan(Int(f.gold)), accent: f.gold < 0 ? Theme.seal : Theme.ink)
                    let net = Int(f.net - f.army)
                    metricChip(title: "月净入", value: "\(net >= 0 ? "+" : "")\(net)", accent: net < 0 ? Theme.seal : Theme.jade)
                    let inf = f.priceIndex ?? 1.5
                    metricChip(title: "通胀", value: "\(String(format: "%.1f", inf))%", accent: inf >= 12 ? Theme.seal : Theme.ink)
                }
                HStack(spacing: 8) {
                    let agri = Int(f.agriculture ?? f.taxes)
                    let ind = Int(f.industry ?? 0)
                    let com = Int(f.commerce ?? f.trade)
                    let sea = Int(f.maritime ?? 0)
                    Text("农 +\(agri) · 工 +\(ind) · 商 +\(com) · 海 +\(sea)")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Button {
                        GameFeel.shared.tap()
                        onSwitchTab("financeTrade")
                    } label: {
                        Text("完整明账 →").font(Theme.caption).foregroundStyle(Theme.tealInk)
                    }
                    .buttonStyle(.giltSubtle)
                }
                if let straits = f.controlledStraits, !straits.isEmpty {
                    Text("实控海峡：\(straits.joined(separator: "、"))")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.jade)
                        .lineLimit(1)
                }
            }
        } else {
            Text("正在载入四维财政与海疆明细…")
                .font(Theme.caption)
                .foregroundStyle(Theme.ink2)
        }
    }

    @ViewBuilder
    private var diplomacyDeck: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                metricChip(title: "战事", value: warCount > 0 ? "\(warCount) 场交战" : "天下承平", accent: warCount > 0 ? Theme.seal : Theme.jade)
                metricChip(title: "同盟", value: allianceName ?? "独立自主", accent: Theme.ink)
            }
            HStack(spacing: 8) {
                Button {
                    GameFeel.shared.tap()
                    onSwitchTab("diplomacy")
                } label: {
                    Text("外交与和谈")
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Theme.wash, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
                .buttonStyle(PressStyle())
                Button {
                    GameFeel.shared.tap()
                    onSwitchTab("govern")
                } label: {
                    Text("国策与内政")
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Theme.wash, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    /// 金线卷首淡金浅晕 + 1pt 淡金细框 + 交互青文字次级激活态，配滑动选块反馈。
    private func quickPill(title: String, active: Bool, groupNS: Namespace.ID, matchId: String, action: @escaping () async -> Void) -> some View {
        Button {
            guard !busy && !active else { return }
            GameFeel.shared.tap()
            Task {
                busy = true
                await action()
                busy = false
            }
        } label: {
            Text(title)
                .font(Theme.caption)
                .foregroundStyle(active ? Theme.tealInk : Theme.ink2)
                .frame(maxWidth: .infinity, minHeight: 31)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: Theme.Control.cornerChip + 1, style: .continuous)
                            .fill(Theme.mark)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Control.cornerChip + 1, style: .continuous)
                                    .strokeBorder(Theme.goldRim, lineWidth: 0.95)
                            )
                            .matchedGeometryEffect(id: matchId, in: groupNS)
                    } else {
                        RoundedRectangle(cornerRadius: Theme.Control.cornerChip + 1, style: .continuous)
                            .fill(Theme.paper)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Control.cornerChip + 1, style: .continuous)
                                    .strokeBorder(Theme.hairline, lineWidth: 0.65)
                            )
                    }
                }
        }
        .buttonStyle(PressStyle())
        .animation(reduceMotion ? nil : Motion.tap, value: active)
    }

    private func metricChip(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.caption).foregroundStyle(Theme.ink2)
            EditorialValueText(value, size: 14, color: accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
    }

    private func applyTax(_ key: String, label: String) async {
        let refused = await model.setTax(nationIndex, key)
        finance = await model.financeInfo(nationIndex)
        onSay(refused ?? "税制已改为「\(label)」")
        GameFeel.shared.notify(refused == nil ? .success : .error)
    }

    private func applyIndustrial(_ key: String, label: String) async {
        let refused = await model.setIndustrialMode(nationIndex, key)
        finance = await model.financeInfo(nationIndex)
        onSay(refused ?? "工业体制已切换为「\(label)」")
        GameFeel.shared.notify(refused == nil ? .success : .error)
    }
}
