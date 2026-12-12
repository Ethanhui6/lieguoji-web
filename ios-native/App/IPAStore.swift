import Foundation

/// Only the updater owns these exact file names, never files from Documents or a signing app.
enum IPAStore {
    static var directory: URL {
        (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory).appendingPathComponent("Updates", isDirectory: true)
    }
    static let retention: TimeInterval = 7 * 24 * 3600
    @MainActor static var sharedURL: URL?
    struct Receipt: Codable {
        let created: Date
        let sha256: String?
        let bytes: Int64
        let filename: String
        var share: String?
    }
    struct Entry: Identifiable {
        let url: URL
        let build: Int
        let version: String
        let partial: Bool
        let bytes: Int64
        let allocated: Int64
        let modified: Date
        let receipt: Receipt?
        var id: String { url.lastPathComponent }
        var expiry: Date { modified.addingTimeInterval(retention) }
    }
    static func identity(_ name: String) -> (String, Int, Bool)? {
        guard name.utf8.count <= 96, name.hasPrefix("lieguoji-") else { return nil }
        let partial = name.hasSuffix(".ipa.part")
        guard partial || name.hasSuffix(".ipa") else { return nil }
        let body = name.dropFirst("lieguoji-".count).dropLast(partial ? 9 : 4)
        let parts = body.components(separatedBy: "-b")
        guard parts.count == 2, let number = Int(parts[1]), number > 0, String(number) == parts[1] else { return nil }
        let version = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard version.count == 3, version.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 6 && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        return (parts[0], number, partial)
    }
    static func validName(_ name: String) -> Bool { identity(name)?.2 == false }
    private static func regular(_ url: URL) -> [FileAttributeKey: Any]? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path),
              a[.type] as? FileAttributeType == .typeRegular,
              (a[.referenceCount] as? NSNumber)?.intValue ?? 1 == 1 else { return nil }
        return a
    }
    private static func safe(_ root: URL) -> Bool {
        let a = try? FileManager.default.attributesOfItem(atPath: root.path)
        return a?[.type] as? FileAttributeType == .typeDirectory
    }
    private static func sidecars(_ url: URL, partial: Bool) -> [URL] {
        partial ? [url.appendingPathExtension("json"), url.appendingPathExtension("resume")] : [url.appendingPathExtension("receipt")]
    }
    private static func readReceipt(_ url: URL) -> Receipt? {
        let side = url.appendingPathExtension("receipt")
        guard let a = regular(side), (a[.size] as? NSNumber)?.intValue ?? Int.max <= 4096,
              let data = try? Data(contentsOf: side),
              let r = try? JSONDecoder().decode(Receipt.self, from: data), r.filename == url.lastPathComponent else { return nil }
        return r
    }
    static func register(_ url: URL, sha256: String?) {
        guard validName(url.lastPathComponent), safe(directory),
              url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path,
              let a = regular(url), let bytes = a[.size] as? NSNumber else { return }
        let item = Receipt(created: Date(), sha256: sha256, bytes: bytes.int64Value, filename: url.lastPathComponent)
        try? JSONEncoder().encode(item).write(to: url.appendingPathExtension("receipt"), options: .atomic)
    }
    static func recordShare(_ url: URL, completed: Bool) {
        guard var item = readReceipt(url), regular(url) != nil else { return }
        item.share = completed ? "已交给分享菜单，尚未确认安装" : "分享未完成，可重试"
        try? JSONEncoder().encode(item).write(to: url.appendingPathExtension("receipt"), options: .atomic)
    }
    /// 确认和回收时只复核目标与它的附属文件，避免每个候选都把目录重扫一遍。
    static func entry(at url: URL, in root: URL = directory) -> Entry? {
        guard safe(root), url.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path else { return nil }
        return inspectEntry(url)
    }
    private static func inspectEntry(_ url: URL) -> Entry? {
        guard let (version, build, partial) = identity(url.lastPathComponent),
              let attributes = regular(url), let size = attributes[.size] as? NSNumber,
              var date = attributes[.modificationDate] as? Date else { return nil }
        let group = [url] + sidecars(url, partial: partial)
        var allocated: Int64 = 0
        for file in group {
            guard let a = regular(file) else { continue }
            let actual = try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
            allocated += Int64(actual?.totalFileAllocatedSize ?? actual?.fileAllocatedSize ?? (a[.size] as? NSNumber)?.intValue ?? 0)
            if partial, let t = a[.modificationDate] as? Date { date = max(date, t) }
        }
        return Entry(url: url, build: build, version: version, partial: partial, bytes: size.int64Value,
                     allocated: allocated, modified: date, receipt: partial ? nil : readReceipt(url))
    }
    static func list(in root: URL = directory) -> [Entry] {
        guard safe(root), let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap(inspectEntry).sorted { $0.id < $1.id }
    }
    static func eligible(_ e: Entry, build: Int, now: Date, busy: Bool, sharing: URL?) -> Bool {
        guard build > 0, !busy, sharing == nil else { return false }
        return e.partial ? (e.modified <= now && now >= e.expiry) : e.build <= build
    }
    /// Recheck ownership and identity after presenting a confirmation or scanning in the background.
    @discardableResult static func remove(_ entry: Entry, in root: URL) throws -> Int64 {
        let url = entry.url
        guard safe(root), identity(url.lastPathComponent) != nil,
              url.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              let current = inspectEntry(url), current.partial == entry.partial, current.id == entry.id,
              current.modified == entry.modified, current.bytes == entry.bytes else { throw CocoaError(.fileWriteNoPermission) }
        let sides = sidecars(url, partial: entry.partial)
        let fm = FileManager.default
        for side in sides where fm.fileExists(atPath: side.path) {
            guard regular(side) != nil else { throw CocoaError(.fileWriteNoPermission) }
        }
        try fm.removeItem(at: url)
        for side in sides where regular(side) != nil { try fm.removeItem(at: side) }
        return current.allocated
    }
    #if os(iOS)
    @MainActor static func discard(_ url: URL) throws {
        let p = OnlinePlatform.shared
        guard !p.downloadingIPA, sharedURL == nil, p.downloadedIPAURL == nil,
              let e = entry(at: url) else { throw CocoaError(.fileWriteNoPermission) }
        try remove(e, in: directory)
        NotificationCenter.default.post(name: .ipaStorageChanged, object: nil)
    }
    @MainActor static func cleanAfterLaunch() async {
        let p = OnlinePlatform.shared
        let build = OnlinePlatform.currentBuildNumber
        let snapshot = await Task.detached(priority: .utility) { list() }.value
        guard !Task.isCancelled else { return }
        var removed = [String](), failed = [String]()
        var bytes: Int64 = 0
        for item in snapshot {
            guard eligible(item, build: build, now: Date(), busy: p.downloadingIPA || p.downloadedIPAURL != nil, sharing: sharedURL) else { continue }
            do {
                bytes += try remove(item, in: directory)
                removed.append(item.id)
            } catch { failed.append(item.id) }
        }
        guard !removed.isEmpty || !failed.isEmpty else { return }
        let count = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let date = Date().formatted(date: .abbreviated, time: .shortened)
        var message = "\(date) · 已清理 \(count)\n" + removed.joined(separator: "、")
        if !failed.isEmpty { message += "\n未能清理 " + failed.joined(separator: "、") }
        UserDefaults.standard.set(message, forKey: "updates.lastCleanup")
        NotificationCenter.default.post(name: .ipaStorageChanged, object: nil)
    }
    #endif
}
extension Notification.Name {
    static let ipaStorageChanged = Notification.Name("lgj.ipaStorageChanged")
}
