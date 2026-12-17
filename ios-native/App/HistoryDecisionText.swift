import Foundation

enum HistoryDecisionText {
    static func lines(
        title: String?,
        historical: Bool?,
        manual: Bool?,
        day: Int?,
        awaiting: Bool,
        changes: [String],
        reason: String?,
        delayedDay: Int?,
        participants: [String] = [],
        diversionNote: String? = nil
    ) -> [String] {
        let handovers = changes.compactMap { clean($0) }
        let summary = summaryLine(choice: clean(title), historical: historical, manual: manual, day: recordedDay(day), awaiting: awaiting)
        let actorsLine = participantsLine(participants)
        let diversion = clean(diversionNote)
        let delay = delayLine(reason: clean(reason), delayedDay: recordedDay(delayedDay), resolved: awaiting || summary != nil || !handovers.isEmpty || actorsLine != nil || diversion != nil)
        var result: [String] = []
        var seen = Set<String>()
        for line in [summary, actorsLine, diversion, delay].compactMap({ $0 }) + handovers where seen.insert(line).inserted {
            result.append(line)
        }
        return result
    }

    private static func participantsLine(_ participants: [String]) -> String? {
        var unique: [String] = []
        var seen = Set<String>()
        for raw in participants {
            guard let name = clean(raw), seen.insert(name).inserted else { continue }
            unique.append(name)
        }
        guard !unique.isEmpty else { return nil }
        return "参与方：" + unique.joined(separator: "、")
    }

    private static func summaryLine(choice: String?, historical: Bool?, manual: Bool?, day: Int?, awaiting: Bool) -> String? {
        if awaiting { return "尚待玩家决定" }
        let dayText = day.map { $0 == 0 ? "开局当日" : "开局第\($0)日" } ?? ""
        let action: String?
        switch (manual, choice) {
        case (.some(true), .some(let text)): action = "玩家亲选\(quote(text))"
        case (.some(false), .some(let text)): action = "自动选定\(quote(text))"
        case (.none, .some(let text)): action = "选定\(quote(text))"
        case (.some(true), .none): action = "由玩家亲选"
        case (.some(false), .none): action = "自动决定"
        case (.none, .none): action = nil
        }
        let branch = historical.map { $0 ? "顺应史实" : "改写史实" }
        let body = [action, branch].compactMap { $0 }.joined(separator: "，")
        if !body.isEmpty { return "\(dayText)\(body)" }
        return day.map { _ in "发生于" + dayText }
    }

    private static func delayLine(reason: String?, delayedDay: Int?, resolved: Bool) -> String? {
        guard reason != nil || delayedDay != nil else { return nil }
        let lead: String
        switch (resolved, delayedDay) {
        case (true, .some(0)): lead = "开局当日曾推迟"
        case (true, .some(let d)): lead = "开局第\(d)日曾推迟"
        case (true, .none): lead = "此前未按期发生"
        case (false, .some(0)): lead = "开局当日未按期发生"
        case (false, .some(let d)): lead = "开局第\(d)日未按期发生"
        case (false, .none): lead = "暂未按期发生"
        }
        guard let reason = reason else { return lead }
        let clause = reason.hasPrefix("因") || reason.hasPrefix("由于") ? reason : "因\(reason)"
        return "\(lead)，\(clause)"
    }

    private static func quote(_ text: String) -> String { text.hasPrefix("「") && text.hasSuffix("」") ? text : "「\(text)」" }
    private static func recordedDay(_ value: Int?) -> Int? { value.flatMap { $0 >= 0 ? $0 : nil } }
    private static func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
