/// Compile with Render/SettlementArmyDependencies.swift. No UIKit or Metal.
@main enum SettlementArmyDependenciesProbe {
    static func main() {
        var tracker = SettlementArmyDependencies()
        var towns = Dictionary(uniqueKeysWithValues: (0..<64).map { ($0, 0) })
        tracker.beginRoster()
        tracker.bindGate(in: 83)
        for frame in 1...360 {
            let next = towns.mapValues { _ in frame }
            precondition(!tracker.sitesChanged(from: towns, to: next))
            towns = next
        }
        var visible = towns
        visible[83] = 1
        visible.removeValue(forKey: 0)
        precondition(tracker.sitesChanged(from: towns, to: visible))
        precondition(!tracker.sitesChanged(from: visible, to: visible))
        var scaled = visible
        scaled[83] = 2
        precondition(tracker.sitesChanged(from: visible, to: scaled))
        precondition(tracker.sitesChanged(from: visible, to: towns))

        // Routes can finish building after arrival. Repaint only for a column
        // still on the approach, and retain the old town during departure.
        tracker.beginArmyFrame()
        tracker.recordMarch(in: 83, followsApproach: true)
        tracker.recordMarch(in: 1, followsApproach: false)
        precondition(tracker.usesApproach)
        tracker.beginRoster()
        tracker.bindGate(in: 97)
        tracker.beginArmyFrame()
        tracker.recordMarch(in: 83, followsApproach: false)
        precondition(!tracker.usesApproach)
        precondition(tracker.sitesChanged(from: visible, to: scaled))
        precondition(tracker.sitesChanged(from: visible, to: towns))
        tracker.beginArmyFrame()
        precondition(!tracker.sitesChanged(from: visible, to: scaled))
        precondition(tracker.sitesChanged(from: [:], to: [97: 1]))
        tracker.beginRoster()
        precondition(!tracker.hasGates)
        precondition(!tracker.sitesChanged(from: [97: 1], to: [:]))

        let port = SIMD2<Float>(11, 12), other = SIMD2<Float>(32, 45)
        let shift = SIMD2<Float>(0.3, -0.5)
        tracker.recordPort(port, offset: nil)
        precondition(!tracker.portsChanged(to: [other: shift]))
        precondition(tracker.portsChanged(to: [port: .zero]))
        tracker.beginArmyFrame()
        tracker.recordPort(port, offset: shift)
        precondition(!tracker.portsChanged(to: [port: shift, other: shift]))
        precondition(tracker.portsChanged(to: [port: -shift]))
        precondition(tracker.portsChanged(to: [:]))
        tracker.beginArmyFrame()
        precondition(!tracker.portsChanged(to: [port: shift]))
        print("PASS 360 unrelated town frames, gate entry/exit, approaches, roster and pier changes")
    }
}
