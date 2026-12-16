@main enum Idle682Probe {
    static func main() {
        for level in 0...3 {
            for flag in [true, false] {
                let allowed = Energy.animateWaves(playing: flag, enabled: true, visible: true,
                                                 reducedMotion: false, thermalLevel: level)
                precondition(allowed == (flag && level < 2))
            }
            precondition(Energy.mapEffectFPS(preferred: 120, combat: true, thermalLevel: level) == [60,60,40,24][level])
            precondition(Energy.mapEffectFPS(preferred: 120, combat: false, thermalLevel: level) == [30,24,24,24][level])
            precondition(Energy.mapEffectFPS(preferred: 15, combat: true, thermalLevel: level) == 15)
        }
        precondition(!Energy.animateWaves(playing: true, enabled: true, visible: true, reducedMotion: true, thermalLevel: 0))
        precondition(!Energy.animateWaves(playing: true, enabled: true, visible: false, reducedMotion: false, thermalLevel: 0))
        precondition(MapFrameDemand.next(motion: false, effects: true, playing: false, holding: true, revealing: false) == .idle)
        precondition(MapFrameDemand.heldMotion.canWaitForDrawable(revealing: false))
        precondition(!MapFrameDemand.heldMotion.canWaitForDrawable(revealing: true))
        precondition(!MapFrameDemand.idle.canWaitForDrawable(revealing: false))
        var throttle = SheetMapRefresh()
        func request(_ t: Double, _ force: Bool = false, _ hot: Bool = false) -> SheetMapRefresh.Action {
            throttle.request(now: t, force: force, hot: hot)
        }
        precondition(request(0) == .draw)
        guard case let .schedule(first, delay) = request(0.001) else { fatalError() }
        precondition(delay > 0.065 && delay < 0.066)
        for i in 2...60 { precondition(request(Double(i) * 0.001) == .scheduled) }
        precondition(throttle.consume(first) && !throttle.consume(first))
        precondition(request(0.067, true) == .draw)
        guard case let .schedule(old, wait) = request(0.068, false, true) else { fatalError() }
        precondition(wait > 0.082 && request(0.069, true) == .draw)
        precondition(!throttle.consume(old))
        guard case let .schedule(hidden, _) = request(0.070) else { fatalError() }
        throttle.cancel()
        precondition(!throttle.consume(hidden) && request(0.071) == .draw)
        print("Idle682 PASS idle, held touch, reveal, thermal levels, paused waves, 60 updates one callback, immediate gesture, freeze.")
    }
}
