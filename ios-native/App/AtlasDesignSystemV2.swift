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
        let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let accent {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.85), accent.opacity(0.25), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 2.2)
            }
            content
                .padding(padding)
        }
        .background(Theme.folioSurface, in: shape)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(Theme.folioBorder, lineWidth: 0.8)
                .allowsHitTesting(false)
        )
        .shadow(color: Theme.shadowSoft, radius: 7, y: 3)
    }
}

// MARK: - L1 云绢悬浮浮岛（CloudFloatingDeck）

struct CloudFloatingDeck<Content: View>: View {
    var cornerRadius: CGFloat = 20
    var padding: CGFloat = 14
    private let content: Content

    init(cornerRadius: CGFloat = 20, padding: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(Theme.cloudGlass, in: shape)
            .overlay(
                shape.strokeBorder(Theme.cloudGlassStroke, lineWidth: 0.85)
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: max(6, cornerRadius - 3), style: .continuous)
                    .strokeBorder(Theme.paperLight.opacity(0.65), lineWidth: 0.6)
                    .padding(2.5)
                    .allowsHitTesting(false)
            )
            .shadow(color: Theme.shadowLift, radius: 14, y: 6)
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
                                    .background(active ? Theme.paperLight.opacity(0.22) : Theme.sealWash, in: Capsule())
                            }
                        }
                        .foregroundStyle(active ? Theme.paperLight : Theme.ink2)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                    .fill(Theme.cinnabarGradient)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                            .strokeBorder(Theme.goldRim.opacity(0.45), lineWidth: 0.65)
                                    )
                                    .shadow(color: Theme.seal.opacity(0.22), radius: 4, y: 1.5)
                                    .matchedGeometryEffect(id: "atlas-seg-thumb", in: thumbNS)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(Theme.wash.opacity(0.82), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                    .strokeBorder(Theme.folioBorder, lineWidth: 0.75)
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
                                        .foregroundStyle(active ? Theme.seal : Theme.ink2)
                                        ZStack {
                                            Color.clear.frame(height: 2.2)
                                            if active {
                                                Capsule()
                                                    .fill(Theme.cinnabarGradient)
                                                    .frame(height: 2.2)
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
    var accent: Color = Theme.seal

    var body: some View {
        HStack(spacing: 8) {
            if let glyph {
                PhosphorIcon(glyph: glyph, size: 15, weight: .light)
                    .foregroundStyle(accent)
            } else {
                Capsule()
                    .fill(accent)
                    .frame(width: 3, height: 14)
            }
            Text(title)
                .font(Theme.serif(15.5))
                .tracking(1.3)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Theme.hairline, Theme.hairline.opacity(0)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.75)
            if let trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
            }
        }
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
        .background(Theme.paper.opacity(0.66), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.7)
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
        let accentColor = destructive ? Theme.seal : (active ? Theme.seal : tint)
        let fillColor: Color = destructive
            ? Theme.sealWash
            : (active ? Theme.sealWash : Theme.folioSurface)
        let strokeColor: Color = (destructive || active) ? Theme.seal.opacity(0.35) : Theme.folioBorder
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
