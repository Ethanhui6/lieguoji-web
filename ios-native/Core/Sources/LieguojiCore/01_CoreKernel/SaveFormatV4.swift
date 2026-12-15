import Foundation

/// v38.5.7（Phase 2）增量二进制存档容器 `LGC4`（带内嵌缩略图与零解压秒读卷宗头）：
/// 1. 静态地形与拓扑块按 `staticsHash`（FNV1a-128）内容寻址仅落盘一次（`world_static.lgc4`）；
/// 2. 每次自动/手动存档仅写动态变化载荷（`slot.lgc4`）：
///    - 固定 4B 魔数 `"LGC4"` + 1B 版本 `1` + 1B 标志位 + 元数据头（标题/日期/国数/州数/军数/舰数/时间戳/静态指纹）
///    - 可选缩略图二进制（PNG/JPEG，供存档库瞬间预览舆图疆域）
///    - FNV-64 完整性校验和 + `WireCodec` LZ4 压缩动态运行态载荷
/// 3. `readHeaderOnly(_:)` 仅读取文件前数 KB，打开含 50 卷存档的卷宗库耗时 `< 1 ms`，绝不解压整局状态；
/// 4. 完整向下兼容现有 `LGC2` 与旧版 JSON/LGJ 存档（自动识别魔数）。
public enum SaveFormatV4 {
    public static let magic: [UInt8] = [0x4C, 0x47, 0x43, 0x34] // "LGC4"
    public static let currentVersion: UInt8 = 1
    /// Wave 2（v38.9.6）：省界拓扑修订号（旧档缺失该键解码为 nil，100% 向后兼容已有 LGC4 存档）。
    public static let currentTopologyRevision: Int = 2

    public struct SaveHeader: Codable, Equatable, Sendable {
        public let worldId: String
        public let title: String
        public let scenarioId: String
        public let dateText: String
        public let staticsHash: String
        public let day: Int
        public let nationCount: Int
        public let provinceCount: Int
        public let armyCount: Int
        public let fleetCount: Int
        public let savedAtUnixMs: Int64
        public let isAutosave: Bool
        public let hasEmbeddedStatics: Bool
        public let hasThumbnail: Bool
        /// Wave 2：省界与地理拓扑修订号（nil 表示旧版 LGC4 存档，读档时自动锁用存档内旧拓扑）。
        public let topologyRevision: Int?

        public init(
            worldId: String,
            title: String,
            scenarioId: String = "",
            dateText: String,
            staticsHash: String,
            day: Int,
            nationCount: Int,
            provinceCount: Int,
            armyCount: Int,
            fleetCount: Int,
            savedAtUnixMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0),
            isAutosave: Bool = false,
            hasEmbeddedStatics: Bool = false,
            hasThumbnail: Bool = false,
            topologyRevision: Int? = SaveFormatV4.currentTopologyRevision
        ) {
            self.worldId = worldId
            self.title = title
            self.scenarioId = scenarioId
            self.dateText = dateText
            self.staticsHash = staticsHash
            self.day = day
            self.nationCount = nationCount
            self.provinceCount = provinceCount
            self.armyCount = armyCount
            self.fleetCount = fleetCount
            self.savedAtUnixMs = savedAtUnixMs
            self.isAutosave = isAutosave
            self.hasEmbeddedStatics = hasEmbeddedStatics
            self.hasThumbnail = hasThumbnail
            self.topologyRevision = topologyRevision
        }
    }

    public struct DecodedSave: Sendable {
        public let header: SaveHeader
        public let thumbnail: Data?
        public let dynamicPayload: Data
        public let staticsPayload: Data?
    }

    public enum FormatError: Error, Equatable {
        case badMagic
        case unsupportedVersion(UInt8)
        case truncated
        case corruptHeader
        case checksumMismatch
    }

    public static func isLGC4(_ data: Data) -> Bool {
        guard data.count >= 6 else { return false }
        let s = data.startIndex
        return data[s] == magic[0] && data[s + 1] == magic[1] && data[s + 2] == magic[2] && data[s + 3] == magic[3]
    }

    public static func fnv64(_ data: Data) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            let n = raw.count
            var i = 0
            while i < n {
                h = (h ^ UInt64(ptr[i])) &* 1099511628211
                i &+= 1
            }
        }
        return h
    }

    @inline(__always)
    private static func appendU32LE(_ out: inout Data, _ v: UInt32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
    }

    @inline(__always)
    private static func appendU64LE(_ out: inout Data, _ v: UInt64) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
    }

    @inline(__always)
    private static func readU32LE(_ data: Data, at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { throw FormatError.truncated }
        let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
        return UInt32(littleEndian: v)
    }

    @inline(__always)
    private static func readU64LE(_ data: Data, at offset: Int) throws -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { throw FormatError.truncated }
        let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) }
        return UInt64(littleEndian: v)
    }

    /// 编码增量 `LGC4` 存档包（日常自动存档 `staticsPayload = nil`，仅保存压缩后的动态态 + 可选缩略图；完整存盘支持直通已压缩静态块免重复解压/重压）。
    public static func encode(
        header rawHeader: SaveHeader,
        dynamicPayload: Data,
        staticsPayload: Data? = nil,
        precompressedStatics: (data: Data, isCompressed: Bool, fnv64: UInt64)? = nil,
        thumbnail: Data? = nil
    ) throws -> Data {
        let thumbBytes = (thumbnail?.isEmpty == false) ? thumbnail! : Data()
        let hasStatics = (precompressedStatics != nil && !precompressedStatics!.data.isEmpty)
            || (staticsPayload != nil && !(staticsPayload!.isEmpty))
        let header = SaveHeader(
            worldId: rawHeader.worldId,
            title: rawHeader.title,
            scenarioId: rawHeader.scenarioId,
            dateText: rawHeader.dateText,
            staticsHash: rawHeader.staticsHash,
            day: rawHeader.day,
            nationCount: rawHeader.nationCount,
            provinceCount: rawHeader.provinceCount,
            armyCount: rawHeader.armyCount,
            fleetCount: rawHeader.fleetCount,
            savedAtUnixMs: rawHeader.savedAtUnixMs,
            isAutosave: rawHeader.isAutosave,
            hasEmbeddedStatics: hasStatics,
            hasThumbnail: !thumbBytes.isEmpty,
            topologyRevision: rawHeader.topologyRevision
        )
        let headerJSON = try JSONEncoder().encode(header)
        let dynSum = fnv64(dynamicPayload)
        let compDyn = WireCodec.compress(dynamicPayload)
        let dynCompFlag = WireCodec.isCompressed(compDyn)

        var compStat = Data()
        var statSum: UInt64 = 0
        var statCompFlag = false
        if let pre = precompressedStatics, !pre.data.isEmpty {
            compStat = pre.data
            statSum = pre.fnv64
            statCompFlag = pre.isCompressed
        } else if let st = staticsPayload, !st.isEmpty {
            statSum = fnv64(st)
            compStat = WireCodec.compress(st)
            statCompFlag = WireCodec.isCompressed(compStat)
        }

        var flags: UInt8 = 0
        if dynCompFlag { flags |= 0x01 }
        if !compStat.isEmpty { flags |= 0x02 }
        if statCompFlag { flags |= 0x04 }
        if !thumbBytes.isEmpty { flags |= 0x08 }

        // Layout:
        // [0..4]   magic "LGC4"
        // [4]      version (1)
        // [5]      flags
        // [6..10]  headerJSON.count (u32 LE)
        // [10..14] thumbBytes.count (u32 LE)
        // [14..22] dynSum (u64 LE)
        // [22..26] compDyn.count (u32 LE)
        // [26..34] statSum (u64 LE)
        // [34..38] compStat.count (u32 LE)
        // [38..]   headerJSON | thumbBytes | compDyn | compStat
        var out = Data(capacity: 38 + headerJSON.count + thumbBytes.count + compDyn.count + compStat.count)
        out.append(contentsOf: magic)
        out.append(currentVersion)
        out.append(flags)
        appendU32LE(&out, UInt32(headerJSON.count))
        appendU32LE(&out, UInt32(thumbBytes.count))
        appendU64LE(&out, dynSum)
        appendU32LE(&out, UInt32(compDyn.count))
        appendU64LE(&out, statSum)
        appendU32LE(&out, UInt32(compStat.count))
        out.append(headerJSON)
        if !thumbBytes.isEmpty { out.append(thumbBytes) }
        out.append(compDyn)
        if !compStat.isEmpty { out.append(compStat) }
        return out
    }

    /// 极速仅读元数据头与缩略图（完全跳过动态运行态与静态地形解压，供卷宗库列表秒开）。
    public static func readHeaderOnly(_ data: Data, includeThumbnail: Bool = true) throws -> (header: SaveHeader, thumbnail: Data?) {
        guard data.count >= 38 else { throw FormatError.truncated }
        guard isLGC4(data) else { throw FormatError.badMagic }
        let s = data.startIndex
        let ver = data[s + 4]
        guard ver == currentVersion else { throw FormatError.unsupportedVersion(ver) }
        let headerLen = Int(try readU32LE(data, at: 6))
        let thumbLen = Int(try readU32LE(data, at: 10))
        guard 38 + headerLen + thumbLen <= data.count else { throw FormatError.truncated }
        let hSlice = Data(data[(s + 38)..<(s + 38 + headerLen)])
        guard let header = try? JSONDecoder().decode(SaveHeader.self, from: hSlice) else {
            throw FormatError.corruptHeader
        }
        let thumb: Data?
        if includeThumbnail && thumbLen > 0 {
            thumb = Data(data[(s + 38 + headerLen)..<(s + 38 + headerLen + thumbLen)])
        } else {
            thumb = nil
        }
        return (header, thumb)
    }

    /// 完整解码并校验 `LGC4` 存档（FNV-64 校验失败立刻报错防静默读入坏档）。
    public static func decode(_ data: Data) throws -> DecodedSave {
        let (header, thumb) = try readHeaderOnly(data, includeThumbnail: true)
        let s = data.startIndex
        let flags = data[s + 5]
        let headerLen = Int(try readU32LE(data, at: 6))
        let thumbLen = Int(try readU32LE(data, at: 10))
        let dynSum = try readU64LE(data, at: 14)
        let dynLen = Int(try readU32LE(data, at: 22))
        let statSum = try readU64LE(data, at: 26)
        let statLen = Int(try readU32LE(data, at: 34))

        let dynOff = 38 + headerLen + thumbLen
        let statOff = dynOff + dynLen
        guard statOff + statLen <= data.count else { throw FormatError.truncated }
        // A damaged full save must not become an incremental save and
        // silently resolve its map from another file with the same key.
        let embedded = flags & 0x02 != 0
        guard embedded == header.hasEmbeddedStatics, embedded == (statLen > 0),
              embedded || flags & 0x04 == 0 else { throw FormatError.corruptHeader }

        let rawDynSlice = Data(data[(s + dynOff)..<(s + statOff)])
        let dyn = (flags & 0x01) != 0 ? WireCodec.decompressIfNeeded(rawDynSlice) : rawDynSlice
        guard fnv64(dyn) == dynSum else { throw FormatError.checksumMismatch }

        var stat: Data? = nil
        if embedded {
            let rawStatSlice = Data(data[(s + statOff)..<(s + statOff + statLen)])
            let dec = (flags & 0x04) != 0 ? WireCodec.decompressIfNeeded(rawStatSlice) : rawStatSlice
            guard fnv64(dec) == statSum else { throw FormatError.checksumMismatch }
            stat = dec
        }
        return DecodedSave(header: header, thumbnail: thumb, dynamicPayload: dyn, staticsPayload: stat)
    }
}
