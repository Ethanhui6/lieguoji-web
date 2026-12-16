import Foundation
import SwiftUI

/// 历史事件触发依据的简洁说明视图，供事件批阅与编年史嵌入使用。
struct EventTriggerNote: View {
    private static let titleText = "触发依据"

    let reason: String?

    init(reason: String?) {
        self.reason = reason
    }

    private var normalizedReason: String? {
        guard let raw = reason else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        if let normalizedReason {
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.titleText)
                    .font(Theme.label)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilitySortPriority(2)

                Text(normalizedReason)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilitySortPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
