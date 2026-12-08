import Foundation
import Compression
import LieguojiCore

/// v16.3.0 官方历史剧本 LZFSE 磁盘快照极速缓存：
/// - 首次进入官方历史剧本时，在进图后由后台低优先级队列静默 LZFSE 压缩落盘首帧快照（约 1–2MB，零感知）；
/// - 再次进入同一剧本（含冷重启 App 后）直接零重算秒载，跳过 100% 地形网格生成、4200 城投影匹配、历史家族构建与路网寻路图建造；
/// - 内置版本 schema 隔离与损坏自动自愈清理，LRU 最多保留 12 份于 `Library/Caches/ScenarioSnapshots/`（永不占 iCloud 备份）。
enum ScenarioSnapshotCache {
    /// v17.1.1：自动绑定当前 App 版本号与构建号（不再写死 v16_3_0），发新版本后自动失效并清理旧版剧本磁盘快照，
    /// 彻底杜绝升级新版本后重开九一八/二战剧本仍秒载旧版本古代政体与旧事件缓存！
    private static let schemaVersion: String = {
        let info = Bundle.main.infoDictionary
        let short = (info?["CFBundleShortVersionString"] as? String) ?? "17.1.1"
        let build = (info?["CFBundleVersion"] as? String) ?? "215"
        let safe = "v\(short)_b\(build)".unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return safe
    }()
    private static let contentPackFingerprint: String = {
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "ContentPacks"),
              let data = try? Data(contentsOf: url), !data.isEmpty else {
            return "nocp"
        }
        var h: UInt64 = 14695981039346656037
        for b in data { h = (h ^ UInt64(b)) &* 1099591628211 }
        return String(h, radix: 16)
    }()
    private static let maxEntries = 12
    private static let magic: [UInt8] = [0x4C, 0x47, 0x53, 0x31] // "LGS1"
    private static let purgeOnce: Void = {
        guard let dir = directoryURL else { return }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return }
        let prefix = "\(schemaVersion)_"
        for u in urls where !u.lastPathComponent.hasPrefix(prefix) {
            try? fm.removeItem(at: u)
        }
    }()

    private static var directoryURL: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("ScenarioSnapshots", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// 仅为标准官方历史剧本（无自定义手绘高程/州界、未指定覆盖随机种子）生成稳定缓存键。
    static func cacheKey(
        scenario: HistoricalScenario,
        tier: MapResolutionTier,
        rebelMode: String?,
        relations: String,
        hotPackFingerprint: String = ""
    ) -> String? {
        guard scenario.customHeightsBase64 == nil,
              scenario.customProvinceCells == nil,
              scenario.customOwnerGridBase64 == nil,
              !scenario.id.isEmpty else { return nil }
        let route = scenario.historicalRoute ?? "historical"
        let control = scenario.eventControl ?? "historical"
        let rebel = rebelMode ?? scenario.rebelMode ?? "historical"
        let gran = scenario.provinceGranularity ?? NativeHost.selectedProvinceGranularity.rawValue
        let fpPart = hotPackFingerprint.isEmpty ? "" : "|\(hotPackFingerprint)"
        let raw = "\(schemaVersion)|\(contentPackFingerprint)\(fpPart)|\(scenario.id)|\(scenario.region.rawValue)|\(scenario.nations.count)|\(scenario.provinceCount)|\(tier.rawValue)|\(gran)|\(route)|\(control)|\(rebel)|\(relations)"
        // FNV-1a 64-bit 安全文件名摘要，彻底消除特殊字符或过长路径隐患
        var h: UInt64 = 14695981039346656037
        for b in raw.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        let safeId = scenario.id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }.map(String.init).joined()
        _ = purgeOnce
        return "\(schemaVersion)_\(safeId.prefix(24))_\(String(h, radix: 16)).lgs"
    }

    static func exists(key: String) -> Bool {
        guard let dir = directoryURL else { return false }
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent(key).path)
    }

    static func load(key: String) -> Data? {
        guard let dir = directoryURL else { return nil }
        let url = dir.appendingPathComponent(key)
        guard FileManager.default.fileExists(atPath: url.path),
              let packed = try? Data(contentsOf: url, options: .mappedIfSafe),
              packed.count > 12 else { return nil }
        guard packed[0] == magic[0], packed[1] == magic[1], packed[2] == magic[2], packed[3] == magic[3] else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        let expectedLen = packed.subdata(in: 4..<8).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        let rawSize = Int(expectedLen)
        guard rawSize > 64, rawSize < 128 * 1024 * 1024 else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        let payload = packed.subdata(in: 8..<packed.count)
        guard let decoded = decompressLZFSE(payload, expectedSize: rawSize) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        // 更新访问时间以便 LRU 保留最常玩剧本
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return decoded
    }

    static func storeAsync(key: String, rawSaveData: Data) {
        guard rawSaveData.count > 64, rawSaveData.count < 128 * 1024 * 1024 else { return }
        DispatchQueue.global(qos: .utility).async {
            guard let dir = directoryURL else { return }
            guard let compressed = compressLZFSE(rawSaveData) else { return }
            var out = Data(capacity: 8 + compressed.count)
            out.append(contentsOf: magic)
            var lenBE = UInt32(rawSaveData.count).bigEndian
            withUnsafeBytes(of: &lenBE) { out.append(contentsOf: $0) }
            out.append(compressed)
            let url = dir.appendingPathComponent(key)
            let tmp = dir.appendingPathComponent(key + ".tmp")
            do {
                try out.write(to: tmp, options: .atomic)
                if FileManager.default.fileExists(atPath: url.path) {
                    try? FileManager.default.removeItem(at: url)
                }
                try FileManager.default.moveItem(at: tmp, to: url)
                pruneLRU(in: dir)
            } catch {
                try? FileManager.default.removeItem(at: tmp)
            }
        }
    }

    static func clearAll() {
        guard let dir = directoryURL else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    private static func pruneLRU(in dir: URL) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles),
              urls.count > maxEntries else { return }
        let sorted = urls.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da > db
        }
        for old in sorted.dropFirst(maxEntries) {
            try? fm.removeItem(at: old)
        }
    }

    private static func compressLZFSE(_ src: Data) -> Data? {
        let dstCap = max(1024, src.count + 4096)
        var dst = Data(count: dstCap)
        let written: Int = src.withUnsafeBytes { srcBuf in
            guard let sBase = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return dst.withUnsafeMutableBytes { dstBuf in
                guard let dBase = dstBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_encode_buffer(dBase, dstCap, sBase, src.count, nil, COMPRESSION_LZFSE)
            }
        }
        guard written > 0 else { return nil }
        dst.count = written
        return dst
    }

    private static func decompressLZFSE(_ src: Data, expectedSize: Int) -> Data? {
        var dst = Data(count: expectedSize)
        let decoded: Int = src.withUnsafeBytes { srcBuf in
            guard let sBase = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return dst.withUnsafeMutableBytes { dstBuf in
                guard let dBase = dstBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(dBase, expectedSize, sBase, src.count, nil, COMPRESSION_LZFSE)
            }
        }
        guard decoded == expectedSize else { return nil }
        return dst
    }
}
