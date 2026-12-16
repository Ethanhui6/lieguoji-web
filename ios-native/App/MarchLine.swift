import Foundation
import LieguojiCore

enum MarchLine {
    private static let maxDestinationCharacters = 16
    private static let itemSeparator = " · "
    static func text(
        moving: Bool,
        fighting: Bool,
        atSea: Bool,
        retreating: Bool,
        destination: String?,
        estimate: String?,
        headline: String
    ) -> String? {
        guard moving, !fighting, !atSea else {
            return nil
        }

        let normalizedHeadline = collapseWhitespace(headline)
        let headlineItems = extractHeadlineItems(from: normalizedHeadline)

        var items: [String] = []

        if let cleanedDestination = cleanDestination(destination) {
            let verb = retreating ? "撤往" : "前往"
            let fullDestinationItem = verb + cleanedDestination
            let displayDestinationItem = verb + truncate(
                cleanedDestination,
                maxCharacters: maxDestinationCharacters
            )
            if !headlineItems.contains(displayDestinationItem),
               !headlineItems.contains(fullDestinationItem) {
                items.append(displayDestinationItem)
            }
        }

        if let trustedEstimate = validatedEstimate(estimate, retreating: retreating),
           !headlineItems.contains(trustedEstimate) {
            items.append(trustedEstimate)
        }

        guard !items.isEmpty else {
            return nil
        }

        let combined = items.joined(separator: itemSeparator)
        return combined == normalizedHeadline ? nil : combined
    }

    private static func cleanDestination(_ raw: String?) -> String? {
        guard let raw = raw else {
            return nil
        }
        let collapsed = collapseWhitespace(raw)
        return collapsed.isEmpty ? nil : collapsed
    }

    /// Compare against the actual Core formatter. A stale warning or a route
    /// in the opposite direction is never an ETA for the current march.
    private static func validatedEstimate(_ raw: String?, retreating: Bool) -> String? {
        guard let raw, raw.utf8.prefix(193).count <= 192 else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = value.split(separator: " ")
        guard words.count == 3, let days = Int(words[1]), days > 0 else { return nil }
        let summary = MarchRouteReading.Summary(
            days: days, sea: value.hasPrefix("渡海"), mountain: value.contains("山地"),
            rough: value.contains("高原"), landing: false
        )
        return value == summary.text(retreating: retreating) ? value : nil
    }

    private static func extractHeadlineItems(from normalizedHeadline: String) -> Set<String> {
        guard !normalizedHeadline.isEmpty else {
            return []
        }
        var items: Set<String> = [normalizedHeadline]
        for part in normalizedHeadline.components(separatedBy: itemSeparator) {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                items.insert(trimmed)
            }
        }
        return items
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
    }

    private static func truncate(_ text: String, maxCharacters: Int) -> String {
        guard maxCharacters > 0, text.count > maxCharacters else {
            return text
        }
        guard maxCharacters > 1 else {
            return "…"
        }
        var head = String(text.prefix(maxCharacters - 1))
        while let last = head.last, last.isWhitespace || last.isNewline {
            head.removeLast()
        }
        return head + "…"
    }
}
