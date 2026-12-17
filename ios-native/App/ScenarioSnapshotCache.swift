import Foundation
import LieguojiCore
#if !HISTORICAL_MAP_SOURCE_PROBE
import Compression
#endif

/// 已安装资源使用热更校验时记录的 SHA-256，并核对大小和修改时间。无需在列表中重读大文件。
/// 覆盖现网全部已启用真实底图/拓扑/政区文件（含 `atlas_core_v2.lgg2` 与 `admin_atlas_v1.lga1`）及 60K/120K 网格包。
enum GISAtlasFingerprint {
    static let atlasFiles: [String] = [
        "basemaps.bin",
        "scenarios_gis.bin",
        "ne10m_hydro.bin",
        "atlas_core_v2.lgg2",
        "admin_atlas_v1.lga1",
    ]

    static func tierFiles(for tierRaw: String) -> [String] {
        let tier = tierRaw.lowercased()
        guard tier == "60k" || tier == "120k" else { return [] }
        let geometry = ["world", "grid", "edges", "doc"].map { "\(tier)/\($0)\(tier).bin" }
        return ["basemaps_\(tier).bin", "scenarios_gis_\(tier).bin"] + geometry
    }

    static func compute(
        atlasDirectory: URL?,
        hdMeshDirectory: URL?,
        tierRaw: String,
        packVersion: Int,
        schemaVersion: Int,
        installedHashes: [String: String] = [:]
    ) -> String {
        let fm = FileManager.default
        let normTier = tierRaw.lowercased()
        var h: UInt64 = 14695981039346656037
        @inline(__always)
        func mix(_ s: String) {
            for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        }
        let atlasPath = atlasDirectory?.standardizedFileURL.path ?? "none"
        mix("hp:\(packVersion)|schema:\(schemaVersion)|tier:\(normTier)|atlas:\(atlasPath)")

        let root = hdMeshDirectory?.deletingLastPathComponent().standardizedFileURL
        func include(_ name: String, in dir: URL?) {
            guard let url = dir?.appendingPathComponent(name).standardizedFileURL else {
                mix("|\(name):0")
                return
            }
            if let root, url.path.hasPrefix(root.path + "/"),
               let hash = installedHashes[String(url.path.dropFirst(root.path.count + 1))] {
                mix("|\(name)#\(hash)")
            }
            mixStat(fileManager: fm, url: url, label: name, mix: mix)
        }
        for name in atlasFiles { include(name, in: atlasDirectory) }
        for name in tierFiles(for: normTier) { include(name, in: hdMeshDirectory) }
        return String(h, radix: 16)
    }

    private static func mixStat(fileManager fm: FileManager, url: URL, label: String, mix: (String) -> Void) {
        if let attrs = try? fm.attributesOfItem(atPath: url.path) {
            let sz = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let mtUs: Int64 = {
                guard let d = attrs[.modificationDate] as? Date else { return 0 }
                let us = d.timeIntervalSince1970 * 1_000_000.0
                return Int64(exactly: us.rounded()) ?? 0
            }()
            mix("|\(label):\(sz):\(mtUs)")
        } else {
            mix("|\(label):0")
        }
    }
}

/// 同一档位复用一次文件检查。挂载与查询并发时，旧结果不能写回或交给新世界。
final class GISAtlasFingerprintCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: String] = [:]
    private var generation: UInt64 = 0
    private var hashes: [String: String] = [:]

    func fingerprint(forTierRaw tierRaw: String, compute: ([String: String]) -> String) -> String {
        let key = tierRaw.lowercased()
        while true {
            lock.lock()
            if let hit = entries[key] {
                lock.unlock()
                return hit
            }
            let gen = generation, installed = hashes
            lock.unlock()
            let value = compute(installed)
            lock.lock()
            guard generation == gen else {
                lock.unlock()
                continue
            }
            entries[key] = value
            lock.unlock()
            return value
        }
    }

    func invalidate(installedHashes: [String: String]? = nil) {
        lock.lock()
        if let installedHashes { hashes = installedHashes }
        generation &+= 1
        entries.removeAll(keepingCapacity: true)
        lock.unlock()
    }
}

/// 缩略图和开局快照共享同一份地图输入。只在快照键上额外叠加开局规则。
struct ScenarioMapInputIdentity: Equatable, Sendable {
    let mapKey: String

    // Read only the digest at the end of each immutable bundled file once.
    // A hot pack may replace basemaps without containing a Coasts subfolder.
    private static let coastIDs: [HistoricalRegion: String] = {
        guard let atlas = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil) else { return [:] }
        var result = [HistoricalRegion: String]()
        for region in HistoricalRegion.allCases where region != .custom {
            let url = atlas.appendingPathComponent("Coasts").appendingPathComponent(region.rawValue + ".lgc")
            guard let file = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? file.close() }
            guard let end = try? file.seekToEnd(), end >= 80,
                  (try? file.seek(toOffset: end - 32)) != nil,
                  let bytes = try? file.read(upToCount: 32), bytes.count == 32 else { continue }
            result[region] = bytes.base64EncodedString()
        }
        return result
    }()

    // Keep the immutable supplemental layers in the input identity even
    // when a separately installed atlas provides the base terrain.
    static func boundaryDigest(atlas: URL, files: [String]) -> String {
        var hash: UInt64 = 14695981039346656037
        for file in files {
            guard let data = try? Data(contentsOf: atlas.appendingPathComponent("History/" + file)) else {
                hash = (hash ^ 0xFF) &* 1099511628211
                continue
            }
            for byte in data { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        }
        return String(hash, radix: 16)
    }

    private static let boundaries: [String: String] = {
        guard let atlas = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil) else { return [:] }
        return [
            "ww1_1914": boundaryDigest(atlas: atlas, files: ["1914.json", "1914_additions.json"]),
            "modern_2025": boundaryDigest(atlas: atlas, files: ["2010_dprk.json"])
        ]
    }()

    static func tier(forMeshCellCount count: Int) -> MapResolutionTier {
        if count >= 90_000 { return .ultra120K }
        if count >= 45_000 { return .high60K }
        return .standard20K
    }

    init(scenario sc: HistoricalScenario, tier: MapResolutionTier, granularity: String, gisFingerprint: String) {
        var h: UInt64 = 14695981039346656037
        func mix(_ value: UInt64) {
            var x = value
            for _ in 0..<8 {
                h = (h ^ (x & 0xFF)) &* 1099511628211
                x >>= 8
            }
        }
        func number(_ value: Int?) {
            if let value {
                mix(1)
                mix(UInt64(bitPattern: Int64(value)))
            } else { mix(0) }
        }
        func string(_ value: String?) {
            guard let value else { mix(0xFF); return }
            for b in value.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            mix(0xFE)
        }
        // The same installed atlas can now be sampled against a different
        // bundled coastline. Invalidate both old snapshots and thumbnails.
        if sc.usesRegionalCoastline {
            string("LGC1-playfield3-" + (Self.coastIDs[sc.region] ?? "fallback"))
            string(Self.boundaries[sc.id])
        }
        number(sc.provinceCount)
        number(sc.year)
        number(sc.startMonth)
        number(sc.startDay)
        string(sc.eraName)
        string(sc.eraOverride)
        number(sc.chronologyVersion)
        string(sc.customHeightsBase64)
        number(sc.customProvinceCells?.count)
        if let cells = sc.customProvinceCells {
            for cell in cells { mix(UInt64(bitPattern: Int64(cell))) }
        }
        string(sc.customOwnerGridBase64)
        number(sc.customOwnerGridW)
        number(sc.customOwnerGridH)
        mix((sc.customOverlayRealDEM ?? true) ? 1 : 0)
        mix((sc.customOverlayRealRivers ?? true) ? 1 : 0)
        number(sc.nations.count)
        for nation in sc.nations {
            string(nation.id)
            string(nation.color)
            mix(nation.capitalLon.bitPattern)
            mix(nation.capitalLat.bitPattern)
            number(nation.anchors.count)
            for anchor in nation.anchors {
                mix(anchor.lon.bitPattern)
                mix(anchor.lat.bitPattern)
                string(anchor.provinceName)
                mix(anchor.weight.bitPattern)
            }
        }
        let detail = sc.provinceGranularity ?? granularity
        mapKey = "\(sc.id)|\(sc.region.rawValue)|\(tier.rawValue)|\(detail)|\(gisFingerprint)|\(String(h, radix: 16))"
    }

    func thumbnailKey(width: Int) -> String {
        #if HISTORICAL_MAP_SOURCE_PROBE
        let labelVersion = "probe"
        #else
        let labelVersion = AtlasSiteLabels.thumbnailLabelVersion
        #endif
        return "\(mapKey)|w\(width)|\(labelVersion)"
    }

    func snapshotSeed(schemaVersion: String, contentPackFingerprint: String, route: String,
                      control: String, rebel: String, relations: String) -> String {
        "\(schemaVersion)|\(contentPackFingerprint)|\(mapKey)|\(route)|\(control)|\(rebel)|\(relations)"
    }
}

#if !HISTORICAL_MAP_SOURCE_PROBE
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
    private static let writes = DispatchQueue(label: "app.lieguoji.snapshot-writes", qos: .utility)
    // 仅允许一个后台压缩任务持有大块原始存档。缓存繁忙时由下次开局重建。
    private static let writerSlot = DispatchSemaphore(value: 1)
    private static let magic: [UInt8] = [0x4C, 0x47, 0x53, 0x31] // "LGS1"
    private static let purgeOnce: Void = {
        writes.async {
            guard let dir = directoryURL else { return }
            SnapshotDiskBudget.trim(dir, schema: schemaVersion)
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

    /// 仅为标准官方历史剧本（无自定义手绘高程/州界、未指定覆盖随机种子）生成稳定缓存键，
    /// 与 `HistoricalThumbnailCache` 共用 `ScenarioMapInputIdentity` 保证预览与开局地图来源一致。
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
        let resolvedFP = hotPackFingerprint.isEmpty ? HotPackManager.activeGISFingerprint(for: tier) : hotPackFingerprint
        let identity = ScenarioMapInputIdentity(
            scenario: scenario,
            tier: tier,
            granularity: NativeHost.selectedProvinceGranularity.rawValue,
            gisFingerprint: resolvedFP
        )
        let raw = identity.snapshotSeed(
            schemaVersion: schemaVersion,
            contentPackFingerprint: contentPackFingerprint,
            route: route,
            control: control,
            rebel: rebel,
            relations: relations
        )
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
        SnapshotDiskBudget.exclusive { loadExclusive(key: key) }
    }

    private static func loadExclusive(key: String) -> Data? {
        guard let dir = directoryURL else { return nil }
        let url = dir.appendingPathComponent(key)
        guard FileManager.default.fileExists(atPath: url.path),
              let packed = try? Data(contentsOf: url, options: .mappedIfSafe),
              packed.count > 12 else { return nil }
        guard packed[0] == magic[0], packed[1] == magic[1], packed[2] == magic[2], packed[3] == magic[3] else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        let expectedLen = packed.subdata(in: 4..<8).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian }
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
        guard writerSlot.wait(timeout: .now()) == .success else { return }
        writes.async {
            defer { writerSlot.signal() }
            guard let dir = directoryURL else { return }
            guard let compressed = compressLZFSE(rawSaveData) else { return }
            var out = Data(capacity: 8 + compressed.count)
            out.append(contentsOf: magic)
            var lenBE = UInt32(rawSaveData.count).bigEndian
            withUnsafeBytes(of: &lenBE) { out.append(contentsOf: $0) }
            out.append(compressed)
            let url = dir.appendingPathComponent(key)
            guard Int64(out.count) <= SnapshotDiskBudget.maximumBytes else { return }
            SnapshotDiskBudget.exclusive {
                guard (try? out.write(to: url, options: .atomic)) != nil else { return }
                SnapshotDiskBudget.trim(dir, schema: schemaVersion)
            }
        }
    }

    static func clearAll() {
        guard let dir = directoryURL else { return }
        SnapshotDiskBudget.trim(dir, schema: schemaVersion, bytes: 0, count: 0)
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
#endif
