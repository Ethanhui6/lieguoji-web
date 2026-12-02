import XCTest
@testable import LieguojiCore

/// v17.8.0（Build 222）军队丝滑汇合连接 × 弱网抗超调防回拉 × 单调帧序守卫 × 自适应抖动缓冲单测（#210 ～ #234）。
final class V178OverhaulTests: XCTestCase {

    /// 1. 核验弱网断流外推硬上限 ≤0.35s 且指数减速悬停，彻底根治 6.0s 狂奔走过头（#216）。
    func testWeakNetworkDeadReckoningCappedAt350ms() {
        XCTAssertEqual(MotionSmoothingV178.WeakNetMotion.deadReckonVelocityScale(silenceSec: 0.05), 1.0, accuracy: 1e-6)
        XCTAssertEqual(MotionSmoothingV178.WeakNetMotion.deadReckonVelocityScale(silenceSec: 0.12), 1.0, accuracy: 1e-6)
        let mid = MotionSmoothingV178.WeakNetMotion.deadReckonVelocityScale(silenceSec: 0.22)
        XCTAssertGreaterThan(mid, 0.0)
        XCTAssertLessThan(mid, 0.75, "断流 0.22s 时应已显著指数减速")
        XCTAssertEqual(MotionSmoothingV178.WeakNetMotion.deadReckonVelocityScale(silenceSec: 0.35), 0.0, accuracy: 1e-6)
        XCTAssertEqual(MotionSmoothingV178.WeakNetMotion.deadReckonVelocityScale(silenceSec: 3.00), 0.0, accuracy: 1e-6)

        // 模拟 3.0 秒完全断网：行军总位移不得超过 0.35 秒正常位移（绝不走过头！）
        let baseVel = 24.0
        var dist = 0.0
        var t = 0.0
        while t < 3.0 {
            let next = MotionSmoothingV178.WeakNetMotion.advanceMonotonic(
                currentDist: dist,
                totalDist: 500.0,
                baseVel: baseVel,
                phaseRate: 1.0,
                silenceSec: t,
                dt: 0.016
            )
            XCTAssertGreaterThanOrEqual(next, dist, "弱网推进必须单调不倒退")
            dist = next
            t += 0.016
        }
        XCTAssertLessThanOrEqual(dist, baseVel * 0.35, "3 秒断网总外推距离 \(dist) 必须严格 <= 0.35s 行军距离 \(baseVel * 0.35)")
        XCTAssertGreaterThan(dist, baseVel * 0.12, "前 0.12s 正常航帧应保持流畅无卡顿")
    }

    /// 2. 核验弱网迟到包 `phaseErr < 0` 零回拉：绝不倒退拉回，而是平缓降速至 0.12×–0.85× 等服务端追平（#217）。
    func testZeroRollbackOnDelayedServerPacket() {
        let baseVel = 20.0
        // 客户端略超前服务端（phaseErr = -8.0）
        let slowRate = MotionSmoothingV178.WeakNetMotion.phaseRateMultiplier(phaseErr: -8.0, baseVel: baseVel)
        XCTAssertGreaterThanOrEqual(slowRate, 0.12)
        XCTAssertLessThan(slowRate, 0.50, "超前时应柔和降速等待服务端")

        // 客户端落后服务端（phaseErr = +8.0）
        let fastRate = MotionSmoothingV178.WeakNetMotion.phaseRateMultiplier(phaseErr: 8.0, baseVel: baseVel)
        XCTAssertGreaterThan(fastRate, 1.15)
        XCTAssertLessThanOrEqual(fastRate, 1.45, "落后时平滑追平上限 1.45×")

        // 连续多帧模拟迟到包与正常包交替到达，位移严格单调非递减（0 次视觉回拉！）
        var cur = 40.0
        for err in [-10.0, -6.0, -2.0, 0.0, 4.0, 8.0] {
            let rate = MotionSmoothingV178.WeakNetMotion.phaseRateMultiplier(phaseErr: err, baseVel: baseVel)
            let next = MotionSmoothingV178.WeakNetMotion.advanceMonotonic(
                currentDist: cur, totalDist: 200.0, baseVel: baseVel, phaseRate: rate, silenceSec: 0.05, dt: 0.05
            )
            XCTAssertGreaterThanOrEqual(next, cur, "任何相位误差下严禁位置向后跳回！")
            cur = next
        }
    }

    /// 3. 核验单调帧序守卫（丢弃乱序/倒退旧包）、自适应网络抖动缓冲与 C¹ 接敌停步（#213 / #218 / #219）。
    func testFrameSequenceGuardJitterBufferAndCombatEase() {
        var guardSeq = MotionSmoothingV178.FrameSequenceGuard()
        XCTAssertTrue(guardSeq.accept(seq: 10, simDay: 50))
        XCTAssertTrue(guardSeq.accept(seq: 11, simDay: 51))
        XCTAssertFalse(guardSeq.accept(seq: 9, simDay: 51), "乱序低 seq 旧包必须丢弃")
        XCTAssertFalse(guardSeq.accept(seq: 12, simDay: 49), "模拟日倒退包必须丢弃")
        XCTAssertEqual(guardSeq.droppedCount, 2)
        XCTAssertTrue(guardSeq.accept(seq: 13, simDay: 52))

        // 自适应抖动缓冲在高抖动网络下平滑扩大并钳位在 [0.06, 0.24]
        var jb = MotionSmoothingV178.AdaptiveJitterBuffer()
        var ts = 1.0
        for interval in [0.04, 0.19, 0.03, 0.22, 0.05, 0.25, 0.04, 0.20] {
            ts += interval
            let d = jb.observeArrival(at: ts)
            XCTAssertGreaterThanOrEqual(d, 0.06)
            XCTAssertLessThanOrEqual(d, 0.24)
        }
        XCTAssertGreaterThan(jb.renderDelay, 0.09, "高抖动弱网应自动增厚渲染缓冲")

        // C¹ 接敌减速单调收敛
        let c0 = MotionSmoothingV178.WeakNetMotion.combatDecelerationProgress(elapsed: 0.0)
        let cMid = MotionSmoothingV178.WeakNetMotion.combatDecelerationProgress(elapsed: 0.125)
        let cEnd = MotionSmoothingV178.WeakNetMotion.combatDecelerationProgress(elapsed: 0.25)
        XCTAssertEqual(c0, 0.0, accuracy: 1e-6)
        XCTAssertGreaterThan(cMid, 0.7)
        XCTAssertEqual(cEnd, 1.0, accuracy: 1e-6)
    }

    /// 4. 核验友军物理接触并编兵力守恒、融合脉冲写入与战争规则预设完整性（#210 / #211 / #226）。
    func testPhysicalMergeConservationAndRulePresets() throws {
        let r = try JS.parse(Data(#"""
        {
          "world": {
            "day": 120,
            "armies": [
              {"id": "a1", "nationId": "n1", "name": "第一师", "troops": 15000, "morale": 90, "supplies": 100, "status": "idle"},
              {"id": "a2", "nationId": "n1", "name": "第二旅", "troops": 10000, "morale": 60, "supplies": 80, "status": "idle"}
            ]
          },
          "regimes": {"enabled": true},
          "units": {"a1": "Infantry", "a2": "ArmoredDivision"},
          "tactics": {"forces": {"a1": {"fullStrength": 15000}, "a2": {"fullStrength": 10000}}, "rounds": {}},
          "armyPositions": {"revision": 1, "records": {}},
          "battles": {"plans": {}},
          "reorganization": {"active": {}}
        }
        """#.utf8))

        let ok = MotionSmoothingV178.executePhysicalMerge(r, donor: r.world.armies[1], anchor: r.world.armies[0])
        XCTAssertTrue(ok)
        XCTAssertEqual(r.world.armies[0].troops.asInt, 25000, "合兵总兵力必须 100% 守恒")
        XCTAssertEqual(r.world.armies[0].morale.asInt, 78, "合兵士气应按兵力加权平均 (90*15+60*10)/25 = 78")
        XCTAssertEqual(r.units["a1"].asString, "ArmoredDivision", "合兵应保留更高战力兵种")
        XCTAssertEqual(r.world.armies[1].status.asString, "destroyed")
        XCTAssertEqual(r.regimes.mergePulseDay["a1"].asInt, 120, "合兵应记录 0.22s 融合微光时间戳")

        // 4 套战争规则预设完整
        XCTAssertEqual(MotionSmoothingV178.WarRulePreset.allCases.count, 4)
        XCTAssertEqual(MotionSmoothingV178.WarRulePreset.historical.historicalFreedom, "strict")
        XCTAssertGreaterThan(MotionSmoothingV178.WarRulePreset.hegemon.warRate, MotionSmoothingV178.WarRulePreset.observer.warRate)
    }
}
