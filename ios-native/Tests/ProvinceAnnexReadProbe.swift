#if PROVINCE_ANNEX_READ_PROBE
import Foundation

@main
enum ProvinceAnnexReadProbe {
    static func main() async {
        let world = UUID()
        func request(_ id: UUID, epoch: Int = 1, revision: Int = 1, province: Int = 17,
                     owner: Int = 2, day: Int = 29, refresh: Int = 0,
                     editRevision: UInt64 = 3) -> ProvinceAnnexReadKey {
            ProvinceAnnexReadKey(world: id, epoch: epoch, revision: revision, province: province,
                                 owner: owner, publishedDay: day, refresh: refresh, editRevision: editRevision)
        }

        let key = request(world)
        let empty = ProvinceAnnexRead(key: key, value: [Int]())
        let rows = ProvinceAnnexRead(key: key, value: [1, 2])
        let earlier = request(world, day: 1)
        let later = request(world, day: 30)
        precondition(key.accepts(earlier) && !key.accepts(later))
        precondition(rows.header(for: later) == [1, 2] && rows.result(for: later) == nil)
        precondition(!later.canKeepHeader(for: earlier))
        precondition(ProvinceAnnexReadKey.notice(reportDay: 31, currentDay: 32) == "第31日州报")
        precondition(ProvinceAnnexReadKey.notice(reportDay: 31, currentDay: 31) == nil)
        precondition(ProvinceAnnexReadKey.notice(reportDay: nil, currentDay: 32) == nil)
        for other in [request(UUID()), request(world, epoch: 2), request(world, revision: 2),
                      request(world, province: 18), request(world, owner: 3), request(world, refresh: 1),
                      request(world, editRevision: 4), request(world, day: 30, editRevision: 4)] {
            precondition(!key.accepts(other))
            precondition(rows.header(for: other) == nil && rows.result(for: other) == nil)
            precondition(other.annex(ready: key, visible: true, era: "modern", year: 2000) == nil)
        }

        // The battle tab and an unmounted section must never require a supplementary read.
        precondition(key.annex(ready: nil, visible: true, era: "modern", year: 2000) == nil)
        precondition(later.annex(ready: key, visible: true, era: "modern", year: 2000) == nil)
        precondition(key.annex(ready: key, visible: false, era: "modern", year: 2000) == nil)
        precondition(key.annex(ready: key, visible: true, era: "", year: 1937) == nil)
        precondition(key.annex(ready: key, visible: true, era: "", year: 1938) == key)
        precondition(key.annex(ready: key, visible: true, era: "ww2", year: 1931) == key)
        precondition(key.annex(ready: key, visible: true, era: "modern", year: 1931) == key)
        precondition(!key.accepts(nil) && rows.result(for: nil) == nil)

        // Returning from a different tab in the same interval also reuses an empty result.
        let visibleAgain = earlier.annex(ready: key, visible: true, era: "modern", year: 2000)
        precondition(empty.result(for: visibleAgain) == [])
        precondition(rows.result(for: visibleAgain) == [1, 2])
        let acceptedAfterCancel = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return key.accepts(key)
        }.value
        precondition(!acceptedAfterCancel)

        // A request can finish after a newer section has mounted. A cancelled
        // visit or old month cannot undo the new response or consume its retry.
        var shown = rows
        let cancelled = Task { @MainActor in
            await Task.yield()
            return key.accepts(key)
        }
        cancelled.cancel()
        let didCommit = await cancelled.value
        precondition(!didCommit && shown.header(for: later) == [1, 2])
        precondition(key.accepts(key))
        if later.accepts(later) { shown = ProvinceAnnexRead(key: later, value: [3]) }
        if key.accepts(later) { shown = rows }
        precondition(shown.result(for: later) == [3] && shown.header(for: key) == nil)
        print("ProvinceAnnexReadProbe passed")
    }
}
#endif
