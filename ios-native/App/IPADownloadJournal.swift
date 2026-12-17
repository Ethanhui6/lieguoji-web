import Foundation

/// No URL, bearer token or mirror preference is part of the release identity.
struct IPAIdentity: Codable, Equatable, Sendable {
    static let pieceSize: Int64 = 2 * 1_024 * 1_024
    let channel: String
    let version: String
    let build: Int
    let total: Int64
    let sha256: String

    static func validDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// Legacy release metadata rounds binary MiB, sometimes dropping trailing decimal places.
    /// Never fabricate an exact size from it. Choose a measured length, then enforce the full SHA.
    static func transferTotal(exact: Int64?, saved: Int64?, publishedMiB: Double?, sha256: String,
                              observed: [Int64]) throws -> Int64 {
        guard let first = observed.first(where: { $0 > 0 }) else { throw IPATransferError.noSource }
        if let exact { return exact }
        guard let mb = publishedMiB, mb.isFinite, mb > 0, mb <= 32_768, validDigest(sha256) else {
            return saved ?? first
        }
        let units = mb.rounded() == mb ? 1.0 : ((mb * 10).rounded() == mb * 10 ? 10.0 : 100.0)
        let tolerance = 0.5 / units * 1_048_576 + 1
        func matches(_ bytes: Int64) -> Bool {
            bytes > 0 && abs(Double(bytes) - mb * 1_048_576) <= tolerance
        }
        if let saved {
            guard matches(saved) else { throw IPATransferError.incompatible }
            return saved
        }
        guard let total = observed.first(where: matches) else { throw IPATransferError.staleSource }
        return total
    }

    var valid: Bool {
        !channel.isEmpty && !version.isEmpty && build > 0 && total > 0 && total <= 32 * 1_024 * 1_024 * 1_024
            && Self.validDigest(sha256)
    }
    var count: Int { valid ? Int((total - 1) / Self.pieceSize + 1) : 0 }
    func piece(_ ordinal: Int) -> IPAPiece? {
        guard ordinal >= 0, ordinal < count else { return nil }
        let start = Int64(ordinal) * Self.pieceSize
        return IPAPiece(index: ordinal, start: start, end: min(total, start + Self.pieceSize) - 1)
    }
}

struct IPAPiece: Codable, Equatable, Sendable {
    let index: Int
    let start: Int64
    let end: Int64
    var length: Int64 { end - start + 1 }
}

enum IPATransferError: Error, LocalizedError, Equatable {
    case noManifest, incompatible, incomplete, corrupt, incorrectRange, noSource, singleExpired, staleSource, disk, changed

    var errorDescription: String? {
        switch self {
        case .noManifest: return "清单缺少可信摘要或精确大小。请重新检查版本，或使用浏览器下载。"
        case .incompatible: return "本地下载与当前清单不一致，已保留原文件。可重新检查版本，或在安装包管理中删除旧包。"
        case .incomplete: return "文件有缺片。请点继续，只补下未通过校验的部分。"
        case .corrupt: return "安装包与发布摘要不符，已拦截错误内容。请检查版本或换一条线路重试。"
        case .incorrectRange: return "节点返回的区间或内容不正确，未写入异常数据。请换源后继续。"
        case .noSource: return "网络中断或暂无可用节点。已保留进度，请检查网络或换源后继续。"
        case .singleExpired: return "单流续传凭据不可用。已保留进度，请重试原节点，或确认放弃后重新下载。"
        case .staleSource: return "当前节点无法确认是同一份安装包。请切回原节点或更新清单，原进度已保留。"
        case .disk: return "无法写入安装包。请清理储存空间后继续，已登记的分片会保留。"
        case .changed: return "版本信息已更新，旧包已保留。请重新核对新版。"
        }
    }
}

struct IPARangeResponse {
    static func isBinary(type: String?, encoding: String?) -> Bool {
        let content = (type ?? "").lowercased()
        let codec = (encoding ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (codec.isEmpty || codec == "identity") && !content.contains("text/")
            && !content.contains("html") && !content.contains("json") && !content.contains("xml")
            && !content.contains("multipart/")
    }

    /// A matching Content-Length alone is insufficient, including on the last partial piece.
    static func validate(status: Int, header: String?, type: String?, encoding: String?,
                         piece: IPAPiece, total: Int64, length: Int64?) -> Bool {
        guard status == 206, total > piece.end, piece.start >= 0, piece.end >= piece.start,
              isBinary(type: type, encoding: encoding),
              let range = header?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              range == "bytes \(piece.start)-\(piece.end)/\(total)" else { return false }
        return length == nil || length == piece.length
    }

    static func validBody(_ data: Data, for piece: IPAPiece) -> Bool {
        guard data.count == piece.length else { return false }
        if piece.start == 0 { return data.starts(with: [0x50, 0x4b, 0x03, 0x04]) }
        let head = String(decoding: data.prefix(80), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !head.hasPrefix("<!doctype html") && !head.hasPrefix("<html")
    }
}

/// A single transfer owns this value. Network children return bytes only. They never touch files.
struct IPADownloadJournal {
    struct Source: Codable, Hashable, Sendable {
        let url: String
        let strongETag: String?
    }
    struct Record: Codable, Equatable {
        let piece: IPAPiece
        let hash: String
    }
    struct Index: Codable {
        let format: Int
        let target: IPAIdentity
        let singleStream: Bool
        let source: String
        let strongETag: String?
        var pieces: [Int: Record]
        var paused: Bool
        // Optional for format-1 journals written before background failover.
        var routes: [Source]? = nil
        var completed: Int64 { pieces.values.reduce(0) { $0 + $1.piece.length } }
    }
    typealias Digest = (Data) -> String

    let part: URL
    private(set) var index: Index
    private var metadata: URL { part.appendingPathExtension("json") }
    var credential: URL { part.appendingPathExtension("resume") }
    var missing: [IPAPiece] {
        (0..<index.target.count).compactMap { index.pieces[$0] == nil ? index.target.piece($0) : nil }
    }

    static func regularSize(_ url: URL) -> Int64? {
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              info[.type] as? FileAttributeType == .typeRegular,
              (info[.referenceCount] as? NSNumber)?.intValue ?? 1 == 1 else { return nil }
        return (info[.size] as? NSNumber)?.int64Value
    }

    static func load(_ part: URL) throws -> Self {
        let metadata = part.appendingPathExtension("json")
        guard let size = regularSize(metadata), size <= 8 * 1_024 * 1_024,
              let data = try? Data(contentsOf: metadata),
              let index = try? JSONDecoder().decode(Index.self, from: data),
              index.format == 1, index.target.valid, !index.source.isEmpty,
              let bytes = regularSize(part), bytes == index.target.total || (index.singleStream && bytes == 0),
              !index.singleStream || index.pieces.isEmpty else { throw IPATransferError.incompatible }
        return Self(part: part, index: index)
    }

    static func create(_ part: URL, target: IPAIdentity, source: String, strongETag: String?, single: Bool) throws -> Self {
        guard target.valid, !source.isEmpty else { throw IPATransferError.noManifest }
        let journal = Self(part: part, index: Index(format: 1, target: target, singleStream: single,
                                                    source: source, strongETag: strongETag, pieces: [:], paused: false))
        let fm = FileManager.default
        guard !fm.fileExists(atPath: part.path) else { throw IPATransferError.incompatible }
        // A crash after promotion can leave sidecars without their payload. Never trust these.
        for item in [journal.metadata, journal.credential] where fm.fileExists(atPath: item.path) {
            guard regularSize(item) != nil else { throw IPATransferError.incompatible }
            try fm.removeItem(at: item)
        }
        try Data().write(to: part, options: .withoutOverwriting)
        do {
            let handle = try FileHandle(forWritingTo: part)
            defer { try? handle.close() }
            if !single { try handle.truncate(atOffset: UInt64(target.total)) }
            try handle.synchronize()
            try journal.persist(journal.index)
            return journal
        } catch {
            try? fm.removeItem(at: part)
            throw error
        }
    }

    private func persist(_ updated: Index) throws {
        try JSONEncoder().encode(updated).write(to: metadata, options: .atomic)
    }

    /// Persist request identities before starting the download window, including
    /// fallback routes whose responses can arrive while the app is suspended.
    mutating func rememberRoutes(_ routes: [Source]) throws {
        guard !index.singleStream, index.routes != routes else { return }
        var next = index
        next.routes = routes
        try persist(next)
        index = next
    }

    /// Only an empty single-stream placeholder can move to a different source.
    /// Its opaque resume credential must never be replayed against a new URL.
    mutating func redirectEmptyStream(to source: Source, ranged: Bool) throws {
        guard index.singleStream, index.pieces.isEmpty, Self.regularSize(part) == 0,
              !source.url.isEmpty else { throw IPATransferError.incompatible }
        if Self.regularSize(credential) != nil { try FileManager.default.removeItem(at: credential) }
        if ranged {
            let file = try FileHandle(forWritingTo: part)
            defer { try? file.close() }
            try file.truncate(atOffset: UInt64(index.target.total))
            try file.synchronize()
        }
        let next = Index(format: index.format, target: index.target, singleStream: !ranged,
                         source: source.url, strongETag: source.strongETag, pieces: [:], paused: false)
        try persist(next)
        index = next
    }

    /// A read-only launch inspection must not extend retention. The next committed piece repairs stale bits.
    mutating func reconcile(target: IPAIdentity, trusted: [String]?, digest: Digest) throws {
        guard index.target == target, let bytes = Self.regularSize(part),
              bytes == target.total || (index.singleStream && bytes == 0)
        else { throw IPATransferError.incompatible }
        if let trusted, trusted.count != target.count { throw IPATransferError.noManifest }
        let file = try FileHandle(forReadingFrom: part)
        defer { try? file.close() }
        var valid: [Int: Record] = [:]
        for (number, entry) in index.pieces {
            try Task.checkCancellation()
            guard let expected = target.piece(number), expected == entry.piece,
                  IPAIdentity.validDigest(entry.hash), trusted == nil || trusted?[number] == entry.hash else { continue }
            try file.seek(toOffset: UInt64(expected.start))
            guard let bytes = try file.read(upToCount: Int(expected.length)),
                  IPARangeResponse.validBody(bytes, for: expected), digest(bytes) == entry.hash else { continue }
            valid[number] = entry
        }
        index.pieces = valid
    }

    mutating func markPaused() throws {
        var next = index
        next.paused = true
        try persist(next)
        index = next
    }

    mutating func commit(_ bytes: Data, piece: IPAPiece, trusted: [String]?, digest: Digest) throws {
        guard !index.singleStream, let expected = index.target.piece(piece.index), expected == piece,
              IPARangeResponse.validBody(bytes, for: expected) else { throw IPATransferError.incorrectRange }
        let hash = digest(bytes)
        if let trusted, trusted.count != index.target.count || trusted[piece.index] != hash {
            throw IPATransferError.incorrectRange
        }
        guard index.pieces[piece.index] == nil else { return }
        try Task.checkCancellation()
        guard Self.regularSize(part) == index.target.total else { throw IPATransferError.incompatible }
        let file = try FileHandle(forWritingTo: part)
        defer { try? file.close() }
        try file.seek(toOffset: UInt64(expected.start))
        try file.write(contentsOf: bytes)
        try file.synchronize()
        var updated = index
        updated.paused = false
        updated.pieces[piece.index] = Record(piece: piece, hash: hash)
        try persist(updated)
        index = updated
    }

    func removeSidecars() {
        for item in [metadata, credential] where Self.regularSize(item) != nil {
            try? FileManager.default.removeItem(at: item)
        }
    }
}
