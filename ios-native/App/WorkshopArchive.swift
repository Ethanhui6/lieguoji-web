import Foundation
#if canImport(LieguojiCore)
import LieguojiCore
#endif
#if canImport(UIKit)
import UIKit
import CryptoKit
import ImageIO
#endif

/// A row contains no encoded raster, province array, character list or decoded image.
struct WorkshopRow: Codable, Sendable, Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let region: HistoricalRegion
    let eraName: String
    let author: String
    let strategicFocus: String?
    let yearDisplayText: String
    let nationCount: Int
    let key: String
    let modified: Date
    let bytes: Int64
}

/// Stable names are derived from the entire work ID. Shared locking covers migrations,
/// edits and confirmed deletion. No lock is held across image rendering or an await.
final class WorkshopArchive: @unchecked Sendable {
    private let root: URL
    private let fm = FileManager.default
    private let lock = NSLock()
    private let key: @Sendable (String) -> String
    private let thumbnailKey: @Sendable (HistoricalScenario) -> String

    init(root: URL, key: @escaping @Sendable (String) -> String,
         thumbnailKey: @escaping @Sendable (HistoricalScenario) -> String) {
        self.root = root
        self.key = key
        self.thumbnailKey = thumbnailKey
    }

    private func slug(_ id: String) -> String { "work-v2-" + key(id.precomposedStringWithCanonicalMapping) }
    func document(_ id: String) -> URL { root.appendingPathComponent(slug(id) + ".json") }
    func cover(_ id: String) -> URL { root.appendingPathComponent("covers").appendingPathComponent(slug(id) + "_cover.jpg") }
    private func rowURL(_ id: String) -> URL { root.appendingPathComponent("catalog").appendingPathComponent(slug(id) + ".row") }
    private func backup(_ file: URL, id: String) throws {
        let dir = root.appendingPathComponent("legacy-backup", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(slug(id) + "." + file.pathExtension + ".bak")
        if !fm.fileExists(atPath: dest.path) { try fm.copyItem(at: file, to: dest) }
        guard regular(dest) != nil, fm.contentsEqual(atPath: file.path, andPath: dest.path)
        else { throw CocoaError(.fileWriteUnknown) }
    }

    private static func legacyName(_ id: String) -> String {
        let allowed = id.utf8.filter { (48...57).contains($0) || (65...90).contains($0) ||
                                      (97...122).contains($0) || $0 == 45 || $0 == 95 }
        if !allowed.isEmpty { return String(decoding: allowed.prefix(64), as: UTF8.self) }
        let h = id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return "map_" + String(h, radix: 16)
    }

    private func regular(_ file: URL) -> (size: Int64, date: Date)? {
        guard let values = try? fm.attributesOfItem(atPath: file.path),
              values[.type] as? FileAttributeType == .typeRegular,
              let size = (values[.size] as? NSNumber)?.int64Value, let date = values[.modificationDate] as? Date
        else { return nil }
        return (size, date)
    }

    private func read(_ file: URL) throws -> HistoricalScenario {
        guard let details = regular(file), details.size > 0, details.size <= 128 * 1_024 * 1_024
        else { throw CocoaError(.fileReadCorruptFile) }
        let scenario = try JSONDecoder().decode(HistoricalScenario.self, from: Data(contentsOf: file, options: .mappedIfSafe))
        guard !scenario.id.isEmpty, scenario.year != Int.min else { throw CocoaError(.fileReadCorruptFile) }
        return Self.normalized(scenario)
    }

    // Older player copies stored raw UInt8 heights, while the engine expects a bounded LGH1 stream.
    // Convert only plausible data in memory, leaving original bytes and backups untouched.
    static func normalized(_ scenario: HistoricalScenario) -> HistoricalScenario {
        guard scenario.region == .custom, let encoded = scenario.customHeightsBase64,
              let raw = Data(base64Encoded: encoded), (1_024...250_000).contains(raw.count),
              !raw.starts(with: [0x4c, 0x47, 0x48, 0x31]), raw.allSatisfy({ $0 <= 100 }) else { return scenario }
        var result = scenario
        result.customHeightsBase64 = HistoricalScenario.encodeHeights(Array(raw))
        return result
    }

    // Preserve original JSON (including unrecognized fields) before switching filenames.
    private func migrate(_ old: URL, scenario: HistoricalScenario) throws {
        let id = scenario.id
        let legacy = Self.legacyName(id)
        let new = document(id)
        guard old.lastPathComponent == legacy + ".json", old != new else { throw CocoaError(.fileReadInvalidFileName) }
        try backup(old, id: id)
        if !fm.fileExists(atPath: new.path) {
            try Data(contentsOf: old).write(to: new, options: .atomic)
        }
        guard (try read(new)).id == id else { throw CocoaError(.fileReadCorruptFile) }
        let oldCover = root.appendingPathComponent("covers").appendingPathComponent(legacy + "_cover.jpg")
        if regular(oldCover) != nil {
            try backup(oldCover, id: id)
            if !fm.fileExists(atPath: cover(id).path) {
                try Data(contentsOf: oldCover).write(to: cover(id), options: .atomic)
                guard fm.contentsEqual(atPath: oldCover.path, andPath: cover(id).path) else { throw CocoaError(.fileWriteUnknown) }
            }
            try fm.removeItem(at: oldCover)
        }
        try fm.removeItem(at: old)
    }

    @discardableResult private func putRow(_ sc: HistoricalScenario) throws -> WorkshopRow {
        guard let stamp = regular(document(sc.id)), sc.year != Int.min else { throw CocoaError(.fileReadCorruptFile) }
        let row = WorkshopRow(id: sc.id, title: sc.title, subtitle: sc.subtitle, region: sc.region, eraName: sc.eraName,
                              author: sc.author, strategicFocus: sc.strategicFocus, yearDisplayText: sc.yearDisplayText,
                              nationCount: sc.nations.count, key: thumbnailKey(sc), modified: stamp.date, bytes: stamp.size)
        let location = rowURL(sc.id)
        try fm.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(row).write(to: location, options: .atomic)
        return row
    }

    func files() throws -> [URL] {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let urls = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                              options: [.skipsHiddenFiles])
        var found: [(URL, Date)] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            if let stamp = regular(url) { found.append((url, stamp.date)) }
        }
        found.sort { a, b in
            if a.1 == b.1 { return a.0.lastPathComponent < b.0.lastPathComponent }
            return a.1 > b.1
        }
        return found.map { $0.0 }
    }

    func metadata(_ url: URL) throws -> WorkshopRow {
        lock.lock()
        defer { lock.unlock() }
        guard url.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              let stamp = regular(url) else { throw CocoaError(.fileReadNoSuchFile) }
        let cache = root.appendingPathComponent("catalog").appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".row")
        if let details = regular(cache), details.size <= 1_048_576,
           let data = try? Data(contentsOf: cache), let row = try? JSONDecoder().decode(WorkshopRow.self, from: data),
           document(row.id).lastPathComponent == url.lastPathComponent, stamp.size == row.bytes,
           abs(stamp.date.timeIntervalSince(row.modified)) < 0.000_001 { return row }
        let scenario = try read(url)
        if url.lastPathComponent != document(scenario.id).lastPathComponent {
            try migrate(url, scenario: scenario)
            return try putRow(read(document(scenario.id)))
        }
        return try putRow(scenario)
    }

    func save(_ scenario: HistoricalScenario) throws {
        guard !scenario.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, scenario.year != Int.min
        else { throw CocoaError(.fileWriteInvalidFileName) }
        let encoded = try JSONEncoder().encode(scenario)
        lock.lock()
        defer { lock.unlock() }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let file = document(scenario.id)
        if fm.fileExists(atPath: file.path) {
            guard try read(file).id == scenario.id else { throw CocoaError(.fileWriteFileExists) }
        }
        try encoded.write(to: file, options: .atomic)
        // The cache is disposable. A full disk after a successful document write must not lose the work.
        try? fm.removeItem(at: rowURL(scenario.id))
        _ = try? putRow(scenario)
    }

    func load(_ row: WorkshopRow) throws -> HistoricalScenario {
        lock.lock()
        defer { lock.unlock() }
        let file = document(row.id)
        guard let stamp = regular(file), stamp.size == row.bytes,
              abs(stamp.date.timeIntervalSince(row.modified)) < 0.000_001 else { throw CocoaError(.fileReadNoSuchFile) }
        let result = try read(file)
        guard result.id == row.id else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    func delete(_ row: WorkshopRow) throws {
        lock.lock()
        defer { lock.unlock() }
        let file = document(row.id)
        guard let stamp = regular(file), stamp.size == row.bytes,
              abs(stamp.date.timeIntervalSince(row.modified)) < 0.000_001,
              try read(file).id == row.id else { throw CocoaError(.fileReadNoSuchFile) }
        try fm.removeItem(at: file)
        for item in [cover(row.id), rowURL(row.id)] where regular(item) != nil { try fm.removeItem(at: item) }
    }

    func storeCover(_ data: Data, id: String) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        let target = cover(id)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return target.lastPathComponent
    }
}

#if canImport(UIKit)
enum LocalWorkshopStore {
    static let archive = WorkshopArchive(
        root: (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("列国纪/工坊舆图", isDirectory: true),
        key: { id in SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined() },
        thumbnailKey: { HistoricalThumbnailCache.cacheKey(for: $0) }
    )

    static func save(_ scenario: HistoricalScenario) throws { try archive.save(scenario) }

    @discardableResult static func saveCoverImage(_ image: UIImage, for id: String) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.88) else { return nil }
        return try? archive.storeCover(data, id: id)
    }

    static func loadCoverImage(for scenario: HistoricalScenario) -> UIImage? {
        UIImage(contentsOfFile: archive.cover(scenario.id).path)
    }

    static func thumbnail(_ row: WorkshopRow) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let url = archive.cover(row.id)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return HistoricalThumbnailCache.loadFromDisk(for: row.key)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard !Task.isCancelled, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }
}
#endif
