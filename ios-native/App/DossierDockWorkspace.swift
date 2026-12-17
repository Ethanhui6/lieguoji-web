import SwiftUI
import LieguojiCore

/// v38.5.3（Phase 4.4）新中式「卷宗与竖签」多对象工作台（吸收并超越 FMS v2 2026.11.18）：
/// 严格遵循 `docs/UI_DESIGN_SPEC.md` 全部 10 条铁律：
/// - 唯一字体：`Theme.serif` / `Theme.body` / `Theme.label` / `Theme.caption`（`TW-Kai`），禁用系统默认字体；
/// - 严格宣纸三色：`Theme.paper` / `Theme.paperLight` / `Theme.wash` / `Theme.ink` / `Theme.ink2` / `Theme.hairline` / `Theme.seal` / `Theme.gold` / `Theme.jade`；
/// - 触控热区 `≥ 44 × 44pt`；
/// - 支持将国家 / 州郡 / 家族 / 人物 / 军团 / 舰队 / 空军 / 文化 / 宗教收折为屏幕左侧多枚宣纸竖签并存横切，一键「展卷」深读并撰写自定义史志。
struct DossierTabItem: Identifiable, Equatable {
    let id: String
    let kind: HistoricalChronicleAtlas.EntityKind
    let entityId: String
    let title: String
    let subtitle: String
    let accentHex: String?
    let summaryLines: [String]
    let customLore: String?

    var glyph: PhosphorGlyph {
        switch kind {
        case .nation:   return .nation
        case .province: return .region
        case .family:   return .familyTree
        case .person:   return .person
        case .army:     return .military
        case .fleet:    return .globe
        case .airWing:  return .views
        case .culture:  return .culture
        case .religion: return .religion
        }
    }

    var badgeChar: String {
        switch kind {
        case .nation:   return "国"
        case .province: return "州"
        case .family:   return "族"
        case .person:   return "人"
        case .army:     return "军"
        case .fleet:    return "舰"
        case .airWing:  return "空"
        case .culture:  return "文"
        case .religion: return "教"
        }
    }
}

@MainActor
final class DossierDockStore: ObservableObject {
    @Published private(set) var tabs: [DossierTabItem] = []
    @Published var activeTabId: String? = nil
    @Published var isExpandedCard: Bool = false
    let maxTabs: Int = 6

    var activeTab: DossierTabItem? {
        guard let id = activeTabId else { return nil }
        return tabs.first(where: { $0.id == id })
    }

    func pin(_ item: DossierTabItem, expand: Bool = true) {
        if let idx = tabs.firstIndex(where: { $0.id == item.id }) {
            tabs[idx] = item
        } else {
            tabs.insert(item, at: 0)
            if tabs.count > maxTabs {
                tabs.removeLast(tabs.count - maxTabs)
            }
        }
        activeTabId = item.id
        isExpandedCard = expand
    }

    func select(_ id: String) {
        if activeTabId == id {
            isExpandedCard.toggle()
        } else {
            activeTabId = id
            isExpandedCard = true
        }
    }

    func collapse() {
        isExpandedCard = false
    }

    func remove(_ id: String) {
        tabs.removeAll { $0.id == id }
        if activeTabId == id {
            activeTabId = tabs.first?.id
            if tabs.isEmpty { isExpandedCard = false }
        }
    }

    func clearAll() {
        tabs.removeAll()
        activeTabId = nil
        isExpandedCard = false
    }
}

/// 屏幕左侧可收折宣纸竖签 + 紧凑卷宗摘要卡（悬浮于舆图边缘，零遮挡中央战局）。
struct DossierDockWorkspace: View {
    @ObservedObject var store: DossierDockStore
    var onOpenFullSheet: (DossierTabItem) -> Void
    var onSaveCustomLore: ((DossierTabItem, String) -> Void)? = nil

    @State private var editingLore = false
    @State private var loreDraft = ""

    var body: some View {
        if store.tabs.isEmpty {
            EmptyView()
        } else {
            HStack(alignment: .top, spacing: 8) {
                verticalRail
                if store.isExpandedCard, let tab = store.activeTab {
                    compactCard(tab)
                        .transition(GiltTransitions.popover(anchor: .leading))
                }
            }
            .animation(GiltMotion.popoverOpen, value: store.isExpandedCard)
            .animation(GiltMotion.segmentSlide, value: store.activeTabId)
        }
    }

    private var verticalRail: some View {
        VStack(spacing: 6) {
            ForEach(store.tabs) { tab in
                let active = (store.activeTabId == tab.id && store.isExpandedCard)
                Button {
                    withAnimation(Motion.tap) {
                        editingLore = false
                        store.select(tab.id)
                    }
                } label: {
                    VStack(spacing: 3) {
                        PhosphorIcon(glyph: tab.glyph, size: 18, weight: active ? .fill : .light)
                            .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                        Text(String(tab.title.prefix(2)))
                            .font(Theme.caption)
                            .foregroundStyle(active ? Theme.tealInk : Theme.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    .frame(width: 44, height: 48)
                    .background(active ? Theme.mark : Theme.folioSurface.opacity(0.95), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                            .strokeBorder(active ? Theme.goldRim : Theme.hairline, lineWidth: active ? 1.0 : 0.75)
                    )
                }
                .buttonStyle(.giltStandard)
                .accessibilityLabel("\(tab.kind.label)卷宗：\(tab.title)")
            }
        }
    }

    private func compactCard(_ tab: DossierTabItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(tab.badgeChar)
                    .font(Theme.serif(12))
                    .foregroundStyle(Theme.goldDeep)
                    .frame(width: 24, height: 24)
                    .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            .strokeBorder(Theme.goldRim, lineWidth: GiltTokens.Space.hairline)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.title)
                        .font(Theme.section)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if !tab.subtitle.isEmpty {
                        Text(tab.subtitle)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                Spacer(minLength: 4)
                Button {
                    withAnimation(Motion.tap) { store.collapse() }
                } label: {
                    PhosphorIcon(glyph: .chevronLeft, size: 15, weight: .light)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("收折为竖签")
            }

            EditorialDivider()

            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(tab.summaryLines.prefix(4).enumerated()), id: \.offset) { row in
                    Text(row.element)
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .monospacedDigit()
                }
            }

            if editingLore {
                VStack(alignment: .leading, spacing: 6) {
                    TextEditor(text: $loreDraft)
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 68)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.75))
                    HStack(spacing: 8) {
                        EditorialTactileButton(title: "保存史志", solid: true, compact: true) {
                            onSaveCustomLore?(tab, loreDraft)
                            editingLore = false
                        }
                        EditorialTactileButton(title: "取消", compact: true) {
                            editingLore = false
                        }
                    }
                }
            } else if let lore = tab.customLore, !lore.isEmpty {
                Text(lore)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineSpacing(3)
                    .lineLimit(3)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
            }

            HStack(spacing: 8) {
                EditorialTactileButton(title: "展卷", solid: true, compact: true) {
                    onOpenFullSheet(tab)
                }
                if onSaveCustomLore != nil {
                    EditorialTactileButton(title: "题志", icon: .edit, compact: true) {
                        loreDraft = tab.customLore ?? ""
                        editingLore = true
                    }
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation(Motion.tap) { store.remove(tab.id) }
                } label: {
                    PhosphorIcon(glyph: .close, size: 14, weight: .light)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("关闭此卷宗")
            }
        }
        .padding(14)
        .frame(width: 248)
        .background(
            MemorialPaper(rules: false, fullBleed: false)
                .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous)
                .strokeBorder(Theme.goldRim, lineWidth: GiltTokens.Space.hairline)
        )
        .shadow(color: Theme.shadowLift, radius: 14, y: 5)
    }
}
