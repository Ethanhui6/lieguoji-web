import Foundation
#if !HISTORICAL_MAP_SOURCE_PROBE
import Compression
import LieguojiCore
#endif

/// v42.1.4：轻量级 GIS 图集文件元数据指纹（仅 stat 字节数与微秒级修改时间，零正文读取、零大文件哈希），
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
        switch tierRaw.lowercased() {
        case "60k":
            return ["basemaps_60k.bin", "scenarios_gis_60k.bin", "60k/doc60k.bin"]
        case "120k":
            return ["basemaps_120k.bin", "scenarios_gis_120k.bin", "120k/doc120k.bin"]
        default:
            return []
        }
    }

    static func compute(
        atlasDirectory: URL?,
        hdMeshDirectory: URL?,
        tierRaw: String,
        packVersion: Int,
        schemaVersion: Int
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

        if let atlasDirectory {
            for name in atlasFiles {
                let u = atlasDirectory.appendingPathComponent(name)
                mixStat(fileManager: fm, url: u, label: name, mix: mix)
            }
        } else {
            for name in atlasFiles {
                mix("|\(name):0")
            }
        }

        let hdFiles = tierFiles(for: normTier)
        if let hdMeshDirectory {
            for rel in hdFiles {
                let u = hdMeshDirectory.appendingPathComponent(rel)
                mixStat(fileManager: fm, url: u, label: rel, mix: mix)
            }
        } else {
            for rel in hdFiles {
                mix("|\(rel):0")
            }
        }
        return String(h, radix: 16)
    }

    private static func mixStat(fileManager fm: FileManager, url: URL, label: String, mix: (String) -> Void) {
        if let attrs = try? fm.attributesOfItem(atPath: url.path) {
            let sz = fileSize(from: attrs)
            let mtUs: Int64 = {
                guard let d = attrs[.modificationDate] as? Date else { return 0 }
                let us = d.timeIntervalSince1970 * 1_000_000.0
                return us.isFinite ? Int64(us.rounded()) : 0
            }()
            mix("|\(label):\(sz):\(mtUs)")
        } else {
            mix("|\(label):0")
        }
    }

    private static func fileSize(from attrs: [FileAttributeKey: Any]) -> Int64 {
        if let n = attrs[.size] as? NSNumber { return n.int64Value }
        if let i = attrs[.size] as? Int64 { return i }
        if let i = attrs[.size] as? Int { return Int64(i) }
        if let u = attrs[.size] as? UInt64 { return Int64(bitPattern: u) }
        return 0
    }
}

/// 线程安全的 GIS 图集指纹内存缓存：避免剧本列表刷新或批量建键时逐项反复 `stat`，
/// 仅在热更激活/回退/卸载/清理或档位变更时失效重算。
final class GISAtlasFingerprintCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: String] = [:]
    private var generation: UInt64 = 0
    private var _computeCount: Int = 0

    var computeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _computeCount
    }

    func fingerprint(forTierRaw tierRaw: String, compute: () -> String) -> String {
        let key = tierRaw.lowercased()
        lock.lock()
        if let hit = entries[key] {
            lock.unlock()
            return hit
        }
        let gen = generation
        lock.unlock()

        let value = compute()

        lock.lock()
        _computeCount += 1
        if generation == gen {
            entries[key] = value
        }
        lock.unlock()
        return value
    }

    func invalidate() {
        lock.lock()
        generation &+= 1
        entries.removeAll(keepingCapacity: true)
        lock.unlock()
    }
}

/// v42.1.4：缩略图缓存（`HistoricalThumbnailCache`）与开局磁盘快照（`ScenarioSnapshotCache`）共用的地图输入标识，
/// 统一锁定实际可用网格档位、剧本分州粒度、区域、已启用的真实图集指纹及剧本自身的底图/州界/政权定义。
struct ScenarioMapInputIdentity: Equatable, Hashable, Sendable {
    struct AnchorInput: Equatable, Hashable, Sendable {
        let lon: Double
        let lat: Double
        let provinceName: String?
        let weight: Double?
    }

    struct NationInput: Equatable, Hashable, Sendable {
        let id: String
        let color: String
        let capitalLon: Double
        let capitalLat: Double
        let anchors: [AnchorInput]
    }

    let scenarioId: String
    let regionRaw: String
    let effectiveTierRaw: String
    let provinceGranularity: String
    let gisFingerprint: String
    let contentHash: String

    static func tierRaw(forMeshCellCount cellCount: Int) -> String {
        if cellCount >= 90_000 { return "120k" }
        if cellCount >= 45_000 { return "60k" }
        return "20k"
    }

    static func make(
        scenarioId: String,
        regionRaw: String,
        effectiveTierRaw: String,
        provinceGranularity: String,
        gisFingerprint: String,
        nationCount: Int,
        provinceCount: Int,
        year: Int,
        eraName: String,
        chronologyVersion: Int?,
        eraOverride: String?,
        customHeightsBase64: String?,
        customProvinceCells: [Int]?,
        customOwnerGridBase64: String?,
        customOwnerGridW: Int?,
        customOwnerGridH: Int?,
        customOverlayRealDEM: Bool?,
        nations: [NationInput]
    ) -> ScenarioMapInputIdentity {
        let normTier = effectiveTierRaw.lowercased()
        var h: UInt64 = 14695981039346656037
        @inline(__always)
        func mixU64(_ v: UInt64) {
            var x = v
            for _ in 0..<8 {
                h = (h ^ (x & 0xFF)) &* 1099511628211
                x >>= 8
            }
        }
        @inline(__always)
        func mixInt(_ v: Int) {
            mixU64(UInt64(bitPattern: Int64(v)))
        }
        @inline(__always)
        func mixOptInt(_ v: Int?) {
            if let v {
                h = (h ^ 0xA1) &* 1099511628211
                mixInt(v)
            } else {
                h = (h ^ 0xA0) &* 1099511628211
            }
        }
        @inline(__always)
        func mixStr(_ s: String?) {
            guard let s else {
                h = (h ^ 0xFF) &* 1099511628211
                return
            }
            for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            h = (h ^ 0xFE) &* 1099511628211
        }
        @inline(__always)
        func mixCoord(_ v: Double) {
            let q: Int64 = v.isFinite ? Int64((v * 10_000.0).rounded()) : Int64.min
            mixU64(UInt64(bitPattern: q))
        }

        mixStr(scenarioId)
        mixStr(regionRaw)
        mixStr(normTier)
        mixStr(provinceGranularity)
        mixStr(gisFingerprint)
        mixInt(nationCount)
        mixInt(provinceCount)
        mixInt(year)
        mixStr(eraName)
        mixOptInt(chronologyVersion)
        mixStr(eraOverride)

        mixStr(customHeightsBase64)
        if let cells = customProvinceCells {
            h = (h ^ 0xB1) &* 1099511628211
            mixInt(cells.count)
            for c in cells {
                mixU64(UInt64(bitPattern: Int64(c)))
            }
        } else {
            h = (h ^ 0xB0) &* 1099511628211
        }
        mixStr(customOwnerGridBase64)
        mixOptInt(customOwnerGridW)
        mixOptInt(customOwnerGridH)
        h = (h ^ UInt64((customOverlayRealDEM ?? true) ? 1 : 0)) &* 1099511628211

        mixInt(nations.count)
        for n in nations {
            mixStr(n.id)
            mixStr(n.color)
            mixCoord(n.capitalLon)
            mixCoord(n.capitalLat)
            mixInt(n.anchors.count)
            for a in n.anchors {
                mixCoord(a.lon)
                mixCoord(a.lat)
                mixStr(a.provinceName)
                if let w = a.weight {
                    h = (h ^ 0xC1) &* 1099511628211
                    mixCoord(w)
                } else {
                    h = (h ^ 0xC0) &* 1099511628211
                }
            }
        }

        return ScenarioMapInputIdentity(
            scenarioId: scenarioId,
            regionRaw: regionRaw,
            effectiveTierRaw: normTier,
            provinceGranularity: provinceGranularity,
            gisFingerprint: gisFingerprint,
            contentHash: String(h, radix: 16)
        )
    }

    var mapKey: String {
        "\(scenarioId)|\(regionRaw)|\(effectiveTierRaw)|\(provinceGranularity)|\(gisFingerprint)|\(contentHash)"
    }

    func thumbnailKey(width: Int) -> String {
        "\(mapKey)|w\(width)"
    }

    func snapshotSeed(
        schemaVersion: String,
        contentPackFingerprint: String,
        route: String,
        control: String,
        rebel: String,
        relations: String
    ) -> String {
        "\(schemaVersion)|\(contentPackFingerprint)|\(mapKey)|\(route)|\(control)|\(rebel)|\(relations)"
    }
}

#if !HISTORICAL_MAP_SOURCE_PROBE
extension ScenarioMapInputIdentity {
    static func tier(forMeshCellCount cellCount: Int) -> MapResolutionTier {
        if cellCount >= 90_000 { return .ultra120K }
        if cellCount >= 45_000 { return .high60K }
        return .standard20K
    }

    init(
        scenario: HistoricalScenario,
        tier: MapResolutionTier,
        granularity: String? = nil,
        gisFingerprint: String
    ) {
        @inline(__always) func optString(_ v: String?) -> String? { v }
        @inline(__always) func optDouble(_ v: Double?) -> Double? { v }
        let effectiveGranularity = scenario.provinceGranularity ?? granularity ?? NativeHost.selectedProvinceGranularity.rawValue
        let nationInputs: [NationInput] = scenario.nations.map { n in
            NationInput(
                id: n.id,
                color: n.color,
                capitalLon: n.capitalLon,
                capitalLat: n.capitalLat,
                anchors: n.anchors.map { a in
                    AnchorInput(
                        lon: a.lon,
                        lat: a.lat,
                        provinceName: optString(a.provinceName),
                        weight: optDouble(a.weight)
                    )
                }
            )
        }
        self = ScenarioMapInputIdentity.make(
            scenarioId: scenario.id,
            regionRaw: scenario.region.rawValue,
            effectiveTierRaw: tier.rawValue,
            provinceGranularity: effectiveGranularity,
            gisFingerprint: gisFingerprint,
            nationCount: scenario.nations.count,
            provinceCount: scenario.provinceCount,
            year: scenario.year,
            eraName: scenario.eraName,
            chronologyVersion: scenario.chronologyVersion,
            eraOverride: scenario.eraOverride,
            customHeightsBase64: scenario.customHeightsBase64,
            customProvinceCells: scenario.customProvinceCells,
            customOwnerGridBase64: scenario.customOwnerGridBase64,
            customOwnerGridW: scenario.customOwnerGridW,
            customOwnerGridH: scenario.customOwnerGridH,
            customOverlayRealDEM: scenario.customOverlayRealDEM,
            nations: nationInputs
        )
    }
}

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
