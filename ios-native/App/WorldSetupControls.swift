import SwiftUI

/// 新世界各区共用同一标题基线。短说明靠右，长说明自然换行。
struct WorldSetupHeading: View {
    let title: String
    let icon: PhosphorGlyph
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            PhosphorIcon(glyph: icon, size: 18, weight: .light)
                .foregroundStyle(Theme.ink2)
                .frame(width: Theme.Layout.iconGutter)
                .accessibilityHidden(true)
            Text(title).font(Theme.kai(17)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let detail {
                Text(detail).font(Theme.kai(13)).foregroundStyle(Theme.ink2)
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(minHeight: 28)
    }
}

struct WorldSetupChoice<Label: View>: View {
    let selected: Bool
    var radius: CGFloat = Theme.Control.cornerControl
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .foregroundStyle(selected ? Theme.tealInk : Theme.ink)
                .background(selected ? Theme.mark : Theme.folioSurface, in: shape)
                .overlay(shape.strokeBorder(selected ? Theme.goldRim : Theme.hairline, lineWidth: 1).allowsHitTesting(false))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Circle().fill(Theme.tealInk).frame(width: 5, height: 5)
                            .padding(8).accessibilityHidden(true).allowsHitTesting(false)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.giltStandard)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 点击数字精确输入，或长按加减、轻点及拖动刻度。每条路径写入同一份规范化绑定。
struct WorldSetupQuantity: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String
    @State private var editing = false
    @State private var draft = ""
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var entered: Int? {
        Int(draft.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.kai(15)).foregroundStyle(Theme.ink)
            Text("\(range.lowerBound)–\(range.upperBound) \(unit)")
                .font(Theme.kai(13)).foregroundStyle(Theme.ink2).monospacedDigit()
        }.fixedSize(horizontal: true, vertical: false)
    }

    private var numberBlock: some View {
        HStack(spacing: 4) {
            step(-1)
            Button {
                draft = String(value)
                editing = true
            } label: {
                Text("\(value) \(unit)").font(Theme.kai(17)).foregroundStyle(Theme.ink)
                    .monospacedDigit().lineLimit(1)
                    .frame(width: 76, height: GiltTokens.Space.minTouch)
                    .contentTransition(reduced ? .identity : .numericText(value: Double(value)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltSubtle)
            .accessibilityLabel("输入" + title)
            .accessibilityValue("\(value) \(unit)")
            .accessibilityIdentifier("setup.value." + unit)
            step(1)
        }
    }

    private func step(_ delta: Int) -> some View {
        let canChange = range.contains(value + delta)
        let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
        return Button {
            guard range.contains(value + delta) else { return }
            withAnimation(reduced ? nil : GiltMotion.stepperRoll) { value += delta }
        } label: {
            InkIcon(glyph: delta < 0 ? .minus : .plus, size: 16, weight: 1.8)
                .foregroundStyle(canChange ? Theme.ink : Theme.ink2.opacity(0.45))
                .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                .background(Theme.folioSurface, in: shape)
                .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false))
                .contentShape(shape)
        }
        .buttonStyle(.giltSubtle)
        .buttonRepeatBehavior(.enabled)
        .disabled(!canChange)
        .accessibilityLabel((delta < 0 ? "减少" : "增加") + title)
    }

    var body: some View {
        VStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { titleBlock; Spacer(minLength: 0); numberBlock }
                VStack(alignment: .leading, spacing: 4) { titleBlock; numberBlock }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            PaperTrack(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                       range: Double(range.lowerBound)...Double(range.upperBound), step: 1, onEditingChanged: nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue("\(value) \(unit)")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: value = min(range.upperBound, value + 1)
                    case .decrement: value = max(range.lowerBound, value - 1)
                    @unknown default: break
                    }
                }
        }
        .gameInputDialog(
            isPresented: $editing,
            title: "输入" + title,
            message: "请输入 \(range.lowerBound) 到 \(range.upperBound) 之间的整数。",
            placeholder: title,
            text: $draft,
            keyboardType: .numberPad,
            validator: { raw in
                guard let parsed = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
                return range.contains(parsed)
            },
            onConfirm: { raw in
                if let parsed = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)), range.contains(parsed) {
                    value = parsed
                }
            }
        )
    }
}
