import SwiftUI

struct StatisticsOpeningChart: View {
    let items: [GiltBarChartItem]
    let entering: Bool
    let onSelect: (GiltBarChartItem) -> Void

    init(
        items: [GiltBarChartItem],
        entering: Bool = false,
        onSelect: @escaping (GiltBarChartItem) -> Void
    ) {
        self.items = items
        self.entering = entering
        self.onSelect = onSelect
    }

    var body: some View {
        let displayedItems = items.count > StatisticsOpeningChartLayout.maxItems
            ? Array(items.prefix(StatisticsOpeningChartLayout.maxItems))
            : items

        ZStack {
            StatisticsOpeningChartCanvas(items: displayedItems, entering: entering)
                .equatable()

            HStack(spacing: StatisticsOpeningChartLayout.columnSpacing) {
                ForEach(displayedItems, id: \.id) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .accessibilityLabel("\(item.label)，\(item.displayValue)")
                    .accessibilityAddTraits(item.highlighted ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: StatisticsOpeningChartLayout.totalHeight)
    }
}

private struct StatisticsOpeningChartCanvas: View, Equatable {
    let items: [GiltBarChartItem]
    let entering: Bool

    var body: some View {
        Canvas { context, size in
            StatisticsOpeningChartRenderer.draw(
                items: items,
                entering: entering,
                in: context,
                size: size
            )
        }
        .accessibilityHidden(true)
    }
}

private enum StatisticsOpeningChartLayout {
    static let maxItems: Int = 7
    static let barAreaHeight: CGFloat = 84
    static let footerHeight: CGFloat = 21
    static let totalHeight: CGFloat = 105
    static let columnSpacing: CGFloat = 5
    static let maxBarWidth: CGFloat = 26
    static let barCornerRadius: CGFloat = 4
    static let barSlotInset: CGFloat = 4
    static let minSlotWidthForInset: CGFloat = 10
    static let minBarHeight: CGFloat = 4
    static let zeroBarHeight: CGFloat = 2
    static let valueBandHeight: CGFloat = 16
    static let valueBarGap: CGFloat = 3
    static let valueFontSize: CGFloat = 10.8
    static let labelFontSize: CGFloat = 11
    static let dividerLineWidth: CGFloat = 1
    static let barBorderHighlightWidth: CGFloat = 1
    static let barBorderRegularWidth: CGFloat = 0.5
    static let enteringRegularBarOpacity: Double = 0.42
    static let minLabelDrawWidth: CGFloat = 8
}

private enum StatisticsOpeningChartRenderer {
    private enum TextStyle {
        case numeral(CGFloat)
        case sans(CGFloat)

        func font(scale: CGFloat) -> Font {
            switch self {
            case .numeral(let size):
                return GiltTokens.Typography.numeral(size * scale)
            case .sans(let size):
                return GiltTokens.Typography.sans(size * scale)
            }
        }
    }

    private struct FittedText {
        let resolved: GraphicsContext.ResolvedText
        let scale: CGFloat
    }

    static func draw(
        items: [GiltBarChartItem],
        entering: Bool,
        in context: GraphicsContext,
        size: CGSize
    ) {
        guard !items.isEmpty, size.width > 0, size.height > 0 else { return }

        let count = items.count
        let totalSpacing = StatisticsOpeningChartLayout.columnSpacing * CGFloat(max(count - 1, 0))
        let slotWidth = max(0, (size.width - totalSpacing) / CGFloat(count))
        guard slotWidth > 0 else { return }

        let barAreaHeight = min(
            StatisticsOpeningChartLayout.barAreaHeight,
            max(0, size.height - StatisticsOpeningChartLayout.footerHeight)
        )
        let maxBarHeight = max(
            StatisticsOpeningChartLayout.minBarHeight,
            barAreaHeight - StatisticsOpeningChartLayout.valueBandHeight - StatisticsOpeningChartLayout.valueBarGap
        )
        let preferredBarWidth: CGFloat = slotWidth > StatisticsOpeningChartLayout.minSlotWidthForInset
            ? slotWidth - StatisticsOpeningChartLayout.barSlotInset
            : slotWidth
        let barWidth = min(StatisticsOpeningChartLayout.maxBarWidth, max(0, preferredBarWidth))
        let halfBarWidth = barWidth * 0.5
        let slotStep = slotWidth + StatisticsOpeningChartLayout.columnSpacing
        let halfSlotWidth = slotWidth * 0.5

        var maxValue: Double = 0
        for item in items {
            if item.value.isFinite && item.value > maxValue {
                maxValue = item.value
            }
        }

        let divider = CGRect(x: 0, y: barAreaHeight, width: size.width,
                             height: StatisticsOpeningChartLayout.dividerLineWidth)
        context.fill(Path(divider), with: .color(GiltTokens.Palette.hairline))

        func rect(_ index: Int, _ value: Double) -> CGRect {
            let height = resolvedBarHeight(for: value, maxValue: maxValue, maxBarHeight: maxBarHeight)
            return CGRect(x: CGFloat(index) * slotStep + halfSlotWidth - halfBarWidth,
                          y: barAreaHeight - height, width: barWidth, height: height)
        }

        let radius = StatisticsOpeningChartLayout.barCornerRadius
        if entering {
            var regular = Path(), highlighted = Path()
            for (index, item) in items.enumerated() {
                let bar = rect(index, item.value)
                if item.highlighted {
                    addTopRoundedBar(to: &highlighted, in: bar, radius: radius)
                } else {
                    addTopRoundedBar(to: &regular, in: bar, radius: radius)
                }
            }
            let opacity = StatisticsOpeningChartLayout.enteringRegularBarOpacity
            if !regular.isEmpty { context.fill(regular, with: .color(GiltTokens.Palette.gold.opacity(opacity))) }
            if !highlighted.isEmpty { context.fill(highlighted, with: .color(GiltTokens.Palette.amber)) }
        } else {
            let gold = GiltTokens.Palette.gold
            let edge = GiltTokens.Palette.goldDeep
            let lead = Gradient(colors: [GiltTokens.Palette.amber, edge])
            let normal = Gradient(colors: [gold.opacity(0.56), gold.opacity(0.22)])
            for (index, item) in items.enumerated() {
                let bar = rect(index, item.value)
                var path = Path()
                addTopRoundedBar(to: &path, in: bar, radius: radius)
                context.fill(path, with: .linearGradient(item.highlighted ? lead : normal,
                    startPoint: CGPoint(x: bar.midX, y: bar.minY), endPoint: CGPoint(x: bar.midX, y: bar.maxY)))
                let width = item.highlighted ? StatisticsOpeningChartLayout.barBorderHighlightWidth
                                             : StatisticsOpeningChartLayout.barBorderRegularWidth
                context.stroke(path, with: .color(item.highlighted ? edge : edge.opacity(0.32)), lineWidth: width)
            }
        }

        guard slotWidth >= StatisticsOpeningChartLayout.minLabelDrawWidth else { return }

        let labelTopY = barAreaHeight + StatisticsOpeningChartLayout.dividerLineWidth
        let labelHeight = max(0, size.height - labelTopY)
        let labelCenterY = labelTopY + labelHeight * 0.5
        let interiorValueMaxWidth = max(0, slotWidth + StatisticsOpeningChartLayout.columnSpacing - 2)
        let edgeValueMaxWidth = slotWidth
        let valueFont = GiltTokens.Typography.numeral(StatisticsOpeningChartLayout.valueFontSize)
        let labelFont = GiltTokens.Typography.sans(StatisticsOpeningChartLayout.labelFontSize)
        let highlightedTextShading = GraphicsContext.Shading.color(GiltTokens.Palette.ink)
        let regularTextShading = GraphicsContext.Shading.color(GiltTokens.Palette.secondary)
        let allowCompactFont = !entering

        for (index, item) in items.enumerated() {
            let centerX = CGFloat(index) * slotStep + halfSlotWidth
            let barHeight = resolvedBarHeight(
                for: item.value,
                maxValue: maxValue,
                maxBarHeight: maxBarHeight
            )
            let barTopY = barAreaHeight - barHeight
            let textShading = item.highlighted ? highlightedTextShading : regularTextShading

            if !item.displayValue.isEmpty {
                let isEdgeColumn = index == 0 || index == count - 1
                let valueMaxWidth = isEdgeColumn ? edgeValueMaxWidth : interiorValueMaxWidth
                let valueText = resolvedFittingText(
                    item.displayValue,
                    font: valueFont,
                    style: .numeral(StatisticsOpeningChartLayout.valueFontSize),
                    allowCompactFont: allowCompactFont,
                    shading: textShading,
                    maxWidth: valueMaxWidth,
                    maxHeight: StatisticsOpeningChartLayout.valueBandHeight,
                    in: context
                )
                drawFittedText(
                    valueText,
                    at: CGPoint(x: centerX, y: barTopY - StatisticsOpeningChartLayout.valueBarGap),
                    anchor: .bottom,
                    in: context
                )
            }

            if !item.label.isEmpty {
                let labelText = resolvedFittingText(
                    item.label,
                    font: labelFont,
                    style: .sans(StatisticsOpeningChartLayout.labelFontSize),
                    allowCompactFont: allowCompactFont,
                    shading: textShading,
                    maxWidth: slotWidth,
                    maxHeight: labelHeight,
                    in: context
                )
                drawFittedText(
                    labelText,
                    at: CGPoint(x: centerX, y: labelCenterY),
                    anchor: .center,
                    in: context
                )
            }
        }
    }

    private static func resolvedBarHeight(
        for rawValue: Double,
        maxValue: Double,
        maxBarHeight: CGFloat
    ) -> CGFloat {
        let safeValue: Double = rawValue.isFinite ? max(0, rawValue) : 0
        guard safeValue > 0 else {
            return StatisticsOpeningChartLayout.zeroBarHeight
        }
        let ratio: CGFloat = maxValue > 0 ? CGFloat(min(1, safeValue / maxValue)) : 0
        return max(StatisticsOpeningChartLayout.minBarHeight, maxBarHeight * ratio)
    }

    private static func addTopRoundedBar(
        to path: inout Path,
        in rect: CGRect,
        radius: CGFloat
    ) {
        guard rect.width > 0, rect.height > 0 else { return }
        let clampedRadius = min(radius, rect.width * 0.5, rect.height)
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + clampedRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + clampedRadius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - clampedRadius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + clampedRadius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
    }

    private static func resolvedFittingText(
        _ raw: String,
        font: Font,
        style: TextStyle,
        allowCompactFont: Bool,
        shading: GraphicsContext.Shading,
        maxWidth: CGFloat,
        maxHeight: CGFloat,
        in context: GraphicsContext
    ) -> FittedText {
        var full = context.resolve(Text(raw).font(font))
        guard maxWidth > 0 else {
            full.shading = shading
            return FittedText(resolved: full, scale: 1)
        }

        let measureBounds = CGSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: max(1, maxHeight)
        )
        let fullWidth = full.measure(in: measureBounds).width
        guard fullWidth.isFinite, fullWidth > maxWidth else {
            full.shading = shading
            return FittedText(resolved: full, scale: 1)
        }

        let fitScale = maxWidth / fullWidth
        guard allowCompactFont else {
            full.shading = shading
            return FittedText(resolved: full, scale: fitScale)
        }

        // Fit the complete short score/label in one compact pass without ellipsis,
        // and clamp via draw scale if nonlinear glyph metrics still exceed maxWidth.
        var compact = context.resolve(Text(raw).font(style.font(scale: fitScale)))
        compact.shading = shading
        let compactWidth = compact.measure(in: measureBounds).width
        let drawScale: CGFloat = (compactWidth.isFinite && compactWidth > maxWidth)
            ? maxWidth / compactWidth
            : 1
        return FittedText(resolved: compact, scale: drawScale)
    }

    private static func drawFittedText(
        _ text: FittedText,
        at point: CGPoint,
        anchor: UnitPoint,
        in context: GraphicsContext
    ) {
        if text.scale > 0 && text.scale < 1 {
            var scaledContext = context
            scaledContext.translateBy(x: point.x, y: point.y)
            scaledContext.scaleBy(x: text.scale, y: text.scale)
            scaledContext.draw(text.resolved, at: .zero, anchor: anchor)
        } else {
            context.draw(text.resolved, at: point, anchor: anchor)
        }
    }
}
