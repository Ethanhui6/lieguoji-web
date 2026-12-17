import Foundation
import SwiftUI

/// 历史事件触发依据的简洁说明视图，供事件批阅与编年史嵌入使用。
struct EventTriggerNote: View {
    private let facts: [EventEvidenceFormatter.Line]

    init(reason: String?, firstDelay: String? = nil, latestBlock: String? = nil, recovery: String? = nil) {
        facts = EventEvidenceFormatter.lines(trigger: reason, firstDelay: firstDelay,
                                             latestBlock: latestBlock, recovery: recovery)
    }

    var body: some View {
        ForEach(facts, id: \.title) { fact in
            VStack(alignment: .leading, spacing: 4) {
                Text(fact.title)
                    .font(Theme.label)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilitySortPriority(2)

                let lines = EventEvidenceFormatter.detailLines(for: fact)
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(nil)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilitySortPriority(1 - Double(index))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
