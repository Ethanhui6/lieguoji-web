import Foundation
import LieguojiCore

/// LGC4 自身会验证动态数据和内嵌地形。增量档的外部 LGST 还要核对独立记录的完整内容摘要。
enum WorldSaveCodec {
    private final class VerificationCache: @unchecked Sendable {
        private var known: [String: StorageInventory.File] = [:]
        private let lock = NSLock()

        private func cacheKey(hash: String, digest: String) -> String {
            hash + "\0" + digest
        }

        func record(stamp: StorageInventory.File, hash: String, digest: String) {
            let key = cacheKey(hash: hash, digest: digest)
            lock.lock()
            if known.count >= 16 { known.removeAll(keepingCapacity: true) }
            known[key] = stamp
            lock.unlock()
        }

        func invalidate(hash: String) {
            let prefix = hash + "\0"
            lock.lock()
            known = known.filter { !$0.key.hasPrefix(prefix) }
            lock.unlock()
        }

        func hasCachedMatch(stamp: StorageInventory.File, hash: String, digest: String) -> Bool {
            let key = cacheKey(hash: hash, digest: digest)
            lock.lock()
            let hit = known[key] == stamp
            lock.unlock()
            return hit
        }

        func matches(_ url: URL, hash: String, digest: String) throws -> Bool {
            guard let stamp = StorageInventory.inspect(url, path: hash) else { return false }
            if hasCachedMatch(stamp: stamp, hash: hash, digest: digest) { return true }
            return try WorldSaveStore.serialized {
                guard let before = StorageInventory.inspect(url, path: hash) else { return false }
                if hasCachedMatch(stamp: before, hash: hash, digest: digest) { return true }
                let data = try WorldSaveStore.data(url)
                guard WorldSaveStore.fingerprint(data) == digest,
                      WorldSaveCodec.isValidLGST(WireCodec.decompressIfNeeded(data)),
                      let confirmed = StorageInventory.inspect(url, path: hash),
                      confirmed == before else { return false }
                record(stamp: confirmed, hash: hash, digest: digest)
                return true
            }
        }
    }
    private static let verification = VerificationCache()

    private static func length(_ data: Data, at offset: Int) -> Int? {
        guard offset >= 0, offset <= data.count - 4 else { return nil }
        return data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
    }

    private static func isValidLGST(_ raw: Data) -> Bool {
        guard raw.count >= 13, raw.starts(with: [0x4C, 0x47, 0x53, 0x54]),
              (1...3).contains(raw[raw.startIndex + 4]),
              let travel = length(raw, at: 5), travel > 0,
              let meta = length(raw, at: 9 + travel), meta > 0,
              13 + travel + meta <= raw.count else { return false }
        // Versions 1 and 2 predate the separate display map. Version 3 has
        // a binary label grid followed by a length-prefixed map.
        guard raw[raw.startIndex + 4] == 3 else { return true }
        let grid = 13 + travel + meta
        guard let points = length(raw, at: grid + 4), let cells = length(raw, at: grid + 8) else { return false }
        let map = grid + 12 + 4 * (points + cells)
        guard let size = length(raw, at: map) else { return false }
        return size > 0 && size <= raw.count - map - 4
    }

    static func staticURL(_ hash: String) -> URL? {
        guard !hash.isEmpty, hash.count <= 128,
              hash.allSatisfy({ $0.isHexDigit || $0 == "-" || $0 == "_" }),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        return documents.appendingPathComponent("WorldStatics/static_\(hash).lgc4")
    }

    private static func digestKey(_ hash: String) -> String { "save.static.digest." + hash }

    static func hasVerifiedStatic(hash: String, stamp: StorageInventory.File) -> Bool {
        guard let digest = UserDefaults.standard.string(forKey: digestKey(hash)), !digest.isEmpty else { return false }
        return verification.hasCachedMatch(stamp: stamp, hash: hash, digest: digest)
    }

    static func external(_ hash: String) throws -> Data {
        guard let url = staticURL(hash) else { throw WorldSaveStore.Failure.invalid }
        return try WorldSaveStore.serialized {
            let stored = try WorldSaveStore.data(url)
            if let digest = UserDefaults.standard.string(forKey: digestKey(hash)),
               WorldSaveStore.fingerprint(stored) != digest { throw WorldSaveStore.Failure.mismatch }
            let raw = WireCodec.decompressIfNeeded(stored)
            guard isValidLGST(raw) else {
                throw WorldSaveStore.Failure.invalid
            }
            return raw
        }
    }

    static func ensureStatic(_ raw: Data, hash: String) throws {
        guard let url = staticURL(hash), isValidLGST(raw) else { throw WorldSaveStore.Failure.invalid }
        try WorldSaveStore.serialized {
            let expectedFNV = SaveFormatV4.fnv64(raw)
            if FileManager.default.fileExists(atPath: url.path) {
                guard WorldSaveStore.regular(url) else { throw WorldSaveStore.Failure.unavailable }
                // A nonempty file can belong to another world or a newer format.
                // Preserve it even if this build cannot decode it.
                let existingStored = try Data(contentsOf: url, options: .mappedIfSafe)
                if !existingStored.isEmpty {
                    let existingRaw = WireCodec.decompressIfNeeded(existingStored)
                    guard existingRaw == raw else { throw WorldSaveStore.Failure.mismatch }
                    let digest = WorldSaveStore.fingerprint(existingStored)
                    UserDefaults.standard.set(digest, forKey: digestKey(hash))
                    verification.invalidate(hash: hash)
                    if let stamp = StorageInventory.inspect(url, path: hash) {
                        verification.record(stamp: stamp, hash: hash, digest: digest)
                    }
                    return
                }
            }
            verification.invalidate(hash: hash)
            try WorldSaveStore.write(WireCodec.compress(raw), to: url)
            let stored = try WorldSaveStore.data(url)
            let verified = WireCodec.decompressIfNeeded(stored)
            guard isValidLGST(verified), SaveFormatV4.fnv64(verified) == expectedFNV, verified == raw else {
                throw WorldSaveStore.Failure.mismatch
            }
            let digest = WorldSaveStore.fingerprint(stored)
            UserDefaults.standard.set(digest, forKey: digestKey(hash))
            if let stamp = StorageInventory.inspect(url, path: hash) {
                verification.record(stamp: stamp, hash: hash, digest: digest)
            }
        }
    }

    /// Match the legacy LGC2 reader without opening another engine or changing
    /// process-wide simulation state while deciding whether to rotate a backup.
    private static func validateCompact(_ data: Data) throws {
        let start = data.startIndex
        guard data.count >= 12, data[start + 4] == 1 else { throw WorldSaveStore.Failure.invalid }
        let flags = data[start + 5]
        let hashSize = Int(data[start + 6]) | Int(data[start + 7]) << 8
        var offset = 8 + hashSize
        func payload(compressed: Bool) throws -> Data {
            guard let n = length(data, at: offset), n > 0, n <= data.count - offset - 4 else {
                throw WorldSaveStore.Failure.invalid
            }
            let index = start + offset + 4
            offset += 4 + n
            let block = data[index..<(index + n)]
            return compressed ? WireCodec.decompressIfNeeded(block) : block
        }
        let run = try payload(compressed: flags & 2 != 0)
        guard let root = try? JSONSerialization.jsonObject(with: run) as? [String: Any],
              let world = root["world"] as? [String: Any],
              let day = world["day"] as? NSNumber, day.doubleValue >= 0,
              world["nations"] is [Any], world["provinces"] is [Any], world["armies"] is [Any] else {
            throw WorldSaveStore.Failure.invalid
        }
        if flags & 1 != 0 {
            guard try isValidLGST(payload(compressed: flags & 4 != 0)) else { throw WorldSaveStore.Failure.invalid }
        } else {
            let hash = String(decoding: data[(start + 8)..<(start + 8 + hashSize)], as: UTF8.self)
            _ = try external(hash)
        }
    }

    static func validate(_ bytes: Data) throws {
        if SaveFormatV4.isLGC4(bytes) {
            let decoded = try SaveFormatV4.decode(bytes)
            if decoded.staticsPayload == nil {
                guard let url = staticURL(decoded.header.staticsHash), WorldSaveStore.regular(url) else {
                    throw WorldSaveStore.Failure.unavailable
                }
                let key = digestKey(decoded.header.staticsHash)
                if let digest = UserDefaults.standard.string(forKey: key), !digest.isEmpty {
                    guard try verification.matches(url, hash: decoded.header.staticsHash, digest: digest) else {
                        throw WorldSaveStore.Failure.mismatch
                    }
                } else { _ = try external(decoded.header.staticsHash) }
            }
            return
        }
        if NativeEngine.isCompactComputeFormat(bytes) { return try validateCompact(bytes) }
        let decoded = WireCodec.decompressIfNeeded(bytes)
        guard decoded.first == UInt8(ascii: "{"),
              let json = try? JSONSerialization.jsonObject(with: decoded) as? [String: Any],
              !json.isEmpty else { throw WorldSaveStore.Failure.invalid }
    }

    /// 跨设备发送必须带齐地形，不能把只适用于本机的增量档直接交给分享菜单。
    static func portable(_ bytes: Data) throws -> Data {
        guard SaveFormatV4.isLGC4(bytes) else { try validate(bytes); return bytes }
        let decoded = try SaveFormatV4.decode(bytes)
        guard decoded.staticsPayload == nil else { return bytes }
        let raw = try external(decoded.header.staticsHash)
        let archive = try SaveFormatV4.encode(header: decoded.header, dynamicPayload: decoded.dynamicPayload,
                                               staticsPayload: raw, thumbnail: decoded.thumbnail)
        guard try SaveFormatV4.decode(archive).staticsPayload != nil else { throw WorldSaveStore.Failure.invalid }
        return archive
    }
}
