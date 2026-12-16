/// CPU-only visibility and LOD regression probe. No Metal device is needed.
@main enum SettlementMesh688Probe {
    final class View {}
    typealias Queue = SettlementMeshQueue<View>
    typealias Job = Queue.Job

    static func main() {
        let queue = Queue()
        let map = View(), preview = View()
        for model in 0..<256 {
            let coarse = model * 2
            precondition(Queue.base(coarse) == coarse && Queue.base(coarse + 1) == coarse)
        }
        for piece in 0..<10 {
            for palace in 0...1 {
                let index = piece * 4 + palace * 2 + 1
                let fallback = Queue.base(index)
                precondition(fallback / 4 == piece && (fallback & 2) / 2 == palace)
            }
        }

        // Two live renderers, same building. One cut also supplies the uncut model.
        queue.replace(map, missing: [.precinct(7), .plot(3)])
        queue.replace(preview, missing: [.city(7)])
        let first = queue.begin()
        precondition(Set(first) == [.precinct(7), .plot(3)] && queue.begin().isEmpty)
        let both = queue.finish(ready: [.city(7), .precinct(7), .plot(3)])
        precondition(both.count == 2 && both.contains { $0 === map } && both.contains { $0 === preview })
        precondition(queue.begin().isEmpty)

        // A pan replaces queued work. A released or zoomed-out world gets no callback.
        queue.replace(map, missing: [.city(9), .plot(7)])
        precondition(queue.begin().count == 2)
        queue.replace(map, missing: [.city(19)])
        queue.replace(preview, missing: [.city(9)])
        queue.replace(preview, missing: [])
        precondition(queue.finish(ready: [.city(9), .plot(7)]).isEmpty)
        precondition(queue.begin() == [.city(19)])
        queue.replace(map, missing: [])
        precondition(queue.finish(ready: [.city(19)]).isEmpty)

        // A precinct appearing during the first build must still request the cut.
        queue.replace(map, missing: [.city(13)])
        precondition(queue.begin() == [.city(13)])
        queue.replace(map, missing: [.precinct(13)])
        precondition(queue.finish(ready: [.city(13)]).isEmpty)
        precondition(queue.begin() == [.precinct(13)])
        precondition(queue.finish(ready: []).isEmpty && queue.begin().isEmpty)

        // A paused camera needs no continuous display link to drain its jobs.
        let requested = Set((0..<13).map { Job.city($0 * 2 + 1) })
        queue.replace(map, missing: requested)
        var seen = Set<Job>(), redraws = 0
        while true {
            let batch = queue.begin()
            if batch.isEmpty { break }
            precondition(batch.count <= 3 && seen.isDisjoint(with: batch))
            seen.formUnion(batch)
            let redraw = queue.finish(ready: Set(batch))
            precondition(redraw.count == 1 && redraw[0] === map)
            redraws += 1
        }
        precondition(seen == requested && redraws == 5)
        var old: View? = View()
        queue.replace(old!, missing: [.city(5)])
        precondition(queue.begin() == [.city(5)])
        old = nil
        precondition(queue.finish(ready: [.city(5)]).isEmpty)
        print("PASS city and plot LOD, shared cuts, latest frame, teardown, failure and bounded paused batches")
    }
}
