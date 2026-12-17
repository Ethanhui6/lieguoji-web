import Foundation

/// Plain-Chinese peace settlement summary formatter (v43.6.3 / Build 762).
/// Turns raw `Settlement.Result` transfers, reparations, annexation, vassalization, and truce
/// metadata into crisp, jargon-free Chinese lines for chronicles and diplomacy boards.
public enum PeaceSummaryFormatter {
    public struct ClauseInput: Equatable, Sendable {
        public let victorName: String?
        public let loserName: String?
        public let primaryAttackerName: String
        public let primaryDefenderName: String
        public let annexation: Bool
        public let cededProvinceCount: Int
        public let cededProvinceNames: [String]
        public let reparationsGold: Int
        public let vassalizedNames: [String]
        public let convertedNames: [String]
        public let truceDays: Int

        public init(
            victorName: String?,
            loserName: String?,
            primaryAttackerName: String,
            primaryDefenderName: String,
            annexation: Bool,
            cededProvinceCount: Int,
            cededProvinceNames: [String] = [],
            reparationsGold: Int = 0,
            vassalizedNames: [String] = [],
            convertedNames: [String] = [],
            truceDays: Int = 180
        ) {
            self.victorName = victorName
            self.loserName = loserName
            self.primaryAttackerName = primaryAttackerName
            self.primaryDefenderName = primaryDefenderName
            self.annexation = annexation
            self.cededProvinceCount = max(0, cededProvinceCount)
            self.cededProvinceNames = cededProvinceNames
            self.reparationsGold = max(0, reparationsGold)
            self.vassalizedNames = vassalizedNames
            self.convertedNames = convertedNames
            self.truceDays = max(0, truceDays)
        }
    }

    public struct FormattedSummary: Equatable, Sendable {
        /// Short player-facing badge text for DiplomacyBoard / chronicle subtitle (e.g. "割地 3 州 · 赔款 420 两").
        public let compactTags: String
        /// Full plain-Chinese chronicle sentence summarizing winner, cessions, reparations, vassalage, and truce.
        public let chronicleLine: String
        /// True when no territory, gold, vassalage, or conversion changed hands.
        public let isWhitePeace: Bool
    }

    public static func format(_ input: ClauseInput) -> FormattedSummary {
        let atk = cleanName(input.primaryAttackerName, fallback: "攻方")
        let def = cleanName(input.primaryDefenderName, fallback: "守方")
        let victor = input.victorName.flatMap { cleanName($0, fallback: "") }.flatMap { $0.isEmpty ? nil : $0 }
        let loser = input.loserName.flatMap { cleanName($0, fallback: "") }.flatMap { $0.isEmpty ? nil : $0 }

        var tags: [String] = []
        var clauses: [String] = []

        if input.annexation {
            tags.append(input.cededProvinceCount > 0 ? "全境并吞（\(input.cededProvinceCount) 州）" : "全境并吞")
        } else if input.cededProvinceCount > 0 {
            tags.append("割地 \(input.cededProvinceCount) 州")
            let sample = input.cededProvinceNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if sample.isEmpty {
                clauses.append("割让 \(input.cededProvinceCount) 州")
            } else {
                let shown = sample.prefix(2).joined(separator: "、")
                let suffix = input.cededProvinceCount > 2 ? "等 \(input.cededProvinceCount) 州" : "共 \(input.cededProvinceCount) 州"
                clauses.append("割让\(shown)\(suffix)")
            }
        }

        if input.reparationsGold > 0 {
            tags.append("赔款 \(input.reparationsGold) 两")
            clauses.append("赔款 \(input.reparationsGold) 两")
        }

        let vassals = input.vassalizedNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !vassals.isEmpty {
            tags.append("称臣附庸")
            clauses.append("\(vassals.prefix(2).joined(separator: "、"))称臣附庸")
        }

        let converted = input.convertedNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !converted.isEmpty {
            tags.append("改奉国教")
            clauses.append("\(converted.prefix(2).joined(separator: "、"))改奉胜方信仰")
        }

        let isWhitePeace = !input.annexation && clauses.isEmpty
        let truceNote = input.truceDays > 0 ? "（停战 \(input.truceDays) 天）" : ""

        let line: String
        if input.annexation {
            let w = victor ?? atk
            let l = loser ?? def
            let countNote = input.cededProvinceCount > 0 ? "，收编 \(input.cededProvinceCount) 州" : ""
            line = "\(w)彻底并吞\(l)\(countNote)，战事终结。"
        } else if isWhitePeace {
            if let victor, let loser {
                line = "\(victor)与\(loser)缔结停战和约，双方按旧界休兵\(truceNote)。"
            } else {
                line = "\(atk)与\(def)缔结停战和约，双方按旧界休兵\(truceNote)。"
            }
        } else {
            let termText = clauses.joined(separator: "、")
            if let victor, let loser {
                line = "\(victor)在战局中胜出，\(loser)\(termText)\(truceNote)。"
            } else {
                line = "\(atk)与\(def)议和停战，约定\(termText)\(truceNote)。"
            }
        }

        let compact = tags.isEmpty ? "白和休兵" : tags.joined(separator: " · ")
        return FormattedSummary(compactTags: compact, chronicleLine: line, isWhitePeace: isWhitePeace)
    }

    private static func cleanName(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// Extracts concise player-facing treaty tags from a peace chronicle entry's text & reason
    /// so `ChronicleSheets` and `DiplomacyBoard` can surface key peace outcomes at a glance.
    public static func extractClauseBadges(text: String, reason: String) -> [String] {
        let combined = text + "\n" + reason
        let isPeace = combined.contains("停战") || combined.contains("和约") || combined.contains("议和") || combined.contains("并吞")
        guard isPeace else { return [] }

        var badges: [String] = []
        if combined.contains("彻底并吞") || combined.contains("全境并吞") || combined.contains("击灭并吞") {
            badges.append("全境并吞")
        } else if let ceded = firstNumber(after: ["割让", "割得", "割地"], in: combined, units: ["州", "省", "处"]) {
            if ceded > 0 { badges.append("割地 \(ceded) 州") }
        }
        if let gold = firstNumber(after: ["赔款"], in: combined, units: ["两", "金"]) {
            if gold > 0 { badges.append("赔款 \(gold) 两") }
        }
        if combined.contains("称臣附庸") || combined.contains("收为附庸") {
            badges.append("称臣附庸")
        }
        if combined.contains("改奉") || combined.contains("改信") {
            badges.append("改奉国教")
        }
        if let days = firstNumber(after: ["停战"], in: combined, units: ["天", "日"]) {
            if days > 0 { badges.append("停战 \(days) 天") }
        } else if badges.isEmpty && (combined.contains("按旧界休兵") || combined.contains("维持现有疆界") || combined.contains("不执行割地")) {
            badges.append("白和休兵")
        }
        return badges
    }

    private static func firstNumber(after prefixes: [String], in text: String, units: [String]) -> Int? {
        for prefix in prefixes {
            var searchRange = text.startIndex..<text.endIndex
            while let range = text.range(of: prefix, range: searchRange) {
                let tail = text[range.upperBound...]
                var digits = ""
                var idx = tail.startIndex
                var skipped = 0
                while idx < tail.endIndex && skipped < 14 {
                    let ch = tail[idx]
                    if ch.isNumber {
                        digits.append(ch)
                    } else if !digits.isEmpty {
                        if units.contains(where: { tail[idx...].hasPrefix($0) }) || ch == " " {
                            if ch == " " {
                                let afterSpace = tail.index(after: idx)
                                if afterSpace < tail.endIndex && units.contains(where: { tail[afterSpace...].hasPrefix($0) }) {
                                    return Int(digits)
                                }
                            } else {
                                return Int(digits)
                            }
                        }
                        break
                    } else if ch == "，" || ch == "。" || ch == "\n" {
                        break
                    } else {
                        skipped += 1
                    }
                    idx = tail.index(after: idx)
                }
                searchRange = range.upperBound..<text.endIndex
            }
        }
        return nil
    }
}
