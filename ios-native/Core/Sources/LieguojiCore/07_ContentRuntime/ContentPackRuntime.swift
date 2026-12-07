import Foundation

/// v38.2.2：统一离线内容包运行时引擎（`LGCP` v1 二进制容器 + FIPS 180-4 SHA-256 校验 + 按需懒加载 + 玩家 Mod 覆写）。
/// - 官方历史事件包（`historical_events_v1.lgcp`）与历史名录包（`historical_roster_v1.lgcp`）从硬编码 Swift 源码迁出，
///   消除上万行巨型静态数组字面量，显著缩短 Xcode/Linux 编译时间并压低冷启动内存；
/// - 官方内容包与玩家工坊 Mod 包共享 100% 同一套 `.lgcp` 格式、SHA-256 完整性防篡改校验与运行时注册表。
public enum ContentPackRuntime {

    public static let magic: [UInt8] = [0x4C, 0x47, 0x43, 0x50] // "LGCP"
    public static let formatVersion: UInt16 = 1

    public enum LoadError: Error, Equatable, Sendable {
        case tooShort
        case invalidMagic
        case unsupportedVersion(UInt16)
        case truncatedPayload
        case checksumMismatch
        case decodeFailed(String)
        case packNotFound(String)
    }

    public struct PackHeader: Codable, Equatable, Sendable {
        public let version: UInt16
        public let flags: UInt16
        public let kind: String
        public let packId: String
        public let payloadBytes: Int
        public let uncompressedBytes: Int
        public let sha256Hex: String
    }

    public struct DecodedPack: Sendable {
        public let header: PackHeader
        public let jsonData: Data
    }

    public struct InstalledModInfo: Codable, Equatable, Sendable {
        public let packId: String
        public let kind: String
        public let sha256Hex: String
        public let itemCount: Int
    }

    public struct RuntimeStats: Codable, Equatable, Sendable {
        public let formatVersion: Int
        public let eventsLoaded: Bool
        public let coreEventCount: Int
        public let v23EventCount: Int
        public let rosterLoaded: Bool
        public let rosterScenarioCount: Int
        public let installedMods: [InstalledModInfo]
    }

    private struct OfficialEventsPayload: Codable {
        let packVersion: Int
        let packId: String
        let coreEvents: [HistoricalEvents.ExternalEventRule]
        let v23Events: [HistoricalEvents.ExternalEventRule]
    }

    private struct OfficialRosterPayload: Codable {
        let packVersion: Int
        let packId: String
        let scenarios: [String: [HistoricalNationRoster]]
    }

    private static let lock = NSLock()
    private static var customDirectories: [URL] = []
    private static var cachedEvents: (core: [HistoricalEvents.EventSpec], v23: [HistoricalEvents.EventSpec])? = nil
    private static var cachedRosters: [String: [HistoricalNationRoster]]? = nil
    private static var modRosterOverrides: [String: [HistoricalNationRoster]] = [:]
    private static var modCulturePacks: [String: CultureModPack] = [:]
    private static var installedModList: [InstalledModInfo] = []

    /// 注册额外的内容包目录（如 App 沙盒热更目录、玩家 Mod 目录或单元测试自定义目录）。
    public static func registerDirectory(_ dir: URL) {
        lock.lock()
        if !customDirectories.contains(dir) {
            customDirectories.insert(dir, at: 0)
        }
        lock.unlock()
    }

    /// 构造标准 `LGCP` v1 二进制内容包（自动附加 32 字节 FIPS 180-4 SHA-256 摘要，可选 `WireCodec` LZ4 压缩）。
    public static func encodePack(kind: String, packId: String, jsonData: Data, compress: Bool = false) -> Data {
        let kindBytes = Array(kind.utf8)
        let idBytes = Array(packId.utf8)
        var flags: UInt16 = 0
        let payload: Data
        if compress && jsonData.count >= 256 {
            let comp = WireCodec.compress(jsonData)
            if comp.count < jsonData.count {
                payload = comp
                flags |= 1
            } else {
                payload = jsonData
            }
        } else {
            payload = jsonData
        }

        var body = Data()
        body.reserveCapacity(24 + kindBytes.count + idBytes.count + payload.count + 32)
        body.append(contentsOf: magic)
        appendU16LE(&body, formatVersion)
        appendU16LE(&body, flags)
        appendU32LE(&body, UInt32(kindBytes.count))
        appendU32LE(&body, UInt32(idBytes.count))
        appendU32LE(&body, UInt32(payload.count))
        appendU32LE(&body, UInt32(jsonData.count))
        body.append(contentsOf: kindBytes)
        body.append(contentsOf: idBytes)
        body.append(payload)

        let bodyBytes = Array(body)
        let digest = GISPackLoader.sha256Bytes(bodyBytes)
        body.append(contentsOf: digest)
        return body
    }

    /// 解析并严格校对 `LGCP` v1 内容包（魔数、版本、边界与 32 字节 SHA-256，任意 1 bit 篡改即抛 `checksumMismatch`）。
    public static func decodePack(_ data: Data) throws -> DecodedPack {
        let bytes = Array(data)
        guard bytes.count >= 24 + 32 else { throw LoadError.tooShort }
        guard bytes[0] == magic[0], bytes[1] == magic[1], bytes[2] == magic[2], bytes[3] == magic[3] else {
            throw LoadError.invalidMagic
        }
        let version = readU16LE(bytes, 4)
        guard version == formatVersion else { throw LoadError.unsupportedVersion(version) }
        let flags = readU16LE(bytes, 6)
        let kindLen = Int(readU32LE(bytes, 8))
        let idLen = Int(readU32LE(bytes, 12))
        let payloadLen = Int(readU32LE(bytes, 16))
        let uncompressedLen = Int(readU32LE(bytes, 20))
        let expectedTotal = 24 + kindLen + idLen + payloadLen + 32
        guard kindLen > 0, idLen > 0, payloadLen >= 0, bytes.count == expectedTotal else {
            throw LoadError.truncatedPayload
        }

        let bodyEnd = bytes.count - 32
        let computed = GISPackLoader.sha256Bytes(bytes, count: bodyEnd)
        for i in 0..<32 {
            if computed[i] != bytes[bodyEnd + i] {
                throw LoadError.checksumMismatch
            }
        }
        let hex = computed.map { String(format: "%02x", $0) }.joined()

        var off = 24
        guard let kind = String(bytes: bytes[off..<(off + kindLen)], encoding: .utf8) else {
            throw LoadError.decodeFailed("非法 kind UTF-8")
        }
        off += kindLen
        guard let packId = String(bytes: bytes[off..<(off + idLen)], encoding: .utf8) else {
            throw LoadError.decodeFailed("非法 packId UTF-8")
        }
        off += idLen
        let rawPayload = Data(bytes[off..<(off + payloadLen)])
        let jsonData = (flags & 1) != 0 ? WireCodec.decompressIfNeeded(rawPayload) : rawPayload

        let header = PackHeader(
            version: version,
            flags: flags,
            kind: kind,
            packId: packId,
            payloadBytes: payloadLen,
            uncompressedBytes: uncompressedLen,
            sha256Hex: hex
        )
        return DecodedPack(header: header, jsonData: jsonData)
    }

    /// 多路径自动寻址内容包文件（覆盖自定义目录、Docker 环境变量、`Bundle.module`、`Bundle.main`、可执行文件邻接目录与源码树回退）。
    public static func resolvePackURL(named fileName: String) -> URL? {
        let fm = FileManager.default
        lock.lock()
        let dirs = customDirectories
        lock.unlock()

        for d in dirs {
            let cand = d.appendingPathComponent(fileName)
            if fm.fileExists(atPath: cand.path) { return cand }
        }
        if let envDir = ProcessInfo.processInfo.environment["LGJ_CONTENT_PACKS_DIR"], !envDir.isEmpty {
            let cand = URL(fileURLWithPath: envDir, isDirectory: true).appendingPathComponent(fileName)
            if fm.fileExists(atPath: cand.path) { return cand }
        }

        let stem = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension

        #if SWIFT_PACKAGE
        if let resRoot = Bundle.module.resourceURL {
            for rel in ["ContentPacks", "Resources/ContentPacks", ""] {
                let cand = rel.isEmpty
                    ? resRoot.appendingPathComponent(fileName)
                    : resRoot.appendingPathComponent(rel, isDirectory: true).appendingPathComponent(fileName)
                if fm.fileExists(atPath: cand.path) { return cand }
            }
        }
        if let u = Bundle.module.url(forResource: stem, withExtension: ext, subdirectory: "ContentPacks")
            ?? Bundle.module.url(forResource: stem, withExtension: ext) {
            return u
        }
        #endif

        if let u = Bundle.main.url(forResource: stem, withExtension: ext, subdirectory: "ContentPacks")
            ?? Bundle.main.url(forResource: stem, withExtension: ext) {
            return u
        }

        if let arg0 = ProcessInfo.processInfo.arguments.first {
            let execDir = URL(fileURLWithPath: arg0).deletingLastPathComponent()
            for rel in ["ContentPacks", "../ContentPacks", "Resources/ContentPacks", "../Resources/ContentPacks"] {
                let cand = execDir.appendingPathComponent(rel, isDirectory: true).appendingPathComponent(fileName)
                if fm.fileExists(atPath: cand.path) { return cand }
            }
        }

        // 开发/源码树直接回退路径（从 07_ContentRuntime/ContentPackRuntime.swift 向上回溯）
        let srcDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent() // 07_ContentRuntime
        let coreDir = srcDir.deletingLastPathComponent() // LieguojiCore
        let iosNativeDir = coreDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() // ios-native
        for base in [
            coreDir.appendingPathComponent("Resources/ContentPacks", isDirectory: true),
            iosNativeDir.appendingPathComponent("Resources/ContentPacks", isDirectory: true),
        ] {
            let cand = base.appendingPathComponent(fileName)
            if fm.fileExists(atPath: cand.path) { return cand }
        }
        return nil
    }

    // MARK: - 官方内容包按需懒加载器（线程安全、一次解包常驻复用）

    /// 按需懒加载官方历史事件包（`historical_events_v1.lgcp`：435 条核心/扩充事件 + 40 条 V23 史诗剧本事件）。
    public static func loadOfficialEventsPack() -> (core: [HistoricalEvents.EventSpec], v23: [HistoricalEvents.EventSpec]) {
        lock.lock()
        if let hit = cachedEvents {
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let url = resolvePackURL(named: "historical_events_v1.lgcp"),
              let raw = try? Data(contentsOf: url),
              let pack = try? decodePack(raw),
              pack.header.kind == "events",
              let payload = try? JSONDecoder().decode(OfficialEventsPayload.self, from: pack.jsonData) else {
            return ([], [])
        }
        let result = (
            core: payload.coreEvents.map { $0.toEventSpec() },
            v23: payload.v23Events.map { $0.toEventSpec() }
        )
        lock.lock()
        if cachedEvents == nil { cachedEvents = result }
        let out = cachedEvents!
        lock.unlock()
        return out
    }

    /// 按需懒加载官方历史人物与国力名录包（`historical_roster_v1.lgcp`：全部 12 部剧本 183 国真实名录 + 玩家 Mod 覆写合并）。
    public static func loadOfficialRosterPack() -> [String: [HistoricalNationRoster]] {
        lock.lock()
        let baseHit = cachedRosters
        let mods = modRosterOverrides
        lock.unlock()

        let base: [String: [HistoricalNationRoster]]
        if let baseHit {
            base = baseHit
        } else if let url = resolvePackURL(named: "historical_roster_v1.lgcp"),
                  let raw = try? Data(contentsOf: url),
                  let pack = try? decodePack(raw),
                  pack.header.kind == "roster",
                  let payload = try? JSONDecoder().decode(OfficialRosterPayload.self, from: pack.jsonData) {
            lock.lock()
            if cachedRosters == nil { cachedRosters = payload.scenarios }
            base = cachedRosters!
            lock.unlock()
        } else {
            base = [:]
        }

        if mods.isEmpty { return base }
        var merged = base
        for (k, v) in mods { merged[k] = v }
        return merged
    }

    // MARK: - 统一玩家 Mod `.lgcp` 内容包安装器

    /// 原子校验并安装玩家或云端下发的 `.lgcp` 内容包（支持 `events` / `roster` / `scenarios` 三类统一 Mod 生态）。
    @discardableResult
    public static func installModPack(_ data: Data) -> (ok: Bool, reason: String, info: InstalledModInfo?) {
        let decoded: DecodedPack
        do {
            decoded = try decodePack(data)
        } catch {
            return (false, "内容包校验失败：\(error)", nil)
        }

        switch decoded.header.kind {
        case "events":
            let res = HistoricalEvents.loadExternalEventPack(jsonData: decoded.jsonData)
            guard res.ok else { return (false, res.reason, nil) }
            let info = InstalledModInfo(
                packId: decoded.header.packId,
                kind: "events",
                sha256Hex: decoded.header.sha256Hex,
                itemCount: res.loadedCount
            )
            recordInstalledMod(info)
            return (true, res.reason, info)

        case "roster":
            guard let payload = try? JSONDecoder().decode(OfficialRosterPayload.self, from: decoded.jsonData),
                  !payload.scenarios.isEmpty else {
                return (false, "名录内容包 JSON 解析失败或内容为空。", nil)
            }
            lock.lock()
            for (scId, list) in payload.scenarios {
                modRosterOverrides[scId] = list
            }
            lock.unlock()
            let totalNations = payload.scenarios.values.reduce(0) { $0 + $1.count }
            let info = InstalledModInfo(
                packId: decoded.header.packId,
                kind: "roster",
                sha256Hex: decoded.header.sha256Hex,
                itemCount: totalNations
            )
            recordInstalledMod(info)
            return (true, "已载入历史名录内容包「\(decoded.header.packId)」（\(payload.scenarios.count) 部剧本 / \(totalNations) 国）。", info)

        case "scenarios":
            let res = HistoricalScenarios.loadExternalScenarioPack(jsonData: decoded.jsonData)
            guard res.ok else { return (false, res.reason, nil) }
            let info = InstalledModInfo(
                packId: decoded.header.packId,
                kind: "scenarios",
                sha256Hex: decoded.header.sha256Hex,
                itemCount: res.loadedCount
            )
            recordInstalledMod(info)
            return (true, res.reason, info)

        case CultureModPack.lgcpKind:
            guard let pack = try? JSONDecoder().decode(CultureModPack.self, from: decoded.jsonData),
                  !pack.packId.isEmpty else {
                return (false, "文化命名包 JSON 解析失败或缺少 packId。", nil)
            }
            lock.lock()
            modCulturePacks[pack.packId] = pack
            lock.unlock()
            let items = pack.nationNames.count + pack.surnames.count + pack.cityNames.count + pack.customUnits.count + pack.customSpirits.count
            let info = InstalledModInfo(
                packId: pack.packId,
                kind: CultureModPack.lgcpKind,
                sha256Hex: decoded.header.sha256Hex,
                itemCount: items
            )
            recordInstalledMod(info)
            return (true, "已载入文化命名包「\(pack.title)」（含 \(items) 项词条/编制）。", info)

        default:
            return (false, "暂不支持的内容包类型：\(decoded.header.kind)", nil)
        }
    }

    private static func recordInstalledMod(_ info: InstalledModInfo) {
        lock.lock()
        installedModList.removeAll { $0.packId == info.packId && $0.kind == info.kind }
        installedModList.append(info)
        lock.unlock()
    }

    public static func installedCulturePacks() -> [CultureModPack] {
        lock.lock()
        let list = modCulturePacks.keys.sorted().compactMap { modCulturePacks[$0] }
        lock.unlock()
        return list
    }

    public static func resetModPacks() {
        lock.lock()
        modRosterOverrides.removeAll()
        modCulturePacks.removeAll()
        installedModList.removeAll()
        lock.unlock()
        HistoricalEvents.resetExternalEvents()
        HistoricalScenarios.resetExternalScenarios()
    }

    public static func stats() -> RuntimeStats {
        lock.lock()
        let ev = cachedEvents
        let rs = cachedRosters
        let mods = installedModList
        lock.unlock()
        return RuntimeStats(
            formatVersion: Int(formatVersion),
            eventsLoaded: ev != nil,
            coreEventCount: ev?.core.count ?? 0,
            v23EventCount: ev?.v23.count ?? 0,
            rosterLoaded: rs != nil,
            rosterScenarioCount: rs?.count ?? 0,
            installedMods: mods
        )
    }

    // MARK: - Little-Endian Binary Helpers

    @inline(__always)
    private static func appendU16LE(_ data: inout Data, _ v: UInt16) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
    }

    @inline(__always)
    private static func appendU32LE(_ data: inout Data, _ v: UInt32) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 24) & 0xFF))
    }

    @inline(__always)
    private static func readU16LE(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    @inline(__always)
    private static func readU32LE(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }
}
