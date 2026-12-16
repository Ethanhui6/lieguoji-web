import SwiftUI

/// Keep the edit action and the historical record as separate controls.
struct PersonRecordRow: View {
    let name: String
    let lines: PersonRecordLines
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    let opening = !expanded
                    GameFeel.shared.tap()
                    withAnimation(reduceMotion ? nil : (opening ? Motion.categoryOpen : Motion.categoryClose)) {
                        expanded = opening
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(lines.heading)
                            .font(Theme.label).foregroundStyle(Theme.tealInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        InkIcon(glyph: .chevronDown, size: 14, weight: 1.65)
                            .foregroundStyle(Theme.ink2)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .accessibilityLabel(name + "，" + lines.heading)
                .accessibilityValue(expanded ? "已展开" : "已收起")

                if expanded {
                    ForEach(lines.notes, id: \.self) { text in
                        Text(text).font(Theme.caption).foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(lines.episodes) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.caption).font(Theme.caption).foregroundStyle(Theme.ink2)
                            Text(event.title).font(Theme.section).foregroundStyle(Theme.ink)
                            Text(event.choice).font(Theme.body).foregroundStyle(Theme.tealInk)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 5)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.bottom, expanded ? 10 : 0)
        }
    }
}
