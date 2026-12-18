import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

struct ChipPicker<T: Hashable>: View {
    enum Style {
        case underline
        case pill
    }
    let items: [(T, String)]
    @Binding var selection: T
    var style: Style = .underline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.nationReading) private var reading
    @Namespace private var pill
    var body: some View {
        strip.animation(reduceMotion ? nil : (reading ? GiltMotion.readingChange : GiltMotion.segmentSlide), value: selection)
    }
    @ViewBuilder private var strip: some View {
        if style == .pill {
            HStack(spacing: 3) {
                ForEach(items.indices, id: \.self) { i in
                    pillChip(items[i])
                }
            }
            .padding(3)
            .background(GiltTokens.Palette.bar, in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
        } else {
            let useScroll = items.count > 5 || (items.count == 5 && items.contains { $0.1.count > 4 })
            VStack(spacing: 0) {
                if useScroll {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 20) {
                                ForEach(items.indices, id: \.self) { i in
                                    chip(items[i], segmented: false)
                                        .id(items[i].0)
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                        .onAppear { proxy.scrollTo(selection, anchor: .center) }
                        .onChange(of: selection) { _, next in
                            withAnimation(reduceMotion ? nil : (reading ? GiltMotion.readingChange : Motion.tap)) { proxy.scrollTo(next, anchor: .center) }
                        }
                    }
                } else {
                    HStack(spacing: 0) {
                        ForEach(items.indices, id: \.self) { i in
                            chip(items[i], segmented: true)
                        }
                    }
                }
                Rectangle().fill(Theme.hairline).frame(height: 0.75)
            }
        }
    }
    private func pillChip(_ item: (T, String)) -> some View {
        let on = item.0 == selection
        return Button {
            guard selection != item.0 else { return }
            if reading { GiltHaptics.shared.selection() }
            selection = item.0
        } label: {
            Text(item.1)
                .font(Theme.kai(14))
                .tracking(0.3)
                .foregroundStyle(on ? Theme.tealInk : GiltTokens.Palette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .padding(.vertical, 6)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background {
                    if on {
                        Capsule(style: .continuous)
                            .fill(GiltTokens.Palette.mark)
                            .overlay(Capsule(style: .continuous).strokeBorder(GiltTokens.Palette.selectedGlassRim, lineWidth: 0.85))
                            .matchedGeometryEffect(id: "chip-pill", in: pill)
                    }
                }
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.giltSubtle)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
    private func chip(_ item: (T, String), segmented: Bool) -> some View {
        let on = item.0 == selection
        return Button {
            guard selection != item.0 else { return }
            if reading { GiltHaptics.shared.selection() }
            selection = item.0
        } label: {
            VStack(spacing: 8) {
                Text(item.1)
                    .font(GiltTokens.Typography.label)
                    .tracking(0.4)
                    .foregroundStyle(on ? Theme.tealInk : GiltTokens.Palette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                ZStack {
                    Color.clear.frame(height: 2.5)
                    if on {
                        Capsule(style: .continuous)
                            .fill(Theme.tealInk)
                            .frame(height: 2.5)
                            .matchedGeometryEffect(id: "chip-underline", in: pill)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.horizontal, segmented ? 4 : 2)
            .frame(maxWidth: segmented ? .infinity : nil)
            .frame(minHeight: GiltTokens.Space.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltSubtle)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// − value + (replaces the system stepper).
struct PaperStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String
    /// − value + with whole-button hit areas (the bare icons were easy to miss inside a scrolling
    /// sheet), hold to repeat, a tick of haptics, and a slider beneath for big moves.
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Glyph.icon(title, size: 15).frame(width: Theme.Layout.iconGutter, alignment: .center)
                    Text(title).font(Theme.body).foregroundStyle(Theme.ink2)
                }
                Spacer()
                stepButton("minus", -1)
                EditorialValueText(unit.isEmpty ? "\(value)" : "\(value)\(unit)", size: 17, color: GiltTokens.Palette.ink)
                    .frame(minWidth: 64)
                    .contentTransition(.numericText(value: Double(value)))
                    .animation(GiltMotion.stepperRoll, value: value)
                stepButton("plus", 1)
            }
            // The bare track for big moves: the title and the value are already on the line above.
            PaperTrack(value: Binding(get: { Double(value) }, set: { let v = Int($0.rounded()); if v != value { value = v; GameFeel.shared.tap() } }),
                       range: Double(range.lowerBound)...Double(range.upperBound), step: 1, onEditingChanged: nil)
                .padding(.leading, 4)
        }
    }
    private func stepButton(_ symbol: String, _ delta: Int) -> some View {
        let enabled = delta < 0 ? value > range.lowerBound : value < range.upperBound
        return Button { change(delta) } label: {
            InkIcon(glyph: delta < 0 ? .minus : .plus, size: 14, weight: 1.85)
                .foregroundStyle(enabled ? Theme.ink : Theme.ink2.opacity(0.4))
                .frame(width: 44, height: 44)
                .background(Theme.paperLight, in: Circle())
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 0.75))
                .contentShape(Circle())
        }
        .buttonStyle(GiltSpringButtonStyle(variant: .subtle, hapticEnabled: false))
        .disabled(!enabled)
        .accessibilityLabel(delta < 0 ? "减少" + title : "增加" + title)
        .onDisappear { repeatTask?.cancel(); repeatTask = nil }
        .onLongPressGesture(minimumDuration: 0.38, maximumDistance: 8, pressing: { pressing in
            repeatTask?.cancel()
            guard pressing, enabled else { return }
            repeatTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 380_000_000)
                while !Task.isCancelled && (delta < 0 ? value > range.lowerBound : value < range.upperBound) {
                    change(delta)
                    try? await Task.sleep(nanoseconds: 90_000_000)
                }
            }
        }, perform: {})
    }
    @State private var repeatTask: Task<Void, Never>?
    private func change(_ delta: Int) {
        guard delta < 0 ? value > range.lowerBound : value < range.upperBound else { return }
        let next = min(range.upperBound, max(range.lowerBound, value + delta))
        if next != value {
            withAnimation(GiltMotion.stepperRoll) { value = next }
            GiltHaptics.shared.selection()
        } else {
            GiltHaptics.shared.confirmRigid()
        }
    }
}

/// Gilt Frontispiece 典籍方润开关（彻底淘汰老式大圆胶囊与厚阴影，采用 6pt 细槽 + 4pt 素白滑块 + 弹簧回弹与刻度触觉）。
/// Only the brass slider moves. A settings change must not animate the entire parent sheet.
struct PaperSwitch: View {
    @Environment(\.nationReading) private var reading
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button {
            on.toggle()
            if GameFeel.shared.haptics {
                if reading { GiltHaptics.shared.selection() }
                else { GiltHaptics.shared.tapLight() }
            }
        } label: {
            HStack(spacing: 10) {
                Glyph.icon(title, size: 15, fallback: .settings)
                Text(title).font(GiltTokens.Typography.body).foregroundStyle(GiltTokens.Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(PaperLeverStyle(on: on))
        .accessibilityLabel(title)
        .accessibilityValue(on ? "已开启" : "已关闭")
    }
}

private struct PaperLeverStyle: ButtonStyle {
    let on: Bool
    @Environment(\.nationReading) private var reading
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.layoutDirection) private var direction
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let held = configuration.isPressed && !reduced && !reading
        let sign: CGFloat = (on == (direction == .leftToRight)) ? 1 : -1
        return HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 0)
            ZStack {
                Capsule().fill(on ? Theme.mark : Theme.wash)
                    .overlay(Capsule().strokeBorder(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.8))
                Capsule().fill(on ? Theme.commandSurface : Theme.ink2.opacity(0.73))
                    .frame(width: held ? 25 : 20, height: 20)
                    .overlay {
                        PhosphorIcon(glyph: .check, size: 12, weight: .fill)
                            .foregroundStyle(Theme.onAccent).opacity(on ? 1 : 0)
                    }
                    .offset(x: sign * (held ? 8 : 10.5))
            }
            .frame(width: 47, height: 26)
            .animation(reduced ? nil : GiltMotion.pressDown, value: held)
            .opacity(reading && configuration.isPressed ? 0.92 : 1)
            .animation(reduced ? nil : (reading ? GiltMotion.readingChange : GiltMotion.segmentSlide), value: on)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 3)
        .frame(minHeight: GiltTokens.Space.minTouch)
        .contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.55)
    }
}

/// Nation chips in a wrapping grid (replaces the system menu picker).
struct NationGrid: View {
    @Environment(\.nationReading) private var reading
    @Environment(\.accessibilityReduceMotion) private var reduced
    let map: WorldMap
    let nations: [Int]
    @Binding var selection: Int
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
            ForEach(nations, id: \.self) { n in
                let on = n == selection
                Button {
                    guard !on else { return }
                    if reading { GiltHaptics.shared.selection() }
                    withAnimation(reduced ? nil : (reading ? GiltMotion.readingChange : Motion.tap)) { selection = n }
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(Names.color(map.meta.nations[n].color)).frame(width: 12, height: 12)
                        Text(map.meta.nations[n].name).font(Theme.body).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(Theme.ink).frame(maxWidth: .infinity).frame(minHeight: GiltTokens.Space.minTouch)
                    .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 1.1 : 0.8))
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// 大事传报（宣战、议和、攻克……）见 HeraldScene.swift。

// MARK: - fleets (open-sea worlds)

/// A stat on a memorial: the label, a large value and an optional gauge.
struct StatTile: View {
    let label: String
    let value: String
    var fraction: Double? = nil
    var warn = false
    /// 点一下数字即可修改: the tile becomes a button with a small brush mark.
    var edit: (() -> Void)? = nil
    /// In a strip where another tile has a bar, keep the room for one so every value sits on one line.
    var reserveBar = false
    /// 同一排 StatStrip 仅在全部列皆有对应水墨微标时统一显示图标，杜绝单列突兀带图标。
    var showIcon = true
    var body: some View {
        Group {
            if let edit {
                Button(action: edit) { content }
                    .buttonStyle(PressStyle())
            } else { content }
        }
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) {
                if showIcon, let s = Glyph.of(label) {
                    InkIcon(glyph: GameActionLabel.glyph(for: s) ?? .edict, size: 12.5, weight: 1.6)
                        .foregroundStyle(Theme.ink.opacity(0.76)).frame(width: 13)
                }
                Text(label)
                    .font(Theme.sans(12)).foregroundStyle(Theme.ink2)
                    .lineLimit(1).minimumScaleFactor(0.68).layoutPriority(1)
            }
            .frame(height: 16, alignment: .leading)
            EditorialValueText(value, size: 20, color: warn ? Theme.seal : Theme.ink)
                .frame(height: 26, alignment: .leading)
                .contentTransition(.numericText()).animation(Motion.tap, value: value)
            if let fraction {
                InkBar(fraction: fraction, color: warn ? Theme.seal : Theme.goldDeep, height: 2.0)
                    .animation(Motion.panel, value: fraction)
            } else if reserveBar { Color.clear.frame(height: 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// 平铺于宣纸上的四列核心数值栏（回归 4.3 极简直铺 + 经典正楷等宽数字 + 1px 淡墨纵线分割，零底盒套娃）。
struct StatStrip: View {
    let tiles: [StatTile]
    var showBottomRule: Bool = true
    private func tile(_ i: Int, _ bars: Bool, _ uniformIcons: Bool) -> StatTile {
        var t = tiles[i]
        t.reserveBar = bars
        t.showIcon = uniformIcons
        return t
    }
    var body: some View {
        let bars = tiles.contains { $0.fraction != nil }
        let uniformIcons = !tiles.isEmpty && tiles.allSatisfy { Glyph.of($0.label) != nil }
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(tiles.indices, id: \.self) { i in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(width: 0.75).frame(maxHeight: .infinity).padding(.vertical, 12) }
                    tile(i, bars, uniformIcons)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if showBottomRule {
                Rectangle().fill(Theme.hairline).frame(height: 0.75)
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }
}
