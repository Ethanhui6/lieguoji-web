import Foundation

@main
struct Amphibious761Probe {
    private static var checks = 0

    private static func expect(_ cond: Bool, _ msg: String) {
        checks += 1
        precondition(cond, "FAIL [\(checks)]: \(msg)")
    }

    static func main() {
        func snap(
            tick: Int = 500,
            stage: String = "sailing",
            returning: Bool = false,
            targetControlled: Bool = true,
            targetBlockaded: Bool = false,
            troops: Int = 4000,
            capacity: Int = 5000,
            seaEnabled: Bool = true,
            moving: Bool = true,
            atDest: Bool = false,
            berthFree: Bool = true,
            combat: Bool = false,
            blockedSince: Int? = nil,
            retryTick: Int = 600,
            reviewRev: Int? = 3,
            portRev: Int? = 3
        ) -> AmphibiousHandoffPolicy.TransitSnapshot {
            .init(
                tick: tick, stage: stage, returning: returning,
                targetControlled: targetControlled, targetBlockaded: targetBlockaded,
                troops: troops, carrierCapacity: capacity, seaTransportEnabled: seaEnabled,
                movingToAssignedDest: moving, atAssignedDest: atDest,
                destBerthFree: berthFree, fleetHeldInCombat: combat,
                berthBlockedSince: blockedSince, retryTick: retryTick,
                reviewRevision: reviewRev, portControlRevision: portRev
            )
        }

        // 1. Normal sailing & normal landing at unblocked friendly port.
        let sailing = AmphibiousHandoffPolicy.evaluate(snap())
        expect(!sailing.mustReturn && sailing.canContinueAssignedLeg && !sailing.canUnloadNow, "normal transit continues")
        let landing = AmphibiousHandoffPolicy.evaluate(snap(moving: false, atDest: true))
        expect(!landing.mustReturn && landing.canUnloadNow, "arrived at free unblocked port must unload")

        // 2. Target port flips ownership while fleet is waiting offshore with active retryTick cooldown -> MUST immediately bypass cooldown & divert!
        let flippedOffshore = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 500, stage: "offshore", targetControlled: false, moving: false, retryTick: 610)
        )
        expect(flippedOffshore.mustReturn, "ownership flip must trigger return")
        expect(flippedOffshore.bypassOffshoreCooldown, "ownership flip must bypass offshore retryTick cooldown")
        expect(!flippedOffshore.canContinueAssignedLeg && !flippedOffshore.canUnloadNow, "cannot continue or unload at lost port")

        // 3. Fleet takes battle damage dropping capacity below troop count -> immediate emergency diversion, never unload at target!
        let damaged = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 500, stage: "offshore", troops: 4000, capacity: 3000, moving: false, atDest: true, retryTick: 610)
        )
        expect(damaged.mustReturn && damaged.bypassOffshoreCooldown && !damaged.canUnloadNow, "capacity drop must divert immediately")
        // 3b. Once already returning to a friendly port, battle-damaged capacity or disabled seaTransport
        //     MUST STILL allow sailing home and safely unloading passengers at the open friendly berth!
        let damagedReturningTransit = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 510, stage: "returning", returning: true, targetControlled: true, targetBlockaded: false, troops: 4000, capacity: 3000, moving: true, atDest: false, berthFree: true)
        )
        expect(damagedReturningTransit.mustReturn && damagedReturningTransit.canContinueAssignedLeg && !damagedReturningTransit.canUnloadNow, "damaged returning fleet must continue leg to friendly port")
        let damagedReturningUnload = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 520, stage: "returning", returning: true, targetControlled: true, targetBlockaded: false, troops: 4000, capacity: 3000, moving: false, atDest: true, berthFree: true)
        )
        expect(damagedReturningUnload.mustReturn && damagedReturningUnload.canUnloadNow, "damaged returning fleet must unload safely at open friendly port")
        let seaOffReturningUnload = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 520, stage: "returning", returning: true, targetControlled: true, targetBlockaded: false, seaEnabled: false, moving: false, atDest: true, berthFree: true)
        )
        expect(seaOffReturningUnload.mustReturn && seaOffReturningUnload.canUnloadNow, "seaTransport-off returning fleet must unload safely at open friendly port")
        // 3c. If the assigned return port itself gets blockaded or lost, bypass offshore cooldown & divert again!
        let returnPortBlockaded = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 525, stage: "offshore", returning: true, targetControlled: true, targetBlockaded: true, moving: false, retryTick: 640)
        )
        expect(returnPortBlockaded.bypassOffshoreCooldown && !returnPortBlockaded.canContinueAssignedLeg && !returnPortBlockaded.canUnloadNow, "blockaded return port must immediately re-divert")
        // 3d. Returning fleet waiting offshore with no assigned port (targetControlled=true, targetBlockaded=false) respects retryTick.
        let returningCalmWait = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 525, stage: "offshore", returning: true, targetControlled: true, targetBlockaded: false, troops: 4000, capacity: 3000, moving: false, berthFree: false, retryTick: 640, reviewRev: 5, portRev: 5)
        )
        expect(!returningCalmWait.bypassOffshoreCooldown && !returningCalmWait.canUnloadNow, "returning offshore wait with no free berth must respect retryTick")

        // 4. Target port blockaded:
        //    (a) Still far at sea & under timeout -> allowed to keep approach leg, NOT unload.
        let farBlockade = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 500, targetBlockaded: true, moving: true, atDest: false, blockedSince: 450)
        )
        expect(!farBlockade.mustReturn && farBlockade.canContinueAssignedLeg && !farBlockade.canUnloadNow, "distant temporary blockade keeps leg")
        //    (b) Arrived at blockaded berth -> NEVER unload!
        let atBlockade = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 500, targetBlockaded: true, moving: false, atDest: true, blockedSince: 450)
        )
        expect(!atBlockade.canUnloadNow && !atBlockade.canContinueAssignedLeg, "never unload at blockaded berth")
        //    (c) Blockade exceeds 240-tick timeout while offshore -> immediately bypass cooldown and divert!
        let timedOut = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 700, stage: "offshore", targetBlockaded: true, moving: false, blockedSince: 450, retryTick: 780)
        )
        expect(timedOut.mustReturn && timedOut.bypassOffshoreCooldown && !timedOut.canContinueAssignedLeg, "blockade timeout must divert immediately")

        // 5. Combat lock prevents unloading even when at berth.
        let inCombat = AmphibiousHandoffPolicy.evaluate(snap(moving: false, atDest: true, combat: true))
        expect(!inCombat.canUnloadNow, "fleet engaged in combat cannot unload")

        // 6. Calm offshore wait without revision/timeout respects retryTick cooldown (prevents per-tick path thrash).
        let calmWait = AmphibiousHandoffPolicy.evaluate(
            snap(tick: 500, stage: "offshore", moving: false, berthFree: false, blockedSince: 460, retryTick: 580, reviewRev: 5, portRev: 5)
        )
        expect(!calmWait.mustReturn && !calmWait.bypassOffshoreCooldown, "normal full-berth offshore wait respects cooldown")

        // 7. Deterministic port ranking: unblocked first, slight embark preference, lexicographic tiebreak.
        let candidates: [AmphibiousHandoffPolicy.PortCandidate] = [
            .init(portId: "port-z", provinceId: "p1", distance: 100, blockaded: true, isOriginalEmbark: true),
            .init(portId: "port-b", provinceId: "p2", distance: 120, blockaded: false, isOriginalEmbark: false),
            .init(portId: "port-a", provinceId: "p3", distance: 120, blockaded: false, isOriginalEmbark: false),
            .init(portId: "port-home", provinceId: "p4", distance: 125, blockaded: false, isOriginalEmbark: true)
        ]
        let ranked = AmphibiousHandoffPolicy.rankPorts(candidates)
        expect(ranked.map(\.portId) == ["port-home", "port-a", "port-b", "port-z"], "deterministic port ranking: \(ranked.map(\.portId))")
        // Reversed input order must yield identical ranking (permutation invariance).
        let rankedRev = AmphibiousHandoffPolicy.rankPorts(candidates.reversed())
        expect(ranked == rankedRev, "port ranking must be permutation-invariant")

        print("PASS Amphibious761Probe (\(checks) assertions: ownership flip, blockade timeout, capacity drop, deterministic port reroute)")
    }
}
