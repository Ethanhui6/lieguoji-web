import Foundation
import SwiftUI

struct BattleFactorNotes: View {
    struct Item: Identifiable {
        let id: String
        let source: String
        let target: String
        let notes: [String]
    }

    let items: [Item]
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(items: [Item]) { self.items = items }

    var body: some View {
        let list = items
        if let first = list.first {
            let rest = list.dropFirst()
            VStack(alignment: .leading, spacing: 6) {
                Text("最近交锋修正").font(Theme.label).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text("各项分别生效，不能直接相加").font(Theme.caption).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                itemRow(first)
                if expanded {
                    ForEach(rest) { itemRow($0).transition(reduceMotion ? AnyTransition.identity : .opacity) }
                }
                if !rest.isEmpty {
                    Button {
                        withAnimation(reduceMotion ? nil : GiltMotion.segmentSlide) { expanded.toggle() }
                    } label: {
                        Text(expanded ? "收起其余 \(rest.count) 项" : "展开其余 \(rest.count) 项")
                            .font(Theme.label).foregroundStyle(Theme.tealInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .accessibilityValue(expanded ? "已展开" : "已折叠")
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func itemRow(_ item: Item) -> some View {
        let sep = dynamicTypeSize.isAccessibilitySize ? "\n" : " · "
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(item.source) 出手\(sep)对手为\(item.target)")
                .font(Theme.label).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(item.notes.enumerated()), id: \.offset) { _, note in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("·").accessibilityHidden(true)
                    Text(note).fixedSize(horizontal: false, vertical: true)
                }.font(Theme.caption).foregroundStyle(Theme.ink2)
            }
        }.accessibilityElement(children: .combine)
    }
}
