import Foundation

@main
struct BattleCluster759Probe {
    private static var checks = 0

    private static func expect(_ cond: Bool, _ msg: String) {
        checks += 1
        precondition(cond, "FAIL [\(checks)]: \(msg)")
    }

    static func main() {
        // 1. Plain theater keeps classic 1.85 / 2.12 hysteresis and ~24–30pt radius.
        let plainFar = MountainClusterPolicy.clusterConfig(
            scale: 1.4, wasMerging: false, visibleUnits: 12, mountainShare: 0.1, militaryView: false
        )
        expect(plainFar.mergeActive && !plainFar.denseMountain, "plain 1.4x should merge normally")
        expect(plainFar.radius >= 24 && plainFar.radius <= 30, "plain radius bounded: \(plainFar.radius)")

        let plainHystStay = MountainClusterPolicy.clusterConfig(
            scale: 2.0, wasMerging: true, visibleUnits: 12, mountainShare: 0.1, militaryView: false
        )
        let plainHystOut = MountainClusterPolicy.clusterConfig(
            scale: 2.0, wasMerging: false, visibleUnits: 12, mountainShare: 0.1, militaryView: false
        )
        expect(plainHystStay.mergeActive && !plainHystOut.mergeActive, "plain 2.0x must obey hysteresis")

        // 2. Dense mountain theater (20a-like) widens clustering radius and extends merge ceiling to 2.85 / 3.25.
        let mtnDense = MountainClusterPolicy.clusterConfig(
            scale: 2.5, wasMerging: false, visibleUnits: 26, mountainShare: 0.75, militaryView: false
        )
        expect(mtnDense.denseMountain && mtnDense.mergeActive, "dense mountain 2.5x should merge adjacent brigades")
        expect(mtnDense.radius >= 34 && mtnDense.radius <= 42, "dense mountain radius should widen to 34-42pt, got \(mtnDense.radius)")

        let mtnMil = MountainClusterPolicy.clusterConfig(
            scale: 2.5, wasMerging: false, visibleUnits: 26, mountainShare: 0.75, militaryView: true
        )
        expect(mtnMil.radius < mtnDense.radius && mtnMil.radius >= 24, "military view keeps tighter cluster radius")

        // Hysteresis sweep across 2.6 -> 3.5 -> 2.6 in dense mountain theater: exactly 1 exit and 1 re-entry.
        var merging = true
        var transitions = 0
        for step in 0..<20 {
            let s = 2.6 + Double(step) * 0.05
            let next = MountainClusterPolicy.clusterConfig(
                scale: s, wasMerging: merging, visibleUnits: 20, mountainShare: 0.6, militaryView: false
            ).mergeActive
            if next != merging { transitions += 1; merging = next }
        }
        expect(transitions == 1 && !merging, "upward sweep must exit merge exactly once")
        // Pinch jitter around 3.05x (between 2.85 and 3.25) must produce 0 transitions!
        for s in [3.10, 2.95, 3.18, 2.90, 3.20] {
            let next = MountainClusterPolicy.clusterConfig(
                scale: s, wasMerging: merging, visibleUnits: 20, mountainShare: 0.6, militaryView: false
            ).mergeActive
            expect(next == false, "pinch jitter inside hysteresis band must not flicker")
        }

        // 3. Multi-nation pinch stability evaluation (5 simultaneous nations across 60 frames).
        let tracked = ["大齐", "大楚", "大秦", "西凉", "南诏"]
        var steadyFrames: [[MountainClusterPolicy.NationSample]] = []
        for f in 0..<60 {
            let t = Float(f) / 60.0
            steadyFrames.append(tracked.enumerated().map { idx, name in
                MountainClusterPolicy.NationSample(
                    name: name,
                    centerX: 120 + Float(idx) * 180 + t * 22,
                    centerY: 200 + Float(idx % 2) * 90 + t * 10,
                    fontSize: 16 + t * 6
                )
            })
        }
        let steady = MountainClusterPolicy.evaluateMultiNationStability(frames: steadyFrames, trackedNames: tracked)
        expect(steady.isStable && steady.totalBlinks == 0 && steady.maxJumpPt < 2, "smooth multi-nation pinch must report 0 blinks")

        // Inject repeated blinking on 2 nations -> must fail stability gate.
        var blinkFrames = steadyFrames
        for f in [10, 15, 20, 25, 30] {
            blinkFrames[f].removeAll { $0.name == "大齐" || $0.name == "大楚" }
        }
        let blinky = MountainClusterPolicy.evaluateMultiNationStability(frames: blinkFrames, trackedNames: tracked)
        expect(!blinky.isStable && blinky.totalBlinks == 10 && blinky.maxSingleNationBlinks == 5, "multi-nation blinks must be detected")

        // 4. Pinch minPx hysteresis gives stronger retention during active pinch.
        let pStatic = MountainClusterPolicy.pinchMinPixelThreshold(baseMinPx: 10, wasVisible: true, interacting: false)
        let pPinch = MountainClusterPolicy.pinchMinPixelThreshold(baseMinPx: 10, wasVisible: true, interacting: true)
        let pNew = MountainClusterPolicy.pinchMinPixelThreshold(baseMinPx: 10, wasVisible: false, interacting: true)
        expect(pPinch < pStatic && pStatic < pNew, "pinch hysteresis ordering: \(pPinch) < \(pStatic) < \(pNew)")

        print("PASS BattleCluster759Probe (\(checks) assertions: mountain cluster radius, hysteresis, 5-nation pinch stability)")
    }
}
