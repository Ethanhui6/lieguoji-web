import Foundation

/// Pure, deterministic amphibious landing, port blockade, ownership-flip & reroute policy (v43.6.2 / Build 761).
/// Hardens `CarrierTransit` and `SeaZoneControl` against:
/// 1. Offshore spin-locks when a target port flips ownership or fleet capacity drops below troop count.
/// 2. Stale 120-tick offshore cooldowns delaying emergency diversion after port loss or blockade timeout.
/// 3. Unloading at a newly blockaded destination berth.
/// 4. Non-deterministic alternate-port oscillation.
public enum AmphibiousHandoffPolicy {
    public static let blockadeDivertTicks: Int = 240
    public static let berthRetryTicks: Int = 120

    public struct TransitSnapshot: Equatable, Sendable {
        public let tick: Int
        public let stage: String
        public let returning: Bool
        public let targetControlled: Bool
        public let targetBlockaded: Bool
        public let troops: Int
        public let carrierCapacity: Int
        public let seaTransportEnabled: Bool
        public let movingToAssignedDest: Bool
        public let atAssignedDest: Bool
        public let destBerthFree: Bool
        public let fleetHeldInCombat: Bool
        public let berthBlockedSince: Int?
        public let retryTick: Int
        public let reviewRevision: Int?
        public let portControlRevision: Int?

        public init(
            tick: Int,
            stage: String,
            returning: Bool,
            targetControlled: Bool,
            targetBlockaded: Bool,
            troops: Int,
            carrierCapacity: Int,
            seaTransportEnabled: Bool,
            movingToAssignedDest: Bool,
            atAssignedDest: Bool,
            destBerthFree: Bool,
            fleetHeldInCombat: Bool,
            berthBlockedSince: Int?,
            retryTick: Int,
            reviewRevision: Int?,
            portControlRevision: Int?
        ) {
            self.tick = tick
            self.stage = stage
            self.returning = returning
            self.targetControlled = targetControlled
            self.targetBlockaded = targetBlockaded
            self.troops = troops
            self.carrierCapacity = carrierCapacity
            self.seaTransportEnabled = seaTransportEnabled
            self.movingToAssignedDest = movingToAssignedDest
            self.atAssignedDest = atAssignedDest
            self.destBerthFree = destBerthFree
            self.fleetHeldInCombat = fleetHeldInCombat
            self.berthBlockedSince = berthBlockedSince
            self.retryTick = retryTick
            self.reviewRevision = reviewRevision
            self.portControlRevision = portControlRevision
        }
    }

    public struct Decision: Equatable, Sendable {
        public let mustReturn: Bool
        public let bypassOffshoreCooldown: Bool
        public let canContinueAssignedLeg: Bool
        public let canUnloadNow: Bool
        public let reason: String

        public init(
            mustReturn: Bool,
            bypassOffshoreCooldown: Bool,
            canContinueAssignedLeg: Bool,
            canUnloadNow: Bool,
            reason: String
        ) {
            self.mustReturn = mustReturn
            self.bypassOffshoreCooldown = bypassOffshoreCooldown
            self.canContinueAssignedLeg = canContinueAssignedLeg
            self.canUnloadNow = canUnloadNow
            self.reason = reason
        }
    }

    public struct PortCandidate: Equatable, Sendable {
        public let portId: String
        public let provinceId: String
        public let distance: Double
        public let blockaded: Bool
        public let isOriginalEmbark: Bool

        public init(portId: String, provinceId: String, distance: Double, blockaded: Bool, isOriginalEmbark: Bool) {
            self.portId = portId
            self.provinceId = provinceId
            self.distance = distance
            self.blockaded = blockaded
            self.isOriginalEmbark = isOriginalEmbark
        }
    }

    /// Evaluates whether an embarked carrier may continue, unload, wait offshore, or immediately divert.
    public static func evaluate(_ s: TransitSnapshot) -> Decision {
        let capacityLost = s.troops > s.carrierCapacity || s.carrierCapacity <= 0
        let targetLost = !s.targetControlled
        let seaDisabled = !s.seaTransportEnabled
        let emergency = targetLost || capacityLost || seaDisabled
        let blockadeTimedOut = s.berthBlockedSince.map { s.tick - $0 >= blockadeDivertTicks } ?? false
        let mustReturn = s.returning || emergency || blockadeTimedOut

        // Once already returning to a friendly port (`s.returning == true`), an earlier trigger such as
        // battle-damaged carrier capacity or disabled sea transport MUST NOT block continuing home
        // or unloading passengers safely at an open friendly berth. Only loss/blockade of the
        // assigned return port itself triggers another immediate diversion.
        let destUsable = s.targetControlled && !s.targetBlockaded
        let revisionChanged = s.reviewRevision != s.portControlRevision
        let newlyReturning = mustReturn && !s.returning
        let emergencyDivert = s.returning ? !destUsable : emergency
        let bypassCooldown = emergencyDivert || blockadeTimedOut || newlyReturning || revisionChanged || s.tick >= s.retryTick

        // Never unload at a blockaded/hostile destination, when engaged in combat, or while
        // an outbound emergency forces diversion to a friendly port instead.
        let canUnloadNow = (s.returning ? destUsable : (!emergency && destUsable))
            && !s.fleetHeldInCombat
            && s.atAssignedDest
            && s.destBerthFree

        // Keep an existing transit leg only if not freshly switching to return, berth is unblocked,
        // and either (a) returning to an open friendly port, or (b) outbound without emergency and
        // not yet stuck at a blockaded destination past timeout.
        let blockadeAllowsApproach = !s.targetBlockaded || (!s.atAssignedDest && !blockadeTimedOut)
        let canContinueAssignedLeg = !newlyReturning
            && (s.returning ? destUsable : (!emergency && blockadeAllowsApproach))
            && s.movingToAssignedDest
            && s.destBerthFree

        let reason: String
        if !s.returning && capacityLost {
            reason = "承运舰队受损或载量不足，转往可通行的友港卸载。"
        } else if targetLost {
            reason = s.returning ? "原返航友港已失守，改道转往其他可通行友港。" : "目标登岸港已易主，改道返回可通行的友港。"
        } else if !s.returning && seaDisabled {
            reason = "海运条件关闭，改道返回可通行的友港。"
        } else if blockadeTimedOut {
            reason = "目标港持续受封锁或满泊，改道转往替代友港。"
        } else if canUnloadNow {
            reason = mustReturn ? "已在替代友港靠泊，沿岸线下船。" : "已在目标港靠泊，沿岸线下船。"
        } else if canContinueAssignedLeg {
            reason = mustReturn ? "沿原返航航线继续接驳。" : "沿现有航线驶向目标港。"
        } else {
            reason = "目标港受封锁或无空泊位，复核替代港口。"
        }

        return Decision(
            mustReturn: mustReturn,
            bypassOffshoreCooldown: bypassCooldown,
            canContinueAssignedLeg: canContinueAssignedLeg,
            canUnloadNow: canUnloadNow,
            reason: reason
        )
    }

    /// Deterministically ranks alternate/return ports:
    /// 1. Unblocked ports strictly precede blockaded ports.
    /// 2. Prefer shorter travel distance (quantized to 1e-4 for cross-platform determinism),
    ///    giving a mild preference to the original embarkation province on near ties.
    /// 3. Break exact ties lexicographically by `portId`.
    public static func rankPorts(_ candidates: [PortCandidate]) -> [PortCandidate] {
        candidates.sorted { a, b in
            if a.blockaded != b.blockaded { return !a.blockaded && b.blockaded }
            let da = a.distance.isFinite ? a.distance : Double.greatestFiniteMagnitude
            let db = b.distance.isFinite ? b.distance : Double.greatestFiniteMagnitude
            let effA = (da * (a.isOriginalEmbark ? 0.92 : 1.0) * 10_000).rounded()
            let effB = (db * (b.isOriginalEmbark ? 0.92 : 1.0) * 10_000).rounded()
            if effA != effB { return effA < effB }
            return a.portId < b.portId
        }
    }
}
