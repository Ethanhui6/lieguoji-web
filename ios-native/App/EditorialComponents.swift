import SwiftUI

/// 新中式极简古籍编辑风核心组件库（全部采用非泛型独立结构体，零卡片套娃、零廉价特效、高留白呼吸感）。

/// 1pt 刊印分割线（默认 `#E3E2DD` / `#2C2D2E`，`gilt: true` 使用 `#C8BB93` 淡金细线）。
struct EditorialDivider: View {
    var inset: CGFloat = 0
    var gilt: Bool = false
    var body: some View {
        Rectangle()
            .fill(gilt ? Theme.goldRim : Theme.hairline)
            .frame(height: 0.85)
            .padding(.horizontal, inset)
    }
}

extension View {
    /// Gilt Frontispiece 淡金荧光底晕（`#F3ECD3` / `#3A3524`），用于单字重楷体下的克制关键词强调。
    func giltMarkHighlight(active: Bool = true) -> some View {
        padding(.horizontal, active ? 3 : 0)
            .padding(.vertical, active ? 0.5 : 0)
            .background(active ? Theme.mark : Color.clear, in: RoundedRectangle(cornerRadius: 2, style: .continuous))
    }
}

/// 古典刊印数值混排（v39.2.8）：主数字满字阶端正呈现，单位后缀（万/亿/石/人/日/年/% 等）自动收束至 ~62% 字阶、次墨色同基线对齐，显著提升全楷紧凑 HUD 的扫读效率。
struct EditorialValueText: View {
    let raw: String
    var size: CGFloat = 20
    var color: Color = Theme.ink

    init(_ raw: String, size: CGFloat = 20, color: Color = Theme.ink) {
        self.raw = raw
        self.size = size
        self.color = color
    }

    var body: some View {
        let parts = Self.splitSegments(raw)
        let unitSize = max(10.8, size <= 14 ? size * 0.72 : size * 0.60)
        HStack(alignment: .firstTextBaseline, spacing: 1.5) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, seg in
                if seg.isNum {
                    Self.tightNumText(seg.text, size: size)
                        .foregroundStyle(color)
                } else {
                    Text(seg.text)
                        .font(Theme.sans(unitSize, weight: .regular))
                        .foregroundStyle(color == Theme.seal ? Theme.seal.opacity(0.84) : Theme.ink2)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.74)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// 收紧 `TW-Kai.ttf` ASCII 小数点 `.`（`adv = 0.500em, lsb = 0.038em`）右侧多余空白，保持 100% 纯正楷体零混搭。
    private static func tightNumText(_ s: String, size: CGFloat) -> Text {
        let f = Theme.numeral(size)
        guard s.contains(".") else { return Text(s).font(f) }
        let pieces = s.split(separator: ".", omittingEmptySubsequences: false)
        var acc = Text("")
        for (i, piece) in pieces.enumerated() {
            if i > 0 {
                acc = acc + Text(".").font(f).kerning(-size * 0.25)
            }
            if !piece.isEmpty {
                acc = acc + Text(String(piece)).font(f)
            }
        }
        return acc
    }

    private struct Seg { let text: String; let isNum: Bool }
    private static func splitSegments(_ s: String) -> [Seg] {
        guard !s.isEmpty else { return [] }
        var out = [Seg]()
        var cur = ""
        var curNum: Bool? = nil
        func isNumChar(_ c: Character) -> Bool {
            c.isASCII && (c.isNumber || "+-−.,/:".contains(c))
        }
        for ch in s {
            let num = isNumChar(ch)
            if curNum == nil {
                curNum = num
                cur.append(ch)
            } else if curNum == num {
                cur.append(ch)
            } else {
                out.append(Seg(text: cur, isNum: curNum!))
                cur = String(ch)
                curNum = num
            }
        }
        if !cur.isEmpty, let curNum {
            out.append(Seg(text: cur, isNum: curNum))
        }
        return out
    }
}

/// 古籍分节标题：正楷（TW-Kai-98_1）+ 疏朗字距 + 左侧极细 Phosphor 图标 + 底部 1px 淡墨线。
struct EditorialSectionHeader: View {
    let title: String
    var icon: PhosphorGlyph? = nil
    var trailing: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let icon {
                    PhosphorIcon(glyph: icon, size: 15, weight: .light)
                        .foregroundStyle(Theme.ink2)
                }
                Text(title)
                    .font(Theme.serif(16))
                    .foregroundStyle(Theme.ink)
                    .tracking(1.8)
                Spacer(minLength: 8)
                if let trailing, !trailing.isEmpty {
                    Text(trailing)
                        .font(Theme.sans(12))
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                }
            }
            EditorialDivider()
        }
    }
}

/// 极简古籍交互按钮（完整回归 4.3 轻盈无影美学：扁平朱砂主态 / 纯宣纸细墨边次态，零渐变零阴影零 GPU 卡顿）。
struct EditorialTactileButton: View {
    let title: String
    var icon: PhosphorGlyph? = nil
    var accent: Bool = false
    var solid: Bool = false
    var compact: Bool = false
    var fullWidth: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        let isDangerSolid = solid && accent
        let fg: Color = isDangerSolid ? Theme.onAccent : (solid ? Theme.folioSurface : (accent ? Theme.tealInk : Theme.ink))
        let bg: Color = isDangerSolid ? Theme.seal : (solid ? Theme.ink : (accent ? Theme.mark : Theme.folioSurface))
        let stroke: Color = isDangerSolid ? Color.clear : (solid ? Theme.goldRim.opacity(0.55) : (accent ? Theme.goldRim : Theme.hairline))
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: compact ? 5 : 7) {
                if let icon {
                    PhosphorIcon(glyph: icon, size: compact ? 13.5 : 15, weight: solid ? .fill : .light)
                }
                Text(title)
                    .font(Theme.sans(compact ? 13 : 14, weight: .regular))
                    .tracking(0.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(fg)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: compact ? 34 : 40)
            .padding(.horizontal, compact ? 11 : 14)
            .background(
                bg,
                in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                    .stroke(stroke, lineWidth: 0.85)
            )
            .opacity(disabled ? 0.42 : 1.0)
        }
        .buttonStyle(PressStyle())
        .disabled(disabled)
    }
}

/// 古籍无框主操作按钮（4.3 纯净朱砂实底 + 宣纸白字，直标核心后果，零阴影零廉价渐变）。
struct EditorialInkButton: View {
    let title: String
    var consequence: String? = nil
    var icon: PhosphorGlyph? = nil
    var emphasized: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                if let icon {
                    PhosphorIcon(glyph: icon, size: 15, weight: .light)
                }
                Text(title)
                    .font(Theme.serif(15.5))
                    .tracking(1.0)
                if let consequence, !consequence.isEmpty {
                    Text("·")
                        .font(Theme.sans(13))
                        .opacity(0.65)
                    Text(consequence)
                        .font(Theme.sans(13, weight: .regular))
                        .opacity(0.92)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(disabled ? Theme.ink2 : (emphasized ? Theme.onAccent : Theme.folioSurface))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .background(
                disabled ? Theme.wash : (emphasized ? Theme.seal : Theme.ink),
                in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                    .stroke(disabled ? Theme.line : (emphasized ? Color.clear : Theme.goldRim.opacity(0.65)), lineWidth: 0.9)
            )
        }
        .buttonStyle(PressStyle())
        .disabled(disabled)
    }
}

/// 古籍平铺列表操作行：直接铺在宣纸上，左侧 Phosphor 轻线图标 + 右侧淡墨柔底动作指示，疏朗克制零按钮堆砌。
struct EditorialActionRow: View {
    let title: String
    var detail: String? = nil
    var consequence: String? = nil
    var icon: PhosphorGlyph
    var actionLabel: String = "执行"
    var accentConsequence: Bool = false
    var active: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                PhosphorIcon(glyph: icon, size: 17, weight: active ? .fill : .light)
                    .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(title)
                            .font(Theme.serif(15))
                            .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                        if let consequence, !consequence.isEmpty {
                            Text(consequence)
                                .font(Theme.sans(12.5, weight: .regular))
                                .foregroundStyle(accentConsequence ? Theme.seal : Theme.ink2)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(Theme.sans(12.5))
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if active {
                    Text("施行中")
                        .font(Theme.sans(12, weight: .regular))
                        .foregroundStyle(Theme.tealInk)
                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                        .background(Theme.mark, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.8))
                } else {
                    HStack(spacing: 3) {
                        Text(actionLabel)
                            .font(Theme.sans(12.5, weight: .regular))
                        PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light)
                    }
                    .foregroundStyle(accentConsequence ? Theme.seal : Theme.tealInk)
                    .padding(.horizontal, 8).padding(.vertical, 4.5)
                }
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
            .opacity(disabled ? 0.45 : 1.0)
        }
        .buttonStyle(.giltRow)
        .disabled(disabled)
    }
}

/// 古籍线刻页签条：严格对齐 Gilt Frontispiece 交互青下划线 + 弹簧触觉反馈。
struct EditorialTabStrip<Value: Hashable>: View {
    let items: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    let item = items[i]
                    let active = selection == item.0
                    Button {
                        withAnimation(GiltMotion.segmentSlide) { selection = item.0 }
                    } label: {
                        VStack(spacing: 9) {
                            Text(item.1)
                                .font(GiltTokens.Typography.serif(15))
                                .tracking(0.8)
                                .foregroundStyle(active ? GiltTokens.Palette.tealInk : GiltTokens.Palette.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Rectangle()
                                .fill(active ? GiltTokens.Palette.teal : Color.clear)
                                .frame(height: GiltTokens.Space.ruleAccent)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: GiltTokens.Space.minTouch)
                        .padding(.top, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                }
            }
            EditorialDivider()
        }
    }
}

/// 页顶单一焦点摘要条（渐进式披露核心：每页顶部只突出 1 项最核心的当前状态或待办议案，零套娃阴影）。
struct EditorialFocusLead: View {
    let eyebrow: String
    let headline: String
    var detail: String? = nil
    var urgent: Bool = false
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Rectangle()
                .fill(urgent ? Theme.seal : Theme.ink.opacity(0.32))
                .frame(width: 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(eyebrow)
                    .font(Theme.sans(11.5, weight: .medium))
                    .tracking(1.2)
                    .foregroundStyle(urgent ? Theme.seal : Theme.ink2)
                Text(headline)
                    .font(Theme.serif(17.5))
                    .tracking(0.8)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(Theme.sans(13))
                        .foregroundStyle(Theme.ink2)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let actionTitle, let onAction {
                    EditorialTactileButton(
                        title: actionTitle,
                        icon: .chevronRight,
                        accent: urgent,
                        solid: urgent,
                        compact: true,
                        action: onAction
                    )
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

/// 二级菜单目录入口行（4.3 极简宣纸风）：将重型子模块拆入独立二级子页，秒开不卡顿且留白疏朗。
struct EditorialSubMenuRow: View {
    let title: String
    var subtitle: String? = nil
    var badge: String? = nil
    var accentBadge: Bool = false
    let icon: PhosphorGlyph
    let action: () -> Void

    var body: some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 12) {
                PhosphorIcon(glyph: icon, size: 17, weight: accentBadge ? .fill : .light)
                    .foregroundStyle(accentBadge ? Theme.seal : Theme.ink)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(Theme.serif(15.5))
                        .tracking(0.6)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(Theme.sans(12.2))
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
                Spacer(minLength: 6)
                if let badge, !badge.isEmpty {
                    PaperTag(text: badge, color: accentBadge ? Theme.seal : Theme.ink2, size: 10.5)
                }
                PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light)
                    .foregroundStyle(Theme.ink2.opacity(0.65))
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }
}

/// 二级子页顶部轻盈返回条（零重弹窗卡顿，遵循 Gilt Frontispiece 交互青返回规范与弹簧触觉反馈）。
struct EditorialSubPageBar: View {
    let parentTitle: String
    let title: String
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    onBack()
                } label: {
                    HStack(spacing: 4) {
                        PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light)
                            .rotationEffect(.degrees(180))
                        Text("返回\(parentTitle)")
                            .font(GiltTokens.Typography.label)
                    }
                    .foregroundStyle(GiltTokens.Palette.tealInk)
                    .padding(.vertical, 6)
                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
                Spacer(minLength: 8)
                Text(title)
                    .font(GiltTokens.Typography.serif(16))
                    .tracking(1.2)
                    .foregroundStyle(GiltTokens.Palette.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, GiltTokens.Space.pageMargin)
            .padding(.vertical, 2)
            EditorialDivider(inset: GiltTokens.Space.pageMargin)
        }
    }
}
