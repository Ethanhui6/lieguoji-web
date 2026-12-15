import Foundation
#if canImport(Darwin)
import Darwin
#elseif os(Windows)
import WinSDK
#endif

/// 本地文稿的单写者。每个文件都在目标目录写完并读回，只有校验通过的临时文件才能原子替换目标。
enum WorldSaveStore {
    enum Failure: LocalizedError {
        case invalid, mismatch, outdated, unavailable
        var errorDescription: String? {
            switch self {
            case .invalid: return "存档格式或地形数据无法核实。"
            case .mismatch: return "存档写入后校验失败，请检查可用空间。"
            case .outdated: return "当前世界已切换，已取消旧世界的保存。"
            case .unavailable: return "无法安全更新存档，已保留原文件。"
            }
        }
    }
    private static let lock = NSRecursiveLock()
    private static let fm = FileManager.default
    private final class Generation: @unchecked Sendable {
        private let gate = NSLock()
        private var current: UInt64 = 0
        func next() -> UInt64 {
            gate.lock()
            defer { gate.unlock() }
            current &+= 1
            return current
        }
        func matches(_ ticket: UInt64) -> Bool {
            gate.lock()
            defer { gate.unlock() }
            return current == ticket
        }
        // Only the final renames share this gate with nextTicket(). Validation,
        // staging and directory sync must never block the UI from taking a ticket.
        func publish(_ ticket: UInt64?, _ body: () throws -> Void) throws {
            guard let ticket else { return try body() }
            gate.lock()
            defer { gate.unlock() }
            guard current == ticket else { throw Failure.outdated }
            try body()
        }
    }
    private static let generation = Generation()
    @discardableResult static func nextTicket() -> UInt64 { generation.next() }

    static func serialized<T>(_ operation: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try operation()
    }

    static func regular(_ url: URL) -> Bool {
        guard let attrs = try? fm.attributesOfItem(atPath: url.path) else { return false }
        return attrs[.type] as? FileAttributeType == .typeRegular
    }

    static func data(_ url: URL) throws -> Data {
        guard regular(url) else { throw Failure.unavailable }
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !bytes.isEmpty else { throw Failure.invalid }
        return bytes
    }

    /// 绑定卷宗卡片和主体。识别崩溃后只切换了一半的卡片、旧档和索引孤档。
    static func fingerprint(_ bytes: Data) -> String {
        let digest = bytes.withUnsafeBytes { raw -> UInt64 in
            var result: UInt64 = 14695981039346656037
            for byte in raw { result = (result ^ UInt64(byte)) &* 1099511628211 }
            return result
        }
        return "\(bytes.count)-\(String(digest, radix: 16))"
    }

    private static func stage(_ bytes: Data, for url: URL) throws -> URL {
        guard !bytes.isEmpty else { throw Failure.invalid }
        let parent = url.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let tmp = parent.appendingPathComponent(".lgj-write-\(UUID().uuidString)")
        do {
            try bytes.write(to: tmp, options: .withoutOverwriting)
            let handle = try FileHandle(forWritingTo: tmp)
            defer { try? handle.close() }
            try handle.synchronize()
            guard try data(tmp) == bytes else { throw Failure.mismatch }
            return tmp
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    private static func syncParentDirectory(of url: URL) {
        #if canImport(Darwin)
        let dir = url.deletingLastPathComponent().path
        let fd = Darwin.open(dir, O_RDONLY)
        if fd >= 0 {
            _ = Darwin.fsync(fd)
            Darwin.close(fd)
        }
        #endif
    }

    private static func publish(_ staged: URL, to destination: URL) throws {
        if fm.fileExists(atPath: destination.path), !regular(destination) { throw Failure.unavailable }
        #if canImport(Darwin)
        guard Darwin.rename(staged.path, destination.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        #elseif os(Windows)
        guard MoveFileExW(Array(staged.path.utf16) + [0], Array(destination.path.utf16) + [0],
                          DWORD(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) else { throw Failure.unavailable }
        #else
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: staged)
        } else { try fm.moveItem(at: staged, to: destination) }
        #endif
    }

    static func write(_ bytes: Data, to destination: URL) throws {
        try serialized {
            let tmp = try stage(bytes, for: destination)
            defer { try? fm.removeItem(at: tmp) }
            try publish(tmp, to: destination)
            syncParentDirectory(of: destination)
        }
    }

    // A structurally valid archive can still fail when the engine decodes
    // its actual world. Remember only the failed body, never another slot.
    private static var unreadablePrimary: (path: String, digest: String)?

    static func backupAfterOpenFailure(_ failed: Data, primary: URL, backup: URL,
                                       validate: (Data) throws -> Void) throws -> Data {
        try serialized {
            guard try data(primary) == failed else { throw Failure.outdated }
            let candidate = try data(backup)
            guard candidate != failed else { throw Failure.invalid }
            try validate(candidate)
            unreadablePrimary = (primary.standardizedFileURL.path, fingerprint(failed))
            return candidate
        }
    }

    /// 先保证新主体、索引和旧主档备份均可用，再提交主体、索引。索引异常时未编目的主体可只读找回。
    static func commit(_ bytes: Data, to url: URL, index: (url: URL, data: Data),
                       backup: URL? = nil, ticket: UInt64? = nil, validate: (Data) throws -> Void) throws {
        try serialized {
            if let ticket, !generation.matches(ticket) { throw Failure.outdated }
            try validate(bytes)
            if let ticket, !generation.matches(ticket) { throw Failure.outdated }
            let body = try stage(bytes, for: url)
            defer { try? fm.removeItem(at: body) }
            if let ticket, !generation.matches(ticket) { throw Failure.outdated }
            let card = try stage(index.data, for: index.url)
            defer { try? fm.removeItem(at: card) }
            if let ticket, !generation.matches(ticket) { throw Failure.outdated }
            let targetPath = url.standardizedFileURL.path
            var rotation: (staged: URL, destination: URL)?
            defer { if let rotation { try? fm.removeItem(at: rotation.staged) } }
            if let backup, fm.fileExists(atPath: url.path) {
                guard regular(url) else { throw Failure.unavailable }
                // An empty interrupted write has no body to rotate. I/O errors
                // still abort the commit and the last useful backup stays intact.
                let old = try Data(contentsOf: url, options: .mappedIfSafe)
                let rejected = unreadablePrimary.map { $0.path == targetPath && fingerprint(old) == $0.digest } ?? false
                if !old.isEmpty {
                    // 坏主档不能挤掉最后一份可读热备。原件放在卷宗中保留，供玩家导出排查。
                    let dir = url.deletingLastPathComponent().appendingPathComponent("卷宗")
                    let usable = !rejected && (try? validate(old)) != nil
                    if let ticket, !generation.matches(ticket) { throw Failure.outdated }
                    let destination = usable ? backup : dir.appendingPathComponent(UUID().uuidString + ".lgj")
                    rotation = (try stage(old, for: destination), destination)
                }
            }
            // A newer save can arrive while we verify or stage the old primary.
            // Commit all replacements under the same ticket, including the backup.
            defer {
                var directories = Set<URL>()
                for file in [rotation?.destination, url, index.url].compactMap({ $0 })
                    where directories.insert(file.deletingLastPathComponent()).inserted {
                    syncParentDirectory(of: file)
                }
            }
            try generation.publish(ticket) {
                if let rotation { try publish(rotation.staged, to: rotation.destination) }
                try publish(body, to: url)
                if unreadablePrimary?.path == targetPath { unreadablePrimary = nil }
                try publish(card, to: index.url)
            }
        }
    }

    /// 回溯 ID 只允许本分支实际生成的文件名，不接受目录成分或从索引借来的外部路径。
    static func checkpointName(_ name: String) -> Bool {
        name.range(of: #"^day-(-?[0-9]+)(-[A-Fa-f0-9-]{36})?\.lgj$"#, options: .regularExpression) != nil
    }

    static func branchDirectory(in documents: URL, id: Foundation.UUID) -> URL {
        documents.appendingPathComponent("列国纪/回溯节点/branch-" + id.uuidString, isDirectory: true)
    }
}
