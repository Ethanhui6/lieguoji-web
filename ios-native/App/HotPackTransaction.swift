import Foundation
#if canImport(Darwin)
import Darwin
#elseif os(Windows) && HOTPACK_FIXTURE
import WinSDK
#endif

/// 同一数据卷上的完整目录切换。新资源只写 .staging，下载器无权修改活动文件和安装索引。
enum HotPackTransaction {
    struct Mount: Codable, Equatable, Sendable {
        var version: Int
        var tag: String
        var total: Int64
        var schema: Int
        var modules: [String: Int]
    }

    private struct Backup: Codable {
        let previous: Mount
        let index: [String: String]
        let changed: [String]
        let lengths: [String: Int64]
    }

    enum Failure: Error {
        case invalidPath, invalidResource, interrupted, unavailable
    }

    static let metadata = ".mount.json"
    private static let index = "installed-index.json"
    private static let record = ".rollback/manifest.json"
    private static let fm = FileManager.default

    static func staged(_ root: URL, _ path: String) -> URL {
        root.appendingPathComponent(".staging", isDirectory: true).appendingPathComponent(path)
    }

    static func valid(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.contains("\\") && !path.contains("\0") && path.lowercased() != index
            && parts.allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") }
    }

    static func tierPaths(_ tier: String) -> Set<String> {
        let key = tier.lowercased()
        guard key == "60k" || key == "120k" else { return [] }
        var paths = Set(["doc", "edges", "grid", "world"].map { "HDMeshes/\(key)/\($0)\(key).bin" })
        paths.insert("HDMeshes/basemaps_\(key).bin")
        paths.insert("HDMeshes/scenarios_gis_\(key).bin")
        return paths
    }

    /// 旧版只装了一部分、索引丢失、磁盘文件等长损坏都可单档修复。
    /// 校验不改活动目录或安装记录，只有整批通过后才由 install 切换。
    static func repairPaths(root: URL, tier: String, index: [String: String],
                            expected: [String: (size: Int64, hash: String)],
                            verify: (URL, String) -> Bool) throws -> Set<String> {
        let required = tierPaths(tier)
        guard !required.isEmpty, required.isSubset(of: Set(expected.keys)) else { throw Failure.invalidResource }
        var needs = Set<String>()
        for path in required {
            try Task.checkCancellation()
            guard let file = expected[path], file.size > 0, !file.hash.isEmpty else { throw Failure.invalidResource }
            let url = root.appendingPathComponent(path)
            if index[path] != file.hash || length(url) != file.size || !verify(url, file.hash) {
                needs.insert(path)
            }
        }
        return needs
    }

    /// 较早发出的按需请求可能在整批热更切换后才返回。只允许原子创建缺失项，
    /// 不覆盖已挂载的新资源。临时文件放在活动目录之外，避免候选树带入下载过程。
    static func fillIfAbsent(_ data: Data, root: URL, path: String) throws -> URL {
        guard valid(path), !data.isEmpty else { throw Failure.invalidResource }
        let destination = root.appendingPathComponent(path)
        if let size = length(destination), size > 0 { return destination }
        let temp = fm.temporaryDirectory.appendingPathComponent("lgj-ondemand-" + UUID().uuidString)
        try data.write(to: temp, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: temp) }
        try Task.checkCancellation()
        do {
            // link 在文件已存在时直接失败，避免 exists 后 replace 的竞态窗口。
            try link(temp, destination)
        } catch {
            guard let size = length(destination), size > 0 else { throw error }
        }
        return destination
    }

    static func length(_ url: URL) -> Int64? {
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular else { return nil }
        return (attrs[.size] as? NSNumber)?.int64Value
    }

    static func mounted(_ root: URL) -> Mount? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(metadata)) else { return nil }
        return try? JSONDecoder().decode(Mount.self, from: data)
    }

    static func hasBackup(_ root: URL) -> Bool {
        length(root.appendingPathComponent(record)) != nil
    }

    static func candidate(for root: URL) -> URL {
        root.deletingLastPathComponent().appendingPathComponent(".\(root.lastPathComponent).next", isDirectory: true)
    }

    // 进程若在交换前退出，此处只有未挂载的候选。若在交换后退出，此处只有旧树，回退资料已随新树一起切换。
    static func discardCandidate(_ root: URL) {
        try? fm.removeItem(at: candidate(for: root))
    }

    private static func link(_ src: URL, _ dest: URL) throws {
        guard length(src) != nil else { throw Failure.invalidResource }
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(Windows) && HOTPACK_FIXTURE
        guard CreateHardLinkW(Array(dest.path.utf16) + [0], Array(src.path.utf16) + [0], nil) else {
            throw Failure.unavailable
        }
        #else
        try fm.linkItem(at: src, to: dest)
        #endif
    }

    // 不支持同卷原子交换的设备保留原目录并报告失败，不使用逐文件覆盖作为退路。
    private static func exchange(_ root: URL, _ next: URL) throws {
        #if canImport(Darwin)
        guard renamex_np(root.path, next.path, UInt32(RENAME_SWAP)) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        #elseif HOTPACK_FIXTURE
        // 仅用于非 Darwin 主机的隔离夹具。真机只编译上面的原子交换。
        let temp = next.appendingPathExtension("testing")
        try fm.moveItem(at: root, to: temp)
        try fm.moveItem(at: next, to: root)
        try fm.moveItem(at: temp, to: next)
        #else
        throw Failure.unavailable
        #endif
    }

    private static func publish(
        root: URL, skip: Set<String>, mount: Mount, hashes: [String: String],
        prepare: (URL) throws -> Void
    ) throws {
        let next = candidate(for: root)
        discardCandidate(root)
        try fm.createDirectory(at: next, withIntermediateDirectories: false)
        defer { discardCandidate(root) }
        #if canImport(Darwin)
        var destination = next
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try destination.setResourceValues(values)
        #endif
        var readError: Error?
        guard let files = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                        errorHandler: { _, error in readError = error; return false }) else {
            throw Failure.unavailable
        }
        let prefix = root.standardizedFileURL.path + "/"
        for case let url as URL in files {
            try Task.checkCancellation()
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(prefix) else { throw Failure.invalidPath }
            let relative = String(path.dropFirst(prefix.count))
            let attrs = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if attrs.isSymbolicLink == true { throw Failure.invalidPath }
            if relative == ".rollback" { files.skipDescendants(); continue }
            if attrs.isDirectory == true || relative == index || relative == metadata || skip.contains(relative) { continue }
            try link(url, next.appendingPathComponent(relative))
        }
        if let readError { throw readError }
        try prepare(next)
        try JSONEncoder().encode(hashes).write(to: next.appendingPathComponent(index), options: .atomic)
        try JSONEncoder().encode(mount).write(to: next.appendingPathComponent(metadata), options: .atomic)
        try Task.checkCancellation()
        try exchange(root, next)
    }

    static func install(
        root: URL, changes: [String: String], oldIndex: [String: String], previous: Mount, mount: Mount,
        verify: (URL, String) -> Bool
    ) throws {
        let paths = Set(changes.keys)
        guard !paths.isEmpty, paths.allSatisfy(valid) else { throw Failure.invalidPath }
        let active = oldIndex.merging(changes) { _, new in new }
        var omitted = paths.union(paths.map { ".staging/" + $0 })
        // 分片失败后若整文件线路成功，也同时丢弃本项过去的续传记录。
        for file in paths {
            let leaf = (file as NSString).lastPathComponent
            let parent = String(file.dropLast(leaf.count))
            omitted.insert(parent + "." + leaf + ".part")
            omitted.insert(parent + "." + leaf + ".meta")
        }
        try publish(root: root, skip: omitted, mount: mount, hashes: active) { next in
            var lengths: [String: Int64] = [:]
            for path in paths {
                try Task.checkCancellation()
                let file = staged(root, path)
                guard let digest = changes[path], verify(file, digest) else { throw Failure.invalidResource }
                try link(file, next.appendingPathComponent(path))
                let current = root.appendingPathComponent(path)
                if fm.fileExists(atPath: current.path) {
                    guard let n = length(current) else { throw Failure.invalidResource }
                    try link(current, next.appendingPathComponent(".rollback/" + path))
                    lengths[path] = n
                }
            }
            let manifest = Backup(previous: previous, index: oldIndex, changed: paths.sorted(), lengths: lengths)
            let url = next.appendingPathComponent(record)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(manifest).write(to: url, options: .atomic)
        }
    }

    static func restore(root: URL, protectedTier: String? = nil, verify: (URL, String) -> Bool) throws {
        let data = try Data(contentsOf: root.appendingPathComponent(record))
        let backup = try JSONDecoder().decode(Backup.self, from: data)
        let paths = Set(backup.changed)
        guard !paths.isEmpty, paths.allSatisfy(valid), paths.isSuperset(of: backup.lengths.keys) else {
            throw Failure.invalidPath
        }
        if let protectedTier, !paths.isDisjoint(with: tierPaths(protectedTier)) { throw Failure.interrupted }
        try publish(root: root, skip: paths, mount: backup.previous, hashes: backup.index) { next in
            for (path, bytes) in backup.lengths {
                let saved = root.appendingPathComponent(".rollback/" + path)
                guard length(saved) == bytes else { throw Failure.invalidResource }
                if let digest = backup.index[path], !verify(saved, digest) { throw Failure.invalidResource }
                try link(saved, next.appendingPathComponent(path))
            }
        }
    }

    /// 手动卸载同步作废一次性回退快照，避免以后恢复时重新占用已明确要求释放的空间。
    static func removeTier(root: URL, tier: String, hashes: [String: String], mount: Mount,
                           validate: () -> Bool) throws {
        let omit = tierPaths(tier)
        guard !omit.isEmpty, omit.allSatisfy({ hashes[$0] != nil }), validate() else { throw Failure.invalidResource }
        try publish(root: root, skip: omit, mount: mount, hashes: hashes.filter { !omit.contains($0.key) }) { _ in
            guard validate() else { throw Failure.interrupted }
        }
    }
}
