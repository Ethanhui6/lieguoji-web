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
        precondition(enter.detailRequest(prepared: nil, visible: nil) == nil)
        precondition(enter.detailRequest(prepared: request, visible: nil) == request)
        precondition(enter.detailRequest(prepared: request, visible: power) == nil)
        precondition(arrived.detailRequest(prepared: request, visible: power) == request)
        precondition(arrived.detailRequest(prepared: wars, visible: power) == nil)
        let next = StatisticsRead(scope: power, publishedDay: 52, retry: 0)
        precondition(arrived.detailRequest(prepared: next, visible: power) == nil)
        for direct in [retry, wars] {
            let reading = StatisticsRead.Load(direct, settled: false, searching: false)
            precondition(reading.detailRequest(prepared: nil, visible: nil) == direct)
        }
        precondition(request.canReuseDetail(from: request, revision: 3, current: 3))
        precondition(!request.canReuseDetail(from: request, revision: 3, current: 4))
        precondition(!request.canReuseDetail(from: next, revision: 3, current: 3))
        precondition(!retry.canReuseDetail(from: retry, revision: 3, current: 3))
        precondition(!wars.canReuseDetail(from: wars, revision: 3, current: 3))
        let edited = StatisticsRead(scope: old, publishedDay: 51, retry: 0)
        precondition(!request.canReuseDetail(from: edited, revision: 3, current: 3))
        precondition(!request.accepts(retry, cancelled: false) && !request.accepts(request, cancelled: true))
        print("PASS preview, missing data, edits, search, retry, category, cancellation and settlement")
    }
}
