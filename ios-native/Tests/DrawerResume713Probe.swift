import Foundation

@main enum DrawerResume713Probe {
    static func main() {
        let world = UUID(), other = UUID()
        var resume = DrawerResumePolicy()
        for step in 0..<32 {
            resume.hold(world: world, epoch: 1)
            let ok = resume.consume(world: step & 1 == 0 ? world : other,
                                    epoch: step & 2 == 0 ? 1 : 2, pauseOnSheet: step & 4 == 0,
                                    replaying: step & 8 != 0, playing: step & 16 != 0)
            precondition(ok == (step == 0))
            precondition(!resume.owns(world: world, epoch: 1))
        }
        resume.hold(world: world, epoch: 5)
        precondition(resume.owns(world: world, epoch: 5))
        resume.clear()
        precondition(!resume.consume(world: world, epoch: 5, pauseOnSheet: true, replaying: false, playing: false))

        var gate = SelectionRefreshGate()
        let first = gate.request(world: world, epoch: 5)!
        for _ in 0..<240 { precondition(gate.request(world: world, epoch: 5) == nil) }
        let next = gate.request(world: other, epoch: 5)!
        precondition(!gate.consume(first, world: world, epoch: 5))
        precondition(gate.consume(next, world: other, epoch: 5))
        precondition(!gate.consume(next, world: other, epoch: 5))
        let retired = gate.request(world: world, epoch: 5)!
        gate.invalidate()
        let fresh = gate.request(world: world, epoch: 5)!
        precondition(!gate.consume(retired, world: world, epoch: 5))
        precondition(gate.consume(fresh, world: world, epoch: 5))
        let stale = gate.request(world: world, epoch: 5)!
        precondition(!gate.consume(stale, world: world, epoch: 6))
        print("PASS 32 dismissal combinations, replay handoff, 240 selection callbacks, snapshot replacement and world switch")
    }
}
