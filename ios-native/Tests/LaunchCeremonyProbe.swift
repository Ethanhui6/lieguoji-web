// swiftc App/LaunchCeremony.swift Tests/LaunchCeremonyProbe.swift -o /tmp/launch-probe
import Foundation

@main enum LaunchCeremonyProbe {
    static func main() {
        for w in [320, 375, 390, 430, 460, 540, 568, 844, 1024, 1366] {
            for h in [280, 320, 390, 507, 568, 640, 844, 932, 1024, 1366] {
                let layout = LaunchArtworkLayout(CGSize(width: w, height: h))
                precondition(layout.art.width > 0 && layout.art.height > 0)
                precondition(layout.title.width >= (layout.compact ? 172 : 216))
                precondition(layout.title.height >= (layout.compact ? 158 : 184))
                let painted = layout.art.width * layout.art.height
                let paper = layout.title.width * layout.title.height
                precondition(abs(painted + paper - CGFloat(w*h)) < 0.001)
            }
        }
        print("PASS 100 splash layouts, compact height, split screen and portrait/landscape")
        for reduceMotion in [true, false] {
            for earlySkip in [true, false] {
                var entry = LaunchCeremony()
                if earlySkip {
                    precondition(entry.requestSkip())
                    precondition(!entry.requestSkip() && !entry.started)
                }
                let result = entry.begin(reduceMotion: reduceMotion)
                precondition(result == (earlySkip ? .skipped : (reduceMotion ? .dissolve : .unfold)))
                precondition(entry.begin(reduceMotion: false) == nil)
                if !earlySkip { precondition(entry.requestSkip()) }
                precondition(!entry.requestSkip())
                entry = LaunchCeremony()
                precondition(entry.begin(reduceMotion: false) == .unfold)
            }
        }
        precondition(LaunchCeremony.Entrance.newWorld.duration == 3.0)
        precondition(LaunchCeremony.Entrance.savedWorld.duration == 1.4)
        precondition(LaunchCeremony.reducedFade == 0.16)
        let radii = (0...360).map { LaunchCeremony.pigmentFront(Float($0)/360) }
        precondition(zip(radii,radii.dropFirst()).allSatisfy { $0 <= $1 })
        precondition(LaunchCeremony.pigmentFront(0.12) < 0)
        precondition(LaunchCeremony.pigmentFront(0.42) > 0.35)
        precondition(LaunchCeremony.pigmentFront(0.60) < 0.68)
        precondition(LaunchCeremony.pigmentFront(0.935) > 1.10)
        precondition(radii.filter { (0...1).contains($0) }.count >= 250)
        var gate = OpeningFrameWait()
        for _ in 0..<1000 {
            precondition(gate.poll(delta: 10, active: false, submitted: true, visible: true) == .wait)
        }
        var retries = 0
        for _ in 0..<70 {
            switch gate.poll(delta: 0.1, active: true, submitted: true, visible: false) {
            case .redraw: retries += 1
            case .wait: break
            default: preconditionFailure("cannot unlock before presentation")
            }
        }
        precondition((9...12).contains(retries))
        var timeout = gate
        for _ in 0..<11 { _ = timeout.poll(delta: 0.1, active: true, submitted: true, visible: false) }
        precondition(timeout.poll(delta: 0, active: true, submitted: true, visible: false) == .timedOut)
        precondition(gate.poll(delta: 0, active: true, submitted: true, visible: true) == .ready)
        print("PASS 3.0s founding, 1.4s restore, reduce motion, skip before and during reveal, one-shot handoff, next world, foreground gate and timeout")
    }
}
