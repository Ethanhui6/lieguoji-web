import Foundation

// From ios-native on macOS:
// swiftc -parse-as-library App/HotPackTransaction.swift App/HotPackTransfer.swift Tests/HotPackTransferProbe.swift -o /tmp/hotpack-transfer && /tmp/hotpack-transfer
@main
enum HotPackTransferProbe {
    static func main() throws {
        func route(_ id: String, origin: Bool = false) -> HotPackRoute {
            HotPackRoute(nodeId: id, name: id, url: URL(string: "https://\(id).example.com/file")!,
                         isOrigin: origin, supportsRange: true)
        }
        let a = route("one"), b = route("two"), origin = route("origin", origin: true)
        let candidates = [a, b, origin]
        let direct = HotPackRoutes(scores: ["origin": 12, "one": 1, "two": 9])
        precondition(direct.next(candidates, excluding: [], range: true, now: 0)?.nodeId == "origin")
        let pool = HotPackRoutes(scores: ["one": 1, "two": 9])
        precondition(pool.next(candidates, excluding: [], range: true, now: 0)?.nodeId == "two")
        pool.succeeded("one", bytes: 100_000, seconds: 0.05)
        for _ in 0..<12 {
            precondition(pool.next(candidates, excluding: [], range: true, now: 1)?.nodeId == "two")
        }
        pool.failed("two", now: 2)
        precondition(pool.next(candidates, excluding: [], range: true, now: 2)?.nodeId == "one")
        pool.succeeded("two", bytes: 500_000, seconds: 0.05)
        precondition(pool.next(candidates, excluding: [], range: true, now: 50)?.nodeId == "one")
        precondition(pool.next([origin], excluding: [], range: false)?.nodeId == "origin")
        precondition(pool.selected == "one")
        pool.failed("one", noRange: true)
        precondition(pool.next([a], excluding: [], range: true) == nil)
        precondition(pool.wholeFileAvailable([a]))
        precondition(pool.next([a], excluding: [], range: false)?.nodeId == "one")
        precondition(pool.next([a], excluding: [a.url], range: false) == nil)

        let second = HotPackRoute(nodeId: "one", name: "one", url: URL(string: "https://one.example.com/other")!,
                                  isOrigin: false, supportsRange: true)
        let retry = HotPackRoutes(scores: ["one": 9, "two": 4], preferred: "one")
        precondition(!retry.interrupted(a, status: 404, ranged: false, now: 1))
        precondition(retry.next([a, b], excluding: [], range: false, now: 1)?.nodeId == "two")
        precondition(retry.next([second, b], excluding: [], range: true, now: 1)?.nodeId == "one")
        precondition(retry.interrupted(second, status: 503, ranged: true, now: 2))
        precondition(retry.selected == "one" && !retry.wholeFileAvailable([second]))
        retry.succeeded("one", bytes: 8, seconds: 0.001)
        precondition(retry.interrupted(second, status: 429, ranged: true, now: 3))
        precondition(!retry.interrupted(second, status: nil, ranged: true, now: 4))
        precondition(retry.next([second, b], excluding: [], range: true, now: 5)?.nodeId == "two")
        let partial = HotPackRoutes(scores: ["one": 9, "two": 4], preferred: "one")
        precondition(!partial.interrupted(a, status: 200, ranged: true))
        precondition(partial.wholeFileAvailable([a]) && !partial.wholeFileAvailable([a, b]))
        precondition(partial.next([second, b], excluding: [], range: true)?.nodeId == "one")
        precondition(partial.interrupted(b, status: 503, ranged: true, now: 1))
        precondition(!partial.interrupted(b, status: 503, ranged: true, now: 2))
        precondition(partial.wholeFileAvailable([a, b], now: 3))
        precondition(!partial.wholeFileAvailable([b], now: 3))
        precondition(partial.next([a,b], excluding: [], range: false, now: 3)?.nodeId == "one")
        print("PASS isolated file failures, transient retry and per-URL range capability")

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let destination = dir.appendingPathComponent("grid.bin")
        let urls = HotPackParts.urls(destination)
        let size: Int64 = 1_048_599
        try Data(count: Int(size)).write(to: urls.part)
        precondition(HotPackParts.load(destination, size: size, sha256: "expected") == nil)
        // A legacy bitmap contains repeated, negative and out-of-bound indices.
        let legacy = #"{"sha256":"expected","size":1048599,"chunkBytes":524288,"done":[0,0,-1,2,3]}"#
        try Data(legacy.utf8).write(to: urls.meta, options: .atomic)
        guard let parts = HotPackParts.load(destination, size: size, sha256: "expected") else { fatalError("legacy") }
        precondition(parts.done == [0, 2] && parts.bytes == 524_311)
        precondition(parts.span(2) == 1_048_576..<size)
        precondition(HotPackParts.load(destination, size: size, sha256: "different") == nil)
        precondition(HotPackParts.matches(contentRange: "bytes 1048576-1048598/1048599", span: parts.span(2), size: size))
        precondition(!HotPackParts.matches(contentRange: "bytes 0-22/1048599", span: parts.span(2), size: size))
        precondition(!HotPackParts.matches(contentRange: "bytes 1048576-1048598/1048600", span: parts.span(2), size: size))
        try Data(count: 1).write(to: urls.part)
        precondition(HotPackParts.load(destination, size: size, sha256: "expected") == nil)

        let meter = HotPackProgress(saved: 100)
        let first = meter.begin(route: "one", module: "map", length: 60, background: true)
        meter.observe(first, bytes: 10)
        meter.observe(first, bytes: 35)
        precondition(meter.snapshot().visible == 135 && meter.snapshot().received == 25)
        meter.finish(first, saved: false)
        meter.observe(first, bytes: 60)
        precondition(meter.snapshot().saved == 100 && meter.snapshot().visible == 100)
        let whole = meter.begin(route: "two", module: "map", length: 180, overlap: 100, background: true)
        let small = meter.begin(route: "one", module: "art", length: 30, background: false)
        meter.observe(whole, bytes: 120)
        precondition(meter.snapshot().visible == 120 && meter.snapshot().received == 25)
        meter.finish(small, saved: true)
        precondition(meter.snapshot().visible == 150 && meter.snapshot().route == "two")
        meter.finish(whole, saved: true)
        meter.finish(whole, saved: true)
        let result = meter.snapshot()
        precondition(result.visible == 210 && result.saved == 210 && result.received == 115)
        precondition(!result.hasBackgroundTransfer && result.route == nil)
        meter.invalidate(180)
        precondition(meter.snapshot().saved == 30)
        print("HotPack transfer probe passed")
    }
}
