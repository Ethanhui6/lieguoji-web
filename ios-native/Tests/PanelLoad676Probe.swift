import Foundation

@main enum PanelLoad676Probe {
    static func main() {
        let world = UUID()
        let power = StatisticsRead.Scope(world: world, epoch: 1, edit: 0, category: "power")
        let other = StatisticsRead.Scope(world: world, epoch: 1, edit: 0, category: "wars")
        let old = StatisticsRead.Scope(world: world, epoch: 1, edit: 1, category: "power")
        let request = StatisticsRead(scope: power, publishedDay: 51, retry: 0)
        let enter = StatisticsRead.Load(request, settled: false, searching: false)
        precondition(!enter.needsDetail(visible: power))
        precondition(enter.needsDetail(visible: old) && enter.needsDetail(visible: nil))
        let arrived = StatisticsRead.Load(request, settled: true, searching: false)
        precondition(arrived != enter && arrived.needsDetail(visible: power))
        precondition(StatisticsRead.Load(request, settled: false, searching: true).needsDetail(visible: power))
        let retry = StatisticsRead(scope: power, publishedDay: 51, retry: 1)
        precondition(StatisticsRead.Load(retry, settled: false, searching: false).needsDetail(visible: power))
        let wars = StatisticsRead(scope: other, publishedDay: 51, retry: 0)
        precondition(StatisticsRead.Load(wars, settled: false, searching: false).needsDetail(visible: other))
        precondition(!request.accepts(retry, cancelled: false) && !request.accepts(request, cancelled: true))
        print("PASS preview, missing data, edits, search, retry, category, cancellation and settlement")
    }
}
