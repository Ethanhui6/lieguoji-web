import SwiftUI

struct StatisticsOpeningChart: View {
    let items: [GiltBarChartItem]
    let onSelect: (GiltBarChartItem) -> Void

    var body: some View {
        let displayedItems = Array(items.prefix(StatisticsOpeningChartLayout.maxItems))

        ZStack {
            StatisticsOpeningChartCanvas(items: displayedItems)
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

    var body: some View {
        Canvas { context, size in
            StatisticsOpeningChartRenderer.draw(
                items: items,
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
    static let dividerLineWidth: CGFloat = 1
    static let barBorderHighlightWidth: CGFloat = 1
    static let barBorderRegularWidth: CGFloat = 0.5
    static let minLabelDrawWidth: CGFloat = 8
}

private enum StatisticsOpeningChartRenderer {
    static func draw(
        items: [GiltBarChartItem],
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

        let maxValue: Double = items
            .map(\.value)
            .filter { $0.isFinite && $0 > 0 }
            .max() ?? 0


        let dividerY = barAreaHeight + StatisticsOpeningChartLayout.dividerLineWidth * 0.5
        var dividerPath = Path()
        dividerPath.move(to: CGPoint(x: 0, y: dividerY))
        dividerPath.addLine(to: CGPoint(x: size.width, y: dividerY))
        context.stroke(
            dividerPath,
            with: .color(GiltTokens.Palette.hairline),
            lineWidth: StatisticsOpeningChartLayout.dividerLineWidth
        )

        let labelTopY = barAreaHeight + StatisticsOpeningChartLayout.dividerLineWidth
        let labelHeight = max(0, size.height - labelTopY)
        let labelCenterY = labelTopY + labelHeight * 0.5
        let valueMaxWidth = max(0, slotWidth + StatisticsOpeningChartLayout.columnSpacing - 2)

        for (index, item) in items.enumerated() {
            let slotX = CGFloat(index) * (slotWidth + StatisticsOpeningChartLayout.columnSpacing)
            let centerX = slotX + slotWidth * 0.5

            let safeValue: Double = item.value.isFinite ? max(0, item.value) : 0
            let ratio: CGFloat = maxValue > 0 ? CGFloat(min(1, safeValue / maxValue)) : 0
            let barHeight: CGFloat = safeValue > 0
                ? max(StatisticsOpeningChartLayout.minBarHeight, maxBarHeight * ratio)
                : StatisticsOpeningChartLayout.zeroBarHeight

            let barRect = CGRect(
                x: centerX - barWidth * 0.5,
                y: barAreaHeight - barHeight,
                width: barWidth,
                height: barHeight
            )
            let barPath = topRoundedBarPath(
                in: barRect,
                radius: StatisticsOpeningChartLayout.barCornerRadius
            )

            let barColors: [Color]
            if item.highlighted {
                barColors = [GiltTokens.Palette.amber, GiltTokens.Palette.goldDeep]
            } else {
                barColors = [GiltTokens.Palette.gold.opacity(0.56), GiltTokens.Palette.gold.opacity(0.22)]
            }

            context.fill(
                barPath,
                with: .linearGradient(
                    Gradient(colors: barColors),
                    startPoint: CGPoint(x: barRect.midX, y: barRect.minY),
                    endPoint: CGPoint(x: barRect.midX, y: barRect.maxY)
                )
            )
            context.stroke(
                barPath,
                with: .color(
                    item.highlighted
                        ? GiltTokens.Palette.goldDeep
                        : GiltTokens.Palette.goldDeep.opacity(0.32)
                ),
                lineWidth: item.highlighted
                    ? StatisticsOpeningChartLayout.barBorderHighlightWidth
                    : StatisticsOpeningChartLayout.barBorderRegularWidth
            )

            guard slotWidth >= StatisticsOpeningChartLayout.minLabelDrawWidth else { continue }

            let valueColor: Color = item.highlighted
                ? GiltTokens.Palette.ink
                : GiltTokens.Palette.secondary
            let valueText = resolvedFittingText(
                item.displayValue,
                font: GiltTokens.Typography.numeral(10.8),
                compactFont: { GiltTokens.Typography.numeral(10.8 * $0) },
                color: valueColor,
                maxWidth: valueMaxWidth,
                maxHeight: StatisticsOpeningChartLayout.valueBandHeight,
                in: context
            )
            context.draw(
                valueText,
                at: CGPoint(x: centerX, y: barRect.minY - StatisticsOpeningChartLayout.valueBarGap),
                anchor: .bottom
            )

            let labelColor: Color = item.highlighted
                ? GiltTokens.Palette.ink
                : GiltTokens.Palette.secondary
            let labelText = resolvedFittingText(
                item.label,
                font: GiltTokens.Typography.sans(11),
                compactFont: { GiltTokens.Typography.sans(11 * $0) },
                color: labelColor,
                maxWidth: slotWidth,
                maxHeight: labelHeight,
                in: context
            )
            context.draw(
                labelText,
                at: CGPoint(x: centerX, y: labelCenterY),
                anchor: .center
            )
        }
    }

    private static func topRoundedBarPath(in rect: CGRect, radius: CGFloat) -> Path {
        let clampedRadius = min(radius, rect.width * 0.5, rect.height)
        var path = Path()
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
        return path
    }

    private static func resolvedFittingText(
        _ raw: String,
        font: Font, compactFont: (CGFloat) -> Font,
        color: Color,
        maxWidth: CGFloat,
        maxHeight: CGFloat,
        in context: GraphicsContext
    ) -> GraphicsContext.ResolvedText {
        let measureBounds = CGSize(width: CGFloat.greatestFiniteMagnitude, height: max(1, maxHeight))

        func resolve(_ string: String) -> GraphicsContext.ResolvedText {
            var resolved = context.resolve(Text(string).font(font))
            resolved.shading = .color(color)
            return resolved
        }

        let full = resolve(raw)
        guard maxWidth > 0, full.measure(in: measureBounds).width > maxWidth else {
            return full
        }

        // Fit the complete short score in one more pass. An ellipsis could
        // otherwise turn different scores into indistinguishable labels.
        let width = full.measure(in: measureBounds).width
        let scale = min(1, maxWidth / max(1, width))
        var compact = context.resolve(Text(raw).font(compactFont(scale)))
        compact.shading = .color(color)
        return compact
    }
}
