@main enum FrameBudgetTelemetry707Probe {
    static func main() {
        var measured = FrameBudgetTelemetry()
        let empty = measured.summary()
        precondition(empty.inputP95Ms == nil && empty.excessMsPerSecond == nil)
        measured.record(presented: 1, input: 0.992, budgetMs: 10, segment: 1)
        measured.record(presented: 1.02, input: 1, budgetMs: 10, segment: 1)
        measured.record(presented: 1.03, input: nil, budgetMs: 10, segment: 1)
        measured.record(presented: 1.03, input: 1, budgetMs: 10, segment: 1)
        measured.record(presented: 0.2, input: 0.1, budgetMs: 10, segment: 1)
        measured.record(presented: 15, input: 15.1, budgetMs: 10, segment: 2)
        measured.record(presented: 15.5, input: 15, budgetMs: 10, segment: 1)
        measured.record(presented: 16, input: 15, budgetMs: .nan, segment: 2)
        let bursts = measured.summary()
        precondition(bursts.intervals == 2 && bursts.inputs == 2)
        precondition(abs((bursts.inputP95Ms ?? 0) - 20) < 0.00001)
        precondition(abs((bursts.excessMsPerSecond ?? 0) - 1000.0 / 3) < 0.00001)
        for i in 1...480 {
            let t = 100 + Double(i) * 0.02
            measured.record(presented: t, input: t - Double(i % 20 + 1) * 0.001,
                            budgetMs: 15, segment: 3)
        }
        let recent = measured.summary()
        precondition(recent.inputs == 240 && recent.intervals == 240)
        precondition(abs((recent.excessMsPerSecond ?? 0) - 250) < 0.00001)
        precondition(abs((recent.inputP95Ms ?? 0) - 19) < 0.00001)
        print("PASS gaps, missing input, stale callbacks, changing budgets, two ring rotations and nearest rank P95")
    }
}
