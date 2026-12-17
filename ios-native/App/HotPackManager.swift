import Foundation
import CryptoKit
import SwiftUI
import LieguojiCore

// MARK: - 游戏内免换包热更新资源引擎（SHA256 精确差分 · 4 路并发断点续传 · 实时热加载生效）

struct HotPackModule: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let detail: String
    let bytes: Int64
    let fileCount: Int

    var sizeText: String { HotPackManager.formatBytes(bytes) }
}

struct HotPackFile: Codable, Equatable, Sendable {
    let path: String
    let module: String
    let size: Int64
    let sha256: String
    let cdnUrls: [String]?
}

private struct HotPackValidationFailure: Error {
    let file: HotPackFile
}

struct HotPackManifest: Codable, Equatable, Sendable {
    let ok: Bool
    let packVersion: Int
    let releaseTag: String
    let summary: String
    let totalBytes: Int64
    let updatedAt: Double
    let modules: [HotPackModule]
    let files: [HotPackFile]
    /// Wave 2 预留：热更包最低 App 版本与数据结构版本（v7 缺省为 nil，向前兼容）。
    var minAppVersion: String? = nil
    var schemaVersion: Int? = nil
}

/// 可热更精选剧本模型（服务器随时下发新剧本，免换包直接出现在「新世界 › 精选剧本」）
struct HotScenarioPreset: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let note: String
    let seal: String
    let symbol: String
    let template: String
    let nations: Int
    let provinces: Int
    let relations: String
    let cultures: [String]
}

struct HotLoreEntry: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let category: String
    let title: String
    let body: String
}

@MainActor final class HotPackManager: ObservableObject {
    static let shared = HotPackManager()

    /// Wave 2（v38.9.5）：当前客户端支持的最高热更包数据结构版本（v7 缺省为 nil 视为 1，v8 预留为 2）。
    nonisolated static let maxSupportedSchemaVersion = 2

    /// 校验远端热更清单的 `schemaVersion` 与 `minAppVersion`，阻止不兼容的高版本热更包覆盖旧客户端。
    nonisolated static func isManifestCompatible(_ manifest: HotPackManifest) -> Bool {
        if let schema = manifest.schemaVersion, schema > maxSupportedSchemaVersion {
            return false
        }
        if let minVer = manifest.minAppVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !minVer.isEmpty {
            let cur = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
            if compareSemver(cur, minVer) < 0 {
                return false
            }
        }
        return true
    }

    nonisolated private static func compareSemver(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va < vb ? -1 : 1 }
        }
        return 0
    }

    /// 持久化热更资源目录（位于 Application Support/LieguojiHotPack，系统永不自动清理，并自动标记不纳入 iCloud 备份）
    nonisolated static var rootURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("LieguojiHotPack", isDirectory: true)
    }

    nonisolated private static func excludeRootFromBackup() {
        var dir = rootURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
    }

    nonisolated private static func availableDiskSpaceBytes() -> Int64? {
        let probe = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        if let vals = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let avail = vals.volumeAvailableCapacityForImportantUsage {
            return avail
        }
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: probe.path),
           let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value {
            return free
        }
        return nil
    }

    /// 经广州实测验证的中国大陆高速镜像池（已剔除 HTTP 403 失效 Cloudflare 节点，最快节点优先）
    nonisolated static let cdnMirrors: [(name: String, baseURL: String)] = [
        ("国内极速 CDN", "https://cdn.gh-proxy.org/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main"),
        ("香港极速专线", "https://hk.gh-proxy.org/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main"),
        ("腾讯云 EdgeOne 专线", "https://edgeone.gh-proxy.com/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main"),
        ("国内高速主线 A", "https://gh-proxy.com/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main"),
        ("国内高速主线 B", "https://gh-proxy.org/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main"),
        ("Gcore 全球加速", "https://gcore.jsdelivr.net/gh/Ethanhui6/lieguoji-web@main"),
    ]

    /// 优先查找已热更落地的最新资源文件，不存在时自动回落至安装包 Bundle，实现全量资源免换包热更。
    nonisolated static func resourceURL(name: String, ext: String, subdirectory: String) -> URL? {
        let fileName = ext.isEmpty ? name : "\(name).\(ext)"
        let candidate = rootURL.appendingPathComponent(subdirectory, isDirectory: true).appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        return Bundle.main.url(forResource: name, withExtension: ext, subdirectory: subdirectory)
    }

    /// 查找已通过 228MB Hotpack v5 下载落地的真实地理与五千年史典目录（支持 `HistoricalAtlas/` 与分模块目录）。
    nonisolated static func downloadedAtlasDirectoryURL() -> URL? {
        let fm = FileManager.default
        let candidates = [
            rootURL.appendingPathComponent("HistoricalAtlas", isDirectory: true),
            rootURL.appendingPathComponent("gis-basemaps-10m", isDirectory: true),
            rootURL.appendingPathComponent("gis-historical-45eras", isDirectory: true),
        ]
        for dir in candidates {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { continue }
            if fm.fileExists(atPath: dir.appendingPathComponent("basemaps.bin").path)
                || fm.fileExists(atPath: dir.appendingPathComponent("scenarios_gis.bin").path)
                || fm.fileExists(atPath: dir.appendingPathComponent("atlas_core_v2.lgg2").path)
                || fm.fileExists(atPath: dir.appendingPathComponent("admin_atlas_v1.lga1").path)
                || fm.fileExists(atPath: dir.appendingPathComponent("cities_zh.json").path) {
                return dir
            }
        }
        return nil
    }

    /// Wave 2（v38.9.6）：优先检查高版本安全热更图集（仅当已安装的 schemaVersion >= 2 且通过完整性校验时覆盖内置包），
    /// 旧版 v5/v7 残留目录继续由内置 20K 权威 GIS 图集兜底保护，60K/120K 仍由 `HDMeshes/` 自动叠加生效。
    nonisolated static func bestAtlasDirectoryURL() -> URL? {
        let installedSchema = UserDefaults.standard.integer(forKey: "hotpack.installedSchemaVersion")
        if installedSchema >= 2, let downloaded = downloadedAtlasDirectoryURL() {
            return downloaded
        }
        if let bundled = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil) {
            return bundled
        }
        return downloadedAtlasDirectoryURL()
    }

    nonisolated private static let gisFingerprintCache = GISAtlasFingerprintCache()

    /// 使用已安装清单摘要和档位对应的文件元数据区分底图
    ///（核对文件大小与修改时间，覆盖 `basemaps.bin`/`scenarios_gis.bin`/`ne10m_hydro.bin`/`atlas_core_v2.lgg2`/`admin_atlas_v1.lga1` 与 60K/120K 网格包；
    /// 列表刷新零重复 stat，热更激活/回退/卸载或切档时统一失效），供 `HistoricalThumbnailCache` 与 `ScenarioSnapshotCache` 共用。
    nonisolated static func activeGISFingerprint(for tier: MapResolutionTier) -> String {
        gisFingerprintCache.fingerprint(forTierRaw: tier.rawValue) { hashes in
            let hdDir = rootURL.appendingPathComponent("HDMeshes", isDirectory: true)
            let atlas = bestAtlasDirectoryURL()
            let packVer = UserDefaults.standard.integer(forKey: "hotpack.installedVersion")
            let schemaVer = UserDefaults.standard.integer(forKey: "hotpack.installedSchemaVersion")
            return GISAtlasFingerprint.compute(
                atlasDirectory: atlas,
                hdMeshDirectory: hdDir,
                tierRaw: tier.rawValue,
                packVersion: packVer,
                schemaVersion: schemaVer,
                installedHashes: hashes
            )
        }
    }

    /// 热更激活或网格档位变更时失效轻量 GIS 指纹缓存，并通知主线程视图刷新缩略图键。
    nonisolated static func invalidateGISFingerprintCache(notifyUI: Bool = true) {
        gisFingerprintCache.invalidate()
        if notifyUI {
            Task { @MainActor in
                HotPackManager.shared.gisIdentityRevision &+= 1
            }
        }
    }

    nonisolated private static func atomicWrite(_ data: Data, to dst: URL) throws {
        let fm = FileManager.default
        let dir = dst.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".\(dst.lastPathComponent).tmp.\(UUID().uuidString)")
        do {
            try data.write(to: tmp, options: .atomic)
            if fm.fileExists(atPath: dst.path) {
                _ = try fm.replaceItemAt(dst, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: dst)
            }
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    // 安装记录随完整的资源树一起切换，UserDefaults 仅保留给既有资源加载器读取的镜像。
    private var currentMount: HotPackTransaction.Mount {
        let defaults = UserDefaults.standard
        let prefix = "hotpack.moduleVersion."
        var modules: [String: Int] = [:]
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            modules[String(key.dropFirst(prefix.count))] = defaults.integer(forKey: key)
        }
        return .init(version: installedVersion, tag: installedTag, total: installedTotalBytes,
                     schema: defaults.integer(forKey: "hotpack.installedSchemaVersion"), modules: modules)
    }

    private func loadMount() {
        guard let state = HotPackTransaction.mounted(Self.rootURL) else { return }
        installedVersion = state.version
        installedTag = state.tag
        installedTotalBytes = state.total
        let defaults = UserDefaults.standard
        defaults.set(state.version, forKey: "hotpack.installedVersion")
        defaults.set(state.tag, forKey: "hotpack.installedTag")
        defaults.set(state.total, forKey: "hotpack.installedBytes")
        defaults.set(state.schema, forKey: "hotpack.installedSchemaVersion")
        let prefix = "hotpack.moduleVersion."
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            if state.modules[String(key.dropFirst(prefix.count))] == nil { defaults.removeObject(forKey: key) }
        }
        for (id, version) in state.modules { defaults.set(version, forKey: prefix + id) }
    }

    private func reloadInstallation() {
        loadMount()
        loadInstalledIndex()
        Self.gisFingerprintCache.invalidate()
        if let manifest {
            pendingFiles = manifest.files.filter { file in
                installedHashes[file.path] != file.sha256 ||
                HotPackTransaction.length(Self.rootURL.appendingPathComponent(file.path)) != file.size
            }
            pendingBytes = pendingFiles.reduce(0) { $0 + $1.size }
        }
        reloadHotContent()
    }

    private func persistMount() {
        if let data = try? JSONEncoder().encode(currentMount) {
            try? data.write(to: Self.rootURL.appendingPathComponent(HotPackTransaction.metadata), options: .atomic)
        }
    }

    var canRollbackHotUpdate: Bool { HotPackTransaction.hasBackup(Self.rootURL) }

    @discardableResult
    func rollbackLastHotUpdate(inGame: Bool) async -> Bool {
        guard !inGame, !checking, !updating, canRollbackHotUpdate else { return false }
        updating = true
        defer { updating = false }
        errorMessage = nil
        do {
            try await Task.detached(priority: .utility) {
                try HotPackTransaction.restore(root: Self.rootURL, protectedTier: NativeHost.selectedResolutionTier.rawValue) { url, expected in
                    Self.sha256OfFile(at: url) == expected
                }
            }.value
            forgetPlan(resetProgress: true)
            reloadInstallation()
            statusMessage = "已恢复上一批资源与安装记录，新增资源已撤回。"
            return true
        } catch HotPackTransaction.Failure.interrupted {
            errorMessage = "这批资源包含当前地图。请先把地图精度切到 20K，再恢复。"
            return false
        } catch {
            errorMessage = "回退副本不完整或暂时无法切换，已保留当前资源。"
            return false
        }
    }

    func tierProtection(_ item: StorageInventory.Entry, inGame: Bool) -> String? {
        if inGame { return "对局中保护所有精度，请退回标题页后操作。" }
        if updating || checking { return "正在检查或安装资源，请稍后再试。" }
        let tier = String(item.id.dropFirst("mesh:".count))
        let paths = HotPackTransaction.tierPaths(tier)
        if NativeHost.selectedResolutionTier.rawValue.lowercased() == tier.lowercased() {
            return "当前精度正在使用。请先在新世界选择其他地图精度。"
        }
        if paths.isEmpty || item.section != .maps || item.shared > 0 || !item.references.isEmpty ||
            Set(item.files.map { String($0.path.dropFirst("资源/".count)) }) != paths ||
            !paths.allSatisfy({ installedHashes[$0] != nil }) {
            return "有共享文件、未知内容或安装记录不完整，已保护。"
        }
        return nil
    }

    func removeTier(_ item: StorageInventory.Entry, inGame: Bool) async -> Bool {
        guard tierProtection(item, inGame: inGame) == nil else { return false }
        let tier = String(item.id.dropFirst("mesh:".count))
        let hashes = installedHashes
        var reduced = currentMount
        reduced.modules.removeValue(forKey: "hd-meshes")
        reduced.total = max(0, reduced.total - item.files.reduce(0) { $0 + $1.size })
        let mount = reduced
        updating = true
        defer { updating = false }
        errorMessage = nil
        do {
            try await Task.detached(priority: .utility) {
                let root = Self.rootURL
                for file in item.files {
                    let path = String(file.path.dropFirst("资源/".count))
                    guard let digest = hashes[path], file.url.standardizedFileURL == root.appendingPathComponent(path).standardizedFileURL,
                          Self.sha256OfFile(at: file.url) == digest else { throw HotPackTransaction.Failure.invalidResource }
                }
                try HotPackTransaction.removeTier(root: root, tier: tier, hashes: hashes, mount: mount) {
                    NativeHost.selectedResolutionTier.rawValue.lowercased() != tier.lowercased() &&
                    item.files.allSatisfy { StorageInventory.inspect($0.url, path: $0.path) == $0 }
                }
            }.value
            forgetPlan(resetProgress: true)
            reloadInstallation()
            statusMessage = "\(tier) 高清地图已卸载，需要时可以重新获取。"
            return true
        } catch {
            errorMessage = "地图文件或使用状态发生变化，未卸载。请重新扫描。"
            return false
        }
    }

    nonisolated private static func atomicMoveTemp(_ tmp: URL, to dst: URL) throws {
        let fm = FileManager.default
        let dir = dst.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: dst.path) {
            _ = try fm.replaceItemAt(dst, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: dst)
        }
    }

    /// 流式分块计算磁盘文件 SHA256（256 KB 缓冲，228MB 大包校验零内存尖峰）。
    nonisolated private static func sha256OfFile(at url: URL) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data
            do {
                guard let read = try fh.read(upToCount: 262_144), !read.isEmpty else { break }
                chunk = read
            } catch {
                return nil
            }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 大文件流式随机偏移落盘句柄（支持 `.part` 真实断点续传写入，内存占用恒定 < 10 MB）。
    private final class StreamingDiskWriter: @unchecked Sendable {
        private let lock = NSLock()
        private var handle: FileHandle?
        private var closed = false

        init(fileURL: URL, totalSize: Int64, resume: Bool = false) throws {
            let fm = FileManager.default
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if resume,
               fm.fileExists(atPath: fileURL.path),
               let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
               let curSize = (attrs[.size] as? NSNumber)?.int64Value,
               curSize == totalSize {
                self.handle = try FileHandle(forUpdating: fileURL)
                return
            }
            if fm.fileExists(atPath: fileURL.path) { try fm.removeItem(at: fileURL) }
            guard fm.createFile(atPath: fileURL.path, contents: nil) else {
                throw NSError(domain: "HotPackManager.DiskWriter", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法创建热更临时文件"])
            }
            let fh = try FileHandle(forWritingTo: fileURL)
            do {
                try fh.truncate(atOffset: UInt64(max(0, totalSize)))
            } catch {
                try? fh.close()
                try? fm.removeItem(at: fileURL)
                throw error
            }
            self.handle = fh
        }

        deinit { close() }

        func write(_ data: Data, at offset: Int64) throws {
            lock.lock()
            defer { lock.unlock() }
            guard !closed, let fh = handle else {
                throw NSError(domain: "HotPackManager.DiskWriter", code: 2, userInfo: [NSLocalizedDescriptionKey: "热更临时句柄已关闭"])
            }
            try fh.seek(toOffset: UInt64(offset))
            try fh.write(contentsOf: data)
        }

        func close() {
            lock.lock()
            defer { lock.unlock() }
            guard !closed else { return }
            closed = true
            if let fh = handle {
                try? fh.synchronize()
                try? fh.close()
                handle = nil
            }
        }
    }

    nonisolated private static func cleanupOrphanTempFiles() {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: rootURL, includingPropertiesForKeys: nil) else { return }
        for case let fileURL as URL in enumerator {
            if fileURL.lastPathComponent.contains(".tmp.") {
                try? fm.removeItem(at: fileURL)
            }
        }
    }

    private final class OnDemandFlightBox: @unchecked Sendable {
        private let lock = NSLock()
        private var inflight: [String: Task<URL?, Never>] = [:]
        private let session: URLSession = {
            let cfg = URLSessionConfiguration.default
            cfg.httpMaximumConnectionsPerHost = 12
            cfg.timeoutIntervalForRequest = 14
            // v17.1.1：收紧单分片总资源超时（120s -> 35s），防止末尾单个 1MB 分片在慢节点长时间挂死在 99%！
            cfg.timeoutIntervalForResource = 35
            return URLSession(configuration: cfg)
        }()

        deinit {
            lock.lock()
            let tasks = Array(inflight.values)
            inflight.removeAll()
            lock.unlock()
            for t in tasks { t.cancel() }
            session.invalidateAndCancel()
        }

        func fetch(path: String) async -> URL? {
            guard HotPackTransaction.valid(path) else { return nil }
            let dst = HotPackManager.rootURL.appendingPathComponent(path)
            if let size = HotPackTransaction.length(dst), size > 0 { return dst }

            let task: Task<URL?, Never> = {
                lock.lock()
                defer { lock.unlock() }
                if let existing = inflight[path] { return existing }
                let s = session
                let t = Task<URL?, Never> { [weak self] in
                    defer {
                        self?.lock.lock()
                        self?.inflight.removeValue(forKey: path)
                        self?.lock.unlock()
                    }
                    let encoded = path
                        .split(separator: "/")
                        .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
                        .joined(separator: "/")
                    var candidates: [URL] = []
                    let parts = path.split(separator: "/", maxSplits: 1)
                    if parts.count == 2 {
                        let top = String(parts[0])
                        let rest = String(parts[1])
                        // v12.0.0：历史事件画卷与名将肖像支持零热更联网按需自动缓存！
                        // 1) 优先直拉广州行宫 18KB 极速压缩版 JPEG（国内 <150ms 秒出图）；
                        // 2) 兜底自动回退至 GitHub Release hotpack-v7 五路满速 CDN 镜像（EventScrolls__*.png）。
                        if top == "EventScrolls" || top == "GeneralPortraits" {
                            if let originFast = URL(string: "\(OnlinePlatform.apiBase)/api/v1/hotpack/file/\(encoded)") {
                                candidates.append(originFast)
                            }
                            let stem = (rest as NSString).deletingPathExtension
                            let flatAsset = "\(top)__\(stem).png"
                            let flatEnc = flatAsset.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? flatAsset
                            let releaseBase = "https://github.com/Ethanhui6/lieguoji-web/releases/download/hotpack-v7/\(flatEnc)"
                            for prefix in [
                                "https://cdn.gh-proxy.org/",
                                "https://edgeone.gh-proxy.com/",
                                "https://gh-proxy.com/",
                                "https://gh-proxy.org/",
                                ""
                            ] {
                                if let u = URL(string: "\(prefix)\(releaseBase)") {
                                    candidates.append(u)
                                }
                            }
                        } else {
                            let ghPath: String? = ["Music", "Art", "Video", "Engine", "Catalog", "World"].contains(top)
                                ? "ios-native/Resources/\(top)/\(rest)"
                                : (top == "Content" ? "server-deploy/platform/hotpack-content/\(rest)" : nil)
                            if let ghPath {
                                let ghEnc = ghPath
                                    .split(separator: "/")
                                    .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
                                    .joined(separator: "/")
                                for mirror in HotPackManager.cdnMirrors {
                                    let cleanPrefix = mirror.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                                    if let u = URL(string: "\(cleanPrefix)/\(ghEnc)") {
                                        candidates.append(u)
                                    }
                                }
                            }
                        }
                    }
                    if let origin = URL(string: "\(OnlinePlatform.apiBase)/api/v1/hotpack/file/\(encoded)"),
                       !candidates.contains(origin) {
                        candidates.append(origin)
                    }
                    for url in candidates {
                        if Task.isCancelled { return nil }
                        let isOrigin = EndpointDirectory.isOriginEndpoint(url.absoluteString)
                        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: isOrigin ? 25 : 10)
                        req.setValue("gzip", forHTTPHeaderField: "Accept-Encoding")
                        if let (data, resp) = try? await s.data(for: req),
                           let http = resp as? HTTPURLResponse,
                           http.statusCode == 200,
                           !data.isEmpty {
                            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                            if ct.contains("text/html") { continue }
                            if Task.isCancelled { return nil }
                            do {
                                return try HotPackTransaction.fillIfAbsent(data, root: HotPackManager.rootURL, path: path)
                            } catch {
                                return nil
                            }
                        }
                    }
                    return nil
                }
                inflight[path] = t
                return t
            }()
            return await task.value
        }
    }

    private final class HotTaskBox: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<Void, Never>?

        func replace(_ newTask: Task<Void, Never>?) {
            lock.lock()
            let old = task
            task = newTask
            lock.unlock()
            old?.cancel()
        }

        func cancel() {
            replace(nil)
        }
    }

    nonisolated private static let onDemandBox = OnDemandFlightBox()

    /// 云端按需静默拉取并永久缓存资源（用于瘦身后移至云端的原声音乐、54 卷传报画幅与旧版引擎），并发自动去重。
    nonisolated static func fetchOnDemand(path: String) async -> URL? {
        await onDemandBox.fetch(path: path)
    }

    @Published private(set) var manifest: HotPackManifest?
    @Published private(set) var installedVersion: Int = UserDefaults.standard.integer(forKey: "hotpack.installedVersion")
    @Published private(set) var installedTag: String = UserDefaults.standard.string(forKey: "hotpack.installedTag") ?? ""
    @Published private(set) var installedTotalBytes: Int64 = Int64(UserDefaults.standard.integer(forKey: "hotpack.installedBytes"))

    @Published private(set) var pendingFiles: [HotPackFile] = []
    @Published private(set) var pendingBytes: Int64 = 0
    /// 玩家可按模块自由勾选下载（默认全选 228MB+ 全量 GIS 与典藏模块，亦可单独挑选地貌/45纪元国界/7,342城百科）。
    @Published var selectedModuleIds: Set<String> = []
    @Published private(set) var checking = false
    @Published private(set) var updating = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var downloadedBytes: Int64 = 0
    @Published private(set) var transferBytes: Int64 = 0
    @Published private(set) var savedBytes: Int64 = 0
    @Published private(set) var isPausing = false
    @Published private(set) var isInstalling = false
    @Published private(set) var hasBackgroundTransfer = false
    @Published private(set) var speedBytesPerSec: Double = 0
    @Published private(set) var activeCDNName: String = ""
    @Published private(set) var rankedFastMirrors: [String] = []
    @Published private(set) var currentModuleName: String = ""
    @Published private(set) var statusMessage: String = ""
    @Published private(set) var errorMessage: String?
    @Published var showHotUpdateSheet = false

    /// 实时热加载生效的内容集合（免重装立即生效）
    @Published private(set) var extraScenarios: [HotScenarioPreset] = []
    @Published private(set) var extraMottos: [String] = []
    @Published private(set) var loreEntries: [HotLoreEntry] = []

    /// 已生效资产实时自检项（实测磁盘与内存/GPU 挂载状态，杜绝“更新完像没生效”的黑盒感）
    struct ActiveAssetCheck: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let detail: String
        let active: Bool
        let sizeBytes: Int64
    }
    @Published private(set) var activeAssetReport: [ActiveAssetCheck] = []
    @Published private(set) var mountedActiveBytes: Int64 = 0
    /// GIS 图集/热更包变更版本号，驱动历史剧本浏览页在热更生效或档位变动后自动刷新预览键。
    @Published private(set) var gisIdentityRevision: UInt64 = 0
    @Published private(set) var isMountingGIS = false
    private var gisMountRevision: UInt64 = 0
    private let gisMountQueue = DispatchQueue(label: "app.lieguoji.gis-mount", qos: .userInitiated)

    private func invalidateGISIdentity() {
        Self.gisFingerprintCache.invalidate(installedHashes: installedHashes)
        gisIdentityRevision &+= 1
    }

    private var installedHashes: [String: String] = [:]
    private var updateGeneration: UInt64 = 0
    @Published private var transferPlan: TransferPlan?
    private var restoring: Task<Void, Never>?
    private static let runningKey = "hotpack.runningPlan"
    private static let routeKey = "hotpack.primaryRoute"
    nonisolated private static var planURL: URL { rootURL.appendingPathComponent(".download.json") }
    private struct TransferPlan: Codable, Sendable {
        let id: UUID
        let manifest: HotPackManifest
        let modules: Set<String>
        let paths: Set<String>
        let tier: String?
    }
    var canResume: Bool {
        guard !updating, let plan = transferPlan else { return false }
        let diff = IPAHTTP.ResumeRetention.planSelectionChange(previous: plan.paths, next: Set(selectedPendingFiles.map(\.path)))
        return !diff.kept.isEmpty
    }
    var canPause: Bool { updating && downloadingResources && !isInstalling && !isPausing }
    private var downloadingResources = false
    var resumeTier: String? { transferPlan?.modules == selectedModuleIds ? transferPlan?.tier : nil }
    private nonisolated let taskBox = HotTaskBox()

    private nonisolated let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.timeoutIntervalForRequest = 24
        cfg.timeoutIntervalForResource = 600
        return URLSession(configuration: cfg)
    }()

    var hasPendingUpdate: Bool { !pendingFiles.isEmpty }
    var pendingSummaryText: String {
        "\(pendingFiles.count) 项资源 · \(Self.formatBytes(pendingBytes))"
    }
    func isModuleSelected(_ moduleId: String) -> Bool {
        selectedModuleIds.contains(moduleId)
    }
    func toggleModule(_ moduleId: String) {
        if selectedModuleIds.contains(moduleId) {
            selectedModuleIds.remove(moduleId)
        } else {
            selectedModuleIds.insert(moduleId)
        }
    }
    func selectAllModules() {
        if let m = manifest {
            selectedModuleIds = Set(m.modules.map(\.id))
        }
    }
    var selectedPendingFiles: [HotPackFile] {
        return pendingFiles.filter { selectedModuleIds.contains($0.module) }
    }
    var selectedPendingBytes: Int64 {
        selectedPendingFiles.reduce(0) { $0 + $1.size }
    }
    var selectedPendingSummaryText: String {
        "\(selectedPendingFiles.count) 项资源 · \(Self.formatBytes(selectedPendingBytes))"
    }

    private init() {
        HotPackTransaction.discardCandidate(Self.rootURL)
        loadMount()
        loadInstalledIndex()
        reloadHotContent()
        if FileManager.default.fileExists(atPath: Self.planURL.path) {
            restoring = Task { [weak self] in await self?.restoreDownload() }
        }
    }

    deinit {
        taskBox.cancel()
        session.invalidateAndCancel()
    }

    nonisolated static func formatBytes(_ bytes: Int64) -> String {
        if bytes >= 1_073_741_824 { return String(format: "%.2f GB", Double(bytes) / 1_073_741_824.0) }
        if bytes >= 1_048_576 { return String(format: "%.1f MB", Double(bytes) / 1_048_576.0) }
        if bytes >= 1024 { return "\(max(1, bytes / 1024)) KB" }
        return "\(max(0, bytes)) B"
    }

    private static var indexURL: URL { rootURL.appendingPathComponent("installed-index.json") }

    private func loadInstalledIndex() {
        installedHashes = [:]
        if let raw = try? Data(contentsOf: Self.indexURL),
           let map = try? JSONDecoder().decode([String: String].self, from: raw) {
            installedHashes = map
        }
    }

    private func saveInstalledIndex() {
        try? FileManager.default.createDirectory(at: Self.rootURL, withIntermediateDirectories: true)
        if let raw = try? JSONEncoder().encode(installedHashes) {
            try? raw.write(to: Self.indexURL, options: .atomic)
        }
    }

    /// 检查服务器与多路国内 CDN 热更资源清单，自动择优取最高 `packVersion` 并计算 SHA256 精确增量；
    /// 彻底修复 3Mbps 源站下发 444KB 未压缩清单偶发 10 秒超时导致「显示没有热更新」的问题！
    @discardableResult
    func checkManifest(autoPrompt: Bool = false, verifyingTier: String? = nil) async -> Bool {
        await restoring?.value
        guard !checking && !updating else { return false }
        checking = true
        errorMessage = nil
        defer { checking = false }

        var manifestURLStrings: [String] = []
        if let customCDN = UserDefaults.standard.string(forKey: CloudConfig.assetCDNStorageKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/")),
           !customCDN.isEmpty {
            manifestURLStrings.append("\(customCDN)/manifest.json")
        }
        manifestURLStrings.append(contentsOf: [
            OnlinePlatform.apiBase + "/api/v1/hotpack/manifest",
            // Wave 2（v38.9.6）：前向探测独立 hotpack-v8-manifest.json（schemaVersion <= 2），绝不覆写存量 hotpack-v7；未发布时自动回落 v7。
            "https://cdn.jsdelivr.net/gh/Ethanhui6/lieguoji-web@main/server-deploy/platform/hotpack-v8-manifest.json",
            "https://cdn.gh-proxy.org/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-v8-manifest.json",
            "https://cdn.jsdelivr.net/gh/Ethanhui6/lieguoji-web@main/server-deploy/platform/hotpack-v7-manifest.json",
            "https://cdn.gh-proxy.org/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-v7-manifest.json",
            "https://edgeone.gh-proxy.com/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-v7-manifest.json",
            "https://gh-proxy.com/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-v7-manifest.json",
            "https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-v7-manifest.json",
        ])
        let manifestCandidates: [URL] = manifestURLStrings.compactMap { URL(string: $0) }

        let sess = session
        let bestManifest: HotPackManifest? = await withTaskGroup(of: HotPackManifest?.self) { group in
            for url in manifestCandidates {
                group.addTask {
                    var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                    req.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
                    guard let (data, resp) = try? await sess.data(for: req),
                          (resp as? HTTPURLResponse)?.statusCode == 200,
                          let decoded = try? JSONDecoder().decode(HotPackManifest.self, from: data),
                          decoded.ok, !decoded.files.isEmpty,
                          Self.isManifestCompatible(decoded) else {
                        return nil
                    }
                    return decoded
                }
            }
            var winner: HotPackManifest? = nil
            var successes = 0
            for await item in group {
                guard let cand = item else { continue }
                successes += 1
                if let cur = winner {
                    if cand.packVersion > cur.packVersion ||
                        (cand.packVersion == cur.packVersion && cand.files.count > cur.files.count) {
                        winner = cand
                    }
                } else {
                    winner = cand
                }
                // 拿到 2 路有效清单（或已是最新高版本 v13+）即提前结束，零卡顿秒出结果
                if successes >= 2 || (winner?.packVersion ?? 0) >= 13 {
                    group.cancelAll()
                    break
                }
            }
            return winner
        }

        guard let m = bestManifest else {
            errorMessage = "热更清单检查失败，请检查网络后点刷新重试"
            return false
        }

        guard Self.validManifest(m) else {
            errorMessage = "资源清单路径或大小异常，请稍后再试。"
            return false
        }
        var repairs = Set<String>()
        if let tier = verifyingTier {
            let index = installedHashes
            let records = m.files.filter { $0.module == "hd-meshes" }
            let expected = Dictionary(uniqueKeysWithValues: records.map { ($0.path, (size: $0.size, hash: $0.sha256)) })
            let job = Task.detached(priority: .utility) {
                try HotPackTransaction.repairPaths(root: Self.rootURL, tier: tier, index: index, expected: expected) {
                    Self.sha256OfFile(at: $0) == $1
                }
            }
            do {
                repairs = try await withTaskCancellationHandler(operation: { try await job.value },
                                                                onCancel: { job.cancel() })
                try Task.checkCancellation()
            } catch {
                if !Task.isCancelled { errorMessage = "清单缺少完整的 \(tier) 地图或无法核对，原有资源已保留。" }
                return false
            }
        }
        manifest = m
        if let plan = transferPlan, !Self.compatible(plan, with: m) {
            forgetPlan(resetProgress: true)
        }
        let checkedTierIsComplete = repairs.isEmpty
        if let plan = transferPlan {
            selectedModuleIds = plan.modules
            // 只用本次实测结果替换所查档位。其他档位已发现的等长损坏无法靠长度和索引重新识别。
            let checkedPaths = verifyingTier.map(HotPackTransaction.tierPaths) ?? []
            repairs.formUnion(plan.paths.subtracting(checkedPaths))
        } else if selectedModuleIds.isEmpty {
            selectedModuleIds = Set(m.modules.map(\.id))
        } else {
            // 新热更包新增模块（如 v13 content 模块）自动勾选，避免漏更
            for mod in m.modules where mod.id == "content" || mod.id == "encyclopedia" {
                selectedModuleIds.insert(mod.id)
            }
        }

        // 计算差分：同时核对文件长度，避免将截断文件计为已安装。
        var diff: [HotPackFile] = []
        var diffBytes: Int64 = 0
        for f in m.files {
            let dst = Self.rootURL.appendingPathComponent(f.path)
            if !repairs.contains(f.path), installedHashes[f.path] == f.sha256, HotPackTransaction.length(dst) == f.size {
                continue
            }
            diff.append(f)
            diffBytes += f.size
        }
        pendingFiles = diff
        pendingBytes = diffBytes

        if let plan = transferPlan, !diff.contains(where: { plan.paths.contains($0.path) }) {
            forgetPlan(resetProgress: true)
        }
        if let tier = verifyingTier, checkedTierIsComplete {
            statusMessage = "\(tier) 地图与安装记录已核对完整，无需下载。"
            return false
        }
        if diff.isEmpty {
            forgetPlan(resetProgress: true)
            installedVersion = m.packVersion
            installedTag = m.releaseTag
            installedTotalBytes = m.totalBytes
            UserDefaults.standard.set(m.packVersion, forKey: "hotpack.installedVersion")
            UserDefaults.standard.set(m.releaseTag, forKey: "hotpack.installedTag")
            UserDefaults.standard.set(Int(min(Int64(Int.max), m.totalBytes)), forKey: "hotpack.installedBytes")
            UserDefaults.standard.set(m.schemaVersion ?? 1, forKey: "hotpack.installedSchemaVersion")
            persistMount()
            invalidateGISIdentity()
            statusMessage = "全部游戏资源与内容已是最新（\(m.releaseTag)）"
            return false
        } else {
            statusMessage = canResume ? "已暂停，保留 \(Self.formatBytes(savedBytes))，可继续下载。"
                : "发现免换包游戏内更新：\(Self.formatBytes(diffBytes))（\(diff.count) 项）"
            let dismissedVer = UserDefaults.standard.integer(forKey: "hotpack.dismissedVersion")
            if autoPrompt && !canResume && !ShotTour.on && dismissedVer < m.packVersion {
                showHotUpdateSheet = true
            }
            return true
        }
    }

    func dismissPrompt() {
        if let v = manifest?.packVersion {
            UserDefaults.standard.set(v, forKey: "hotpack.dismissedVersion")
        }
        showHotUpdateSheet = false
    }

    private struct HotCDNNode: Sendable {
        enum Kind: Sendable {
            case rawProxy
            case origin
        }
        let id: String
        let name: String
        let kind: Kind
        let prefix: String
        let supportsRange: Bool
    }

    nonisolated private static func defaultHotCDNs(base: String) -> [HotCDNNode] {
        let cleanBase = base.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var nodes: [HotCDNNode] = cdnMirrors.map { item in
            let cleanPrefix = item.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
            return HotCDNNode(
                id: "cdn-" + (URL(string: cleanPrefix)?.host?.lowercased() ?? cleanPrefix),
                name: item.name,
                kind: .rawProxy,
                prefix: cleanPrefix,
                supportsRange: true
            )
        }
        nodes.append(
            HotCDNNode(
                id: "tencent-origin",
                name: "腾讯云源站专线",
                kind: .origin,
                prefix: "\(cleanBase)/api/v1/hotpack/download/",
                supportsRange: true
            )
        )
        return nodes
    }

    nonisolated private static func urlForPath(_ path: String, on node: HotCDNNode) -> URL? {
        switch node.kind {
        case .origin:
            let encodedPath = path
                .split(separator: "/")
                .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
                .joined(separator: "/")
            return URL(string: node.prefix + encodedPath)
        case .rawProxy:
            let parts = path.split(separator: "/", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let top = String(parts[0])
            let rest = String(parts[1])
            let ghPath: String
            if ["Music", "Art", "Video", "Engine", "Catalog", "World", "Audio", "HistoricalAtlas"].contains(top) {
                ghPath = "ios-native/Resources/\(top)/\(rest)"
            } else if top == "Content" {
                ghPath = "server-deploy/platform/hotpack-content/\(rest)"
            } else {
                return nil
            }
            let ghEnc = ghPath
                .split(separator: "/")
                .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
                .joined(separator: "/")
            return URL(string: node.prefix + ghEnc)
        }
    }

    /// 线路按主机命名，不随清单内某个文件的链接顺序变化。
    nonisolated private static func candidateURLs(
        for file: HotPackFile,
        nodes: [HotCDNNode],
        originBase: String
    ) -> [HotPackRoute] {
        var out: [HotPackRoute] = []
        var originDeferred: [HotPackRoute] = []
        var seen = Set<String>()

        func append(_ nodeId: String, _ name: String, _ url: URL, isOrigin: Bool, supportsRange: Bool) {
            let key = url.absoluteString
            guard !seen.contains(key) else { return }
            seen.insert(key)
            let item = HotPackRoute(nodeId: nodeId, name: name, url: url, isOrigin: isOrigin, supportsRange: supportsRange)
            if isOrigin {
                originDeferred.append(item)
            } else {
                out.append(item)
            }
        }

        // 0) v19.0.0 若已配置对象存储直连 CDN（腾讯云 COS / Cloudflare R2），最高优先级直取 2GB+ 模块包，彻底绕开 GitHub 限流
        if let customCDN = UserDefaults.standard.string(forKey: CloudConfig.assetCDNStorageKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/")),
           !customCDN.isEmpty {
            let encPath = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
            if let u = URL(string: "\(customCDN)/\(encPath)") {
                append("cos-r2-primary", "专属对象存储 CDN", u, isOrigin: false, supportsRange: true)
            }
        }

        // 1) 优先匹配高速测速池节点（针对常规仓库内资源）
        for node in nodes where node.kind == .rawProxy {
            if let u = urlForPath(file.path, on: node) {
                append(node.id, node.name, u, isOrigin: false, supportsRange: node.supportsRange)
            }
        }

        let topDir = file.path.split(separator: "/").first.map { String($0).lowercased() } ?? ""
        let isExternalReleaseAsset = [
            "hdmeshes", "relieftiles", "encyclopedia", "eraunits",
            "eventscrolls", "generalportraits", "audiohd", "eras45"
        ].contains(topDir) && !(file.cdnUrls?.isEmpty ?? true)

        // 2) 纳入清单下发的多镜像 `cdnUrls`（按实时测速胜出主机排序，剔除超时死节点与 VPS 404 回源）
        if let manifestURLs = file.cdnUrls {
            let rankedHosts = nodes.compactMap { URL(string: $0.prefix)?.host?.lowercased() }
            let sortedRaw = manifestURLs.enumerated().sorted { a, b in
                let ha = URL(string: a.element.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() ?? ""
                let hb = URL(string: b.element.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() ?? ""
                let ia = rankedHosts.firstIndex(of: ha) ?? 99
                let ib = rankedHosts.firstIndex(of: hb) ?? 99
                if ia != ib { return ia < ib }
                return a.offset < b.offset
            }
            for (_, raw) in sortedRaw {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let u = URL(string: trimmed) else { continue }
                let host = (u.host ?? "").lowercased()
                if host.contains("ghfast.top") || host.contains("lieguoji-edge.pages.dev") || host.contains("lieguoji-web.pages.dev") { continue }
                let isOrigin = EndpointDirectory.isOriginEndpoint(trimmed)
                if isExternalReleaseAsset && isOrigin { continue }
                let known = nodes.first(where: { $0.id == "cdn-" + host })
                let label = known?.name ?? OnlinePlatform.mirrorLabel(for: trimmed)
                append(known?.id ?? "manifest-\(host)", label, u, isOrigin: isOrigin, supportsRange: true)
            }
        }

        // 3) 源站双路径兜底（仅用于托管在 VPS 磁盘的轻量动态资源；2GB GitHub Release 大包不落 VPS 磁盘，避免无意义的 404 回源重试）
        if !isExternalReleaseAsset {
            let cleanBase = originBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let encodedPath = file.path
                .split(separator: "/")
                .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
                .joined(separator: "/")
            if let dl = URL(string: "\(cleanBase)/api/v1/hotpack/download/\(encodedPath)") {
                append("tencent-origin-dl", "腾讯云源站专线", dl, isOrigin: true, supportsRange: true)
            }
            if let legacy = URL(string: "\(cleanBase)/api/v1/hotpack/file/\(encodedPath)") {
                append("tencent-origin-file", "腾讯云源站兜底", legacy, isOrigin: true, supportsRange: true)
            }
        }
        return out + originDeferred
    }

    /// Probe one of the player's selected files. IPAHTTP caps even an ignored
    /// range, so a probe cannot accidentally buffer a whole map or album.
    nonisolated private static func preferredRoutes(for sample: HotPackFile, candidates: [HotPackRoute],
                                                     retained: String?) async -> HotPackRoutes {
        let span = Int64(0)..<min(131_072, sample.size)
        if let retained, candidates.contains(where: { $0.nodeId == retained }) {
            return HotPackRoutes(scores: [:], preferred: retained)
        }
        guard span.count >= 16_384, !candidates.isEmpty else { return HotPackRoutes(scores: [:]) }
        // 同一节点的多个地址只测一次，另留一个名额给该文件实际可用的源站。
        var sampledIDs = Set<String>()
        var probes = Array(candidates.filter { !$0.isOrigin && sampledIDs.insert($0.nodeId).inserted }.prefix(4))
        if let origin = candidates.first(where: { $0.isOrigin }) { probes.append(origin) }
        let http = IPAHTTP(cellular: true)
        defer { http.finish() }
        let piece = IPAPiece(index: 0, start: 0, end: span.upperBound - 1)
        var scores: [String: Double] = [:]
        var noRanges = Set<String>()
        await withTaskGroup(of: (String, Double, Bool)?.self) { group in
            for route in probes {
                group.addTask {
                    guard let reply = try? await http.read(url: route.url, piece: piece, probe: true),
                          reply.data.count == span.count else { return nil }
                    let partial = reply.response.statusCode == 206
                    if partial && !HotPackParts.matches(contentRange: reply.response.value(forHTTPHeaderField: "Content-Range"),
                                                        span: span, size: sample.size) { return nil }
                    let rate = Double(reply.data.count) / max(0.02, reply.duration + reply.latency)
                    return (route.nodeId, rate, partial)
                }
            }
            // Bound start-up even if one of the links never responds.
            group.addTask {
                try? await Task.sleep(nanoseconds: 2_400_000_000)
                return ("", 0, false)
            }
            var pending = probes.count
            for await result in group {
                pending -= 1
                if let (id, rate, partial) = result {
                    if id.isEmpty { break }
                    scores[id] = rate
                    if !partial && sample.size > span.upperBound { noRanges.insert(id) }
                }
                if pending <= 0 || scores.count - noRanges.count >= 2 { break }
            }
            group.cancelAll()
        }
        let pool = HotPackRoutes(scores: scores)
        for route in probes where noRanges.contains(route.nodeId) {
            _ = pool.interrupted(route, status: 200, ranged: true)
        }
        return pool
    }

    private final class PartWriter: @unchecked Sendable {
        private let lock = NSLock()
        private let writer: StreamingDiskWriter
        private let metadata: URL
        private var parts: HotPackParts

        init(writer: StreamingDiskWriter, metadata: URL, parts: HotPackParts) {
            self.writer = writer
            self.metadata = metadata
            self.parts = parts
        }

        func save(_ data: Data, index: Int) throws {
            // Serialize the bitmap write as well as the file write. Otherwise a
            // slower earlier snapshot can overwrite a newer one after a pause.
            lock.lock(); defer { lock.unlock() }
            try writer.write(data, at: parts.span(index).lowerBound)
            parts.done.insert(index)
            do {
                try JSONEncoder().encode(parts).write(to: metadata, options: .atomic)
            } catch {
                parts.done.remove(index)
                throw error
            }
        }
    }

    nonisolated private static func transferID(_ file: HotPackFile, route: HotPackRoute, offset: String) -> String {
        "hotpack|\(file.path)|\(file.sha256)|\(offset)|\(route.nodeId)"
    }

    nonisolated private static func downloadPart(
        _ file: HotPackFile, index: Int, span: Range<Int64>, candidates: [HotPackRoute],
        pool: HotPackRoutes, progress: HotPackProgress, writer: PartWriter
    ) async -> Bool {
        var attempted = Set<URL>(), retries = [URL: Int]()
        let offset = "\(span.lowerBound)-\(span.upperBound - 1)"
        while !Task.isCancelled, let route = pool.next(candidates, excluding: attempted, range: true) {
            attempted.insert(route.url)
            var request = URLRequest(url: route.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
            request.setValue("bytes=" + offset, forHTTPHeaderField: "Range")
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            let token = progress.begin(route: route.name, module: file.module, length: Int64(span.count), background: true)
            var saved = false
            defer { progress.finish(token, saved: saved) }
            let start = ProcessInfo.processInfo.systemUptime
            do {
                let (temp, response) = try await BackgroundTransfer.shared.download(
                    request, id: transferID(file, route: route, offset: offset), maximumBytes: Int64(span.count)
                ) { received, _ in progress.observe(token, bytes: received) }
                guard response.statusCode == 206,
                      HotPackParts.matches(contentRange: response.value(forHTTPHeaderField: "Content-Range"),
                                           span: span, size: file.size),
                      ["", "identity"].contains((response.value(forHTTPHeaderField: "Content-Encoding") ?? "").lowercased()),
                      !(response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased().contains("html"),
                      HotPackTransaction.length(temp) == Int64(span.count) else {
                    await BackgroundTransfer.shared.acknowledge(temp)
                    pool.failed(route.nodeId)
                    continue
                }
                do {
                    let data = try Data(contentsOf: temp, options: .mappedIfSafe)
                    guard data.count == span.count else { return false }
                    try writer.save(data, index: index)
                } catch { return false }
                saved = true
                await BackgroundTransfer.shared.acknowledge(temp)
                pool.succeeded(route.nodeId, bytes: Int64(span.count), seconds: ProcessInfo.processInfo.systemUptime - start)
                return true
            } catch {
                if Task.isCancelled { return false }
                if (error as? IPATransferError) == .incorrectRange {
                    pool.failed(route.nodeId)
                    continue
                }
                let status = (error as? BackgroundTransfer.HTTPFailure)?.status
                if pool.interrupted(route, status: status, ranged: true), retries[route.url, default: 0] < 3 {
                    attempted.remove(route.url)
                    retries[route.url, default: 0] += 1
                    try? await Task.sleep(nanoseconds: retries[route.url] == 1 ? (status == 429 ? 900_000_000 : 300_000_000) : 2_100_000_000)
                }
            }
        }
        return false
    }

    private enum PartResult { case complete, wholeFile, stopped }

    /// Keep the original .part layout. At most two large files with three
    /// requests each are scheduled, regardless of how many modules are selected.
    nonisolated private static func downloadLargeFileRangeStreaming(
        file: HotPackFile, candidates: [HotPackRoute], pool: HotPackRoutes, progress: HotPackProgress
    ) async -> PartResult {
        let destination = rootURL.appendingPathComponent(file.path)
        let paths = HotPackParts.urls(destination)
        let previous = HotPackParts.load(destination, size: file.size, sha256: file.sha256)
        let parts = previous ?? HotPackParts(sha256: file.sha256, size: file.size,
                                              chunkBytes: HotPackParts.chunkSize(file.size), done: [])
        let missing = (0..<parts.count).filter { !parts.done.contains($0) }
        if !missing.isEmpty, pool.next(candidates, excluding: [], range: true) == nil { return .wholeFile }
        if previous == nil { try? FileManager.default.removeItem(at: paths.meta) }
        guard let disk = try? StreamingDiskWriter(fileURL: paths.part, totalSize: file.size, resume: previous != nil) else {
            return .stopped
        }
        let writer = PartWriter(writer: disk, metadata: paths.meta, parts: parts)
        let complete = await withTaskGroup(of: Bool.self, returning: Bool.self) { group in
            var cursor = 0
            func schedule(_ index: Int) {
                group.addTask {
                    await downloadPart(file, index: index, span: parts.span(index), candidates: candidates,
                                       pool: pool, progress: progress, writer: writer)
                }
            }
            while cursor < min(3, missing.count) { schedule(missing[cursor]); cursor += 1 }
            while let ok = await group.next() {
                if !ok || Task.isCancelled { group.cancelAll(); return false }
                if cursor < missing.count { schedule(missing[cursor]); cursor += 1 }
            }
            return true
        }
        disk.close()
        guard !Task.isCancelled else { return .stopped }
        guard complete else { return pool.wholeFileAvailable(candidates) ? .wholeFile : .stopped }
        guard Self.sha256OfFile(at: paths.part) == file.sha256 else {
            progress.invalidate(file.size)
            try? FileManager.default.removeItem(at: paths.part)
            try? FileManager.default.removeItem(at: paths.meta)
            return .wholeFile
        }
        do {
            try atomicMoveTemp(paths.part, to: HotPackTransaction.staged(rootURL, file.path))
            try? FileManager.default.removeItem(at: paths.meta)
            return .complete
        } catch { return .stopped }
    }

    nonisolated private static func downloadOne(
        _ file: HotPackFile, pool: HotPackRoutes, originBase: String, session: URLSession, progress: HotPackProgress
    ) async -> Bool {
        let candidates = candidateURLs(for: file, nodes: defaultHotCDNs(base: originBase), originBase: originBase)
        let large = file.size >= 1_048_576
        let dst = HotPackTransaction.staged(rootURL, file.path)
        let wholeKey = "hotpack.whole." + file.sha256
        var retained = large ? UserDefaults.standard.string(forKey: wholeKey).flatMap { id in
            candidates.first(where: { $0.nodeId == id })
        } : nil
        if large && retained == nil {
            switch await downloadLargeFileRangeStreaming(file: file, candidates: candidates, pool: pool, progress: progress) {
            case .complete: return true
            case .stopped: return false
            case .wholeFile: break
            }
        }
        let overlap = HotPackParts.load(rootURL.appendingPathComponent(file.path),
                                        size: file.size, sha256: file.sha256)?.bytes ?? 0
        var attempted = Set<URL>(), retries = [URL: Int]()
        while !Task.isCancelled, let route = retained ?? pool.next(candidates, excluding: attempted, range: false) {
            retained = nil
            attempted.insert(route.url)
            var request = URLRequest(url: route.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: large ? 60 : 16)
            request.setValue(large ? "identity" : "gzip", forHTTPHeaderField: "Accept-Encoding")
            let token = progress.begin(route: route.name, module: file.module, length: file.size,
                                       overlap: overlap, background: large)
            var saved = false
            defer { progress.finish(token, saved: saved) }
            let start = ProcessInfo.processInfo.systemUptime
            do {
                if large {
                    UserDefaults.standard.set(route.nodeId, forKey: wholeKey)
                    defer {
                        if saved || !Task.isCancelled { UserDefaults.standard.removeObject(forKey: wholeKey) }
                    }
                    let (temp, response) = try await BackgroundTransfer.shared.download(
                        request, id: transferID(file, route: route, offset: "full"), maximumBytes: file.size
                    ) { received, _ in progress.observe(token, bytes: received) }
                    // A system-resumed task can return 206 with a complete,
                    // reassembled file. Check both length and the full digest.
                    guard [200, 206].contains(response.statusCode), HotPackTransaction.length(temp) == file.size,
                          sha256OfFile(at: temp) == file.sha256 else {
                        await BackgroundTransfer.shared.acknowledge(temp)
                        pool.failed(route.nodeId)
                        continue
                    }
                    do { try atomicMoveTemp(temp, to: dst) } catch { return false }
                    saved = true
                    await BackgroundTransfer.shared.acknowledge(temp)
                } else {
                    let (data, response) = try await session.data(for: request)
                    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                    guard http.statusCode == 200 else { throw BackgroundTransfer.HTTPFailure(status: http.statusCode) }
                    guard Int64(data.count) == file.size,
                          SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == file.sha256 else {
                        pool.failed(route.nodeId)
                        continue
                    }
                    do { try atomicWrite(data, to: dst) } catch { return false }
                }
                saved = true
                pool.succeeded(route.nodeId, bytes: file.size, seconds: ProcessInfo.processInfo.systemUptime - start)
                return true
            } catch {
                if Task.isCancelled { return false }
                let status = (error as? BackgroundTransfer.HTTPFailure)?.status
                if pool.interrupted(route, status: status, ranged: false), retries[route.url, default: 0] < 3 {
                    attempted.remove(route.url)
                    retries[route.url, default: 0] += 1
                    try? await Task.sleep(nanoseconds: retries[route.url] == 1 ? (status == 429 ? 900_000_000 : 300_000_000) : 2_100_000_000)
                }
            }
        }
        return false
    }

    nonisolated private static func validManifest(_ m: HotPackManifest) -> Bool {
        var total: Int64 = 0
        guard m.ok, !m.files.isEmpty, isManifestCompatible(m),
              Set(m.files.map { $0.path.lowercased() }).count == m.files.count,
              Set(m.modules.map(\.id)).count == m.modules.count else { return false }
        for file in m.files {
            guard HotPackTransaction.valid(file.path), IPAIdentity.validDigest(file.sha256), file.size >= 0,
                  file.size <= 16_000_000_000, total <= Int64.max - file.size - 200_000_000 else { return false }
            total += file.size
        }
        return true
    }

    nonisolated private static func compatible(_ plan: TransferPlan, with manifest: HotPackManifest) -> Bool {
        guard plan.manifest.packVersion == manifest.packVersion, !plan.paths.isEmpty else { return false }
        if let tier = plan.tier, !plan.paths.isSubset(of: HotPackTransaction.tierPaths(tier)) { return false }
        let originals = Dictionary(uniqueKeysWithValues: plan.manifest.files.map { ($0.path, $0) })
        let selected = manifest.files.filter { plan.paths.contains($0.path) }
        return selected.count == plan.paths.count && selected.allSatisfy {
            let old = originals[$0.path]
            return plan.modules.contains($0.module) && old?.module == $0.module && old?.size == $0.size && old?.sha256 == $0.sha256
        }
    }

    private func forgetPlan(resetProgress: Bool) {
        // 启动时的磁盘扫描可能还没返回。卸载、清理或回退后不能再接管旧计划。
        restoring?.cancel()
        transferPlan = nil
        UserDefaults.standard.removeObject(forKey: Self.runningKey)
        UserDefaults.standard.removeObject(forKey: Self.routeKey)
        try? FileManager.default.removeItem(at: Self.planURL)
        if resetProgress {
            progress = 0
            downloadedBytes = 0
            savedBytes = 0
            transferBytes = 0
            speedBytesPerSec = 0
            activeCDNName = ""
        }
    }

    /// Keep the selected files, including repairs of equal-length damaged
    /// maps. The active tree may have already been exchanged before a restart.
    private func restoreDownload() async {
        defer { restoring = nil }
        guard !Task.isCancelled else { return }
        let generation = updateGeneration
        let index = installedHashes
        let result = await Task.detached(priority: .utility) { () -> (TransferPlan, [HotPackFile])? in
            guard let data = try? Data(contentsOf: Self.planURL),
                  let plan = try? JSONDecoder().decode(TransferPlan.self, from: data),
                  Self.validManifest(plan.manifest), Self.compatible(plan, with: plan.manifest) else { return nil }
            let pending = plan.manifest.files.filter { file in
                let active = Self.rootURL.appendingPathComponent(file.path)
                if index[file.path] != file.sha256 || HotPackTransaction.length(active) != file.size { return true }
                return plan.paths.contains(file.path) && Self.sha256OfFile(at: active) != file.sha256
            }
            return (plan, pending)
        }.value
        guard !Task.isCancelled, generation == updateGeneration, !updating, !checking else { return }
        guard let (plan, pending) = result, plan.manifest.packVersion >= installedVersion,
              pending.contains(where: { plan.paths.contains($0.path) }) else {
            forgetPlan(resetProgress: true)
            return
        }
        manifest = plan.manifest
        pendingFiles = pending
        pendingBytes = pending.reduce(0) { $0 + $1.size }
        selectedModuleIds = plan.modules
        transferPlan = plan
        if UserDefaults.standard.string(forKey: Self.runningKey) == plan.id.uuidString {
            startHotUpdate()
        } else {
            let queue = pending.filter { plan.paths.contains($0.path) }
            transferBytes = queue.reduce(0) { $0 + $1.size }
            let base = OnlinePlatform.apiBase
            await Self.pauseTransfers(plan, base: base)
            let bytes = await Task.detached(priority: .utility) { await Self.scan(queue, base: base).bytes }.value
            guard !Task.isCancelled, generation == updateGeneration, !updating, transferPlan?.id == plan.id else { return }
            showSaved(bytes)
            statusMessage = "已暂停，保留 \(Self.formatBytes(bytes))，可继续下载。"
        }
    }

    /// A completed system download occupies disk even before the foreground
    /// transfer plan has staged it. Verify and move it before the space check.
    nonisolated private static func recoverWhole(_ file: HotPackFile, base: String, staged: URL) async -> Bool {
        guard file.size >= 1_048_576 else { return false }
        let key = "hotpack.whole." + file.sha256
        guard let chosen = UserDefaults.standard.string(forKey: key) else { return false }
        let routes = candidateURLs(for: file, nodes: defaultHotCDNs(base: base), originBase: base)
        for route in routes where route.nodeId == chosen {
            var request = URLRequest(url: route.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            let id = transferID(file, route: route, offset: "full")
            let transfers = BackgroundTransfer.shared
            guard transfers.hasCompletedFile(request, id: id, bytes: file.size),
                  let (body, response) = try? await transfers.completedFile(request, id: id) else { continue }
            guard [200, 206].contains(response.statusCode), sha256OfFile(at: body) == file.sha256 else {
                await transfers.acknowledge(body)
                UserDefaults.standard.removeObject(forKey: key)
                continue
            }
            do { try atomicMoveTemp(body, to: staged) } catch { return false }
            await transfers.acknowledge(body)
            UserDefaults.standard.removeObject(forKey: key)
            return true
        }
        return false
    }

    nonisolated private static func scan(_ queue: [HotPackFile], base: String) async -> (ready: Set<String>, bytes: Int64) {
        var ready = Set<String>()
        var bytes: Int64 = 0
        for file in queue {
            let staged = HotPackTransaction.staged(rootURL, file.path)
            let valid = HotPackTransaction.length(staged) == file.size && sha256OfFile(at: staged) == file.sha256
            if valid {
                ready.insert(file.path)
                bytes += file.size
            } else if await recoverWhole(file, base: base, staged: staged) {
                ready.insert(file.path)
                bytes += file.size
            } else if let parts = HotPackParts.load(rootURL.appendingPathComponent(file.path), size: file.size, sha256: file.sha256) {
                bytes += parts.bytes
            }
        }
        return (ready, bytes)
    }

    private func showSaved(_ bytes: Int64) {
        savedBytes = bytes
        downloadedBytes = bytes
        progress = min(0.998, Double(bytes) / Double(max(1, transferBytes)))
        speedBytesPerSec = 0
        hasBackgroundTransfer = false
    }

    /// Start background maps immediately, even in a batch containing hundreds
    /// of small foreground assets. A free worker takes the next pending file.
    nonisolated private static func transfer(
        _ queue: [HotPackFile], pool: HotPackRoutes, base: String, session: URLSession, progress: HotPackProgress
    ) async -> Int {
        var large = queue.filter { $0.size >= 1_048_576 }.makeIterator()
        var small = queue.filter { $0.size < 1_048_576 }.makeIterator()
        return await withTaskGroup(of: (Bool, Bool).self, returning: Int.self) { group in
            func schedule(largeFile: Bool) {
                guard let file = largeFile ? large.next() : small.next() else { return }
                group.addTask {
                    let ok = await downloadOne(file, pool: pool, originBase: base, session: session, progress: progress)
                    return (largeFile, ok)
                }
            }
            for _ in 0..<2 { schedule(largeFile: true) }
            let foregroundSlots = group.isEmpty ? 6 : 4
            for _ in 0..<foregroundSlots { schedule(largeFile: false) }
            var completed = 0
            while let (largeFile, ok) = await group.next() {
                if ok { completed += 1 }
                // 单个文件失败只影响本批完成数，空出的下载位仍应接手后续文件。
                if !Task.isCancelled { schedule(largeFile: largeFile) }
            }
            return completed
        }
    }

    /// Only update the main actor at a bounded cadence. Reused disk data and
    /// opaque system resume offsets are excluded from measured network speed.
    private func monitor(_ meter: HotPackProgress, pool: HotPackRoutes, modules: [String: String],
                         generation: UInt64) async {
        var samples: [(time: Double, bytes: Int64)] = [(ProcessInfo.processInfo.systemUptime, 0)]
        var lastPin: String?
        while !Task.isCancelled && updateGeneration == generation && !isInstalling && updating {
            let snap = meter.snapshot()
            let now = ProcessInfo.processInfo.systemUptime
            samples.append((now, snap.received))
            while samples.count > 2 && now - samples[0].time > 2.5 { samples.removeFirst() }
            let elapsed = now - samples[0].time
            let speed = elapsed > 0.25 ? Double(snap.received - samples[0].bytes) / elapsed : 0
            if speedBytesPerSec != speed { speedBytesPerSec = speed }
            if savedBytes != snap.saved { savedBytes = snap.saved }
            if downloadedBytes != snap.visible {
                downloadedBytes = min(transferBytes, snap.visible)
                progress = min(0.998, Double(downloadedBytes) / Double(max(1, transferBytes)))
            }
            if let name = snap.route, activeCDNName != name { activeCDNName = name }
            if let pin = pool.selected, pin != lastPin {
                lastPin = pin
                UserDefaults.standard.set(pin, forKey: Self.routeKey)
            }
            if hasBackgroundTransfer != snap.hasBackgroundTransfer { hasBackgroundTransfer = snap.hasBackgroundTransfer }
            if let module = snap.module, !isPausing {
                let label = modules[module] ?? module
                if currentModuleName != label {
                    currentModuleName = label
                    statusMessage = "正在下载「\(label)」"
                }
            }
            do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
        }
    }

    func startHotUpdate(modules: Set<String>? = nil, tier: String? = nil, onApplied: (() async -> Void)? = nil) {
        guard !updating, !checking, let m = manifest else { return }
        let resume = modules == nil && tier == nil && transferPlan?.modules == selectedModuleIds && canResume ? transferPlan : nil
        let chosen = modules ?? selectedModuleIds
        let targetTier = tier ?? resume?.tier
        let paths = targetTier.map(HotPackTransaction.tierPaths)
        let targetFiles = pendingFiles.filter { file in
            if let resume { return resume.paths.contains(file.path) }
            if let paths { return file.module == "hd-meshes" && paths.contains(file.path) }
            return chosen.contains(file.module)
        }
        guard !targetFiles.isEmpty else { return }
        if let paths, paths.isEmpty || !paths.isSubset(of: Set(m.files.filter { $0.module == "hd-meshes" }.map(\.path))) {
            errorMessage = "清单中没有这一档完整地图，请先刷新资源清单。"
            return
        }
        let targetPaths = Set(targetFiles.map(\.path))
        let priorPlan = transferPlan
        let diff = IPAHTTP.ResumeRetention.planSelectionChange(previous: priorPlan?.paths ?? [], next: targetPaths)
        let reuse = priorPlan?.paths == targetPaths && priorPlan?.tier == targetTier
        let plan = TransferPlan(id: resume?.id ?? UUID(), manifest: m, modules: chosen, paths: targetPaths, tier: targetTier)
        let total = targetFiles.reduce(Int64(0)) { $0 + $1.size }
        Self.excludeRootFromBackup()
        downloadingResources = true
        updating = true
        isPausing = false
        isInstalling = false
        errorMessage = nil
        transferBytes = total
        showSaved(reuse ? savedBytes : 0)
        selectedModuleIds = chosen
        transferPlan = plan
        activeCDNName = ""
        currentModuleName = ""
        rankedFastMirrors = []
        statusMessage = "正在核对暂存文件和已保存分片…"
        let defaults = UserDefaults.standard
        if !diff.preserveRoute { defaults.removeObject(forKey: Self.routeKey) }
        let compatibleRoute = priorPlan?.tier == targetTier || priorPlan?.manifest.packVersion == m.packVersion
        let retained = compatibleRoute ? defaults.string(forKey: Self.routeKey) : nil
        defaults.set(plan.id.uuidString, forKey: Self.runningKey)

        let priority: [String: Int] = [
            "content": 0, "scenarios": 0, "rules": 0, "lore": 1, "catalog": 1, "world": 2,
            "hd-meshes": 2, "eras-45": 3, "encyclopedia": 4, "era-units": 5,
            "gis-basemaps-10m": 3, "gis-historical-45eras": 4, "gis-cities-encyclopedia": 5,
            "audio-hd": 6, "relief-tiles": 7,
            "video": 8, "engine": 9, "art": 10, "audio": 11, "music": 12
        ]
        let queue = targetFiles.sorted {
            let pa = priority[$0.module] ?? 9, pb = priority[$1.module] ?? 9
            if pa != pb { return pa < pb }
            if $0.size != $1.size { return $0.size < $1.size }
            return $0.path < $1.path
        }
        let moduleNames = Dictionary(uniqueKeysWithValues: m.modules.map { ($0.id, $0.name) })
        let base = OnlinePlatform.apiBase
        updateGeneration &+= 1
        let runGen = updateGeneration

        let newTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.updateGeneration == runGen {
                    UserDefaults.standard.removeObject(forKey: Self.runningKey)
                    self.isPausing = false
                    self.isInstalling = false
                    self.downloadingResources = false
                    self.updating = false
                    self.hasBackgroundTransfer = false
                    self.speedBytesPerSec = 0
                }
            }
            if !diff.retired.isEmpty {
                await Self.pauseTransfers(priorPlan, only: diff.retired, base: base)
            }
            await BackgroundTransfer.shared.activate(.hotpack)
            let initial = await Task.detached(priority: .utility) {
                Self.cleanupOrphanTempFiles()
                let persisted = (try? JSONEncoder().encode(plan).write(to: Self.planURL, options: .atomic)) != nil
                return (await Self.scan(queue, base: base), persisted)
            }.value
            guard self.updateGeneration == runGen else { return }
            self.showSaved(initial.0.bytes)
            if Task.isCancelled {
                await self.finishPause()
                return
            }
            guard initial.1 else {
                self.errorMessage = "无法保存续传记录，请检查可用空间后重试。"
                self.statusMessage = "已保留原有资源。"
                return
            }
            let needed = total - initial.0.bytes
            if let freeBytes = Self.availableDiskSpaceBytes(), freeBytes < needed + 200_000_000 {
                self.errorMessage = "空间不足，剩余 \(Self.formatBytes(freeBytes))，还需预留 \(Self.formatBytes(needed + 200_000_000))。"
                self.statusMessage = "暂存和原有资源均已保留。"
                GameFeel.shared.notify(.warning)
                return
            }
            let missing = queue.filter { !initial.0.ready.contains($0.path) }
            var completedCount = initial.0.ready.count
            if let sample = missing.max(by: { $0.size < $1.size }), !Task.isCancelled {
                self.statusMessage = retained == nil ? "正在比较本批资源的下载速度…" : "正在接续上次下载…"
                let candidates = Self.candidateURLs(for: sample, nodes: Self.defaultHotCDNs(base: base), originBase: base)
                let pool = await Self.preferredRoutes(for: sample, candidates: candidates, retained: retained)
                if !Task.isCancelled {
                    let winner = pool.next(candidates, excluding: [], range: sample.size >= 1_048_576)
                        ?? pool.next(candidates, excluding: [], range: false)
                    if let winner {
                        UserDefaults.standard.set(winner.nodeId, forKey: Self.routeKey)
                        self.activeCDNName = winner.name
                        self.rankedFastMirrors = [winner.name]
                    }
                    let meter = HotPackProgress(saved: initial.0.bytes)
                    self.statusMessage = "正在接收资源…"
                    let monitor = Task { await self.monitor(meter, pool: pool, modules: moduleNames, generation: runGen) }
                    completedCount += await Self.transfer(missing, pool: pool, base: base, session: self.session, progress: meter)
                    monitor.cancel()
                    self.showSaved(meter.snapshot().saved)
                }
            }
            guard self.updateGeneration == runGen else { return }
            if Task.isCancelled {
                await self.finishPause()
                return
            }
            guard completedCount == queue.count else {
                self.errorMessage = "还有 \(queue.count - completedCount) 项未完成，原有资源仍可用。"
                self.statusMessage = "已保存 \(Self.formatBytes(self.savedBytes))，可继续下载。"
                GameFeel.shared.notify(.warning)
                return
            }
            self.isInstalling = true
            self.statusMessage = "已暂存 \(completedCount) 项，正在复核并切换整批资源…"
            let changes = Dictionary(uniqueKeysWithValues: queue.map { ($0.path, $0.sha256) })
            let oldIndex = self.installedHashes
            let previous = self.currentMount
            let job = Task.detached(priority: .utility) {
                let root = Self.rootURL
                let merged = oldIndex.merging(changes) { _, new in new }
                let selected = Set(queue.map(\.module))
                var incomplete = Set<String>()
                // 复核同一模块中沿用的旧文件。某一档地图可独立安装，不强制安装另一档。
                for file in m.files where changes[file.path] == nil {
                    try Task.checkCancellation()
                    let url = root.appendingPathComponent(file.path)
                    if merged[file.path] != file.sha256 || HotPackTransaction.length(url) != file.size {
                        incomplete.insert(file.module)
                        if selected.contains(file.module) && (paths?.contains(file.path) ?? true) {
                            throw HotPackTransaction.Failure.invalidResource
                        }
                    } else if selected.contains(file.module) && (paths?.contains(file.path) ?? true) &&
                              Self.sha256OfFile(at: url) != file.sha256 {
                        throw HotPackValidationFailure(file: file)
                    }
                }
                var mount = previous
                for module in m.modules where !incomplete.contains(module.id) {
                    mount.modules[module.id] = m.packVersion
                }
                if incomplete.isEmpty {
                    mount.version = m.packVersion
                    mount.tag = m.releaseTag
                    mount.total = m.totalBytes
                    mount.schema = m.schemaVersion ?? 1
                }
                try HotPackTransaction.install(root: root, changes: changes, oldIndex: oldIndex,
                                               previous: previous, mount: mount) { url, expected in
                    Self.sha256OfFile(at: url) == expected
                }
            }
            do {
                try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
                self.forgetPlan(resetProgress: false)
                self.reloadInstallation()
                self.progress = 1
                self.statusMessage = self.pendingFiles.isEmpty
                    ? "全部资源已更新至 \(m.releaseTag)，可在储存管理回退。"
                    : "已完成所选资源，另有 \(self.pendingFiles.count) 项可下载。"
                await onApplied?()
                GameFeel.shared.notify(.success)
            } catch {
                if let failed = error as? HotPackValidationFailure {
                    self.installedHashes.removeValue(forKey: failed.file.path)
                    self.saveInstalledIndex()
                    self.reloadInstallation()
                    // A previously installed file may have decayed without a
                    // length change. Include it in the next attempt as well.
                    let repaired = TransferPlan(id: plan.id, manifest: m, modules: chosen,
                                                paths: plan.paths.union([failed.file.path]), tier: targetTier)
                    self.transferPlan = repaired
                    self.transferBytes += failed.file.size
                    self.showSaved(self.savedBytes)
                    await Task.detached(priority: .utility) {
                        try? JSONEncoder().encode(repaired).write(to: Self.planURL, options: .atomic)
                    }.value
                }
                self.statusMessage = "本次未切换资源，原有版本与暂存文件已保留。"
                if !Task.isCancelled {
                    self.errorMessage = "校验或安装失败，请检查可用空间后继续。"
                    GameFeel.shared.notify(.warning)
                }
            }
        }
        taskBox.replace(newTask)
    }

    private static func pauseTransfers(_ plan: TransferPlan?, only paths: Set<String>? = nil, base: String) async {
        await BackgroundTransfer.shared.pause(.hotpack, matchingOnly: paths != nil) { request in
            guard let plan, let url = request.url else { return [] }
            let range = request.value(forHTTPHeaderField: "Range")
            let offset = range.map { String($0.dropFirst(6)) } ?? "full"
            let nodes = defaultHotCDNs(base: base)
            for file in plan.manifest.files where file.size >= 1_048_576 && (paths ?? plan.paths).contains(file.path) {
                let routes = candidateURLs(for: file, nodes: nodes, originBase: base)
                let ids = routes.filter { $0.url == url }.map { transferID(file, route: $0, offset: offset) }
                if !ids.isEmpty { return ids }
            }
            return []
        }
    }

    private func finishPause() async {
        await systemPause?.value
        systemPause = nil
        statusMessage = "已暂停，保留 \(Self.formatBytes(savedBytes))，可继续下载。"
    }

    private var systemPause: Task<Void, Never>?

    func cancelHotUpdate() {
        guard canPause else { return }
        isPausing = true
        UserDefaults.standard.removeObject(forKey: Self.runningKey)
        statusMessage = "正在保存进度…"
        let plan = transferPlan
        systemPause = Task { await Self.pauseTransfers(plan, base: OnlinePlatform.apiBase) }
        taskBox.cancel()
    }

    /// v22.0.0（Stage M3）：按单个模块精准卸载本地磁盘缓存以释放手机空间，不影响其余已同步模块。
    func removeModule(_ moduleId: String) {
        guard !updating, !checking else { return }
        guard moduleId != "hd-meshes" else {
            errorMessage = "请到系统设置 → 储存管理 → 地图，分别管理 60K 和 120K 资源。"
            return
        }
        let dirMap: [String: String] = [
            "relief-tiles": "ReliefTiles",
            "encyclopedia": "Encyclopedia",
            "era-units": "EraUnits",
            "event-scrolls": "EventScrolls",
            "general-portraits": "GeneralPortraits",
            "audio-hd": "AudioHD",
        ]
        guard let folder = dirMap[moduleId] else { return }
        forgetPlan(resetProgress: true)
        let targetDir = Self.rootURL.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.removeItem(at: targetDir)
        let prefix = "\(folder)/"
        installedHashes = installedHashes.filter { !$0.key.hasPrefix(prefix) }
        saveInstalledIndex()
        UserDefaults.standard.removeObject(forKey: "hotpack.moduleVersion.\(moduleId)")
        persistMount()
        try? FileManager.default.removeItem(at: Self.rootURL.appendingPathComponent(".rollback"))
        if let m = manifest {
            let fm = FileManager.default
            var remain: [HotPackFile] = []
            var remainBytes: Int64 = 0
            for f in m.files {
                let dst = Self.rootURL.appendingPathComponent(f.path)
                if installedHashes[f.path] == f.sha256, fm.fileExists(atPath: dst.path) { continue }
                remain.append(f)
                remainBytes += f.size
            }
            pendingFiles = remain
            pendingBytes = remainBytes
        }
        reloadHotContent()
        statusMessage = "已释放模块「\(folder)」本地空间，需要时可随时重新勾选同步"
    }

    /// 清除本地热更缓存（排错或释放空间用）
    @discardableResult
    func clearCache() -> Bool {
        guard !updating, !checking else {
            errorMessage = "请先暂停热更新并等待下载停止。"
            return false
        }
        let fm = FileManager.default
        let hd = Self.rootURL.appendingPathComponent("HDMeshes")
        if fm.enumerator(atPath: hd.path)?.allObjects.contains(where: { ($0 as? String)?.hasSuffix(".bin") == true }) == true {
            errorMessage = "保留高清地图。请先到系统设置 → 储存管理，分别卸载不再使用的精度。"
            return false
        }
        updateGeneration &+= 1
        taskBox.cancel()
        forgetPlan(resetProgress: true)
        updating = false
        do {
            if fm.fileExists(atPath: Self.rootURL.path) { try fm.removeItem(at: Self.rootURL) }
        } catch {
            errorMessage = "无法完整清理，请稍后重新扫描。"
            return false
        }
        installedHashes = [:]
        installedVersion = 0
        installedTag = ""
        installedTotalBytes = 0
        rankedFastMirrors = []
        extraScenarios = []
        extraMottos = []
        loreEntries = []
        UserDefaults.standard.removeObject(forKey: "hotpack.installedVersion")
        UserDefaults.standard.removeObject(forKey: "hotpack.installedTag")
        UserDefaults.standard.removeObject(forKey: "hotpack.installedBytes")
        UserDefaults.standard.removeObject(forKey: "hotpack.installedSchemaVersion")
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("hotpack.moduleVersion.") {
            UserDefaults.standard.removeObject(forKey: key)
        }
        pendingFiles = manifest?.files ?? []
        pendingBytes = pendingFiles.reduce(0) { $0 + $1.size }
        reloadHotContent()
        statusMessage = "已清理本地热更资源缓存"
        return true
    }

    /// 立即热加载本地已安装的 1 GB+ 全量模块（高精 60K/120K 网格、8K–16K 卫星瓦片、45 纪元剧本、50K 城市百科、6 时代兵模与高清交响音画，免换包免重启立即生效）。
    func reloadHotContent() {
        gisMountRevision &+= 1
        let mount = gisMountRevision
        isMountingGIS = true
        invalidateGISIdentity()
        extraScenarios = []
        extraMottos = []
        loreEntries = []
        let dec = JSONDecoder()
        let fm = FileManager.default

        let scenURL = Self.rootURL.appendingPathComponent("Content/scenarios.json")
        if let raw = try? Data(contentsOf: scenURL),
           let list = try? dec.decode([HotScenarioPreset].self, from: raw) {
            extraScenarios = list
        }

        let mottoURL = Self.rootURL.appendingPathComponent("Content/mottos.json")
        if let raw = try? Data(contentsOf: mottoURL),
           let list = try? dec.decode([String].self, from: raw) {
            extraMottos = list
        }

        let loreURL = Self.rootURL.appendingPathComponent("Content/chronicle-lore.json")
        if let raw = try? Data(contentsOf: loreURL),
           let list = try? dec.decode([HotLoreEntry].self, from: raw) {
            loreEntries = list
        }

        let rulesURL = Self.rootURL.appendingPathComponent("Content/hot-rules.json")
        if let raw = try? Data(contentsOf: rulesURL) {
            _ = CloudConfig.shared.applyServerHotpatch(raw, patchVersion: max(installedVersion, CloudConfig.shared.version))
        }
        let cityOverridesURL = Self.rootURL.appendingPathComponent("Content/city-overrides.json")
        if let raw = try? Data(contentsOf: cityOverridesURL),
           let map = try? dec.decode([String: String].self, from: raw), !map.isEmpty {
            HistoricalBasemaps.applyCityNameOverrides(map)
        }

        // v22.0.0（Stage M3）：自动热挂载外部 JSON 历史剧本扩展包与 DAG 校验外部事件包
        let contentDir = Self.rootURL.appendingPathComponent("Content", isDirectory: true)
        if let contentFiles = try? fm.contentsOfDirectory(at: contentDir, includingPropertiesForKeys: nil) {
            for u in contentFiles.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = u.lastPathComponent
                guard name.hasSuffix(".json"), let raw = try? Data(contentsOf: u), !raw.isEmpty else { continue }
                if name.hasPrefix("historical-scenarios") {
                    _ = HistoricalScenarios.loadExternalScenarioPack(jsonData: raw)
                } else if name.hasPrefix("events-pack") {
                    _ = HistoricalEvents.loadExternalEventPack(jsonData: raw)
                }
            }
        }

        // 1. 挂载 6 时代高清兵模贴图目录并清理 Metal 兵模缓存
        let eraUnitsURL = Self.rootURL.appendingPathComponent("EraUnits", isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: eraUnitsURL.path, isDirectory: &isDir), isDir.boolValue {
            UnitArt.hotPackEraUnitsRoot = eraUnitsURL
        } else {
            UnitArt.hotPackEraUnitsRoot = nil
        }
        MapRenderer.invalidateUnitTextureCache()

        // 2. 清理旧网格与美术缓存，使新下载的 60K/120K 网格立即进入可选档位
        InkPlayerHostView.clearCache()
        BundleArt.clearCache()
        NativeHost.invalidateCatalogCache()
        NativeHost.invalidateCreationInputsCache()

        // 3. 后台无阻塞挂载：8K–16K GPU 卫星瓦片金字塔 + 60K/120K GIS 底图 + 45 纪元国界库 + 纯正中文城市百科
        // 支持单模块勾选下载后独立挂载生效（同时仍拦截旧版 v6–v8 错位瓦片与旧版乱码城市表）
        let root = Self.rootURL
        let atlasFallback = Self.bestAtlasDirectoryURL()
        let activePackVer = installedVersion
        let reliefModVer = UserDefaults.standard.integer(forKey: "hotpack.moduleVersion.relief-tiles")
        let encModVer = UserDefaults.standard.integer(forKey: "hotpack.moduleVersion.encyclopedia")
        let allowRelief = (activePackVer >= 9 || reliefModVer >= 9)
        let allowEncyclopedia = (activePackVer >= 10 || encModVer >= 10)
        // v38.9.5：v38.5.0 起 china 东界扩至 146.5°E、east_asia_japan 北界扩至 54.0°N，
        // 而 hotpack-v7（packVersion 7–16）内全部 china / east_asia_japan.lgtr 均为缺少经纬度头部的旧版 LGTR v1（导致 24.7% 海域错位重影）。
        // 改为无条件拦截这两区的旧版 v1 瓦片（待后续 hotpack-v8 重烘为带画幅校验的 LGTR v2 后自动启用）。
        let staleV1ReliefRegions: Set<String> = ["china", "east_asia_japan"]
        gisMountQueue.async { [weak self] in
            let tilesDir = root.appendingPathComponent("ReliefTiles", isDirectory: true)
            if allowRelief && fm.fileExists(atPath: tilesDir.path) {
                MapTileStreamer.shared.mountDirectory(tilesDir, excludedV1Regions: staleV1ReliefRegions)
            } else {
                MapTileStreamer.shared.unmountAll()
            }
            let activeTier = NativeHost.selectedResolutionTier
            if let atlasURL = atlasFallback {
                HistoricalBasemaps.loadAtlasDirectory(atlasURL, forTier: activeTier)
            }
            let hdMeshDir = root.appendingPathComponent("HDMeshes", isDirectory: true)
            if fm.fileExists(atPath: hdMeshDir.path) {
                HistoricalBasemaps.loadAtlasDirectory(hdMeshDir, forTier: activeTier)
            }
            let encDir = root.appendingPathComponent("Encyclopedia", isDirectory: true)
            if allowEncyclopedia && fm.fileExists(atPath: encDir.path) {
                HistoricalBasemaps.loadAtlasDirectory(encDir, forTier: activeTier)
            }
            let erasDir = root.appendingPathComponent("Eras45", isDirectory: true)
            if fm.fileExists(atPath: erasDir.path) {
                HistoricalErasCatalog.loadDirectory(erasDir)
            }
            _ = EncyclopediaIndex.shared.rebuild(hotPackRoot: root)
            Task { @MainActor [weak self] in
                guard let self, self.gisMountRevision == mount else { return }
                self.invalidateGISIdentity()
                self.isMountingGIS = false
                self.refreshActiveAssetReport()
                GameFeel.shared.reloadAudioEngine()
            }
        }
        refreshActiveAssetReport()
    }

    nonisolated private static func directorySize(_ dir: URL) -> (bytes: Int64, files: Int) {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else {
            return (0, 0)
        }
        var total: Int64 = 0
        var count = 0
        for case let u as URL in en {
            if let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true {
                total += Int64(v.fileSize ?? 0)
                count += 1
            }
        }
        return (total, count)
    }

    /// 实时自检 v8.0.0（hotpack-v7 · 2.1 GB+）7 大零水分精绘模块的磁盘体积与内存/GPU 生效状态。
    func refreshActiveAssetReport() {
        let root = Self.rootURL
        let has60k = MeshCatalog.isAvailable(.high60K, hotPackRoot: root)
        let has120k = MeshCatalog.isAvailable(.ultra120K, hotPackRoot: root)
        let meshStat = Self.directorySize(root.appendingPathComponent("HDMeshes", isDirectory: true))
        let tileSummary = MapTileStreamer.shared.mountedSummary
        let encStat = Self.directorySize(root.appendingPathComponent("Encyclopedia", isDirectory: true))
        let cityCount = HistoricalBasemaps.globalCities().count
        let unitStat = Self.directorySize(root.appendingPathComponent("EraUnits", isDirectory: true))
        let scrollStat = Self.directorySize(root.appendingPathComponent("EventScrolls", isDirectory: true))
        let portraitStat = Self.directorySize(root.appendingPathComponent("GeneralPortraits", isDirectory: true))
        let audioStat = Self.directorySize(root.appendingPathComponent("AudioHD", isDirectory: true))
        let hasStudioV8 = FileManager.default.fileExists(atPath: root.appendingPathComponent("AudioHD/studio-master-v8.json").path)

        let meshDetail: String = (has60k && has120k)
            ? "已挂载 60K（1,200 州）与 120K（2,400 州）精绘拓扑及 12 剧本高精 GIS 国界"
            : (has60k ? "已挂载 60K（1,200 州）精绘拓扑" : "当前使用内置 20K 拓扑 · 下载即解锁 60K/120K 细密州郡")
        let tileDetail: String = tileSummary.regions > 0
            ? "Metal GPU 瓦片金字塔实时流式就绪：\(tileSummary.regions) 大战区 · \(tileSummary.tiles) 块 25.6K 级山川河谷瓦片"
            : "尚未挂载 · 下载即解锁 25.6K 级真实山脉河谷与深海地貌渲染"
        let encDetail: String = cityCount >= 10000
            ? "已挂载 \(cityCount) 座 100% 纯中文真实城市志与 6,000+ 历史将帅人物谱"
            : "当前内置 \(cityCount) 座城市 · 下载扩展至 15,000+ 纯中文真实地名与名将库"
        let unitDetail: String = unitStat.files > 0
            ? "已接管 Metal 兵模管线：\(unitStat.files) 套 6 时代高清军团与舰船贴图"
            : "当前使用程序化雕漆兵模 · 下载即随时代自动换装"
        let scrollDetail: String = scrollStat.files > 0
            ? "已挂载 \(scrollStat.files) 幅史实大事件古舆插画（德奥合并·九一八·闪击波兰·中途岛等）"
            : "尚未挂载 · 下载后历史大事件弹窗展示高清战史卷轴画卷"
        let portraitDetail: String = portraitStat.files > 0
            ? "已挂载 \(portraitStat.files) 枚史实名将与君主肖像徽章"
            : "尚未挂载 · 下载后军团与朝堂展示名将肖像徽章"
        let audioDetail: String = hasStudioV8
            ? "已接管 AVAudio 引擎：v8 工作室物理建模重制（\(audioStat.files) 条交响乐章与实感拟音）"
            : (audioStat.files > 0 ? "检测到旧版音频缓存，更新至 hotpack-v7 即刻切换重制交响母带" : "当前使用经典原作纯净原声 · 下载即解锁重制版时代交响")

        let activePackVer = installedVersion
        let encModVer = UserDefaults.standard.integer(forKey: "hotpack.moduleVersion.encyclopedia")
        let allowEncyclopedia = (activePackVer >= 10 || encModVer >= 10)
        let encActive = (allowEncyclopedia && encStat.bytes > 0) || cityCount >= 10000
        let rulesVer = CloudConfig.shared.version
        let overrideCnt = CloudConfig.shared.cityOverrideCount
        let verifiedFiles = installedHashes.count
        let rulesDetail: String = rulesVer > 0
            ? "云热更规则 v\(rulesVer) 已实装生效（含 \(overrideCnt) 条地名修正、平衡参数与 \(verifiedFiles) 项 SHA256 核验资源）"
            : "尚未拉取云热更规则 · 联网后自动免换包生效"

        let totalScenarios = HistoricalScenarios.allScenarios.count
        let totalEvents = HistoricalEvents.allEvents.count
        let encStats = EncyclopediaIndex.shared.stats
        let cdnTag = (CloudConfig.shared.assetCDNBase?.isEmpty == false) ? "COS/R2 专属对象存储直连" : "多路国内边缘镜像"
        let contentExpansionDetail = "\(totalScenarios) 部历史剧本 · \(totalEvents) 条 DAG 校验事件 · \(max(cityCount, encStats.totalEntries)) 条全典词条（\(cdnTag)）"

        let rows: [ActiveAssetCheck] = [
            ActiveAssetCheck(id: "hot-rules", title: "云端热更规则、平衡与城市译名覆写（实效核验）", detail: rulesDetail, active: rulesVer > 0, sizeBytes: Int64(max(0, verifiedFiles) * 1024)),
            ActiveAssetCheck(id: "m3-content", title: "历史剧本资料片、DAG 事件包与全典索引", detail: contentExpansionDetail, active: true, sizeBytes: 0),
            ActiveAssetCheck(id: "hd-meshes", title: "60K / 120K 精绘拓扑与历史战区 GIS 国界", detail: meshDetail, active: has60k || has120k, sizeBytes: meshStat.bytes),
            ActiveAssetCheck(id: "relief-tiles", title: "25.6K 真实山川河流 GPU 地形瓦片", detail: tileDetail, active: tileSummary.regions > 0, sizeBytes: tileSummary.bytes),
            ActiveAssetCheck(id: "encyclopedia", title: "100% 纯中文全球城市与名将大典", detail: encDetail, active: encActive, sizeBytes: encStat.bytes),
            ActiveAssetCheck(id: "era-units", title: "6 时代高清兵模与战舰贴图", detail: unitDetail, active: unitStat.files > 0, sizeBytes: unitStat.bytes),
            ActiveAssetCheck(id: "event-scrolls", title: "52+ 幅真实历史大事件战史画卷", detail: scrollDetail, active: scrollStat.files > 0, sizeBytes: scrollStat.bytes),
            ActiveAssetCheck(id: "general-portraits", title: "48+ 位真实名将与统帅肖像徽章", detail: portraitDetail, active: portraitStat.files > 0, sizeBytes: portraitStat.bytes),
            ActiveAssetCheck(id: "audio-hd", title: "v8 工作室物理建模重制交响与实感拟音", detail: audioDetail, active: hasStudioV8, sizeBytes: audioStat.bytes),
        ]
        activeAssetReport = rows
        mountedActiveBytes = rows.dropFirst(2).reduce(0) { $0 + $1.sizeBytes }
    }
}
