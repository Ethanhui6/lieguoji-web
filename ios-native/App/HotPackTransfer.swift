import Foundation

// Routes are pinned for this batch. A concurrent response from an older
// request may improve a backup's score, but cannot steal the active route.
struct HotPackRoute: Sendable {
    let nodeId: String
    let name: String
    let url: URL
    let isOrigin: Bool
    let supportsRange: Bool
}

final class HotPackRoutes: @unchecked Sendable {
    private let lock = NSLock()
    private var speeds: [String: Double]
    private var blocked: [String: TimeInterval] = [:]
    private var preferred: String?
    private var alternates: [String: String] = [:]
    private var noRanges: Set<String>
    private var wholeOnly = Set<URL>()
    private var missing = Set<URL>()
    private var successes: [String: Int] = [:]
    private var incidents: [String: (count: Int, time: TimeInterval)] = [:]

    init(scores: [String: Double], preferred: String? = nil, noRanges: Set<String> = []) {
        self.speeds = scores
        self.preferred = preferred
        self.noRanges = noRanges
    }

    var selected: String? {
        lock.lock(); defer { lock.unlock() }
        return preferred
    }

    func wholeFileAvailable(_ candidates: [HotPackRoute], now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let available = candidates.filter { !missing.contains($0.url) && (blocked[$0.nodeId] ?? 0) <= now }
        return !available.isEmpty && available.allSatisfy {
            noRanges.contains($0.nodeId) || !$0.supportsRange || wholeOnly.contains($0.url)
        }
    }

    func next(_ candidates: [HotPackRoute], excluding: Set<URL>, range: Bool,
              now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> HotPackRoute? {
        lock.lock(); defer { lock.unlock() }
        let allowed = candidates.filter {
            !excluding.contains($0.url) && !missing.contains($0.url) &&
                (!range || ($0.supportsRange && !noRanges.contains($0.nodeId) && !wholeOnly.contains($0.url)))
        }
        guard !allowed.isEmpty else { return nil }
        let healthy = allowed.filter { (blocked[$0.nodeId] ?? 0) <= now }
        let options = healthy.isEmpty ? allowed : healthy
        if let pin = options.first(where: { $0.nodeId == preferred }) { return pin }
        let family = candidates.map(\.nodeId).joined(separator: "|")
        if let fallback = alternates[family], let pin = options.first(where: { $0.nodeId == fallback }) { return pin }
        let best = options.max { left, right in
            let lhs = speeds[left.nodeId] ?? 0, rhs = speeds[right.nodeId] ?? 0
            if lhs != rhs { return lhs < rhs }
            return left.isOrigin && !right.isOrigin
        }
        // A file that only exists on a different host must not displace
        // the first choice for the rest of the catalogue.
        if preferred == nil { preferred = best?.nodeId }
        else { alternates[family] = best?.nodeId }
        return best
    }

    func succeeded(_ id: String, bytes: Int64, seconds: Double) {
        lock.lock(); defer { lock.unlock() }
        incidents[id] = nil
        if bytes > 0 { successes[id] = min(4, successes[id, default: 0] + 1) }
        guard bytes > 0, seconds >= 0.02 else { return }
        let rate = Double(bytes) / seconds
        speeds[id] = (speeds[id] ?? rate) * 0.7 + rate * 0.3
    }

    /// A missing object says nothing about the other objects on this host.
    func interrupted(_ route: HotPackRoute, status: Int?, ranged: Bool,
                     now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if status == 200 && ranged {
            wholeOnly.insert(route.url)
            return false
        }
        if let status, (400..<500).contains(status), status != 408 && status != 429 {
            if status == 416 && ranged { wholeOnly.insert(route.url) }
            else { missing.insert(route.url) }
            return false
        }
        let id = route.nodeId
        if (blocked[id] ?? 0) > now { return false }
        let steady = successes[id] == 4
        let prior = incidents[id]
        if steady, let prior, now >= prior.time, now - prior.time < 2 { return true }
        let count = (prior?.count ?? 0) + 1
        if count < (steady ? 3 : 2) {
            incidents[id] = (count, now)
            return true
        }
        drop(id, noRange: false, now: now)
        return false
    }

    func failed(_ id: String, noRange: Bool = false, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lock.lock(); defer { lock.unlock() }
        drop(id, noRange: noRange, now: now)
    }

    private func drop(_ id: String, noRange: Bool, now: TimeInterval) {
        incidents[id] = nil
        successes[id] = nil
        if noRange { noRanges.insert(id) } else { blocked[id] = now + 30 }
        if preferred == id { preferred = nil }
        alternates = alternates.filter { $0.value != id }
    }
}

struct HotPackParts: Codable, Sendable {
    let sha256: String
    let size: Int64
    let chunkBytes: Int64
    var done: Set<Int>

    static func chunkSize(_ size: Int64) -> Int64 {
        size >= 12_000_000 ? 2_097_152 : (size >= 4_000_000 ? 1_048_576 : 524_288)
    }

    static func urls(_ destination: URL) -> (part: URL, meta: URL) {
        let dir = destination.deletingLastPathComponent()
        let leaf = "." + destination.lastPathComponent
        return (dir.appendingPathComponent(leaf + ".part"), dir.appendingPathComponent(leaf + ".meta"))
    }

    // The preallocated .part length never means the whole file was received.
    static func load(_ destination: URL, size: Int64, sha256: String) -> HotPackParts? {
        let paths = urls(destination)
        guard size >= 1_048_576, HotPackTransaction.length(paths.part) == size,
              let data = try? Data(contentsOf: paths.meta),
              var index = try? JSONDecoder().decode(Self.self, from: data),
              index.size == size, index.sha256 == sha256, index.chunkBytes == chunkSize(size) else { return nil }
        let count = index.count
        index.done = index.done.filter { (0..<count).contains($0) }
        return index
    }

    var count: Int { Int((size - 1) / chunkBytes + 1) }
    func span(_ index: Int) -> Range<Int64> {
        let start = Int64(index) * chunkBytes
        return start..<min(start + chunkBytes, size)
    }
    var bytes: Int64 { done.reduce(0) { $0 + Int64(span($1).count) } }

    static func matches(contentRange: String?, span: Range<Int64>, size: Int64) -> Bool {
        let header = contentRange?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return header == "bytes \(span.lowerBound)-\(span.upperBound - 1)/\(size)"
    }
}

/// A durable byte is counted once, irrespective of retries or the number of
/// concurrent HTTP tasks. A whole-file fallback overlaps the retained parts.
final class HotPackProgress: @unchecked Sendable {
    struct Snapshot {
        let saved: Int64
        let visible: Int64
        let received: Int64
        let route: String?
        let module: String?
        let hasBackgroundTransfer: Bool
    }
    private struct Attempt {
        let label: String
        let module: String
        let limit: Int64
        let overlap: Int64
        let background: Bool
        var value: Int64 = 0
        var hasSample = false
    }
    private let lock = NSLock()
    private var saved: Int64
    private var network: Int64 = 0
    private var nextID = 0
    private var active: [Int: Attempt] = [:]
    private var displayed: Int?

    init(saved: Int64) { self.saved = saved }

    func begin(route: String, module: String, length: Int64, overlap: Int64 = 0, background: Bool) -> Int {
        lock.lock(); defer { lock.unlock() }
        nextID += 1
        active[nextID] = Attempt(label: route, module: module, limit: length, overlap: overlap, background: background)
        if displayed == nil || (background && active[displayed ?? 0]?.background != true) { displayed = nextID }
        return nextID
    }

    func observe(_ id: Int, bytes: Int64) {
        lock.lock(); defer { lock.unlock() }
        guard var attempt = active[id] else { return }
        let value = min(attempt.limit, max(0, bytes))
        // The first callback can contain a previous process's resume offset.
        if attempt.hasSample { network += max(0, value - attempt.value) }
        attempt.hasSample = true
        attempt.value = value
        active[id] = attempt
    }

    func finish(_ id: Int, saved success: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard let attempt = active.removeValue(forKey: id) else { return }
        if success {
            saved += attempt.limit - attempt.overlap
            // Foreground small files have no intermediate callbacks.
            if !attempt.background { network += attempt.limit }
            else if attempt.hasSample { network += max(0, attempt.limit - attempt.value) }
        }
        if displayed == id {
            let large = active.keys.filter { active[$0]?.background == true }
            displayed = large.min() ?? active.keys.min()
        }
    }

    func invalidate(_ bytes: Int64) {
        lock.lock(); defer { lock.unlock() }
        saved = max(0, saved - bytes)
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        let focus = displayed.flatMap { active[$0] }
        let live = active.values.reduce(saved) { $0 + max(0, $1.value - $1.overlap) }
        return Snapshot(saved: saved, visible: live, received: network,
                        route: focus?.label, module: focus?.module,
                        hasBackgroundTransfer: active.values.contains { $0.background })
    }
}
