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
    var courtMark: CourtMark? = nil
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
                    Capsule()
                        .fill(accentBar)
                        .frame(width: 3.5, height: inSidePanel ? 26 : 30)
                } else if showEmblem, let courtMark {
                    CourtBadge(mark: courtMark, size: inSidePanel ? 26 : 30)
                } else if showEmblem {
                    BrassEmblemMark(size: inSidePanel ? 24 : 28)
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
                shape.strokeBorder(
                    giltBorder ? GiltTokens.Palette.selectedGlassRim : GiltTokens.Palette.cardTopRim,
                    lineWidth: GiltTokens.Space.hairline
                )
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
                    .foregroundStyle(urgent ? GiltTokens.Palette.cinnabar : GiltTokens.Palette.amber)
                    .padding(.top, 2)
                    .fixedSize()
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(padding)
        .background(GiltTokens.Palette.surfaceRaised, in: shape)
        .overlay(
            shape.strokeBorder(
                urgent
                    ? LinearGradient(colors: [GiltTokens.Palette.cinnabar.opacity(0.75), GiltTokens.Palette.cinnabar.opacity(0.28)], startPoint: .top, endPoint: .bottom)
                    : GiltTokens.Palette.cardTopRim,
                lineWidth: 0.95
            )
            .allowsHitTesting(false)
        )
        .giltCardAppear(delay: 0.02, offsetY: 8)
        .shadow(
            color: colorScheme == .dark ? Color.clear : GiltTokens.Palette.shadowLift,
            radius: colorScheme == .dark ? 0 : 10,
            y: colorScheme == .dark ? 0 : 3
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
    @Environment(\.drawerSettled) private var drawerSettled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let maxVal = max(1e-6, items.map(\.value).max() ?? 1.0)
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let isSelected = (selectedId == item.id) || (selectedId == nil && item.highlighted)
                    let ratio = min(1.0, max(0.0, item.value / maxVal))
                    let barH: CGFloat = ratio <= 0.001 ? 4.0 : max(8.0, CGFloat(ratio) * (chartHeight - 26))

                    Button {
                        withAnimation(reduceMotion ? GiltMotion.fade : GiltMotion.chartUI) {
                            selectedId = (selectedId == item.id) ? nil : item.id
                        }
                        onSelect?(item)
                    } label: {
                        VStack(spacing: 4) {
                            Text(item.displayValue)
                                .font(GiltTokens.Typography.numeral(10.8))
                                .foregroundStyle(isSelected ? GiltTokens.Palette.goldDeep : GiltTokens.Palette.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.62)
                                .padding(.horizontal, 1.5)
                                .contentTransition(.numericText())
                                .frame(height: 16)

                            Spacer(minLength: 0)

                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    ratio <= 0.001
                                        ? LinearGradient(colors: [GiltTokens.Palette.wash, GiltTokens.Palette.wash], startPoint: .top, endPoint: .bottom)
                                        : (isSelected
                                           ? LinearGradient(colors: [GiltTokens.Palette.goldDeep, GiltTokens.Palette.amber, GiltTokens.Palette.gold], startPoint: .top, endPoint: .bottom)
                                           : LinearGradient(colors: [GiltTokens.Palette.gold.opacity(0.56), GiltTokens.Palette.gold.opacity(0.22)], startPoint: .top, endPoint: .bottom))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(isSelected ? GiltTokens.Palette.goldDeep.opacity(0.55) : GiltTokens.Palette.hairline.opacity(0.6), lineWidth: 0.7)
                                )
                                .frame(maxWidth: 26)
                                // Keep layout fixed while the bar rises. The row, value
                                // label and button target stay in their final positions.
                                .frame(height: barH)
                                .scaleEffect(x: isSelected ? 1.05 : 1.0,
                                             y: appeared || reduceMotion ? 1 : 4 / barH, anchor: .bottom)
                                .animation(
                                    reduceMotion ? nil : GiltMotion.chartBar.delay(Double(min(idx, 8)) * 0.032),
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
        .onChange(of: drawerSettled || reduceMotion, initial: true) { _, ready in
            if ready && !appeared { appeared = true }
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

        ZStack(alignment: .leading) {
            GiltTokens.Palette.surfaceRaised

            if reduceMotion {
                GeometryReader { geo in
                    let w = geo.size.width * holdProgress
                    ZStack(alignment: .bottomLeading) {
                        accent.opacity(0.12)
                            .frame(width: w, height: geo.size.height)
                        accent
                            .frame(width: w, height: 3)
                    }
                }
                .allowsHitTesting(false)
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
                        gc.fill(Path(rect), with: .color(accent.opacity(0.12)))
                        let rail = CGRect(x: 0, y: max(0, size.height - 3), width: frontX, height: 3)
                        gc.fill(Path(rail), with: .color(accent))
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
                    .foregroundStyle(pressing ? GiltTokens.Palette.onSemanticFill : accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        pressing ? accent : GiltTokens.Palette.surfaceRaised,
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
                    .foregroundStyle(GiltTokens.Palette.onSemanticFill)
                    .frame(width: max(revealWidth, -offsetX))
                    .frame(maxHeight: .infinity)
                    .background(tint)
                }
                .buttonStyle(.giltPrimary)
            }

            content
                .background(GiltTokens.Palette.surfaceRaised)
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

// MARK: - 8. Brass Fretlight 专属组件（曜金玄案罗盘徽、50pt 琥珀主胶囊、3pt 景底进尺线与灵动药丸通知）

/// 极简几何曜金罗盘星徽（替代旧版白底线描小屋盾徽，纯矢量 Canvas 零锯齿）。
struct BrassEmblemMark: View {
    var size: CGFloat = 32
    var glowing: Bool = false

    var body: some View {
        ZStack {
            if glowing {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [GiltTokens.Palette.goldDeep.opacity(0.32), GiltTokens.Palette.amber.opacity(0.10), Color.clear],
                            center: .center,
                            startRadius: 2,
                            endRadius: size * 0.92
                        )
                    )
                    .frame(width: size * 1.9, height: size * 1.9)
                    .giltBreathingGlow(active: glowing, minOpacity: 0.62, maxOpacity: 1.0, maxScale: 1.12, duration: 2.6)
            }
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let r = min(sz.width, sz.height) * 0.45
                let outer = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                ctx.fill(outer, with: .color(GiltTokens.Palette.surfaceRaised))
                ctx.stroke(outer, with: .color(GiltTokens.Palette.gold.opacity(0.88)), lineWidth: max(1.0, size * 0.036))

                let innerR = r * 0.76
                let inner = Path(ellipseIn: CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2))
                ctx.stroke(inner, with: .color(GiltTokens.Palette.gold.opacity(0.32)), lineWidth: max(0.65, size * 0.018))

                // 四芒鎏金经纬星针
                let tip = r * 0.68
                let waist = r * 0.17
                var star = Path()
                star.move(to: CGPoint(x: c.x, y: c.y - tip))
                star.addLine(to: CGPoint(x: c.x + waist, y: c.y - waist))
                star.addLine(to: CGPoint(x: c.x + tip, y: c.y))
                star.addLine(to: CGPoint(x: c.x + waist, y: c.y + waist))
                star.addLine(to: CGPoint(x: c.x, y: c.y + tip))
                star.addLine(to: CGPoint(x: c.x - waist, y: c.y + waist))
                star.addLine(to: CGPoint(x: c.x - tip, y: c.y))
                star.addLine(to: CGPoint(x: c.x - waist, y: c.y - waist))
                star.closeSubpath()
                ctx.fill(
                    star,
                    with: .linearGradient(
                        Gradient(colors: [GiltTokens.Palette.goldDeep, GiltTokens.Palette.amber, GiltTokens.Palette.gold]),
                        startPoint: CGPoint(x: c.x - tip * 0.5, y: c.y - tip),
                        endPoint: CGPoint(x: c.x + tip * 0.5, y: c.y + tip)
                    )
                )

                let coreR = max(1.6, r * 0.13)
                let core = Path(ellipseIn: CGRect(x: c.x - coreR, y: c.y - coreR, width: coreR * 2, height: coreR * 2))
                ctx.fill(core, with: .color(GiltTokens.Palette.amberInk))
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Brass Fretlight 每屏唯一核心琥珀亮金胶囊主按钮（`#F2B03D` + 恒定 `#1A1205` 深墨字 + 柔和斜向金属扫光）。
struct BrassCapsuleCTA: View {
    let title: String
    var subtitle: String? = nil
    var glyph: InkGlyph? = nil
    var height: CGFloat = GiltTokens.Space.pillHeight
    var glare: Bool = true
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 9) {
                if let glyph {
                    InkIcon(glyph: glyph, size: 16, weight: 2.1, filled: true)
                }
                VStack(spacing: subtitle == nil ? 0 : 1) {
                    Text(title)
                        .font(GiltTokens.Typography.numeral(15.5))
                        .tracking(1.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(GiltTokens.Typography.sans(10.8))
                            .opacity(0.74)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .foregroundStyle(disabled ? GiltTokens.Palette.tertiary : GiltTokens.Palette.amberInk)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .padding(.horizontal, 22)
            .background {
                if disabled {
                    Capsule().fill(GiltTokens.Palette.wash)
                } else {
                    Capsule().fill(GiltTokens.Palette.goldMetallicGradient)
                }
            }
            .clipShape(Capsule())
            .brassGlareSweep(active: glare && !disabled, period: 3.4)
            .overlay(
                Capsule()
                    .strokeBorder(
                        disabled
                            ? LinearGradient(colors: [GiltTokens.Palette.hairline, GiltTokens.Palette.hairline], startPoint: .top, endPoint: .bottom)
                            : LinearGradient(colors: [GiltTokens.Palette.onAccent.opacity(0.45), GiltTokens.Palette.gold.opacity(0.35)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: disabled ? Color.clear : GiltTokens.Palette.amber.opacity(0.22), radius: 14, y: 5)
        }
        .buttonStyle(.giltPrimary)
        .disabled(disabled)
    }
}

/// Brass Fretlight 标志性 3pt 琥珀进尺线（紧贴地图画框/场景底缘）。
struct BrassPlaybackLine: View {
    var progress: CGFloat = 1.0
    var indeterminate: Bool = false
    @State private var phase: CGFloat = -0.35
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(GiltTokens.Palette.hairline)
                if indeterminate && !reduceMotion && !ShotTour.on {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [GiltTokens.Palette.gold.opacity(0.2), GiltTokens.Palette.amber, GiltTokens.Palette.gold.opacity(0.2)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: w * 0.34)
                        .offset(x: phase * w)
                        .onAppear {
                            withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) {
                                phase = 0.72
                            }
                        }
                } else {
                    Capsule()
                        .fill(GiltTokens.Palette.amber)
                        .frame(width: max(0, min(w, w * progress)))
                }
            }
        }
        .frame(height: 3)
        .clipped()
    }
}

/// 灵动药丸轻提示条（移植自 Stringers `dynamic-pill-toast-notification.swift`：弹性微倾入场 + 进度驻留线 + 上/下橡皮筋滑消）。
struct BrassDynamicPillToast: View {
    let message: String
    var accent: Color = GiltTokens.Palette.amber
    var dwellSeconds: Double = 2.4
    let onDismiss: () -> Void

    @State private var shown = false
    @State private var progress: CGFloat = 0
    @State private var dragOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func rubber(_ v: CGFloat) -> CGFloat {
        let limit: CGFloat = 84
        return v / (1 + abs(v) / limit) * 0.55
    }

    var body: some View {
        let shape = Capsule(style: .continuous)
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.18))
                    .frame(width: 14, height: 14)
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
            }
            Text(message)
                .font(GiltTokens.Typography.label)
                .foregroundStyle(GiltTokens.Palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.84)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(GiltTokens.Palette.hairline)
                    .frame(width: 44, height: 3)
                Capsule(style: .continuous)
                    .fill(accent)
                    .frame(width: max(3, 44 * progress), height: 3)
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 15)
        .padding(.vertical, 10)
        .background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(GiltTokens.Palette.hudSurface)
                LinearGradient(
                    colors: [accent.opacity(0.15), Color.clear],
                    startPoint: .leading,
                    endPoint: UnitPoint(x: 0.48, y: 0.5)
                )
                .clipShape(shape)
                LinearGradient(
                    colors: [GiltTokens.Palette.hudHighlight.opacity(0.24), Color.clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.55)
                )
                .clipShape(shape)
            }
            .shadow(color: GiltTokens.Palette.shadowLift.opacity(0.65), radius: 3, y: 1)
            .shadow(color: GiltTokens.Palette.shadowLift, radius: 13, y: 5)
        }
        .overlay(
            shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.85)
                .allowsHitTesting(false)
        )
        .scaleEffect(shown || reduceMotion ? 1.0 : 0.90)
        .opacity(shown || reduceMotion ? 1.0 : 0.0)
        .offset(dragOffset)
        .contentShape(shape)
        .onTapGesture { onDismiss() }
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { v in
                    dragOffset = CGSize(width: rubber(v.translation.width), height: rubber(v.translation.height))
                }
                .onEnded { v in
                    if abs(v.translation.height) > 22 || abs(v.predictedEndTranslation.height) > 48 {
                        onDismiss()
                    } else {
                        withAnimation(GiltMotion.toastExpand) { dragOffset = .zero }
                    }
                }
        )
        .onAppear {
            if reduceMotion || ShotTour.on {
                shown = true
                progress = 1
                return
            }
            withAnimation(GiltMotion.toastExpand) { shown = true }
            withAnimation(.linear(duration: max(0.8, dwellSeconds))) { progress = 1 }
        }
    }
}
