import Foundation
import LieguojiCore

@main
struct HistoryChoiceEffectsProbe {
    private struct BadgeSnapshot: Equatable {
        let text: String
        let tone: String
    }

    static func main() {
        let allEvents = verifyAllHistoricalEvents()
        let buffBadgeCount = verifyBuffFormatsAndSpeed()
        let negativeCaseCount = verifyNegativeNumericCases()
        let spotCounts = verifySpotChecks()

        let totalSpotBadges = spotCounts.unitedFrontCount + spotCounts.mobilizeFrontCount
        precondition(allEvents.badges > 0, "Total allEvents badges must be non-empty")
        precondition(buffBadgeCount > 0, "Total buff verification badges must be non-empty")
        precondition(negativeCaseCount > 0, "Negative numeric case count must be non-empty")
        precondition(totalSpotBadges > 0, "Total spot-check badges must be non-empty")

        print(
            "[probe] PASS events=\(allEvents.events) choices=\(allEvents.choices) "
                + "clauses=\(allEvents.clauses) allEventsBadges=\(allEvents.badges) "
                + "buffBadges=\(buffBadgeCount) negativeCases=\(negativeCaseCount) "
                + "unitedFrontBadges=\(spotCounts.unitedFrontCount) "
                + "mobilizeFrontBadges=\(spotCounts.mobilizeFrontCount)"
        )
    }

    private static func verifyAllHistoricalEvents() -> (
        events: Int,
        choices: Int,
        nonEmptyEffectCodes: Int,
        clauses: Int,
        badgedClauses: Int,
        badges: Int
    ) {
        var eventCount = 0
        var choiceCount = 0
        var nonEmptyEffectCodeCount = 0
        var clauseCount = 0
        var badgedClauseCount = 0
        var totalBadgeCount = 0
        var toneCounts: [String: Int] = [:]
        var prefixClauseCounts: [String: Int] = [:]
        var prefixBadgeCounts: [String: Int] = [:]

        for event in HistoricalEvents.allEvents {
            eventCount += 1
            for choice in event.choices {
                choiceCount += 1
                let rawCode = unwrapEffectCode(choice.effectCode)
                let trimmedCode = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedCode.isEmpty {
                    nonEmptyEffectCodeCount += 1
                }

                for rawClause in rawCode.split(separator: "|", omittingEmptySubsequences: false) {
                    let clause = rawClause.trimmingCharacters(in: .whitespacesAndNewlines)
                    if clause.isEmpty {
                        continue
                    }

                    clauseCount += 1
                    let prefix = clausePrefix(clause)
                    prefixClauseCounts[prefix, default: 0] += 1

                    let badges = fetchBadges(for: clause)
                    if !badges.isEmpty {
                        badgedClauseCount += 1
                    }
                    totalBadgeCount += badges.count
                    prefixBadgeCounts[prefix, default: 0] += badges.count

                    for badge in badges {
                        toneCounts[badge.tone, default: 0] += 1
                    }
                }
            }
        }

        let toneSummary = toneCounts
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ", ")
        let prefixSummary = prefixClauseCounts
            .sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value)/\(prefixBadgeCounts[$0.key, default: 0])" }
            .joined(separator: ", ")

        print(
            "[allEvents] events=\(eventCount) choices=\(choiceCount) "
                + "nonEmptyEffectCodes=\(nonEmptyEffectCodeCount) clauses=\(clauseCount) "
                + "badgedClauses=\(badgedClauseCount) totalBadges=\(totalBadgeCount)"
        )
        print("[allEvents] tones={\(toneSummary)}")
        print("[allEvents] prefixes(clauses/badges)={\(prefixSummary)}")

        precondition(eventCount > 0, "HistoricalEvents.allEvents must not be empty")
        precondition(choiceCount > 0, "HistoricalEvents.allEvents choices must not be empty")
        precondition(clauseCount > 0, "Split effectCode clauses must not be empty")
        precondition(totalBadgeCount > 0, "effectModifierBadges across HistoricalEvents.allEvents must not be empty")

        return (
            events: eventCount,
            choices: choiceCount,
            nonEmptyEffectCodes: nonEmptyEffectCodeCount,
            clauses: clauseCount,
            badgedClauses: badgedClauseCount,
            badges: totalBadgeCount
        )
    }

    private static func verifyBuffFormatsAndSpeed() -> Int {
        let legacyBuffCode = "buff:germany:90:10:5:训练"
        let legacyBadges = fetchBadges(for: legacyBuffCode)
        print("[buff6] code=\(legacyBuffCode) count=\(legacyBadges.count) badges=\(formatBadges(legacyBadges))")
        precondition(!legacyBadges.isEmpty, "6-field legacy buff must produce badges")
        verifyAttackDefenseDays(
            badges: legacyBadges,
            attack: 10,
            defense: 5,
            days: 90,
            context: legacyBuffCode
        )
        verifyNoSpeedBonus(badges: legacyBadges, context: legacyBuffCode)

        let speed1Code = "buff:germany:训练:10:5:1:0:90"
        let speed1Badges = fetchBadges(for: speed1Code)
        print("[buff8_speed1] code=\(speed1Code) count=\(speed1Badges.count) badges=\(formatBadges(speed1Badges))")
        precondition(!speed1Badges.isEmpty, "8-field buff (speed=1) must produce badges")
        verifyAttackDefenseDays(
            badges: speed1Badges,
            attack: 10,
            defense: 5,
            days: 90,
            context: speed1Code
        )
        verifyNoSpeedBonus(badges: speed1Badges, context: speed1Code)

        let speed10Code = "buff:germany:训练:10:5:1.0:0:90"
        let speed10Badges = fetchBadges(for: speed10Code)
        print("[buff8_speed1_0] code=\(speed10Code) count=\(speed10Badges.count) badges=\(formatBadges(speed10Badges))")
        precondition(!speed10Badges.isEmpty, "8-field buff (speed=1.0) must produce badges")
        verifyAttackDefenseDays(
            badges: speed10Badges,
            attack: 10,
            defense: 5,
            days: 90,
            context: speed10Code
        )
        verifyNoSpeedBonus(badges: speed10Badges, context: speed10Code)
        precondition(
            speed1Badges == speed10Badges,
            "8-field buff speed=1 and speed=1.0 should produce identical badges"
        )

        let speed118Code = "buff:germany:训练:10:5:1.18:0:90"
        let speed118Badges = fetchBadges(for: speed118Code)
        print("[buff8_speed1_18] code=\(speed118Code) count=\(speed118Badges.count) badges=\(formatBadges(speed118Badges))")
        precondition(!speed118Badges.isEmpty, "8-field buff (speed=1.18) must produce badges")
        verifyAttackDefenseDays(
            badges: speed118Badges,
            attack: 10,
            defense: 5,
            days: 90,
            context: speed118Code
        )
        verifySpeedBonusPercent(
            badges: speed118Badges,
            percent: 18,
            baselineBadges: speed1Badges,
            context: speed118Code
        )

        return legacyBadges.count + speed1Badges.count + speed10Badges.count + speed118Badges.count
    }

    private static func verifyNegativeNumericCases() -> Int {
        let nonFiniteSpeedCases: [String] = [
            "buff:germany:训练:10:5:nan:0:90",
            "buff:germany:训练:10:5:-nan:0:90",
            "buff:germany:训练:10:5:inf:0:90",
            "buff:germany:训练:10:5:+inf:0:90",
            "buff:germany:训练:10:5:-inf:0:90",
            "buff:germany:训练:10:5:infinity:0:90",
            "buff:germany:训练:10:5:-infinity:0:90",
            "buff:germany:训练:10:5:1e309:0:90",
            "buff:germany:训练:10:5:-1e309:0:90",
        ]

        let overflowNumericCases: [String] = [
            "buff:germany:训练:10:5:1e17:0:90",
            "buff:germany:训练:10:5:-1e17:0:90",
            "buff:germany:训练:10:5:92233720368547758:0:90",
            "buff:germany:训练:10:5:-92233720368547758:0:90",
            "buff:germany:训练:10:5:9223372036854775807:0:90",
            "buff:germany:训练:10:5:9223372036854775808:0:90",
            "buff:germany:训练:10:5:1e20:0:90",
            "buff:germany:训练:10:5:-1e20:0:90",
            "buff:germany:训练:10:5:1e308:0:90",
            "buff:germany:训练:10:5:-1e308:0:90",
            "buff:germany:训练:10:5:99999999999999999999999:0:90",
            "buff:germany:训练:nan:inf:1e30:nan:1e30",
            "buff:germany:训练:1e30:-1e30:1.0:1e30:99999999999999999999999",
            "buff:germany:1e30:nan:inf:训练",
            "buff:germany:99999999999999999999999:99999999999999999999999:-99999999999999999999999:训练",
            "mobilize_front:roc:长沙:nan:inf",
            "mobilize_front:roc:长沙:1e30:99999999999999999999999",
        ]

        let nonFiniteTokenPattern = #"(?<![a-z])(?:nan|inf|infinity)(?![a-z])"#
        var testedCount = 0
        var totalReturnedBadges = 0

        for sample in nonFiniteSpeedCases {
            let badges = fetchBadges(for: sample)
            testedCount += 1
            totalReturnedBadges += badges.count
            let joined = joinedTexts(badges)
            precondition(
                !matchesRegex(joined.lowercased(), pattern: nonFiniteTokenPattern),
                "Non-finite token leaked into badge text for \(sample): \(joined)"
            )
            verifyNoSpeedBonus(badges: badges, context: sample)
            print("[negative_nonfinite] code=\(sample) count=\(badges.count) badges=\(formatBadges(badges))")
        }

        for sample in overflowNumericCases {
            let badges = fetchBadges(for: sample)
            testedCount += 1
            totalReturnedBadges += badges.count
            let joined = joinedTexts(badges)
            precondition(
                !matchesRegex(joined.lowercased(), pattern: nonFiniteTokenPattern),
                "Non-finite token leaked into badge text for \(sample): \(joined)"
            )
            print("[negative_overflow] code=\(sample) count=\(badges.count) badges=\(formatBadges(badges))")
        }

        let expectedCount = nonFiniteSpeedCases.count + overflowNumericCases.count
        precondition(testedCount == expectedCount && testedCount > 0, "Negative numeric cases must all execute")
        print("[negative] tested=\(testedCount) totalBadges=\(totalReturnedBadges)")
        return testedCount
    }

    private static func verifySpotChecks() -> (unitedFrontCount: Int, mobilizeFrontCount: Int) {
        let unitedFrontCode = "united_front:front:合作:roc:japan:ccp,roc"
        let unitedFrontBadges = fetchBadges(for: unitedFrontCode)
        print(
            "[spot] code=\(unitedFrontCode) count=\(unitedFrontBadges.count) "
                + "badges=\(formatBadges(unitedFrontBadges))"
        )
        precondition(!unitedFrontBadges.isEmpty, "united_front sample must produce non-empty badges")

        let mobilizeFrontCode = "mobilize_front:roc:长沙:3:60"
        let mobilizeFrontBadges = fetchBadges(for: mobilizeFrontCode)
        print(
            "[spot] code=\(mobilizeFrontCode) count=\(mobilizeFrontBadges.count) "
                + "badges=\(formatBadges(mobilizeFrontBadges))"
        )
        precondition(!mobilizeFrontBadges.isEmpty, "mobilize_front sample must produce non-empty badges")

        return (
            unitedFrontCount: unitedFrontBadges.count,
            mobilizeFrontCount: mobilizeFrontBadges.count
        )
    }

    private static func fetchBadges(for clause: String) -> [BadgeSnapshot] {
        let rawBadges = HistoricalEvents.effectModifierBadges(effectCode: clause)
        var snapshots: [BadgeSnapshot] = []
        snapshots.reserveCapacity(rawBadges.count)
        for badge in rawBadges {
            let text: String = badge.text
            let tone: String = badge.tone
            precondition(
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "Badge text must not be empty for clause: \(clause)"
            )
            precondition(
                !tone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "Badge tone must not be empty for clause: \(clause)"
            )
            snapshots.append(BadgeSnapshot(text: text, tone: tone))
        }
        return snapshots
    }

    private static func verifyAttackDefenseDays(
        badges: [BadgeSnapshot],
        attack: Int,
        defense: Int,
        days: Int,
        context: String
    ) {
        let joined = joinedTexts(badges)
        let attackPattern = #"(?:攻[^0-9\-−+＋]*[+＋]?\s*\#(attack)(?![0-9])|[+＋]\s*\#(attack)%?\s*攻)"#
        let defensePattern = #"(?:防[^0-9\-−+＋]*[+＋]?\s*\#(defense)(?![0-9])|[+＋]\s*\#(defense)%?\s*防)"#
        let daysPattern = #"(?:(?<![0-9])\#(days)(?![0-9])\s*(?:天|日|d(?![A-Za-z]))|(?:天|持续|时长)[^0-9]*\#(days)(?![0-9]))"#

        precondition(
            matchesRegex(joined, pattern: attackPattern),
            "Expected attack +\(attack) in badges for \(context), got: \(joined)"
        )
        precondition(
            matchesRegex(joined, pattern: defensePattern),
            "Expected defense +\(defense) in badges for \(context), got: \(joined)"
        )
        precondition(
            matchesRegex(joined, pattern: daysPattern),
            "Expected duration \(days) days in badges for \(context), got: \(joined)"
        )
    }

    private static func verifyNoSpeedBonus(badges: [BadgeSnapshot], context: String) {
        let joined = joinedTexts(badges)
        let forbiddenSpeedPattern = #"速|加速|增速|移速|行军|机动|(?<![0-9])[+＋\-−]?\s*0%"#
        precondition(
            !matchesRegex(joined, pattern: forbiddenSpeedPattern),
            "Expected no speed bonus in badges for \(context), got: \(joined)"
        )
        precondition(
            !matchesRegex(joined, pattern: #"(?<![0-9])18%"#),
            "Unexpected 18% speed bonus in badges for \(context), got: \(joined)"
        )
    }

    private static func verifySpeedBonusPercent(
        badges: [BadgeSnapshot],
        percent: Int,
        baselineBadges: [BadgeSnapshot],
        context: String
    ) {
        let joined = joinedTexts(badges)
        let positivePercentPattern = #"(?<![0-9\-−])[+＋]?\s*\#(percent)%"#
        let negativePercentPattern = #"[-−]\s*\#(percent)%"#

        precondition(
            badges != baselineBadges,
            "Expected speed bonus badges for \(context) to differ from speed=1 baseline"
        )
        precondition(
            matchesRegex(joined, pattern: positivePercentPattern),
            "Expected +\(percent)% speed bonus in badges for \(context), got: \(joined)"
        )
        precondition(
            !matchesRegex(joined, pattern: negativePercentPattern),
            "Unexpected negative -\(percent)% speed text in badges for \(context), got: \(joined)"
        )
    }

    private static func unwrapEffectCode(_ value: String) -> String {
        value
    }

    private static func unwrapEffectCode(_ value: String?) -> String {
        value ?? ""
    }

    private static func clausePrefix(_ clause: String) -> String {
        if let colonIndex = clause.firstIndex(of: ":") {
            return String(clause[..<colonIndex])
        }
        return clause
    }

    private static func joinedTexts(_ badges: [BadgeSnapshot]) -> String {
        badges.map { $0.text }.joined(separator: " | ")
    }

    private static func formatBadges(_ badges: [BadgeSnapshot]) -> String {
        if badges.isEmpty {
            return "[]"
        }
        let items = badges.map { "(\($0.tone): \($0.text))" }.joined(separator: ", ")
        return "[\(items)]"
    }

    private static func matchesRegex(_ text: String, pattern: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            preconditionFailure("Invalid regex pattern: \(pattern)")
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
