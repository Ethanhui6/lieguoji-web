import Foundation

/// Deterministic manual-command presence and AI handoff rules (43.5.1 / Build 750).
/// Pure value logic shared between `WarCouncil`, `Commands`, and `ArmyCommands`
/// so nearby AI formations account for player-commanded allies already on site
/// or en route (by land or sea), and handing control back preserves valid live
/// destinations instead of causing immediate turnarounds.
public enum ManualHandoffPolicy {
    public struct ManualUnit: Equatable, Sendable {
        public let id: String
        public let troops: Double
        public let province: Int?
        public let destination: Int?
        public let still: Bool
        public let retreating: Bool
        public let reorganizing: Bool
        public let atSea: Bool

        public init(
            id: String,
            troops: Double,
            province: Int?,
            destination: Int?,
            still: Bool,
            retreating: Bool = false,
            reorganizing: Bool = false,
            atSea: Bool = false
        ) {
            self.id = id
            self.troops = troops
            self.province = province
            self.destination = destination
            self.still = still
            self.retreating = retreating
            self.reorganizing = reorganizing
            self.atSea = atSea
        }
    }

    public struct HandoffIntent: Equatable, Sendable {
        public let retainedTarget: Int?
        public let preserveCarrier: Bool
        public let decisionTag: String

        public init(retainedTarget: Int?, preserveCarrier: Bool, decisionTag: String) {
            self.retainedTarget = retainedTarget
            self.preserveCarrier = preserveCarrier
            self.decisionTag = decisionTag
        }
    }

    /// Deterministically sum manual allied troop presence per province.
    /// Sorting by unit ID before accumulating ensures bit-identical floating
    /// point totals regardless of input ordering across replays and reloads.
    public static func tallyAlliedPresence(manualUnits: [ManualUnit]) -> [Int: Double] {
        var totals = [Int: Double]()
        let ordered = manualUnits.sorted { $0.id < $1.id }
        for unit in ordered {
            guard unit.troops.isFinite, unit.troops > 0, !unit.retreating, !unit.reorganizing else { continue }
            let post: Int?
            if !unit.still, let dest = unit.destination, dest >= 0 {
                post = dest
            } else if unit.still, let loc = unit.province, loc >= 0 {
                post = loc
            } else if let dest = unit.destination, dest >= 0 {
                post = dest
            } else if let loc = unit.province, loc >= 0 {
                post = loc
            } else {
                post = nil
            }
            if let post {
                totals[post, default: 0] += unit.troops
            }
        }
        return totals
    }

    /// Remaining troop shortfall after counting friendly manual armies already
    /// defending, holding, or marching/sailing toward the post.
    public static func remainingNeed(rawNeed: Double, alliedSupport: Double) -> Double {
        guard rawNeed.isFinite, rawNeed > 0 else { return 0 }
        let safeAlly = alliedSupport.isFinite && alliedSupport > 0 ? alliedSupport : 0
        return max(0, rawNeed - safeAlly)
    }

    /// Whether the combined friendly strength (manual allies already on site or
    /// en route + reachable AI reserves) clears the 50% relief viability gate.
    public static func canRelieve(reachableAI: Double, alliedSupport: Double, need: Double, mustHold: Bool) -> Bool {
        if mustHold { return true }
        guard need.isFinite, need > 0 else { return true }
        let safeAI = reachableAI.isFinite && reachableAI > 0 ? reachableAI : 0
        let safeAlly = alliedSupport.isFinite && alliedSupport > 0 ? alliedSupport : 0
        return (safeAI + safeAlly) >= need * 0.5
    }

    /// Decide what initial target/carrier intent to keep when returning a unit
    /// from manual control back to the AI war council so it continues naturally
    /// instead of clearing its target and shuttling backward on the next tick.
    public static func resolveReleaseIntent(
        currentProvince: Int?,
        activeDestination: Int?,
        isMoving: Bool,
        inCarrierTransit: Bool,
        isFriendlyCurrent: Bool
    ) -> HandoffIntent {
        if inCarrierTransit {
            let validDest = activeDestination.flatMap { $0 >= 0 ? $0 : nil }
            let validCur = currentProvince.flatMap { $0 >= 0 ? $0 : nil }
            return HandoffIntent(
                retainedTarget: validDest ?? validCur,
                preserveCarrier: true,
                decisionTag: "supporting"
            )
        }
        if isMoving, let dest = activeDestination, dest >= 0 {
            return HandoffIntent(
                retainedTarget: dest,
                preserveCarrier: false,
                decisionTag: "supporting"
            )
        }
        if !isMoving, let cur = currentProvince, cur >= 0 {
            return HandoffIntent(
                retainedTarget: cur,
                preserveCarrier: false,
                decisionTag: isFriendlyCurrent ? "guarding" : "supporting"
            )
        }
        return HandoffIntent(retainedTarget: nil, preserveCarrier: false, decisionTag: "waiting")
    }
}
