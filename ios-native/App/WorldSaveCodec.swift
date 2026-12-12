import Foundation
import LieguojiCore

/// LGC4 自身会验证动态数据和内嵌地形。增量档的外部 LGST 还要核对独立记录的完整内容摘要。
enum WorldSaveCodec {
    private final class VerificationCache: @unchecked Sendable {
        private var known: [String: StorageInventory.File] = [:]
        private let lock = NSLock()

        func matches(_ url: URL, hash: String, digest: String) throws -> Bool {
            guard let stamp = StorageInventory.inspect(url, path: hash) else { return false }
            lock.lock()
            let cached = known[digest] == stamp
            lock.unlock()
            if cached { return true }
            let data = try WorldSaveStore.data(url)
            guard WorldSaveStore.fingerprint(data) == digest,
                  StorageInventory.inspect(url, path: hash) == stamp else { return false }
            lock.lock()
            if known.count >= 16 { known.removeAll(keepingCapacity: true) }
            known[digest] = stamp
            lock.unlock()
            return true
        }
    }
    private static let verification = VerificationCache()

    static func staticURL(_ hash: String) -> URL? {
        guard !hash.isEmpty, hash.count <= 128,
              hash.allSatisfy({ $0.isHexDigit || $0 == "-" || $0 == "_" }),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        return documents.appendingPathComponent("WorldStatics/static_\(hash).lgc4")
    }

    private static func digestKey(_ hash: String) -> String { "save.static.digest." + hash }

    static func external(_ hash: String) throws -> Data {
        guard let url = staticURL(hash) else { throw WorldSaveStore.Failure.invalid }
        let stored = try WorldSaveStore.data(url)
        if let digest = UserDefaults.standard.string(forKey: digestKey(hash)),
           WorldSaveStore.fingerprint(stored) != digest { throw WorldSaveStore.Failure.mismatch }
        let raw = WireCodec.decompressIfNeeded(stored)
        guard raw.count >= 13, raw.starts(with: [0x4C,0x47,0x53,0x54]), (1...3).contains(raw[raw.startIndex + 4]) else {
            throw WorldSaveStore.Failure.invalid
        }
        return raw
    }

    static func ensureStatic(_ raw: Data, hash: String) throws {
        guard let url = staticURL(hash), !raw.isEmpty else { throw WorldSaveStore.Failure.invalid }
        try WorldSaveStore.serialized {
            if !FileManager.default.fileExists(atPath: url.path) {
                try WorldSaveStore.write(WireCodec.compress(raw), to: url)
            }
            // 同一指纹若恰好指向另一份旧地形，不覆盖任何旧世界。调用者可改用自包含存档。
            let verified = try external(hash)
            guard SaveFormatV4.fnv64(verified) == SaveFormatV4.fnv64(raw), verified == raw else {
                throw WorldSaveStore.Failure.mismatch
            }
            let stored = try WorldSaveStore.data(url)
            UserDefaults.standard.set(WorldSaveStore.fingerprint(stored), forKey: digestKey(hash))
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
                if let digest = UserDefaults.standard.string(forKey: key) {
                    guard try verification.matches(url, hash: decoded.header.staticsHash, digest: digest) else {
                        throw WorldSaveStore.Failure.mismatch
                    }
                } else { _ = try external(decoded.header.staticsHash) }
            }
            return
        }
        if NativeEngine.isCompactComputeFormat(bytes) { return }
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
