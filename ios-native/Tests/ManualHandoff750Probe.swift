import Foundation

/// 43.5.1 (Build 750) 手动指挥友军在场协同、改令/驻留/跨海救援交接与读档确定性回放探针。
@main
enum ManualHandoff750Probe {
    typealias Policy = ManualHandoffPolicy
    typealias Unit = Policy.ManualUnit

    static func main() {
        var assertions = 0
        testManualHoldEliminatesDuplicateDispatch(assertions: &assertions)
        testPartialAllySupportAndOrderChange(assertions: &assertions)
        testCrossSeaReliefAndHandoffContinuity(assertions: &assertions)
        testReloadAndOrderShuffledDeterminism(assertions: &assertions)
        print("ManualHandoff750Probe PASSED: \(assertions) assertions verified across hold, reorder, cross-sea relief, handoff & deterministic replay.")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        assertions: inout Int,
        line: UInt = #line
    ) {
        assertions += 1
        if !condition() {
            fatalError("ManualHandoff750Probe FAILED (line \(line)): \(message())")
        }
    }

    /// 场景 1：玩家手动驻留主力已满编守住受袭州/首都 -> 净缺口为 0，退却/整编友军不误计。
    private static func testManualHoldEliminatesDuplicateDispatch(assertions: inout Int) {
        let units = [
            Unit(id: "m1", troops: 4500, province: 10, destination: nil, still: true),
            Unit(id: "m2", troops: 2000, province: 10, destination: nil, still: true, retreating: true),
            Unit(id: "m3", troops: 1500, province: 10, destination: nil, still: true, reorganizing: true)
        ]
        let support = Policy.tallyAlliedPresence(manualUnits: units)
        expect(support[10] == 4500, "only non-retreating, non-reorganizing manual ally counts, got \(String(describing: support[10]))", assertions: &assertions)
        expect(Policy.remainingNeed(rawNeed: 4000, alliedSupport: support[10] ?? 0) == 0, "fully covered post must have 0 remaining need", assertions: &assertions)
        expect(Policy.remainingNeed(rawNeed: 6000, alliedSupport: support[10] ?? 0) == 1500, "partially covered post needs only 1500 shortfall", assertions: &assertions)
    }

    /// 场景 2：手动友军顶住半数敌军使救援可行；改令后原州释放缺口、新目标州立即计入友军。
    private static func testPartialAllySupportAndOrderChange(assertions: inout Int) {
        // 敌情需求 10000，AI 仅 3000 单独不够 50%，但手动友军已在场 3500 -> 合计 6500 >= 5000，AI 协同出援！
        expect(!Policy.canRelieve(reachableAI: 3000, alliedSupport: 0, need: 10000, mustHold: false), "isolated 3000 AI alone should not suicide against 10000", assertions: &assertions)
        expect(Policy.canRelieve(reachableAI: 3000, alliedSupport: 3500, need: 10000, mustHold: false), "3000 AI + 3500 on-site manual ally clears 50% relief gate", assertions: &assertions)

        // 改令：m1 原在州 5 驻留，改令行军赴州 8
        let before = Policy.tallyAlliedPresence(manualUnits: [
            Unit(id: "m1", troops: 5000, province: 5, destination: nil, still: true)
        ])
        expect(before[5] == 5000 && before[8] == nil, "before reorder m1 covers 5", assertions: &assertions)

        let after = Policy.tallyAlliedPresence(manualUnits: [
            Unit(id: "m1", troops: 5000, province: 5, destination: 8, still: false)
        ])
        expect(after[5] == nil && after[8] == 5000, "after reorder m1 counts at destination 8 and releases 5", assertions: &assertions)
    }

    /// 场景 3：跨海救援与交还军机——在途跨海友军计入目的港，交还时保留跨海接驳/行军目标/驻留岗位不折返。
    private static func testCrossSeaReliefAndHandoffContinuity(assertions: inout Int) {
        // 跨海救援中：当前在海上（province == nil, atSea == true），目的港在州 22
        let seaRelief = Policy.tallyAlliedPresence(manualUnits: [
            Unit(id: "sea-1", troops: 6000, province: nil, destination: 22, still: false, atSea: true)
        ])
        expect(seaRelief[22] == 6000, "cross-sea manual relief must count at destination port 22", assertions: &assertions)

        // 交还军机 1：跨海接驳中交还 -> 保留渡海目标且绝不打断接驳
        let hSea = Policy.resolveReleaseIntent(currentProvince: nil, activeDestination: 22, isMoving: true, inCarrierTransit: true, isFriendlyCurrent: false)
        expect(hSea.retainedTarget == 22 && hSea.preserveCarrier && hSea.decisionTag == "supporting", "carrier handoff must preserve destination & carrier", assertions: &assertions)

        // 交还军机 2：陆路行军中交还 -> 保留现有目的地，避免立刻折返
        let hMarch = Policy.resolveReleaseIntent(currentProvince: 11, activeDestination: 14, isMoving: true, inCarrierTransit: false, isFriendlyCurrent: true)
        expect(hMarch.retainedTarget == 14 && !hMarch.preserveCarrier && hMarch.decisionTag == "supporting", "marching handoff must preserve active destination", assertions: &assertions)

        // 交还军机 3：己方州驻留交还 -> 保留原地守备，不无故拉走
        let hHoldHome = Policy.resolveReleaseIntent(currentProvince: 11, activeDestination: nil, isMoving: false, inCarrierTransit: false, isFriendlyCurrent: true)
        expect(hHoldHome.retainedTarget == 11 && !hHoldHome.preserveCarrier && hHoldHome.decisionTag == "guarding", "friendly hold handoff retains province as guarding", assertions: &assertions)

        // 交还军机 4：敌境攻占/围城驻留交还 -> 保留当前州推进
        let hHoldEnemy = Policy.resolveReleaseIntent(currentProvince: 30, activeDestination: nil, isMoving: false, inCarrierTransit: false, isFriendlyCurrent: false)
        expect(hHoldEnemy.retainedTarget == 30 && hHoldEnemy.decisionTag == "supporting", "enemy province handoff keeps local target", assertions: &assertions)

        // 交还军机 5：无位置无目标 -> 回到 waiting
        let hNone = Policy.resolveReleaseIntent(currentProvince: nil, activeDestination: nil, isMoving: false, inCarrierTransit: false, isFriendlyCurrent: false)
        expect(hNone.retainedTarget == nil && !hNone.preserveCarrier && hNone.decisionTag == "waiting", "unplaced unit hands off cleanly as waiting", assertions: &assertions)
    }

    /// 场景 4：读档与 200 次乱序重放，核对浮点求和与交接输出 100% 确定性一致。
    private static func testReloadAndOrderShuffledDeterminism(assertions: inout Int) {
        let base: [Unit] = (0..<25).map { i in
            let p = i % 5
            let moving = (i % 3 == 0)
            let troops = 1000.0 + Double(i) * 137.3333333
            return Unit(
                id: String(format: "army-%02d", i),
                troops: troops,
                province: moving && i % 6 == 0 ? nil : p,
                destination: moving ? (p + 2) % 5 : nil,
                still: !moving,
                retreating: i == 19,
                reorganizing: i == 23,
                atSea: moving && i % 6 == 0
            )
        }
        let baseline = Policy.tallyAlliedPresence(manualUnits: base)
        expect(!baseline.isEmpty, "baseline presence non-empty", assertions: &assertions)

        var state: UInt64 = 0x5EED_750_CAFE
        func nextRand() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
        for round in 0..<200 {
            var shuffled = base
            for i in stride(from: shuffled.count - 1, through: 1, by: -1) {
                let j = Int(nextRand() % UInt64(i + 1))
                shuffled.swapAt(i, j)
            }
            let replayed = Policy.tallyAlliedPresence(manualUnits: shuffled)
            expect(replayed == baseline, "determinism mismatch on round \(round)", assertions: &assertions)
            for (post, amount) in baseline {
                expect(replayed[post]?.bitPattern == amount.bitPattern, "bit-exact float mismatch at post \(post) round \(round)", assertions: &assertions)
            }
        }
    }
}
