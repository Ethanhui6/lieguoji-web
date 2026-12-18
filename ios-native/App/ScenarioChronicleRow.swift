import SwiftUI

/// 以细年线与横刻度对齐各卷。空间不足时将年款移到题名上方。
struct ScenarioChronicleRow: View {
    let year: String
    let title: String
    let region: String
    let situation: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Theme.hairline).frame(width: 1)
                Rectangle().fill(Theme.tealInk).frame(width: 8, height: 1.5).padding(.top, 13)
            }
            .frame(width: 8).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        date.fixedSize().frame(minWidth: 87, alignment: .leading)
                        label.fixedSize(horizontal: true, vertical: false)
                    }
                }
                VStack(alignment: .leading, spacing: 4) { date; label }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                .foregroundStyle(Theme.ink2).accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var date: some View {
        Text(year).font(Theme.label).foregroundStyle(Theme.tealInk).monospacedDigit()
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Theme.serif(17)).foregroundStyle(Theme.ink)
            Text("\(region) · \(situation)").font(Theme.caption).foregroundStyle(Theme.ink2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
