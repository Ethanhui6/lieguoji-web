@main
enum ArmyFrameGate671Probe {
    private static func check(_ ok: Bool, _ msg: String) { if !ok { fatalError("ArmyFrameGate671Probe failed: \(msg)") } }
    private static func step(_ g: inout ArmyFrameGate, _ r: Int, _ c: Bool, _ s: Bool, _ want: ArmyFrameGate.Action, _ def: Bool, _ msg: String) {
        let got = g.update(revision: r, covered: c, snap: s)
        check(got == want && g.deferred == def, "\(msg) got=\(got) deferred=\(g.deferred)")
    }
    static func main() {
        var gate = ArmyFrameGate()
        check(!gate.deferred, "init deferred")
        step(&gate, 0, false, false, .display(snap: false), false, "init rev 0")
        step(&gate, 0, false, false, .unchanged, false, "repeat rev 0")
        var coveredDisplays = 0
        for rev in 1...1000 {
            let action = gate.update(revision: rev, covered: true, snap: false)
            if case .display = action { coveredDisplays += 1 }
            check(action == .deferred && gate.deferred, "covered rev \(rev)")
        }
        check(coveredDisplays == 0, "covered displayed \(coveredDisplays)")
        var resumeDisplays = 0
        for (idx, want) in [ArmyFrameGate.Action.display(snap: true), .unchanged].enumerated() {
            let action = gate.update(revision: 1000, covered: false, snap: false)
            if case .display = action { resumeDisplays += 1 }
            check(action == want && !gate.deferred, "resume[\(idx)] got=\(action) deferred=\(gate.deferred)")
        }
        check(resumeDisplays == 1, "resumeDisplays=\(resumeDisplays)")
        step(&gate, 1001, false, false, .display(snap: false), false, "next anim")
        step(&gate, 1002, false, true, .display(snap: true), false, "explicit snap")
        step(&gate, 1002, true, false, .unchanged, false, "cover unchanged")
        step(&gate, 1002, false, false, .unchanged, false, "uncover unchanged")
        step(&gate, 1003, false, false, .display(snap: false), false, "post cover anim")
        var hidden = ArmyFrameGate()
        step(&hidden, 0, true, false, .deferred, true, "init covered")
        step(&hidden, 0, false, false, .display(snap: true), false, "init uncover")
        step(&hidden, 0, false, false, .unchanged, false, "init uncover repeat")
        print("ArmyFrameGate671Probe OK")
    }
}
