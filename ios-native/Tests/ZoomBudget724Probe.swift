/// Build with Render/ZoomRenderBudget.swift. No Metal device required.
@main enum ZoomBudget724Probe {
    static func main() {
        var budget = ZoomRenderBudget()
        func light(_ zoom: Double, _ time: Double, moving: Bool = true) -> Bool {
            budget.useLightGrain(scale: zoom, moving: moving, at: time)
        }
        precondition(!light(34, 0))
        for bad in [Double.nan, .infinity, -.infinity, -1, 0] {
            budget.record(gpuSeconds: bad, at: 0)
            precondition(!light(13, 0))
        }
        budget.record(gpuSeconds: 0.020, at: 0.01)
        precondition(!light(13, 0.02))
        budget.record(gpuSeconds: 0.013, at: 0.02)
        budget.record(gpuSeconds: 0.020, at: 0.03)
        precondition(!light(13, 0.03))
        budget.record(gpuSeconds: 0.021, at: 0.04)
        precondition(!light(4.8, 0.04) && !light(10, 0.04))
        precondition(light(13, 0.05) && light(9, 0.06) && !light(8, 0.07))
        precondition(!light(9, 0.08) && light(34, 0.09))
        precondition(!light(34, 0.10, moving: false) && !light(9, 0.11))
        for i in 1...3 {
            let t = 0.11 + 0.01 * Double(i)
            budget.record(gpuSeconds: 0.009, at: t)
            precondition(light(34, t))
        }
        budget.record(gpuSeconds: 0.010, at: 0.15)
        precondition(!light(34, 0.16))
        budget.record(gpuSeconds: 0.050, at: 0.25)
        precondition(light(13, 0.25) && !light(.nan, 0.25))
        budget.record(gpuSeconds: 0, at: 0.74)
        precondition(light(13, 0.74) && !light(13, 0.75))
        budget.record(gpuSeconds: 0.060, at: 1.0)
        precondition(!light(13, 0.3))
        print("PASS ZoomBudget724 slow streak, spike, cool, hysteresis, idle, clock, invalid samples")
    }
}
