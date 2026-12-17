import Foundation

/// Pure, deterministic third-party diplomatic evaluator for historical event choices (v43.5.2 / Build 751).
/// Keeps neutrality, eliminated states, active truces, and player-rewritten diplomacy coherent
/// without altering pre-751 saves or primary-pair authored pact breaks.
public enum ThirdPartyEventPolicy {
    public static let revision = 751

    public struct NationState: Equatable, Sendable {
        public let specId: String
        public let nationId: String
        public let name: String
        public let alive: Bool
        public let permanentNeutral: Bool

        public init(specId: String, nationId: String, name: String, alive: Bool, permanentNeutral: Bool = false) {
            self.specId = specId
            self.nationId = nationId
            self.name = name
            self.alive = alive
            self.permanentNeutral = permanentNeutral
        }
    }

    public struct PairRelation: Equatable, Sendable {
        public let atWar: Bool
        public let truceDaysLeft: Int
        /// Same alliance or active defense treaty.
        public let allied: Bool
        /// Active non-aggression pact.
        public let hasPact: Bool
        /// One side is allied with an active war enemy of the other.
        public let opposingAllies: Bool

        public init(
            atWar: Bool = false,
            truceDaysLeft: Int = 0,
            allied: Bool = false,
            hasPact: Bool = false,
            opposingAllies: Bool = false
        ) {
            self.atWar = atWar
            self.truceDaysLeft = max(0, truceDaysLeft)
            self.allied = allied
            self.hasPact = hasPact
            self.opposingAllies = opposingAllies
        }
    }

    public enum BlockKind: String, Equatable, Sendable {
        case eliminated
        case neutral
        case truce
        case diplomacyChanged
    }

    public struct ClauseExclusion: Equatable, Sendable {
        public let clause: String
        public let specId: String
        public let nationName: String
        public let kind: BlockKind
        public let reason: String

        public init(clause: String, specId: String, nationName: String, kind: BlockKind, reason: String) {
            self.clause = clause
            self.specId = specId
            self.nationName = nationName
            self.kind = kind
            self.reason = reason
        }
    }

    public struct ChoiceEvaluation: Equatable, Sendable {
        public let blockedReason: String?
        public let blockKind: BlockKind?
        public let isThirdPartyBlock: Bool
        /// True when a historical choice is blocked by a third-party diplomatic change
        /// (neutrality, third-party truce, or player-rewritten diplomacy) and may steer
        /// automatically to an eligible alternative branch.
        public let canRedirectHistorical: Bool
        public let filteredEffectCode: String
        public let exclusions: [ClauseExclusion]
        public let participants: [String]
        public let participantNationIds: [String]

        public init(
            blockedReason: String?,
            blockKind: BlockKind?,
            isThirdPartyBlock: Bool,
            canRedirectHistorical: Bool,
            filteredEffectCode: String,
            exclusions: [ClauseExclusion],
            participants: [String],
            participantNationIds: [String]
        ) {
            self.blockedReason = blockedReason
            self.blockKind = blockKind
            self.isThirdPartyBlock = isThirdPartyBlock
            self.canRedirectHistorical = canRedirectHistorical
            self.filteredEffectCode = filteredEffectCode
            self.exclusions = exclusions
            self.participants = participants
            self.participantNationIds = participantNationIds
        }
    }

    private struct PairKey: Hashable {
        let low: String
        let high: String

        init(_ a: String, _ b: String) {
            if a <= b {
                low = a
                high = b
            } else {
                low = b
                high = a
            }
        }
    }

    public static func splitEffectParts(_ clause: String) -> [String] {
        clause.split(separator: ":", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public static func redirectionNote(originalTitle: String?, reason: String) -> String {
        let cleanReason = stripTrailingPunctuation(reason.trimmingCharacters(in: .whitespacesAndNewlines))
        let cleanTitle = originalTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !cleanTitle.isEmpty {
            let quoted = cleanTitle.hasPrefix("「") && cleanTitle.hasSuffix("」") ? cleanTitle : "「\(cleanTitle)」"
            if !cleanReason.isEmpty {
                return "原定\(quoted)因\(cleanReason)，已按当前局势改向。"
            }
            return "原定\(quoted)与当前局势不符，已改向执行。"
        }
        if !cleanReason.isEmpty {
            return "因\(cleanReason)，已按当前局势改向。"
        }
        return "因局势变动，已按当前外交改向。"
    }

    public static func participantSummary(_ participants: [String]) -> String? {
        var unique: [String] = []
        var seen = Set<String>()
        for raw in participants {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            unique.append(trimmed)
        }
        guard !unique.isEmpty else { return nil }
        return "参与方：" + unique.joined(separator: "、")
    }

    public static func evaluateChoice(
        effectCode: String,
        actorSpec: String,
        targetSpec: String?,
        nations: [String: NationState],
        relation: (String, String) -> PairRelation
    ) -> ChoiceEvaluation {
        let rawClauses = effectCode.split(separator: "|").map(String.init)
        var primarySpecs = Set<String>()
        if !actorSpec.isEmpty { primarySpecs.insert(actorSpec) }
        if let targetSpec, !targetSpec.isEmpty { primarySpecs.insert(targetSpec) }

        var liftedNeutrals = Set<String>()
        var peacePairs = Set<PairKey>()
        var hasPrimaryWar = false

        for clause in rawClauses {
            let parts = splitEffectParts(clause)
            guard let op = parts.first else { continue }
            if op == "neutral", parts.count >= 3 {
                let enable = parts[2] != "0" && parts[2].lowercased() != "false"
                if !enable { liftedNeutrals.insert(parts[1]) }
            } else if op == "peace", parts.count >= 3 {
                peacePairs.insert(PairKey(parts[1], parts[2]))
            } else if (op == "war" || op == "assault_city" || op == "amphibious_assault"),
                      parts.count >= 3,
                      let targetSpec, !targetSpec.isEmpty, !actorSpec.isEmpty {
                let a = parts[1], b = parts[2]
                if (a == actorSpec && b == targetSpec) || (a == targetSpec && b == actorSpec) {
                    hasPrimaryWar = true
                }
            }
        }

        func displayName(_ spec: String) -> String {
            if let name = nations[spec]?.name.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return name
            }
            return spec
        }

        func isAlive(_ spec: String) -> Bool {
            nations[spec]?.alive == true
        }

        func isBlockedNeutral(_ spec: String) -> Bool {
            guard let state = nations[spec], state.alive, state.permanentNeutral else { return false }
            return !liftedNeutrals.contains(spec)
        }

        func involvesThirdParty(_ a: String, _ b: String) -> Bool {
            if primarySpecs.isEmpty { return false }
            if primarySpecs.count == 2 {
                return !primarySpecs.contains(a) || !primarySpecs.contains(b)
            }
            return !primarySpecs.contains(a) || !primarySpecs.contains(b)
        }

        func blocked(_ reason: String, kind: BlockKind, thirdParty: Bool) -> ChoiceEvaluation {
            ChoiceEvaluation(
                blockedReason: reason,
                blockKind: kind,
                isThirdPartyBlock: thirdParty,
                canRedirectHistorical: thirdParty && kind != .eliminated,
                filteredEffectCode: effectCode,
                exclusions: [],
                participants: [],
                participantNationIds: []
            )
        }

        var keptClauses: [(clause: String, diplomaticSpecs: [String], supportSpec: String?)] = []
        var exclusions: [ClauseExclusion] = []
        var excludedSpecs = Set<String>()
        var keptDiplomaticSpecs = Set<String>()

        for clause in rawClauses {
            let parts = splitEffectParts(clause)
            guard let op = parts.first, !op.isEmpty else { continue }

            switch op {
            case "war", "assault_city", "amphibious_assault":
                guard parts.count >= 3 else {
                    keptClauses.append((clause, [], nil))
                    continue
                }
                let a = parts[1], b = parts[2]
                let thirdParty = involvesThirdParty(a, b)
                let parallelThirdWar = op == "war" && hasPrimaryWar && thirdParty
                let thirdSpec = !primarySpecs.contains(a) ? a : (!primarySpecs.contains(b) ? b : a)

                if a == b || !isAlive(a) || !isAlive(b) {
                    let missing = !isAlive(a) ? a : b
                    let missingName = displayName(missing)
                    if parallelThirdWar {
                        exclusions.append(ClauseExclusion(
                            clause: clause,
                            specId: thirdSpec,
                            nationName: displayName(thirdSpec),
                            kind: .eliminated,
                            reason: "\(missingName)已退场，未参与此次行动"
                        ))
                        excludedSpecs.insert(thirdSpec)
                        continue
                    }
                    return blocked("当事双方已不齐全，\(missingName)已退场，原方案暂时无法执行。", kind: .eliminated, thirdParty: thirdParty)
                }

                if isBlockedNeutral(a) || isBlockedNeutral(b) {
                    let neutralSpec = isBlockedNeutral(a) ? a : b
                    let neutralName = displayName(neutralSpec)
                    if parallelThirdWar {
                        exclusions.append(ClauseExclusion(
                            clause: clause,
                            specId: neutralSpec,
                            nationName: neutralName,
                            kind: .neutral,
                            reason: "\(neutralName)保持中立，未参与此次行动"
                        ))
                        excludedSpecs.insert(neutralSpec)
                        continue
                    }
                    return blocked("\(neutralName)保持中立，不参与此次行动。", kind: .neutral, thirdParty: thirdParty || neutralSpec != actorSpec)
                }

                let rel = relation(a, b)
                if !rel.atWar && rel.truceDaysLeft > 0 {
                    let nameA = displayName(a), nameB = displayName(b)
                    if parallelThirdWar {
                        exclusions.append(ClauseExclusion(
                            clause: clause,
                            specId: thirdSpec,
                            nationName: displayName(thirdSpec),
                            kind: .truce,
                            reason: "\(nameA)与\(nameB)已停战，未参与此次行动"
                        ))
                        excludedSpecs.insert(thirdSpec)
                        continue
                    }
                    return blocked("\(nameA)与\(nameB)已停战，休战期还剩\(rel.truceDaysLeft)日。", kind: .truce, thirdParty: thirdParty)
                }

                if thirdParty && !rel.atWar && (rel.allied || rel.hasPact) {
                    let nameA = displayName(a), nameB = displayName(b)
                    let relLabel = rel.allied ? "已结为同盟" : "签有互不侵犯条约"
                    if parallelThirdWar {
                        exclusions.append(ClauseExclusion(
                            clause: clause,
                            specId: thirdSpec,
                            nationName: displayName(thirdSpec),
                            kind: .diplomacyChanged,
                            reason: "\(nameA)与\(nameB)\(relLabel)，未参与此次行动"
                        ))
                        excludedSpecs.insert(thirdSpec)
                        continue
                    }
                    return blocked("\(nameA)与\(nameB)\(relLabel)，不再按原路线交兵。", kind: .diplomacyChanged, thirdParty: true)
                }

                keptClauses.append((clause, [a, b], nil))
                keptDiplomaticSpecs.insert(a)
                keptDiplomaticSpecs.insert(b)

            case "ally", "lend_lease", "pact":
                guard parts.count >= 3 else {
                    keptClauses.append((clause, [], nil))
                    continue
                }
                let a = parts[1], b = parts[2]
                let thirdParty = involvesThirdParty(a, b)

                if a == b || !isAlive(a) || !isAlive(b) {
                    let missing = !isAlive(a) ? a : b
                    let missingName = displayName(missing)
                    return blocked("当事双方已不齐全，\(missingName)已退场，原方案暂时无法执行。", kind: .eliminated, thirdParty: thirdParty)
                }

                if op != "pact", isBlockedNeutral(a) || isBlockedNeutral(b) {
                    let neutralSpec = isBlockedNeutral(a) ? a : b
                    let neutralName = displayName(neutralSpec)
                    return blocked("\(neutralName)保持中立，不加入此项协约。", kind: .neutral, thirdParty: true)
                }

                let rel = relation(a, b)
                if rel.atWar && !peacePairs.contains(PairKey(a, b)) {
                    let nameA = displayName(a), nameB = displayName(b)
                    return blocked("\(nameA)与\(nameB)正在交战，无法按原方案缔约或支援。", kind: .diplomacyChanged, thirdParty: thirdParty)
                }

                if op == "ally" && rel.opposingAllies {
                    let nameA = displayName(a), nameB = displayName(b)
                    return blocked("\(nameA)与\(nameB)所处阵营已经对立，原定结盟方案不再成立。", kind: .diplomacyChanged, thirdParty: true)
                }

                keptClauses.append((clause, [a, b], nil))
                keptDiplomaticSpecs.insert(a)
                keptDiplomaticSpecs.insert(b)

            case "annex", "annex_if_controlled", "form_union", "puppet_split", "vassal", "cede", "cede_east", "cede_region":
                guard parts.count >= 3 else {
                    keptClauses.append((clause, [], nil))
                    continue
                }
                let a = parts[1], b = parts[2]
                let thirdParty = involvesThirdParty(a, b)

                if a == b || !isAlive(a) || !isAlive(b) {
                    let missing = !isAlive(a) ? a : b
                    let missingName = displayName(missing)
                    return blocked("当事双方已不齐全，\(missingName)已退场，原方案暂时无法执行。", kind: .eliminated, thirdParty: thirdParty)
                }

                if (op == "annex" || op == "form_union" || op == "puppet_split" || op == "vassal"),
                   isBlockedNeutral(a) || isBlockedNeutral(b) {
                    let neutralSpec = isBlockedNeutral(a) ? a : b
                    let neutralName = displayName(neutralSpec)
                    return blocked("\(neutralName)保持中立，不参与此次变动。", kind: .neutral, thirdParty: thirdParty || neutralSpec != actorSpec)
                }

                let rel = relation(a, b)
                if op == "annex", !rel.atWar && rel.truceDaysLeft > 0 {
                    let nameA = displayName(a), nameB = displayName(b)
                    return blocked("\(nameA)与\(nameB)已停战，休战期还剩\(rel.truceDaysLeft)日。", kind: .truce, thirdParty: thirdParty)
                }

                if thirdParty && (op == "annex" || op == "puppet_split") && !rel.atWar && (rel.allied || rel.hasPact) {
                    let nameA = displayName(a), nameB = displayName(b)
                    return blocked("\(nameA)与\(nameB)已有盟约或互不侵犯条约，原方案不再成立。", kind: .diplomacyChanged, thirdParty: true)
                }

                keptClauses.append((clause, [a, b], nil))
                keptDiplomaticSpecs.insert(a)
                keptDiplomaticSpecs.insert(b)

            case "united_front":
                guard parts.count >= 6 else {
                    keptClauses.append((clause, [], nil))
                    continue
                }
                let leader = parts[3], agg = parts[4]
                if leader == agg || !isAlive(leader) || !isAlive(agg) {
                    let missing = !isAlive(leader) ? leader : agg
                    let missingName = displayName(missing)
                    return blocked("当事双方已不齐全，\(missingName)已退场，原方案暂时无法执行。", kind: .eliminated, thirdParty: involvesThirdParty(leader, agg))
                }
                if isBlockedNeutral(leader) {
                    return blocked("\(displayName(leader))保持中立，无法牵头联合阵线。", kind: .neutral, thirdParty: true)
                }
                let leaderAggRel = relation(leader, agg)
                if !hasPrimaryWar && !leaderAggRel.atWar && (leaderAggRel.allied || leaderAggRel.hasPact) {
                    return blocked("\(displayName(leader))与\(displayName(agg))已有协约，不再组建原定联合阵线。", kind: .diplomacyChanged, thirdParty: true)
                }

                let rawMembers = parts[5].split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                var validMembers: [String] = []
                var firstKind: BlockKind?
                for member in rawMembers {
                    if member == leader {
                        validMembers.append(member)
                        continue
                    }
                    if member == agg { continue }
                    if !isAlive(member) {
                        let name = displayName(member)
                        firstKind = firstKind ?? .eliminated
                        exclusions.append(ClauseExclusion(
                            clause: clause, specId: member, nationName: name, kind: .eliminated,
                            reason: "\(name)已退场，未加入联合阵线"
                        ))
                        excludedSpecs.insert(member)
                        continue
                    }
                    if isBlockedNeutral(member) {
                        let name = displayName(member)
                        firstKind = firstKind ?? .neutral
                        exclusions.append(ClauseExclusion(
                            clause: clause, specId: member, nationName: name, kind: .neutral,
                            reason: "\(name)保持中立，未加入联合阵线"
                        ))
                        excludedSpecs.insert(member)
                        continue
                    }
                    let withLeader = relation(leader, member)
                    if withLeader.atWar && !peacePairs.contains(PairKey(leader, member)) {
                        let name = displayName(member)
                        firstKind = firstKind ?? .diplomacyChanged
                        exclusions.append(ClauseExclusion(
                            clause: clause, specId: member, nationName: name, kind: .diplomacyChanged,
                            reason: "\(name)正与\(displayName(leader))交战，未加入联合阵线"
                        ))
                        excludedSpecs.insert(member)
                        continue
                    }
                    let withAgg = relation(member, agg)
                    if !withAgg.atWar && (withAgg.truceDaysLeft > 0 || withAgg.allied || withAgg.hasPact) {
                        let name = displayName(member)
                        let kind: BlockKind = withAgg.truceDaysLeft > 0 ? .truce : .diplomacyChanged
                        let detail = withAgg.truceDaysLeft > 0 ? "已停战" : (withAgg.allied ? "已结盟" : "签有互不侵犯条约")
                        firstKind = firstKind ?? kind
                        exclusions.append(ClauseExclusion(
                            clause: clause, specId: member, nationName: name, kind: kind,
                            reason: "\(name)与\(displayName(agg))\(detail)，未加入联合阵线"
                        ))
                        excludedSpecs.insert(member)
                        continue
                    }
                    validMembers.append(member)
                }

                let nonLeaderMembers = validMembers.filter { $0 != leader }
                if !rawMembers.filter({ $0 != leader }).isEmpty && nonLeaderMembers.isEmpty {
                    if hasPrimaryWar {
                        continue
                    }
                    return blocked("原定联合阵线的第三方均已无法参战。", kind: firstKind ?? .diplomacyChanged, thirdParty: true)
                }

                var rewrittenParts = parts
                rewrittenParts[5] = validMembers.joined(separator: ",")
                let rewritten = rewrittenParts.joined(separator: ":")
                let specs = [leader, agg] + nonLeaderMembers
                keptClauses.append((rewritten, specs, nil))
                for s in specs { keptDiplomaticSpecs.insert(s) }

            case "peace":
                if parts.count >= 3 {
                    let a = parts[1], b = parts[2]
                    var specs: [String] = []
                    if isAlive(a) { specs.append(a); keptDiplomaticSpecs.insert(a) }
                    if isAlive(b) { specs.append(b); keptDiplomaticSpecs.insert(b) }
                    keptClauses.append((clause, specs, nil))
                } else {
                    keptClauses.append((clause, [], nil))
                }

            case "buff", "morale", "war_support", "spawn_army", "deploy_army":
                let target = parts.count >= 2 ? parts[1] : nil
                keptClauses.append((clause, [], target))

            default:
                keptClauses.append((clause, [], nil))
            }
        }

        // Drop follow-up combat buffs/morale/spawns strictly tied to an excluded third party.
        let prunedSpecs = excludedSpecs.subtracting(keptDiplomaticSpecs)
        let finalClauses = keptClauses.filter { entry in
            if let supportSpec = entry.supportSpec, prunedSpecs.contains(supportSpec) {
                return false
            }
            return true
        }

        var participants: [String] = []
        var participantIds: [String] = []
        var seenIds = Set<String>()

        func appendParticipant(_ spec: String) {
            guard !spec.isEmpty, let state = nations[spec], state.alive else { return }
            guard !prunedSpecs.contains(spec) else { return }
            let cleanName = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty, seenIds.insert(state.nationId).inserted else { return }
            participants.append(cleanName)
            participantIds.append(state.nationId)
        }

        appendParticipant(actorSpec)
        if let targetSpec { appendParticipant(targetSpec) }
        for entry in finalClauses {
            for spec in entry.diplomaticSpecs {
                appendParticipant(spec)
            }
        }

        let filteredCode = finalClauses.isEmpty ? "ack" : finalClauses.map(\.clause).joined(separator: "|")
        return ChoiceEvaluation(
            blockedReason: nil,
            blockKind: nil,
            isThirdPartyBlock: false,
            canRedirectHistorical: false,
            filteredEffectCode: filteredCode,
            exclusions: exclusions,
            participants: participants,
            participantNationIds: participantIds
        )
    }

    private static func stripTrailingPunctuation(_ text: String) -> String {
        var out = text
        while let last = out.last, last == "。" || last == "；" || last == "，" {
            out.removeLast()
        }
        return out
    }
}
