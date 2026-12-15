import Foundation

enum HistoryNoticeText {
    private static let datePrefixes = ["推演时间", "史料时间"]
    private static let dateSeparators: Set<Character> = ["：", ":", "·", "•"]

    static func heading(projection: Bool, resolved: Bool, sandbox: Bool, changed: Bool) -> String {
        if projection { return resolved ? "局势推演" : "推演抉择" }
        if !resolved { return sandbox ? "沙盘抉择" : "历史抉择" }
        return (sandbox || changed) ? "本局改写" : "历史记载"
    }

    static func badge(projection: Bool, primary: Bool) -> String {
        if projection { return primary ? "预设走向" : "另一走向" }
        return primary ? "史实路线" : "架空分支"
    }

    static func date(_ raw: String, projection: Bool) -> String {
        var body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let prefix = datePrefixes.first(where: { body.hasPrefix($0) }) {
            body = String(body.dropFirst(prefix.count).drop {
                $0.isWhitespace || $0.isNewline || dateSeparators.contains($0)
            })
        }
        guard !body.isEmpty else { return "" }
        return "\(projection ? "推演时间" : "史料时间")：\(body)"
    }
}
