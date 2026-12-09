import SwiftUI

/// UI 2.0「宋韵青绿典藏 · 流体秩序」高阶组件库：
/// 提供四阶材质容器、弹性朱砂滑块分段器、精绘双态网格卡片、状态微仪卡与可复用弹簧转场修饰器。

// MARK: - L2 精装册页卡（FolioCard）

struct FolioCard<Content: View>: View {
    var accent: Color? = nil
    var padding: CGFloat = Theme.Layout.cardPadding
    private let content: Content

    init(accent: Color? = nil, padding: CGFloat = Theme.Layout.cardPadding, @ViewBuilder content: () -> Content) {
        self.accent = accent
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerNote, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.folioSurface, in: shape)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    accent != nil ? accent!.opacity(0.62) : Theme.folioBorder,
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
            )
    }
}

// MARK: - 金线卷首山河盾徽（FrontispieceShieldEmblem，1pt 纯淡金线描，零填充、零投影，透底适配任意背景）

struct FrontispieceShieldEmblem: View {
    var width: CGFloat = 76
    var height: CGFloat = 104
    var mini: Bool = false

    private static func shieldPath(in rect: CGRect, inset: CGFloat = 0) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let shoulderY = r.minY + r.height * (112.0 / 150.0)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: shoulderY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: shoulderY))
        p.closeSubpath()
        return p
    }

    var body: some View {
        let strokeW: CGFloat = height <= 68 ? 0.8 : 1.0
        Canvas { ctx, size in
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: strokeW, dy: strokeW)
            let outer = Self.shieldPath(in: bounds)
            let gold = GraphicsContext.Shading.color(Theme.goldRim)
            let goldFine = GraphicsContext.Shading.color(Theme.goldRim.opacity(0.72))

            ctx.drawLayer { layer in
                layer.clip(to: outer)
                if mini {
                    let inner = Self.shieldPath(in: bounds, inset: 2.8)
                    layer.stroke(inner, with: goldFine, lineWidth: 0.65)
                    let midY = bounds.minY + bounds.height * 0.57
                    var peak = Path()
                    peak.move(to: CGPoint(x: bounds.minX + 4.5, y: midY))
                    peak.addLine(to: CGPoint(x: bounds.midX, y: bounds.minY + bounds.height * 0.30))
                    peak.addLine(to: CGPoint(x: bounds.maxX - 4.5, y: midY))
                    layer.stroke(peak, with: gold, style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round))
                    var wave = Path()
                    wave.move(to: CGPoint(x: bounds.minX + 5.5, y: midY + bounds.height * 0.12))
                    wave.addQuadCurve(
                        to: CGPoint(x: bounds.maxX - 5.5, y: midY + bounds.height * 0.12),
                        control: CGPoint(x: bounds.midX, y: midY + bounds.height * 0.07)
                    )
                    layer.stroke(wave, with: goldFine, style: StrokeStyle(lineWidth: 0.65, lineCap: .round))
                    return
                }

                // 17 道卷首隐日细芒（遵循 Gilt Frontispiece 110×150 盾徽构图，居中略低于中线向上扇形放射）
                let sun = CGPoint(x: bounds.midX, y: bounds.minY + bounds.height * 0.56)
                let rayLen = max(bounds.width, bounds.height) * 0.96
                var rays = Path()
                for i in 0..<17 {
                    let t = Double(i) / 16.0
                    let ang = -Double.pi * 0.95 + t * Double.pi * 0.90
                    rays.move(to: sun)
                    rays.addLine(to: CGPoint(
                        x: sun.x + CGFloat(cos(ang)) * rayLen,
                        y: sun.y + CGFloat(sin(ang)) * rayLen
                    ))
                }
                layer.stroke(rays, with: goldFine, style: StrokeStyle(lineWidth: 0.65, lineCap: .round))

                // 使用 destinationOut 擦除山峦与水域背后的光芒，使盾徽 100% 纯线透底、零白块灰块！
                let shoreY = bounds.minY + bounds.height * 0.59
                var farRidge = Path()
                farRidge.move(to: CGPoint(x: bounds.minX - 2, y: shoreY))
                farRidge.addLine(to: CGPoint(x: bounds.minX + bounds.width * 0.24, y: bounds.minY + bounds.height * 0.42))
                farRidge.addLine(to: CGPoint(x: bounds.minX + bounds.width * 0.44, y: bounds.minY + bounds.height * 0.50))
                farRidge.addLine(to: CGPoint(x: bounds.minX + bounds.width * 0.68, y: bounds.minY + bounds.height * 0.37))
                farRidge.addLine(to: CGPoint(x: bounds.maxX + 2, y: shoreY))
                farRidge.closeSubpath()
                layer.blendMode = .destinationOut
                layer.fill(farRidge, with: .color(Theme.ink))
                layer.blendMode = .normal
                layer.stroke(farRidge, with: gold, style: StrokeStyle(lineWidth: strokeW * 0.88, lineJoin: .round))

                var nearPeak = Path()
                nearPeak.move(to: CGPoint(x: bounds.minX + bounds.width * 0.14, y: shoreY))
                nearPeak.addLine(to: CGPoint(x: bounds.midX, y: bounds.minY + bounds.height * 0.33))
                nearPeak.addLine(to: CGPoint(x: bounds.minX + bounds.width * 0.86, y: shoreY))
                nearPeak.closeSubpath()
                layer.blendMode = .destinationOut
                layer.fill(nearPeak, with: .color(Theme.ink))
                layer.blendMode = .normal
                layer.stroke(nearPeak, with: gold, style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

                var spine = Path()
                spine.move(to: CGPoint(x: bounds.midX, y: bounds.minY + bounds.height * 0.33))
                spine.addLine(to: CGPoint(x: bounds.midX - bounds.width * 0.04, y: shoreY))
                layer.stroke(spine, with: goldFine, lineWidth: 0.7)

                // 盾底江海错列细波（纯透明擦除 + 淡金波纹）
                var waterFill = Path()
                waterFill.addRect(CGRect(x: bounds.minX - 2, y: shoreY, width: bounds.width + 4, height: bounds.maxY - shoreY + 2))
                layer.blendMode = .destinationOut
                layer.fill(waterFill, with: .color(Theme.ink))
                layer.blendMode = .normal

                var waves = Path()
                waves.move(to: CGPoint(x: bounds.minX, y: shoreY))
                waves.addQuadCurve(
                    to: CGPoint(x: bounds.maxX, y: shoreY),
                    control: CGPoint(x: bounds.midX, y: shoreY - 2.2)
                )
                let rowStep = bounds.height * 0.056
                let segW = bounds.width / 6.0
                for row in 1...6 {
                    let y = shoreY + CGFloat(row) * rowStep
                    let shift: CGFloat = (row % 2 == 0) ? segW * 0.5 : 0
                    var x = bounds.minX - segW + shift
                    waves.move(to: CGPoint(x: x, y: y))
                    while x < bounds.maxX + segW {
                        waves.addLine(to: CGPoint(x: x + segW * 0.5, y: y - 1.9))
                        waves.addLine(to: CGPoint(x: x + segW, y: y))
                        x += segW
                    }
                }
                layer.stroke(waves, with: goldFine, style: StrokeStyle(lineWidth: 0.72, lineCap: .round, lineJoin: .round))
            }

            ctx.stroke(outer, with: gold, style: StrokeStyle(lineWidth: strokeW, lineJoin: .miter))
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - 1pt 淡金空心重点卡（GiltOutlinedCard：每屏至多一处，零填充零投影）

struct GiltOutlinedCard<Content: View>: View {
    var padding: CGFloat = 18
    private let content: Content

    init(padding: CGFloat = 18, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(shape.strokeBorder(Theme.goldRim, lineWidth: 1.0).allowsHitTesting(false))
    }
}

// MARK: - 刊印书架行（GiltShelfRow：迷你淡金双框盾徽 + 齐字左缩进 1pt 分割线 + 交互青尾标）

struct GiltShelfRow: View {
    let title: String
    let subtitle: String
    var trailing: String? = nil
    var showDivider: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 14) {
                    FrontispieceShieldEmblem(width: 26, height: 35, mini: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(Theme.serif(15.5))
                            .tracking(1.1)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if let trailing, !trailing.isEmpty {
                        HStack(spacing: 3) {
                            Text(trailing)
                                .font(Theme.sans(12.5))
                                .foregroundStyle(Theme.tealInk)
                            PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light)
                                .foregroundStyle(Theme.teal)
                        }
                        .fixedSize()
                    }
                }
                .frame(minHeight: 56)
                .contentShape(Rectangle())
                if showDivider {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(height: 0.9)
                        .padding(.leading, 40)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 刊印三列大号数值条（GiltStatTrio：44pt 垂直 1pt 细线分隔，零底盒零阴影）

struct GiltStatTrio: View {
    struct Item: Identifiable {
        let id: String
        let value: String
        let caption: String
        var warn: Bool = false
    }
    let items: [Item]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                if idx > 0 {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(width: 0.9, height: 44)
                }
                VStack(spacing: 4) {
                    EditorialValueText(item.value, size: 24, color: item.warn ? Theme.seal : Theme.ink)
                    Text(item.caption)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 8)
    }
}

// MARK: - 刊印刻线进度条（GiltRuledProgress：1pt 轨道 + 2pt 深哑金/青色细线）

struct GiltRuledProgress: View {
    let progress: Double
    var tint: Color = Theme.goldDeep

    var body: some View {
        let clamped = min(1.0, max(0.0, progress))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.hairline).frame(height: 1.0)
                Rectangle().fill(tint).frame(width: geo.size.width * clamped, height: 2.0)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 4)
    }
}

// MARK: - L1 云绢悬浮浮岛（CloudFloatingDeck：浅色清透纸霜 ↔ 深色 Obsidian Mist 零脏影高光描边）

struct CloudFloatingDeck<Content: View>: View {
    var cornerRadius: CGFloat = Theme.Control.cornerDeck
    var padding: CGFloat = 12
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(cornerRadius: CGFloat = Theme.Control.cornerDeck, padding: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let rimGradient = LinearGradient(
            colors: colorScheme == .dark
                ? [Theme.glassHighlight, Theme.cloudGlassStroke.opacity(0.42), Theme.cloudGlassStroke.opacity(0.75)]
                : [Theme.glassHighlight, Theme.cloudGlassStroke],
            startPoint: .top,
            endPoint: .bottom
        )
        content
            .padding(padding)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Theme.cloudGlass)
                }
            }
            .overlay(
                shape.strokeBorder(rimGradient, lineWidth: colorScheme == .dark ? 0.95 : 0.8)
                    .allowsHitTesting(false)
            )
            .shadow(color: Theme.shadowLift, radius: colorScheme == .dark ? 0 : 18, y: colorScheme == .dark ? 0 : 8)
    }
}

// MARK: - 弹性流体分段器（AtlasSegmentBar）

struct AtlasSegmentItem<T: Hashable>: Identifiable {
    let value: T
    let title: String
    var glyph: PhosphorGlyph? = nil
    var badge: String? = nil
    var id: T { value }
}

struct AtlasSegmentBar<T: Hashable>: View {
    let items: [AtlasSegmentItem<T>]
    @Binding var selection: T
    var style: Style = .capsuleTrack

    enum Style {
        case capsuleTrack
        case ribbonUnderline
    }

    @Namespace private var thumbNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if style == .capsuleTrack {
            HStack(spacing: 4) {
                ForEach(items) { item in
                    let active = item.value == selection
                    Button {
                        guard !active else { return }
                        GameFeel.shared.tap()
                        withAnimation(reduceMotion ? nil : Motion.springSegment) {
                            selection = item.value
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if let glyph = item.glyph {
                                PhosphorIcon(glyph: glyph, size: 13.5, weight: active ? .fill : .light)
                            }
                            Text(item.title)
                                .font(Theme.serif(13.8))
                                .tracking(0.5)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                            if let badge = item.badge, !badge.isEmpty {
                                Text(badge)
                                    .font(Theme.numeral(10.8))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(active ? Theme.mark : Theme.wash, in: Capsule())
                            }
                        }
                        .foregroundStyle(active ? Theme.tealInk : Theme.ink2)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                    .fill(Theme.folioSurface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                            .strokeBorder(Theme.goldRim, lineWidth: 0.95)
                                    )
                                    .matchedGeometryEffect(id: "atlas-seg-thumb", in: thumbNS)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            // 严格同心圆角：内滑块 6pt + 槽内距 4pt = 外槽 10pt
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl + 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerControl + 4, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.85)
            )
        } else {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(items) { item in
                                let active = item.value == selection
                                Button {
                                    guard !active else { return }
                                    GameFeel.shared.tap()
                                    withAnimation(reduceMotion ? nil : Motion.springSegment) {
                                        selection = item.value
                                    }
                                } label: {
                                    VStack(spacing: 7) {
                                        HStack(spacing: 5) {
                                            if let glyph = item.glyph {
                                                PhosphorIcon(glyph: glyph, size: 14, weight: active ? .fill : .light)
                                            }
                                            Text(item.title)
                                                .font(Theme.serif(14.5))
                                                .tracking(0.8)
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(active ? Theme.tealInk : Theme.ink2)
                                        ZStack {
                                            Color.clear.frame(height: 2.0)
                                            if active {
                                                Rectangle()
                                                    .fill(Theme.teal)
                                                    .frame(height: 2.0)
                                                    .matchedGeometryEffect(id: "atlas-ribbon-thumb", in: thumbNS)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 6)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(item.value)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .onAppear { proxy.scrollTo(selection, anchor: .center) }
                    .onChange(of: selection) { _, next in
                        withAnimation(reduceMotion ? nil : Motion.springSegment) {
                            proxy.scrollTo(next, anchor: .center)
                        }
                    }
                }
                Rectangle().fill(Theme.hairline).frame(height: 0.75)
            }
        }
    }
}

// MARK: - 典藏分节标题（AtlasSectionHeader）

struct AtlasSectionHeader: View {
    let title: String
    var glyph: PhosphorGlyph? = nil
    var trailing: String? = nil
    var accent: Color = Theme.goldDeep

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let glyph {
                PhosphorIcon(glyph: glyph, size: 13.5, weight: .light)
                    .foregroundStyle(Theme.ink2)
                    .alignmentGuide(.firstTextBaseline) { d in d.height * 0.82 }
            }
            Text(title)
                .font(Theme.serif(14.5))
                .tracking(1.1)
                .foregroundStyle(Theme.ink2)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.inkSoft)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 6)
    }
}

// MARK: - 精装状态微仪卡（FolioMetricPill）

struct FolioMetricPill: View {
    let label: String
    let value: String
    var glyph: PhosphorGlyph? = nil
    var tint: Color = Theme.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let glyph {
                    PhosphorIcon(glyph: glyph, size: 12, weight: .light)
                        .foregroundStyle(tint == Theme.ink ? Theme.ink2 : tint)
                }
                Text(label)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            EditorialValueText(value, size: 15.5, color: tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
    }
}

// MARK: - 精绘功能格按钮（FolioActionTile）

struct FolioActionTile: View {
    let title: String
    var subtitle: String? = nil
    let glyph: PhosphorGlyph
    var tint: Color = Theme.ink
    var destructive: Bool = false
    var active: Bool = false
    let action: () -> Void

    var body: some View {
        let accentColor = destructive ? Theme.seal : (active ? Theme.tealInk : tint)
        let fillColor: Color = destructive
            ? Theme.sealWash
            : (active ? Theme.mark : Theme.folioSurface)
        let strokeColor: Color = destructive
            ? Theme.seal.opacity(0.45)
            : (active ? Theme.goldRim : Theme.hairline)
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            VStack(spacing: subtitle == nil ? 6 : 4) {
                PhosphorIcon(glyph: glyph, size: 19, weight: (active || destructive) ? .fill : .light)
                    .foregroundStyle(accentColor)
                Text(title)
                    .font(Theme.label)
                    .foregroundStyle(destructive ? Theme.seal : Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.sans(10.8))
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: subtitle == nil ? 62 : 70)
            .padding(.horizontal, 6)
            .background(fillColor, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - 统一弹性入场与分页过渡修饰器

struct AtlasRevealModifier: ViewModifier {
    let appeared: Bool
    let delay: Double
    var yOffset: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : yOffset)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.975)
            .animation(reduceMotion ? nil : Motion.springCard.delay(delay), value: appeared)
    }
}

extension View {
    /// UI 2.0 弹性阶梯浮现动效（支持无障碍降动效）。
    func atlasReveal(_ appeared: Bool, index: Int = 0, yOffset: CGFloat = 16) -> some View {
        modifier(AtlasRevealModifier(appeared: appeared, delay: Motion.stagger(index), yOffset: yOffset))
    }

    /// UI 2.0 分页切换弹性滑入过渡（替代呆板 `.opacity`）。
    func atlasTabTransition<ID: Hashable>(id: ID) -> some View {
        self
            .id(id)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .offset(y: 10)).combined(with: .scale(scale: 0.988)),
                removal: .opacity.combined(with: .offset(y: -6))
            ))
            .animation(Motion.springSegment, value: id)
    }
}
