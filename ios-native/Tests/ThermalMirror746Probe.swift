import Foundation

/// 43.4.7 (Build 746) 热态稳态清晰度切换 + 镜像模型/山岭/农田背面绕序验证探针。
@main
enum ThermalMirror746Probe {
    static func main() {
        var assertions = 0
        testThermalScaleHysteresis15Minutes(assertions: &assertions)
        testThermalGestureLockAndPlayerOverride(assertions: &assertions)
        testThermalDeadlineAcrossGesture(assertions: &assertions)
        testMirroredSolidCubeWinding360Degrees(assertions: &assertions)
        testMountainAndFarmlandCanonicalWinding(assertions: &assertions)
        testDoubleSidedThinGeometryAndBatchChunking(assertions: &assertions)
        print("ThermalMirror746Probe PASSED: \(assertions) assertions verified across 15-min thermal dwell, 360° mirrored culling & terrain winding.")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        assertions: inout Int,
        line: UInt = #line
    ) {
        assertions += 1
        if !condition() {
            fatalError("ThermalMirror746Probe FAILED (line \(line)): \(message())")
        }
    }

    /// 模拟 15 分钟（900s）连续游玩：边界高频热抖动零切换、持续过热降档 1 次、稳定降温恢复 1 次。
    private static func testThermalScaleHysteresis15Minutes(assertions: inout Int) {
        var policy = ThermalScalePolicy()
        let initial = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 0, interactive: false, autoCool: true, at: 0)
        expect(abs(initial - 2.0) < 1e-6, "initial scale should match preferred 2.0", assertions: &assertions)

        // 阶段 1（0..300s）：fair (1) ↔ serious (2) 每 2 秒来回抖动，绝不能触发反复变清晰度！
        var switches = 0
        var prev = initial
        for sec in stride(from: 1.0, through: 300.0, by: 1.0) {
            let level = (Int(sec) / 2) % 2 == 0 ? 2 : 1
            let s = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: level, interactive: false, autoCool: true, at: sec)
            if abs(s - prev) > 1e-6 { switches += 1; prev = s }
        }
        expect(switches == 0, "rapid fair<->serious flicker must cause 0 sharpness switches, got \(switches)", assertions: &assertions)

        // 阶段 2（301..310s）：持续 serious (2)，应在持续 >=4s 后平稳降档 1 次至 ~1.70
        var droppedAt: Double?
        for sec in stride(from: 301.0, through: 310.0, by: 0.5) {
            let s = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 2, interactive: false, autoCool: true, at: sec)
            if abs(s - prev) > 1e-6 {
                switches += 1
                droppedAt = sec
                prev = s
            }
        }
        expect(switches == 1, "sustained serious heat should step down exactly once, got \(switches)", assertions: &assertions)
        // t=300 已进入 serious，故持续满 4.0s 恰好在 t=304.0 平稳降档
        expect((droppedAt ?? 0) >= 304.0 && (droppedAt ?? 999) <= 304.5, "step down should occur after 4s dwell from t=300, got \(String(describing: droppedAt))", assertions: &assertions)
        expect(prev < 1.80 && prev >= 1.25, "serious thermal scale should stay legible in [1.25, 1.80), got \(prev)", assertions: &assertions)

        // 阶段 3（311..340s）：间歇短暂冷却（连续 8s fair 后又回 serious），绝不能过早恢复！
        for sec in stride(from: 311.0, through: 318.0, by: 1.0) {
            let s = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 1, interactive: false, autoCool: true, at: sec)
            expect(abs(s - prev) < 1e-6, "brief 8s cool spell must not prematurely restore scale at \(sec)", assertions: &assertions)
        }
        let backHot = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 2, interactive: false, autoCool: true, at: 319.0)
        expect(abs(backHot - prev) < 1e-6, "returning to serious keeps stepped-down scale", assertions: &assertions)

        // 阶段 4（320..360s）：持续稳定冷却 >=12s 后平稳恢复原清晰度 2.0，后续至 900s 保持稳定
        var restoredAt: Double?
        for sec in stride(from: 320.0, through: 360.0, by: 0.5) {
            let s = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 0, interactive: false, autoCool: true, at: sec)
            if abs(s - prev) > 1e-6 {
                switches += 1
                restoredAt = sec
                prev = s
            }
        }
        expect(switches == 2, "sustained cool should restore exactly once, total switches=\(switches)", assertions: &assertions)
        expect((restoredAt ?? 0) >= 332.0 && (restoredAt ?? 999) <= 333.0, "restore should require 12s cool dwell, got \(String(describing: restoredAt))", assertions: &assertions)
        expect(abs(prev - 2.0) < 1e-6, "restored scale must return to full 2.0", assertions: &assertions)

        // 阶段 5（361..900s）：critical (3) 在 1.5s 内快速降档保护
        let critStart = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 3, interactive: false, autoCool: true, at: 500.0)
        expect(abs(critStart - 2.0) < 1e-6, "critical does not flip instantaneously on 1st sample", assertions: &assertions)
        let critMid = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 3, interactive: false, autoCool: true, at: 501.0)
        expect(abs(critMid - 2.0) < 1e-6, "critical waits 1.5s dwell", assertions: &assertions)
        let critDone = policy.evaluate(preferred: 2.0, deviceScale: 3.0, thermalLevel: 3, interactive: false, autoCool: true, at: 501.6)
        expect(critDone <= 1.50 && critDone >= 1.10, "critical should step down after 1.5s dwell, got \(critDone)", assertions: &assertions)
    }

    /// 验证：交互手势中绝不切清晰度；玩家手动改画质或关闭 autoCool 时立即生效。
    private static func testThermalGestureLockAndPlayerOverride(assertions: inout Int) {
        var policy = ThermalScalePolicy()
        _ = policy.evaluate(preferred: 3.0, deviceScale: 3.0, thermalLevel: 0, interactive: false, autoCool: true, at: 0)
        // 持续过热 10 秒但手指一直在拖动：绝不切清晰度
        for t in stride(from: 1.0, through: 10.0, by: 1.0) {
            let s = policy.evaluate(preferred: 3.0, deviceScale: 3.0, thermalLevel: 3, interactive: true, autoCool: true, at: t)
            expect(abs(s - 3.0) < 1e-6, "scale must stay frozen during active gesture at t=\(t)", assertions: &assertions)
        }
        // 玩家关闭 autoCool：立即恢复 3.0
        let manual = policy.evaluate(preferred: 3.0, deviceScale: 3.0, thermalLevel: 3, interactive: false, autoCool: false, at: 11.0)
        expect(abs(manual - 3.0) < 1e-6, "disabling autoCool immediately restores full scale", assertions: &assertions)
        // 玩家把设置调到 1.5：立即跟随
        let lowered = policy.evaluate(preferred: 1.5, deviceScale: 3.0, thermalLevel: 0, interactive: false, autoCool: false, at: 12.0)
        expect(abs(lowered - 1.5) < 1e-6, "explicit player preferred change applies immediately", assertions: &assertions)
    }

    private static func testThermalDeadlineAcrossGesture(assertions: inout Int) {
        var p = ThermalScalePolicy()
        @discardableResult func sample(_ t: Double, _ heat: Int, dragging: Bool = true) -> Double {
            p.evaluate(preferred: 2, deviceScale: 3, thermalLevel: heat, interactive: dragging, autoCool: true, at: t)
        }
        sample(0, 0, dragging: false)
        sample(1, 3)
        let held = sample(6, 3)
        expect(held == 2 && p.recheckAt == 2.5, "overdue while held, scale locked", assertions: &assertions)
        let released = sample(6.1, 3, dragging: false)
        expect(released < 1.5 && p.recheckAt == nil, "critical applies on release", assertions: &assertions)
        sample(10, 0, dragging: false)
        sample(17, 3)
        expect(p.recheckAt == nil, "renewed heat interrupts recovery while held", assertions: &assertions)
        sample(19, 0)
        let stillHot = sample(25, 0, dragging: false)
        expect(stillHot == released && p.recheckAt == 31, "only six seconds of new recovery", assertions: &assertions)
        let recovered = sample(31, 0, dragging: false)
        expect(recovered == 2 && p.recheckAt == nil, "restore on the remaining deadline", assertions: &assertions)
        sample(40, 2)
        sample(43.5, 2, dragging: false)
        expect(p.recheckAt == 44, "release must only wait the remaining half second", assertions: &assertions)
        let serious = sample(44, 2, dragging: false)
        expect(serious < 2 && serious > released, "serious downgrade once", assertions: &assertions)
    }

    /// 对闭合 3D 建筑实体在 360° 朝向 × 俯仰角 × 正向/镜像（basis.z = ±1）下逐面验证绕序与背面剔除正确性。
    private static func testMirroredSolidCubeWinding360Degrees(assertions: inout Int) {
        // 闭合单位方体（外向法线约定：从体外部逆时针看各面，与 StudyGeometry 闭合建筑网格一致）
        // 在世界坐标系 (X右, Y下, Z上) 下，左手/右手系：
        // 顶面 z=1: (-1,-1,1), (1,-1,1), (1,1,1) -> u=(2,0,0), v=(2,2,0), u×v=(0,0,+4) 朝+Z，在NDC中为CW(det<0)
        let verts: [SIMD3<Float>] = [
            SIMD3(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(1, 1, 0), SIMD3(-1, 1, 0), // 底面 0..3
            SIMD3(-1, -1, 2), SIMD3(1, -1, 2), SIMD3(1, 1, 2), SIMD3(-1, 1, 2)  // 顶面 4..7
        ]
        // 6 个面 × 2 三角形 = 12 个外向绕序三角形（与正向正面=CW一致）
        let faces: [(Int, Int, Int, SIMD3<Float>)] = [
            // 顶 (+Z)
            (4, 5, 6, SIMD3(0, 0, 1)), (4, 6, 7, SIMD3(0, 0, 1)),
            // 底 (-Z)
            (0, 2, 1, SIMD3(0, 0, -1)), (0, 3, 2, SIMD3(0, 0, -1)),
            // 南 (+Y)
            (7, 6, 2, SIMD3(0, 1, 0)), (7, 2, 3, SIMD3(0, 1, 0)),
            // 北 (-Y)
            (5, 4, 0, SIMD3(0, -1, 0)), (5, 0, 1, SIMD3(0, -1, 0)),
            // 东 (+X)
            (6, 5, 1, SIMD3(1, 0, 0)), (6, 1, 2, SIMD3(1, 0, 0)),
            // 西 (-X)
            (4, 7, 3, SIMD3(-1, 0, 0)), (4, 3, 0, SIMD3(-1, 0, 0))
        ]

        for deg in stride(from: 0, to: 360, by: 15) {
            let h = Float(deg) * .pi / 180
            for pitchDeg: Float in [0, 18, 38] {
                let p = pitchDeg * .pi / 180
                // 相机观察方向（从屏幕表面指向相机）：使 dot(n, viewDir) > 0 恰好为可见正面
                let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
                let viewDir = SIMD3<Float>(sh * sp, ch * sp, cp)

                for mirror: Float in [1.0, -1.0] {
                    let facing = CullWindingPolicy.facing(closedSolid: true, mirrored: mirror < 0)
                    expect(facing == (mirror < 0 ? .counterClockwise : .clockwise), "solid facing mismatch", assertions: &assertions)

                    var frontCount = 0
                    var backCount = 0
                    for (i0, i1, i2, rawNormal) in faces {
                        func xform(_ v: SIMD3<Float>) -> SIMD3<Float> { SIMD3(v.x * mirror, v.y, v.z) }
                        let a = xform(verts[i0]), b = xform(verts[i1]), c = xform(verts[i2])
                        let n = SIMD3<Float>(rawNormal.x * mirror, rawNormal.y, rawNormal.z)
                        let visibleDot = n.x * viewDir.x + n.y * viewDir.y + n.z * viewDir.z
                        let det = CullWindingPolicy.ndcDeterminant(a, b, c, heading: h, pitch: p)

                        if abs(visibleDot) < 1e-4 { continue } // 精确侧切面（投影退化为线）
                        let isFrontInMetal = (facing == .clockwise) ? (det < 0) : (det > 0)
                        if visibleDot > 0 {
                            expect(isFrontInMetal, "visible front face culled! deg=\(deg) pitch=\(pitchDeg) mirror=\(mirror) det=\(det)", assertions: &assertions)
                            frontCount += 1
                        } else {
                            expect(!isFrontInMetal, "hidden back face NOT culled! deg=\(deg) pitch=\(pitchDeg) mirror=\(mirror) det=\(det)", assertions: &assertions)
                            backCount += 1
                        }
                    }
                    expect(frontCount >= 2 && backCount >= 2, "closed cube must keep front faces and cull back faces", assertions: &assertions)
                }
            }
        }
    }

    /// 验证山岭（含混合原始绕序）与农田支持片经 canonical 归一化后，所有缓坡/平地均为 CW 正面，极陡背坡自然剔除。
    private static func testMountainAndFarmlandCanonicalWinding(assertions: inout Int) {
        let rawTris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            // 原始正向（normal.z > 0）
            (SIMD3(0, 0, 0.2), SIMD3(4, 0, 0.4), SIMD3(2, 4, 0.8)),
            // 原始反向（normal.z < 0，类似 Voronoi 邻接反向三角形）
            (SIMD3(0, 0, 0.2), SIMD3(2, 4, 0.8), SIMD3(4, 0, 0.4)),
            // 农田平地片
            (SIMD3(-1.45, -1.45, 0), SIMD3(1.45, -1.45, 0), SIMD3(1.45, 1.45, 0))
        ]
        for (a, b, c) in rawTris {
            let swapBC = CullWindingPolicy.needsSwapForUpwardWinding(a, b, c)
            let p1 = swapBC ? c : b
            let p2 = swapBC ? b : c
            expect(!CullWindingPolicy.needsSwapForUpwardWinding(a, p1, p2), "canonical triangle must not need second swap", assertions: &assertions)
            for heading: Float in [0, 0.7, 2.1, 4.4] {
                let det = CullWindingPolicy.ndcDeterminant(a, p1, p2, heading: heading, pitch: 0.45)
                expect(det < 0, "canonical upward terrain/farmland triangle must wind CW (det < 0), got \(det)", assertions: &assertions)
            }
        }
    }

    /// 验证双面细物强制关闭剔除，且混合镜像批与超 64 实例批正确分块。
    private static func testDoubleSidedThinGeometryAndBatchChunking(assertions: inout Int) {
        expect(CullWindingPolicy.facing(closedSolid: false, mirrored: false) == .doubleSided, "thin non-mirrored must be double-sided", assertions: &assertions)
        expect(CullWindingPolicy.facing(closedSolid: false, mirrored: true) == .doubleSided, "thin mirrored must be double-sided", assertions: &assertions)

        // 混合批分割点
        expect(CullWindingPolicy.positivePrefixCount(mirrors: [1, 1, 1]) == 3, "all positive", assertions: &assertions)
        expect(CullWindingPolicy.positivePrefixCount(mirrors: [-1, -1]) == 0, "all mirrored", assertions: &assertions)
        expect(CullWindingPolicy.positivePrefixCount(mirrors: [1, 1, 0, -1, -1]) == 3, "mixed with 0 boundary", assertions: &assertions)
        expect(CullWindingPolicy.positivePrefixCount(mirrors: []) == 0, "empty batch", assertions: &assertions)

        // 超过 64 实例（3072B <= 4096B）分块测试
        let chunks = CullWindingPolicy.chunkRanges(from: 0, to: 150)
        expect(chunks == [0..<64, 64..<128, 128..<150], "150 instances should split into 64+64+22 chunks", assertions: &assertions)
        expect(CullWindingPolicy.chunkRanges(from: 10, to: 10).isEmpty, "empty range yields no chunks", assertions: &assertions)
    }
}
