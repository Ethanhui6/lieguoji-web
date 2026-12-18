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

    private struct FinanceRequest: Equatable {
        let owner: NationPageRead.Owner
        let period: Int
        let attempt: UInt64

        func accepts(current: FinanceRequest, started: Int, finished: Int, cancelled: Bool) -> Bool {
            !cancelled && self == current && finished >= started && finished / 15 == period
        }
    }
    private var request: FinanceRequest {
        FinanceRequest(owner: model.nationReportOwner(nationIndex), period: day / 15, attempt: attempt)
    }
    @State private var attempt: UInt64 = 0
    @State private var response: (key: FinanceRequest, day: Int, value: FinanceOverview?)?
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
        guard let response, response.key == request, response.day <= day else { return nil }
        return response.value
    }

    var body: some View {
        let key = request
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

            if let response, response.key == key, response.day <= day, curFinance == nil, activeDeckTab != 2 {
                Button { attempt &+= 1 } label: {
                    Text("未能读取财政，点此重试").font(Theme.caption).foregroundStyle(Theme.tealInk)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
            }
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
        .task(id: key) {
            // Reuse this deck's verified result on scroll. The shared finance
            // preview is keyed by index only within a map revision.
            if let response, response.key == key, response.day <= day { return }
            guard !Task.isCancelled, key == request, let startedDay = model.state?.day,
                  model.state?.nations.indices.contains(nationIndex) == true, startedDay / 15 == key.period else { return }
            let fresh = await model.financeInfo(nationIndex)
            guard let receivedDay = model.state?.day,
                  key.accepts(current: request, started: startedDay, finished: receivedDay,
                              cancelled: Task.isCancelled) else { return }
            response = (key, receivedDay, fresh)
        }
    }

    private func deckButton(index: Int, title: String, glyph: InkGlyph) -> some View {
        let active = (activeDeckTab == index)
        return Button {
            guard !active else { return }
            GiltHaptics.shared.selection()
            withAnimation(reduceMotion ? nil : GiltMotion.readingChange) { activeDeckTab = index }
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
                    let on = (activeFinance?.industrialMode == item.key)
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
                        GiltHaptics.shared.selection()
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
                    let inflation = f.priceIndex.map { String(format: "%.1f%%", $0) } ?? "—"
                    metricChip(title: "通胀", value: inflation, accent: (f.priceIndex ?? 0) >= 12 ? Theme.seal : Theme.ink)
                }
                HStack(spacing: 8) {
                    Text(Self.sectorLine(f))
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Button {
                        GiltHaptics.shared.selection()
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
        } else if response?.key != request {
            Text("正在读取财政与海疆明细…")
                .font(Theme.caption)
                .foregroundStyle(Theme.ink2)
        }
    }

    static func sectorLine(_ finance: FinanceOverview) -> String {
        func value(_ raw: Double?) -> String {
            guard let raw, raw.isFinite, let number = Int(exactly: raw.rounded(.towardZero)) else { return "—" }
            return number > 0 ? "+\(number)" : String(number)
        }
        return "农 \(value(finance.agriculture)) · 工 \(value(finance.industry)) · 商 \(value(finance.commerce)) · 海 \(value(finance.maritime))"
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
                    GiltHaptics.shared.selection()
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
                    GiltHaptics.shared.selection()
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
        let key = request
        return Button {
            guard !busy, !active, key == request, activeFinance != nil else { return }
            busy = true
            GiltHaptics.shared.selection()
            Task { @MainActor in
                defer { busy = false }
                guard key == request else { return }
                await action()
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
        .disabled(activeFinance == nil || busy)
        .animation(reduceMotion ? nil : GiltMotion.readingChange, value: active)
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
        let epoch = model.worldEpoch, world = model.worldID
        let refused = await model.setTax(nationIndex, key)
        guard epoch == model.worldEpoch, world == model.worldID else { return }
        if refused == nil { attempt &+= 1 }
        onSay(refused ?? "税制已改为「\(label)」")
        GameFeel.shared.notify(refused == nil ? .success : .error)
    }

    private func applyIndustrial(_ key: String, label: String) async {
        let epoch = model.worldEpoch, world = model.worldID
        let refused = await model.setIndustrialMode(nationIndex, key)
        guard epoch == model.worldEpoch, world == model.worldID else { return }
        if refused == nil { attempt &+= 1 }
        onSay(refused ?? "工业体制已切换为「\(label)」")
        GameFeel.shared.notify(refused == nil ? .success : .error)
    }
}
