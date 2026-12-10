import SwiftUI

/// 《列国纪》「Gilt Frontispiece · 金线卷首」唯一权威组件库：
/// 统一页头、书页浮条、8pt 刊印柱状图、长按蓄力防误触键、侧滑快捷弹性行、方润开关、弹性步进器、批注便签卡与首字下沉大数。
/// 全员默认内置 Stringers 60fps 物理弹簧回弹 + 自动触觉反馈 + `accessibilityReduceMotion` 降级 + ≥ 44×44pt 触控热区。

// MARK: - 1. 46pt 纯净典籍导航栏（GiltNavBar — 彻底淘汰旧版左盾右印双标叠压）

struct GiltNavBar: View {
    let title: String
    var subtitle: String? = nil
    var accentBar: Color? = nil
    var showEmblem: Bool = true
    var showGrabber: Bool = true
    var trailingText: String? = nil
    var onTrailing: (() -> Void)? = nil
    @Environment(\.inSidePanel) private var inSidePanel
    @Environment(\.hasBackBar) private var hasBackBar
    @Environment(\.sidePanelClose) private var sidePanelClose

    var body: some View {
        let grabberVisible = showGrabber && !inSidePanel && !hasBackBar
        VStack(spacing: 0) {
            if grabberVisible { SheetGrabber() }
            HStack(alignment: .center, spacing: 12) {
                if let accentBar {
                    Rectangle()
                        .fill(accentBar)
                        .frame(width: 2.5, height: inSidePanel ? 28 : 32)
                } else if showEmblem {
                    FrontispieceShieldEmblem(width: 20, height: 28, mini: true)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(GiltTokens.Typography.serif(inSidePanel ? 20.5 : 22.5))
                        .foregroundStyle(GiltTokens.Palette.ink)
                        .tracking(1.4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(GiltTokens.Typography.meta)
                            .foregroundStyle(GiltTokens.Palette.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                }

                Spacer(minLength: 8)

                if let trailingText, let onTrailing {
                    Button(action: onTrailing) {
                        Text(trailingText)
                            .font(GiltTokens.Typography.label)
                            .foregroundStyle(GiltTokens.Palette.tealInk)
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)
                }

                if inSidePanel, !hasBackBar, let close = sidePanelClose {
                    CardCloseButton(action: close)
                }
            }
            .padding(.horizontal, GiltTokens.Space.pageMargin)
            .padding(.top, grabberVisible ? 6 : 12)
            .padding(.bottom, 11)
            .frame(minHeight: GiltTokens.Space.navHeight)

            Rectangle()
                .fill(GiltTokens.Palette.hairline)
                .frame(height: GiltTokens.Space.hairline)
        }
    }
}

// MARK: - 2. 地图悬浮轻薄书页浮条（GiltHudStrip — 取代旧版 20pt 大圆浮岛与杂乱 Capsule）

struct GiltHudStrip<Content: View>: View {
    var radius: CGFloat = GiltTokens.Radius.hud
    var padH: CGFloat = 10
    var padV: CGFloat = 6
    var giltBorder: Bool = false
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(
        radius: CGFloat = GiltTokens.Radius.hud,
        padH: CGFloat = 10,
        padV: CGFloat = 6,
        giltBorder: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.radius = radius
        self.padH = padH
        self.padV = padV
        self.giltBorder = giltBorder
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let strokeColor: Color = giltBorder
            ? GiltTokens.Palette.gold
            : GiltTokens.Palette.hudBorder
        content
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(GiltTokens.Palette.hudSurface)
                }
            }
            .overlay(
                shape.strokeBorder(strokeColor, lineWidth: GiltTokens.Space.hairline)
                    .allowsHitTesting(false)
            )
            .shadow(
                color: colorScheme == .dark ? Color.clear : GiltTokens.Palette.shadowLift,
                radius: colorScheme == .dark ? 0 : 10,
                y: colorScheme == .dark ? 0 : 4
            )
    }
}

// MARK: - 3. 刊印 1pt 淡金批注便签卡（GiltNoteCard — DESIGN.md 第 4 节正统便签）

struct GiltNoteCard<Content: View>: View {
    var marker: String? = nil
    var urgent: Bool = false
    var padding: CGFloat = 14
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(
        marker: String? = nil,
        urgent: Bool = false,
        padding: CGFloat = 14,
        @ViewBuilder content: () -> Content
    ) {
        self.marker = marker
        self.urgent = urgent
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous)
        HStack(alignment: .top, spacing: 10) {
            if let marker, !marker.isEmpty {
                Text(marker)
                    .font(GiltTokens.Typography.meta)
                    .foregroundStyle(urgent ? GiltTokens.Palette.cinnabar : GiltTokens.Palette.tealInk)
                    .padding(.top, 2)
                    .fixedSize()
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(padding)
        .background(GiltTokens.Palette.canvas, in: shape)
        .overlay(
            shape.strokeBorder(
                urgent ? GiltTokens.Palette.cinnabar.opacity(0.65) : GiltTokens.Palette.gold,
                lineWidth: 1.0
            )
            .allowsHitTesting(false)
        )
        .shadow(
            color: colorScheme == .dark ? Color.clear : GiltTokens.Palette.shadowLift,
            radius: colorScheme == .dark ? 0 : 12,
            y: colorScheme == .dark ? 0 : 4
        )
    }
}

// MARK: - 4. 8pt 方头刊印微型柱状图（GiltBarChart — 严格对齐 DESIGN.md 第 6 节 + interactive-mini-bar-chart-morph 弹性生长）

struct GiltBarChartItem: Identifiable, Equatable {
    let id: String
    let label: String
    let value: Double
    let displayValue: String
    var highlighted: Bool = false
}

struct GiltBarChart: View {
    let items: [GiltBarChartItem]
    var chartHeight: CGFloat = 92
    var onSelect: ((GiltBarChartItem) -> Void)? = nil

    @State private var selectedId: String? = nil
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let maxVal = max(1e-6, items.map(\.value).max() ?? 1.0)
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let isSelected = (selectedId == item.id) || (selectedId == nil && item.highlighted)
                    let ratio = min(1.0, max(0.0, item.value / maxVal))
                    let barH: CGFloat = ratio <= 0.001 ? 3.0 : max(6.0, CGFloat(ratio) * (chartHeight - 26))
                    let barFill: Color = ratio <= 0.001
                        ? GiltTokens.Palette.hairline
                        : (isSelected ? GiltTokens.Palette.teal : GiltTokens.Palette.gold)

                    Button {
                        withAnimation(reduceMotion ? GiltMotion.fade : GiltMotion.chartUI) {
                            selectedId = (selectedId == item.id) ? nil : item.id
                        }
                        onSelect?(item)
                    } label: {
                        VStack(spacing: 4) {
                            Text(item.displayValue)
                                .font(GiltTokens.Typography.numeral(11.5))
                                .foregroundStyle(isSelected ? GiltTokens.Palette.tealInk : GiltTokens.Palette.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.68)
                                .contentTransition(.numericText())
                                .frame(height: 16)

                            Spacer(minLength: 0)

                            Rectangle()
                                .fill(barFill)
                                .frame(width: isSelected ? 10 : 8, height: appeared || reduceMotion ? barH : 3)
                                .scaleEffect(x: isSelected ? 1.08 : 1.0, y: 1.0, anchor: .bottom)
                                .animation(
                                    reduceMotion ? nil : GiltMotion.chartBar.delay(Double(min(idx, 8)) * 0.025),
                                    value: appeared
                                )
                                .animation(reduceMotion ? GiltMotion.fade : GiltMotion.chartUI, value: isSelected)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: chartHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GiltSpringButtonStyle(variant: .row))
                }
            }

            Rectangle()
                .fill(GiltTokens.Palette.hairline)
                .frame(height: 1.0)

            HStack(spacing: 0) {
                ForEach(items) { item in
                    let isSelected = (selectedId == item.id) || (selectedId == nil && item.highlighted)
                    Text(item.label)
                        .font(GiltTokens.Typography.sans(11))
                        .foregroundStyle(isSelected ? GiltTokens.Palette.ink : GiltTokens.Palette.tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                }
            }
        }
        .onAppear {
            if !appeared { appeared = true }
        }
    }
}

// MARK: - 5. 长按蓄力防误触按钮（GiltHoldConfirmButton — 融合 hold-to-confirm-fill-button 缓动曲线与灼纸金烬火线）

struct GiltHoldConfirmButton: View {
    let title: String
    var detail: String = ""
    var holdSeconds: Double = 0.72
    var destructive: Bool = true
    var disabled: Bool = false
    let onConfirm: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressing = false
    @State private var startedAt: Date = .distantPast
    @State private var holdProgress: CGFloat = 0

    /// 来源：`hold-to-confirm-fill-button` — 兼顾前段线性反馈与末段圆润蓄力手感
    private static func easedFill(_ raw: Double) -> CGFloat {
        let p = min(1.0, max(0.0, raw))
        let smooth = p * p * (3.0 - 2.0 * p)
        return CGFloat(0.62 * p + 0.38 * smooth)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
        let accent: Color = destructive ? GiltTokens.Palette.cinnabar : GiltTokens.Palette.tealInk
        let fillWash: Color = destructive ? GiltTokens.Palette.cinnabarWash : GiltTokens.Palette.tealWash

        ZStack(alignment: .leading) {
            fillWash

            if reduceMotion {
                GeometryReader { geo in
                    accent.opacity(0.22)
                        .frame(width: geo.size.width * holdProgress)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: !pressing)) { ctx in
                    let raw = pressing
                        ? ctx.date.timeIntervalSince(startedAt) / max(0.2, holdSeconds)
                        : Double(holdProgress)
                    let p = Self.easedFill(raw)
                    Canvas { gc, size in
                        guard p > 0.004 else { return }
                        let frontX = size.width * p
                        let rect = CGRect(x: 0, y: 0, width: frontX, height: size.height)
                        gc.fill(Path(rect), with: .color(accent.opacity(0.20)))
                        // 1.5pt 推进淡金/朱砂火线（零模糊，纯矢量 120Hz）
                        var edge = Path()
                        edge.move(to: CGPoint(x: frontX, y: 0))
                        edge.addLine(to: CGPoint(x: frontX, y: size.height))
                        gc.stroke(edge, with: .color(GiltTokens.Palette.gold), lineWidth: 2.0)
                        gc.stroke(edge, with: .color(accent), lineWidth: 1.0)
                    }
                }
                .allowsHitTesting(false)
            }

            HStack(spacing: 10) {
                PhosphorIcon(glyph: destructive ? .fire : .stamp, size: 16, weight: pressing ? .fill : .light)
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pressing ? "继续按住以执行…" : title)
                        .font(GiltTokens.Typography.serif(15))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(GiltTokens.Typography.meta)
                            .foregroundStyle(GiltTokens.Palette.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 6)
                Text(pressing ? "蓄力中" : "长按确认")
                    .font(GiltTokens.Typography.sans(11.5))
                    .foregroundStyle(pressing ? GiltTokens.Palette.onAccent : accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        pressing ? accent : GiltTokens.Palette.canvas.opacity(0.85),
                        in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            .strokeBorder(accent.opacity(0.45), lineWidth: 0.8)
                    )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                pressing ? accent : accent.opacity(0.42),
                lineWidth: pressing ? 1.2 : GiltTokens.Space.hairline
            )
        )
        .scaleEffect(pressing && !reduceMotion ? 0.984 : 1.0)
        .opacity(disabled ? 0.45 : 1.0)
        .animation(reduceMotion ? GiltMotion.fade : (pressing ? GiltMotion.pressDown : GiltMotion.holdRebound), value: pressing)
        .contentShape(shape)
        .allowsHitTesting(!disabled)
        .onLongPressGesture(minimumDuration: holdSeconds, maximumDistance: 24, pressing: { isDown in
            guard !disabled else { return }
            if isDown {
                startedAt = Date()
                pressing = true
                GiltHaptics.shared.tapLight()
                if reduceMotion {
                    withAnimation(.linear(duration: holdSeconds)) { holdProgress = 1 }
                } else {
                    holdProgress = 0.01
                }
            } else {
                let elapsed = CGFloat(Date().timeIntervalSince(startedAt) / max(0.2, holdSeconds))
                holdProgress = min(1, max(0, elapsed))
                pressing = false
                withAnimation(reduceMotion ? GiltMotion.fade : GiltMotion.holdRebound) {
                    holdProgress = 0
                }
            }
        }, perform: {
            guard !disabled else { return }
            pressing = false
            holdProgress = 0
            GiltHaptics.shared.notify(destructive ? .warning : .success)
            GameFeel.shared.playSfx(.seal, gain: 0.65)
            onConfirm()
        })
        .accessibilityLabel(detail.isEmpty ? "\(title)，长按确认" : "\(title)，\(detail)，长按确认")
    }
}

// MARK: - 6. 侧滑快捷操作弹性行（GiltSwipeRow — 来源：swipe-to-action-spring-row）

struct GiltSwipeRow<Content: View>: View {
    let actionTitle: String
    var actionGlyph: PhosphorGlyph = .trash
    var destructive: Bool = true
    var revealWidth: CGFloat = 86
    let onAction: () -> Void
    private let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offsetX: CGFloat = 0
    @State private var isOpen = false
    @State private var crossedThreshold = false

    init(
        actionTitle: String,
        actionGlyph: PhosphorGlyph = .trash,
        destructive: Bool = true,
        revealWidth: CGFloat = 86,
        onAction: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.actionTitle = actionTitle
        self.actionGlyph = actionGlyph
        self.destructive = destructive
        self.revealWidth = revealWidth
        self.onAction = onAction
        self.content = content()
    }

    var body: some View {
        let tint: Color = destructive ? GiltTokens.Palette.cinnabar : GiltTokens.Palette.tealInk
        ZStack(alignment: .trailing) {
            if offsetX < -2 || isOpen {
                Button {
                    withAnimation(reduceMotion ? GiltMotion.fade : GiltMotion.swipeSpring) {
                        offsetX = 0
                        isOpen = false
                    }
                    onAction()
                } label: {
                    VStack(spacing: 4) {
                        PhosphorIcon(glyph: actionGlyph, size: 16, weight: .light)
                        Text(actionTitle)
                            .font(GiltTokens.Typography.sans(11.5))
                            .lineLimit(1)
                    }
                    .foregroundStyle(GiltTokens.Palette.onAccent)
                    .frame(width: max(revealWidth, -offsetX))
                    .frame(maxHeight: .infinity)
                    .background(tint)
                }
                .buttonStyle(.giltPrimary)
            }

            content
                .background(GiltTokens.Palette.canvas)
                .offset(x: offsetX)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 16)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) * 1.25 else { return }
                            let base: CGFloat = isOpen ? -revealWidth : 0
                            let raw = base + value.translation.width
                            if raw > 0 {
                                offsetX = sqrt(raw) * 2.2
                            } else if raw < -revealWidth {
                                let extra = -raw - revealWidth
                                offsetX = -revealWidth - sqrt(extra) * 3.0
                            } else {
                                offsetX = raw
                            }
                            let crossed = (-offsetX) >= revealWidth * 0.52
                            if crossed != crossedThreshold {
                                crossedThreshold = crossed
                                GiltHaptics.shared.selection()
                            }
                        }
                        .onEnded { value in
                            let projected = (isOpen ? -revealWidth : 0) + value.predictedEndTranslation.width
                            let shouldOpen = (-offsetX > revealWidth * 0.45) || (-projected > revealWidth * 0.85)
                            crossedThreshold = shouldOpen
                            withAnimation(reduceMotion ? GiltMotion.fade : GiltMotion.swipeSpring) {
                                isOpen = shouldOpen
                                offsetX = shouldOpen ? -revealWidth : 0
                            }
                        }
                )
        }
        .clipped()
    }
}

// MARK: - 7. 刊印大号首字统计块（GiltDropCapFigure — 对应 DESIGN.md 70pt/30pt 章节首字视觉锚）

struct GiltDropCapFigure: View {
    let figure: String
    let label: String
    var subtitle: String? = nil
    var tint: Color = GiltTokens.Palette.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(figure)
                .font(GiltTokens.Typography.numeral(44))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .contentTransition(.numericText())
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(GiltTokens.Typography.serif(16))
                    .tracking(0.8)
                    .foregroundStyle(GiltTokens.Palette.ink)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(GiltTokens.Typography.meta)
                        .foregroundStyle(GiltTokens.Palette.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
