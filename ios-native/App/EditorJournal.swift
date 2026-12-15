import Foundation
#if canImport(LieguojiCore)
import LieguojiCore
#endif

/// Inverse of one brush action. Sparse edits retain only changed cells, dense fills use a
/// contiguous buffer. Restoring produces the inverse for redo, including added or deleted cities.
enum EditorPatch<Value: Equatable & Sendable>: Sendable {
    case replace([Value])
    case changes([Int], [Value])

    init(from old: [Value], to new: [Value]) {
        guard old.count == new.count else { self = .replace(old); return }
        let limit = max(1, old.count * MemoryLayout<Value>.stride / (MemoryLayout<Int>.stride + MemoryLayout<Value>.stride))
        var ids = [Int](), values = [Value]()
        for i in old.indices where old[i] != new[i] {
            if ids.count >= limit { self = .replace(old); return }
            ids.append(i)
            values.append(old[i])
        }
        self = .changes(ids, values)
    }

    func restore(_ current: inout [Value]) -> Self {
        switch self {
        case .replace(let before):
            let newer = current
            current = before
            return .replace(newer)
        case .changes(let ids, let values):
            var reverse = [Value]()
            reverse.reserveCapacity(ids.count)
            for (slot, i) in ids.enumerated() {
                reverse.append(current[i])
                current[i] = values[slot]
            }
            return .changes(ids, reverse)
        }
    }
}

struct EditorNationPatch: Sendable {
    var owners: EditorPatch<Int>
    var seeds: EditorPatch<Int>
    var selected: Int

    func restore(owners current: inout [Int], seeds cities: inout [Int], selected choice: inout Int) -> Self {
        let inverse = Self(owners: owners.restore(&current), seeds: seeds.restore(&cities), selected: choice)
        choice = min(max(0, selected), max(0, cities.count - 1))
        return inverse
    }
}

struct EditorDraft: Codable, Sendable {
    let schema: Int
    let date: Date
    let mesh: String
    let seed: String
    let template: String
    let heights: Data
    let provinces: Int
    let nations: Int
    let provinceCells: [Int]?
    let owners: [Int]
    let capitals: [Int]
    let selected: Int
    let stage: Int
    let region: HistoricalRegion
    let scenario: HistoricalScenario?

    static func meshID(_ sites: [Float], count: Int) -> String {
        var hash: UInt64 = 14695981039346656037
        for f in sites { hash = (hash ^ UInt64(f.bitPattern)) &* 1099511628211 }
        return "\(count)-\(String(hash, radix: 16))"
    }

    func valid(id: String, count: Int) -> Bool {
        guard schema == 1, mesh == id, (1...250_000).contains(count), heights.count == count, (0...2).contains(stage),
              (1...250_000).contains(provinces), (1...80).contains(nations), heights.allSatisfy({ $0 <= 100 }) else { return false }
        if let cells = provinceCells {
            guard cells.count == count, cells.allSatisfy({ $0 >= -1 && $0 < 250_000 }) else { return false }
        }
        guard stage == 2 else { return true }
        return !owners.isEmpty && !capitals.isEmpty && capitals.count <= 80 &&
            capitals.indices.contains(selected) && Set(capitals).count == capitals.count &&
            capitals.allSatisfy { owners.indices.contains($0) } &&
            owners.allSatisfy { capitals.indices.contains($0) }
    }
}

/// The serial writer coalesces pending edits and never promotes a partial JSON document.
final class EditorDraftStore: @unchecked Sendable {
    static let shared = EditorDraftStore(root: (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                                                 ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("列国纪/编辑草稿", isDirectory: true))
    private let root: URL
    private let queue = DispatchQueue(label: "com.lieguoji.editor-draft", qos: .utility)
    private let lock = NSLock()
    private var latest: [String: UUID] = [:]

    init(root: URL) { self.root = root }
    private func file(_ mesh: String) -> URL { root.appendingPathComponent("map-\(mesh).draft") }
    private func isLatest(_ ticket: UUID, mesh: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return latest[mesh] == ticket
    }

    func enqueue(_ draft: EditorDraft, onError: @escaping @Sendable () -> Void) {
        // A malformed edit must not supersede the last complete draft.
        guard draft.valid(id: draft.mesh, count: draft.heights.count) else { onError(); return }
        let ticket = UUID()
        lock.lock()
        latest[draft.mesh] = ticket
        lock.unlock()
        queue.async { [self] in
            guard isLatest(ticket, mesh: draft.mesh) else { return }
            do {
                let data = try JSONEncoder().encode(draft)
                guard isLatest(ticket, mesh: draft.mesh) else { return }
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try data.write(to: file(draft.mesh), options: .atomic)
            } catch { onError() }
        }
    }

    func read(mesh: String, count: Int) async -> EditorDraft? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard let bytes = try? Data(contentsOf: file(mesh)),
                      let draft = try? JSONDecoder().decode(EditorDraft.self, from: bytes),
                      draft.valid(id: mesh, count: count) else { continuation.resume(returning: nil); return }
                continuation.resume(returning: draft)
            }
        }
    }
}
